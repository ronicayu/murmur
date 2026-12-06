import AppKit
import Combine
import Foundation
import Sparkle

/// Finds and installs new versions of Murmur with Sparkle.
///
/// Sparkle only starts when the bundle names a feed over HTTPS and carries the
/// key that signs the updates. A `swift run` build and the test process have
/// neither, so they never contact the feed.
///
/// Sparkle installs the update itself. The exception is an app the user owns
/// in a folder the user cannot write: there Sparkle would ask for an
/// administrator password, so `SelfUpdateSession` downloads and verifies the
/// DMG and exchanges the bundle's `Contents` folder instead (see `SelfUpdate`).
@MainActor
final class UpdateService: NSObject, ObservableObject {
    @Published private(set) var canCheckForUpdates = false

    private var updater: SPUUpdater?
    private var standardDriver: SPUStandardUserDriver?
    private var driver: SelfInstallUserDriver?
    private var session: SelfUpdateSession?
    private var observations: [AnyCancellable] = []

    init(bundle: Bundle = .main) {
        super.init()
        guard Self.isConfigured(infoDictionary: bundle.infoDictionary) else { return }

        let standard = SPUStandardUserDriver(hostBundle: bundle, delegate: nil)
        let driver = SelfInstallUserDriver(standard: standard, bundle: bundle)
        let updater = SPUUpdater(hostBundle: bundle, applicationBundle: bundle, userDriver: driver, delegate: nil)
        driver.owner = self
        do { try updater.start() } catch {
            NSLog("Sparkle could not start: %@", String(describing: error))
            return
        }
        standardDriver = standard
        self.driver = driver
        self.updater = updater
        observations.append(updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canCheckForUpdates = $0 })
        observations.append(NotificationCenter.default
            .publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.installStagedUpdateAtQuit() })
        SelfUpdateSession.removeLeftovers()
    }

    var isAvailable: Bool { updater != nil }

    func checkForUpdates() {
        if let session, session.isReady {
            // The user cancelled the restart earlier: offer it again.
            session.offerRestart()
        } else if let session {
            session.showInFocus()
        } else if updater?.canCheckForUpdates == true {
            updater?.checkForUpdates()
        }
    }

    nonisolated static func isConfigured(infoDictionary: [String: Any]?) -> Bool {
        guard let info = infoDictionary,
              let feed = info["SUFeedURL"] as? String,
              URL(string: feed)?.scheme == "https",
              let key = info["SUPublicEDKey"] as? String,
              Data(base64Encoded: key)?.count == 32
        else { return false }
        return true
    }

    // MARK: Called by the driver and the session

    fileprivate func begin(_ session: SelfUpdateSession) {
        self.session = session
    }

    fileprivate func end(_ session: SelfUpdateSession) {
        if self.session === session { self.session = nil }
    }

    fileprivate var standard: SPUStandardUserDriver? { standardDriver }

    private func installStagedUpdateAtQuit() {
        guard let session, session.isReady else { return }
        do { try session.install() } catch {
            NSLog("The staged update could not be installed at quit: %@", String(describing: error))
        }
    }
}

// MARK: - Self-install session

/// Downloads the DMG, verifies it and exchanges `Contents`, for an update that
/// Sparkle would only install with administrator rights.
@MainActor
fileprivate final class SelfUpdateSession: NSObject, URLSessionDownloadDelegate {
    private let item: SUAppcastItem
    private let bundle: Bundle
    private let bundlePath: String
    private let stageDirectory: String
    private let validator: SelfUpdate.BundleValidator
    private let signature: Data
    private let publicKey: Data
    private let sparkleReply: (SPUUserUpdateChoice) -> Void
    private weak var owner: UpdateService?

    private var urlSession: URLSession?
    private var archivePath: String?
    private var statusCode = 0
    private var reportedLength = false
    private var preparing = false
    private var finished = false
    private var stagedApp: String?
    private var restartRequested = false

    private var standard: SPUStandardUserDriver? { owner?.standard }
    var isReady: Bool { stagedApp != nil && !finished }

    static var stagingRoot: String {
        let caches = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first ?? NSTemporaryDirectory()
        let id = Bundle.main.bundleIdentifier ?? "com.murmur.app"
        return "\(caches)/\(id)/SelfUpdate"
    }

    /// Earlier sessions leave only disposable copies: staged downloads or the
    /// contents a completed update replaced. Move them aside at once so a new
    /// session never races the background deletion.
    static func removeLeftovers() {
        let root = stagingRoot
        guard FileManager.default.fileExists(atPath: root) else { return }
        let trash = root + ".trash-" + UUID().uuidString
        guard rename(root, trash) == 0 else { return }
        DispatchQueue.global(qos: .background).async { try? FileManager.default.removeItem(atPath: trash) }
    }

    /// nil when Sparkle should install as usual, including when it needs no
    /// administrator rights.
    static func make(item: SUAppcastItem, bundle: Bundle, owner: UpdateService,
                     reply: @escaping (SPUUserUpdateChoice) -> Void) -> SelfUpdateSession? {
        let bundlePath = bundle.bundlePath
        guard SelfUpdate.sparkleNeedsAuthorization(bundlePath: bundlePath),
              !item.isInformationOnlyUpdate, !item.isDeltaUpdate, item.installationType == "application",
              item.signingValidationStatus == .succeeded,
              item.fileURL?.scheme == "https",
              let signature = edSignature(of: item),
              let key = bundle.infoDictionary?["SUPublicEDKey"] as? String,
              let publicKey = Data(base64Encoded: key), publicKey.count == 32,
              let validator = SelfUpdate.hostValidator()
        else { return nil }
        let root = stagingRoot
        let folder: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        guard (try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true, attributes: folder)) != nil
        else { return nil }
        if let problem = SelfUpdate.swapIneligibility(bundlePath: bundlePath, stagingRoot: root) {
            NSLog("Using Sparkle's installer: %@", problem)
            return nil
        }
        let stage = root + "/" + UUID().uuidString
        guard (try? FileManager.default.createDirectory(atPath: stage, withIntermediateDirectories: false, attributes: folder)) != nil
        else { return nil }
        return SelfUpdateSession(item: item, bundle: bundle, stage: stage, validator: validator,
                                 signature: signature, publicKey: publicKey, owner: owner, reply: reply)
    }

    private static func edSignature(of item: SUAppcastItem) -> Data? {
        guard let enclosure = item.propertiesDictionary["enclosure"] as? [String: Any],
              let text = enclosure["sparkle:edSignature"] as? String,
              let data = Data(base64Encoded: text), data.count == 64
        else { return nil }
        return data
    }

    private init(item: SUAppcastItem, bundle: Bundle, stage: String, validator: @escaping SelfUpdate.BundleValidator,
                 signature: Data, publicKey: Data, owner: UpdateService,
                 reply: @escaping (SPUUserUpdateChoice) -> Void) {
        self.item = item
        self.bundle = bundle
        self.bundlePath = bundle.bundlePath
        self.stageDirectory = stage
        self.validator = validator
        self.signature = signature
        self.publicKey = publicKey
        self.owner = owner
        self.sparkleReply = reply
        super.init()
    }

    func start() {
        standard?.showDownloadInitiated { [weak self] in self?.finish(error: nil) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
        urlSession = session
        guard let url = item.fileURL else { fail("The update has no download address."); return }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        session.downloadTask(with: request).resume()
    }

    func showInFocus() { standard?.showUpdateInFocus() }

    /// Asks again whether to restart now; otherwise it installs at quit.
    func offerRestart() {
        standard?.showReady(toInstallAndRelaunch: { [weak self] choice in self?.answer(choice) })
    }

    private func answer(_ choice: SPUUserUpdateChoice) {
        standard?.dismissUpdateInstallation()
        // Otherwise the update installs when the application quits.
        guard choice == .install else { return }
        restartRequested = true
        NSApp.terminate(nil)
    }

    private var maximumLength: UInt64 {
        item.contentLength > 0 ? item.contentLength : 1 << 30
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                willPerformHTTPRedirection response: HTTPURLResponse,
                                newRequest request: URLRequest,
                                completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme == "https" ? request : nil)
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData written: Int64, totalBytesWritten total: Int64,
                                totalBytesExpectedToWrite expected: Int64) {
        Task { @MainActor in
            guard !finished else { return }
            if UInt64(total) > maximumLength {
                fail("The update is larger than the update feed advertised.")
                return
            }
            if !reportedLength {
                reportedLength = true
                standard?.showDownloadDidReceiveExpectedContentLength(expected > 0 ? UInt64(expected) : item.contentLength)
            }
            standard?.showDownloadDidReceiveData(ofLength: UInt64(written))
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        // The temporary file disappears when this method returns, so move it
        // before hopping to the main actor.
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let stage = MainActor.assumeIsolated { stageDirectory }
        var moved: String?
        if code == 200 {
            let archive = stage + "/update.dmg"
            if (try? FileManager.default.moveItem(atPath: location.path, toPath: archive)) != nil { moved = archive }
        }
        Task { @MainActor in
            statusCode = code
            archivePath = moved
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        Task { @MainActor in downloadEnded(error: error) }
    }

    private func downloadEnded(error: Error?) {
        urlSession = nil
        guard !finished else { return }
        guard error == nil, let archive = archivePath else {
            let detail = error.map { ": \($0.localizedDescription)" }
                ?? (statusCode != 0 ? " (HTTP \(statusCode))." : ".")
            fail("The update could not be downloaded" + detail)
            return
        }
        var info = stat()
        if stat(archive, &info) != 0 || (item.contentLength > 0 && UInt64(info.st_size) != item.contentLength) {
            fail("The downloaded update has an unexpected size.")
            return
        }
        standard?.showDownloadDidStartExtractingUpdate()
        let input = SelfUpdate.Input(
            archivePath: archive, signature: signature, publicKey: publicKey,
            bundleIdentifier: bundle.bundleIdentifier ?? "", expectedVersion: item.versionString,
            currentVersion: bundle.infoDictionary?["CFBundleVersion"] as? String ?? "",
            stageDirectory: stageDirectory)
        let validator = validator
        preparing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try SelfUpdate.prepare(input, validator: validator) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.prepared(result) } }
        }
    }

    private func prepared(_ result: Result<String, Error>) {
        preparing = false
        if finished { removeStage(); return }
        switch result {
        case .failure(let error):
            fail(error.localizedDescription)
        case .success(let staged):
            stagedApp = staged
            standard?.showExtractionReceivedProgress(1)
            offerRestart()
        }
    }

    /// Exchanges the contents. Called at quit, after the user chose to
    /// restart or simply quit.
    func install() throws {
        guard let stagedApp, !finished else { throw SelfUpdate.Failure("The update is no longer ready.") }
        try SelfUpdate.swap(bundlePath: bundlePath, stagedApp: stagedApp, validator: validator)
        finished = true
        owner?.end(self)
        if restartRequested {
            do { try SelfUpdate.relaunchAfterExit(bundlePath: bundlePath, pid: getpid()) } catch {
                NSLog("Updated, but could not relaunch: %@", String(describing: error))
            }
        }
        // The replaced contents stay in the stage folder until the next launch.
    }

    private func removeStage() {
        let stage = stageDirectory
        DispatchQueue.global(qos: .background).async { try? FileManager.default.removeItem(atPath: stage) }
    }

    private func fail(_ message: String) {
        finish(error: SelfUpdate.Failure(message + " No changes were made to Murmur."))
    }

    /// Ends the session, drops the staged files and releases Sparkle's reply so
    /// later checks can offer the update again.
    private func finish(error: Error?) {
        guard !finished else { return }
        finished = true
        urlSession?.invalidateAndCancel()
        urlSession = nil
        if !preparing { removeStage() }
        owner?.end(self)
        let reply = sparkleReply
        let release = { reply(.dismiss) }
        if let error { standard?.showUpdaterError(error as NSError, acknowledgement: release) } else { release() }
    }
}

// MARK: - User driver

/// Sparkle's standard UI, except that choosing Install for an update that
/// would need administrator rights starts a self-install session instead.
@MainActor
fileprivate final class SelfInstallUserDriver: NSObject, SPUUserDriver {
    private let standard: SPUStandardUserDriver
    private let bundle: Bundle
    weak var owner: UpdateService?

    init(standard: SPUStandardUserDriver, bundle: Bundle) {
        self.standard = standard
        self.bundle = bundle
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        standard.show(request, reply: reply)
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        standard.showUserInitiatedUpdateCheck(cancellation: cancellation)
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        standard.showUpdateFound(with: appcastItem, state: state) { [weak self] choice in
            guard let self, let owner = self.owner, choice == .install, state.stage == .notDownloaded,
                  let session = SelfUpdateSession.make(item: appcastItem, bundle: self.bundle, owner: owner, reply: reply)
            else { reply(choice); return }
            // Sparkle's reply is held until the session ends, which keeps
            // Sparkle from starting a concurrent check or install.
            owner.begin(session)
            session.start()
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) { standard.showUpdateReleaseNotes(with: downloadData) }
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) { standard.showUpdateReleaseNotesFailedToDownloadWithError(error) }
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) { standard.showUpdateNotFoundWithError(error, acknowledgement: acknowledgement) }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) { standard.showUpdaterError(error, acknowledgement: acknowledgement) }
    func showDownloadInitiated(cancellation: @escaping () -> Void) { standard.showDownloadInitiated(cancellation: cancellation) }
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) { standard.showDownloadDidReceiveExpectedContentLength(expectedContentLength) }
    func showDownloadDidReceiveData(ofLength length: UInt64) { standard.showDownloadDidReceiveData(ofLength: length) }
    func showDownloadDidStartExtractingUpdate() { standard.showDownloadDidStartExtractingUpdate() }
    func showExtractionReceivedProgress(_ progress: Double) { standard.showExtractionReceivedProgress(progress) }
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { standard.showReady(toInstallAndRelaunch: reply) }
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        standard.showInstallingUpdate(withApplicationTerminated: applicationTerminated, retryTerminatingApplication: retryTerminatingApplication)
    }
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        standard.showUpdateInstalledAndRelaunched(relaunched, acknowledgement: acknowledgement)
    }
    func showUpdateInFocus() { standard.showUpdateInFocus() }
    func dismissUpdateInstallation() { standard.dismissUpdateInstallation() }
}

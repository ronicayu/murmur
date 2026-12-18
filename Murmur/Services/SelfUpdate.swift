import CoreServices
import CryptoKit
import Foundation
import Security
import Sparkle

/// Installs an update without administrator rights, for an app the user owns
/// inside a folder the user cannot write (`/Applications` of a standard
/// account).
///
/// Sparkle replaces the whole bundle, so it asks for a password whenever the
/// bundle's folder is not writable. When the user owns the bundle itself, its
/// `Contents` folder can be exchanged with a verified copy instead; writing
/// inside a user-owned bundle needs no elevation.
enum SelfUpdate {
    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    /// Throws when the bundle at the path does not meet the trust policy.
    typealias BundleValidator = (_ bundlePath: String) throws -> Void

    struct Input {
        var archivePath: String
        /// 64-byte Ed25519 signature over the whole archive, from the feed.
        var signature: Data
        /// 32-byte Ed25519 public key from the running app's Info.plist.
        var publicKey: Data
        var bundleIdentifier: String
        /// CFBundleVersion the feed advertises.
        var expectedVersion: String
        /// Running CFBundleVersion; the staged app must be newer.
        var currentVersion: String
        /// Private folder on the bundle's volume.
        var stageDirectory: String
    }

    private static let toolTimeout: TimeInterval = 180

    // MARK: Eligibility

    /// Whether Sparkle would need administrator rights to replace this bundle:
    /// it has to write both the bundle and the folder that holds it.
    static func sparkleNeedsAuthorization(bundlePath: String) -> Bool {
        let parent = (bundlePath as NSString).deletingLastPathComponent
        return access(bundlePath, W_OK) != 0 || access(parent, W_OK) != 0
    }

    /// nil when `Contents` can be exchanged with a folder under `stagingRoot`
    /// by the current user; otherwise the reason it cannot.
    static func swapIneligibility(bundlePath: String, stagingRoot: String) -> String? {
        guard bundlePath.hasPrefix("/"), (bundlePath as NSString).pathExtension == "app" else {
            return "The application is not an app bundle."
        }
        if bundlePath.contains("/AppTranslocation/") {
            return "The application is running from a translocated location."
        }
        var bundle = stat(), contents = stat(), staging = stat()
        if let problem = ownedDirectoryProblem(bundlePath, &bundle)
            ?? ownedDirectoryProblem(bundlePath + "/Contents", &contents)
            ?? ownedDirectoryProblem(stagingRoot, &staging) {
            return problem
        }
        // RENAME_SWAP only works within one volume.
        if bundle.st_dev != staging.st_dev || contents.st_dev != bundle.st_dev {
            return "The update staging folder is on a different volume."
        }
        return nil
    }

    /// A real folder (never a symlink) that the current user owns and can
    /// write, without immutable or append-only flags.
    private static func ownedDirectoryProblem(_ path: String, _ info: inout stat) -> String? {
        if lstat(path, &info) != 0 { return "Cannot inspect \(path) (\(String(cString: strerror(errno))))." }
        if info.st_mode & S_IFMT != S_IFDIR { return "\(path) is not a real folder." }
        if info.st_uid != getuid() { return "\(path) is not owned by the current user." }
        if info.st_mode & S_IWUSR == 0 { return "\(path) is not writable by its owner." }
        let locked = UInt32(UF_IMMUTABLE) | UInt32(SF_IMMUTABLE) | UInt32(UF_APPEND) | UInt32(SF_APPEND)
        if info.st_flags & locked != 0 { return "\(path) is locked." }
        return nil
    }

    // MARK: Code signature

    private static func validator(for requirement: SecRequirement) -> BundleValidator {
        { bundlePath in
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: bundlePath, isDirectory: true) as CFURL, [], &code) == errSecSuccess,
                  let code
            else { throw Failure("The update's code signature could not be read.") }
            let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode
                | kSecCSStrictValidate | kSecCSRestrictSymlinks)
            var error: Unmanaged<CFError>?
            let status = SecStaticCodeCheckValidityWithErrors(code, flags, requirement, &error)
            if status != errSecSuccess {
                NSLog("Code signature check failed for %@: %d %@", bundlePath, status,
                      String(describing: error?.takeRetainedValue()))
                throw Failure("The update is not signed by this application's developer.")
            }
        }
    }

    /// Requires the staged app to satisfy the running app's own designated
    /// requirement (same identifier and signing team). nil when the running app
    /// has no team, as with an ad-hoc signature, which can never vouch for a
    /// different build.
    static func hostValidator() -> BundleValidator? {
        var me: SecCode?
        var code: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &code) == errSecSuccess, let code
        else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let signing = info as? [String: Any],
              let team = signing[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty
        else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement
        else { return nil }
        return validator(for: requirement)
    }

    /// For an explicit requirement string. Used by tests.
    static func requirementValidator(_ text: String) -> BundleValidator? {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { return nil }
        return validator(for: requirement)
    }

    // MARK: Prepare

    /// Verifies the archive signature, mounts it read-only, copies the single
    /// app with the bundle identifier into the stage folder and checks the
    /// copy. Returns the staged app's path. Blocks; call off the main thread.
    static func prepare(_ input: Input, validator: BundleValidator) throws -> String {
        guard input.signature.count == 64, input.publicKey.count == 32 else {
            throw Failure("The update signature or public key is malformed.")
        }
        guard let archive = try? Data(contentsOf: URL(fileURLWithPath: input.archivePath), options: .mappedIfSafe) else {
            throw Failure("The downloaded update could not be read.")
        }
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: input.publicKey),
              key.isValidSignature(input.signature, for: archive)
        else { throw Failure("The update's signature is invalid. It was not installed.") }

        let files = FileManager.default
        let mount = input.stageDirectory + "/mount"
        let staging = input.stageDirectory + "/app"
        let privateFolder: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try files.createDirectory(atPath: mount, withIntermediateDirectories: false, attributes: privateFolder)
        try files.createDirectory(atPath: staging, withIntermediateDirectories: false, attributes: privateFolder)
        // The signature is already verified, so hdiutil's checksum pass is
        // redundant. Never browse, auto-open or mount writable.
        try run("/usr/bin/hdiutil", ["attach", input.archivePath, "-mountpoint", mount,
                                      "-readonly", "-nobrowse", "-noautoopen", "-noverify", "-quiet"])
        var staged: String?
        var copyError: Error?
        do {
            let source = try findApp(in: mount, bundleIdentifier: input.bundleIdentifier)
            let destination = staging + "/" + (source as NSString).lastPathComponent
            try run("/usr/bin/ditto", [source, destination])
            staged = destination
        } catch {
            copyError = error
        }
        do { try run("/usr/bin/hdiutil", ["detach", mount, "-quiet"]) } catch {
            try? run("/usr/bin/hdiutil", ["detach", mount, "-force", "-quiet"])
        }
        guard let staged else { throw copyError ?? Failure("The update could not be copied.") }

        var info = stat()
        guard lstat(staged + "/Contents", &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              let plist = bundleInfo(staged),
              plist["CFBundleIdentifier"] as? String == input.bundleIdentifier,
              let version = plist["CFBundleVersion"] as? String
        else { throw Failure("The update's application bundle is malformed.") }
        guard version == input.expectedVersion else {
            throw Failure("The update's version does not match the update feed.")
        }
        guard SUStandardVersionComparator.default.compareVersion(version, toVersion: input.currentVersion) == .orderedDescending else {
            throw Failure("The update is not newer than the installed version.")
        }
        // Keep future updates verifiable: never install a build without a key.
        guard let stagedKey = plist["SUPublicEDKey"] as? String, Data(base64Encoded: stagedKey)?.count == 32 else {
            throw Failure("The update has no update signing key.")
        }
        try validator(staged)
        return staged
    }

    // MARK: Swap

    /// Atomically exchanges `bundlePath/Contents` with `stagedApp/Contents`,
    /// checks the result and swaps back if the check fails. Afterwards the
    /// previous contents are at `stagedApp/Contents`.
    static func swap(bundlePath: String, stagedApp: String, validator: BundleValidator) throws {
        if let problem = swapIneligibility(bundlePath: bundlePath, stagingRoot: stagedApp) {
            throw Failure(problem)
        }
        let installed = bundlePath + "/Contents"
        let replacement = stagedApp + "/Contents"
        var info = stat()
        guard lstat(replacement, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
            throw Failure("The staged update is missing.")
        }
        // One atomic exchange: the installed path is never left without Contents.
        guard renamex_np(replacement, installed, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure("Could not replace the application's contents (\(String(cString: strerror(errno)))).")
        }
        do {
            try validator(bundlePath)
        } catch {
            guard renamex_np(replacement, installed, UInt32(RENAME_SWAP)) == 0 else {
                throw Failure("The installed update failed verification and the previous version could not be restored (\(String(cString: strerror(errno)))).")
            }
            throw error
        }
        // Refresh Finder and Launch Services for the new version.
        utimes(bundlePath, nil)
        LSRegisterURL(URL(fileURLWithPath: bundlePath, isDirectory: true) as CFURL, true)
    }

    /// Opens the bundle once process `pid` has exited. Modifies no bundle.
    static func relaunchAfterExit(bundlePath: String, pid: pid_t) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Positional arguments only; no path is ever put into the script.
        task.arguments = ["-c",
                          #"i=0; while /bin/kill -0 "$1" 2>/dev/null && [ $i -lt 600 ]; do /bin/sleep 0.1; i=$((i+1)); done; exec /usr/bin/open "$2""#,
                          "murmur-relaunch", String(pid), bundlePath]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
    }

    // MARK: Helpers

    private static func bundleInfo(_ bundlePath: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: bundlePath + "/Contents/Info.plist") else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    private static func findApp(in volume: String, bundleIdentifier: String) throws -> String {
        var found: String?
        for name in try FileManager.default.contentsOfDirectory(atPath: volume) where (name as NSString).pathExtension == "app" {
            let path = volume + "/" + name
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  bundleInfo(path)?["CFBundleIdentifier"] as? String == bundleIdentifier
            else { continue }
            if found != nil { throw Failure("The update contains more than one copy of the application.") }
            found = path
        }
        guard let found else { throw Failure("The update does not contain this application.") }
        return found
    }

    /// Runs an Apple tool with no shell, no inherited stdin and a hard timeout.
    private static func run(_ tool: String, _ arguments: [String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        task.standardError = errors
        let done = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in done.signal() }
        let name = (tool as NSString).lastPathComponent
        do { try task.run() } catch { throw Failure("Could not run \(name): \(error.localizedDescription)") }
        var output = Data()
        let reading = DispatchGroup()
        reading.enter()
        DispatchQueue.global(qos: .utility).async {
            output = errors.fileHandleForReading.readDataToEndOfFile()
            reading.leave()
        }
        if done.wait(timeout: .now() + toolTimeout) == .timedOut {
            task.terminate()
            _ = done.wait(timeout: .now() + 5)
            throw Failure("\(name) timed out.")
        }
        _ = reading.wait(timeout: .now() + 5)
        guard task.terminationReason == .exit, task.terminationStatus == 0 else {
            let detail = (String(data: output, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(detail.isEmpty ? "\(name) failed." : "\(name) failed: \(detail)")
        }
    }
}

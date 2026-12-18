import CryptoKit
import XCTest
@testable import Murmur

/// The update install that needs no administrator rights. Every test builds
/// its own stand-in apps and disk images in a temporary folder.
final class SelfUpdateTests: XCTestCase {
    private let identifier = "com.example.selfupdatetest"
    private var folders: [String] = []
    private let signingKey = Curve25519.Signing.PrivateKey()

    override func tearDownWithError() throws {
        for folder in folders {
            _ = shell("/bin/chmod", ["-R", "u+w", folder])
            try? FileManager.default.removeItem(atPath: folder)
        }
        folders = []
    }

    // MARK: Eligibility

    func test_anOwnedBundleInAFolderTheUserCannotWrite_needsSparkleAuthorization_butCanSwap() throws {
        let root = try scratch()
        let applications = root + "/Applications"
        try FileManager.default.createDirectory(atPath: applications, withIntermediateDirectories: true)
        let app = try makeApp(in: applications, version: "1")
        let stage = try scratch()
        XCTAssertTrue(!SelfUpdate.sparkleNeedsAuthorization(bundlePath: app))

        _ = shell("/bin/chmod", ["555", applications])

        XCTAssertTrue(SelfUpdate.sparkleNeedsAuthorization(bundlePath: app))
        XCTAssertEqual(SelfUpdate.swapIneligibility(bundlePath: app, stagingRoot: stage), nil)
    }

    func test_aSymlinkIsNotASwappableBundle() throws {
        let root = try scratch()
        let app = try makeApp(in: root, version: "1")
        let link = root + "/Link.app"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: app)

        XCTAssertTrue(SelfUpdate.swapIneligibility(bundlePath: link, stagingRoot: try scratch()) != nil)
    }

    func test_aPathThatIsNotAnAppIsNotSwappable() throws {
        let root = try scratch()

        XCTAssertTrue(SelfUpdate.swapIneligibility(bundlePath: root, stagingRoot: root) != nil)
        XCTAssertTrue(SelfUpdate.swapIneligibility(bundlePath: "Murmur.app", stagingRoot: root) != nil)
        XCTAssertTrue(SelfUpdate.swapIneligibility(bundlePath: "/private/AppTranslocation/X/d/Murmur.app", stagingRoot: root) != nil)
    }

    // MARK: Prepare

    func test_prepare_stagesANewerSignedApp() throws {
        let (dmg, signature) = try makeUpdate(version: "2")
        let stage = try makeStage()

        let staged = try SelfUpdate.prepare(input(dmg, signature, stage: stage, expected: "2", current: "1"),
                                            validator: { _ in })

        XCTAssertEqual(try version(of: staged), "2")
    }

    func test_prepare_refusesASignatureFromAnotherKey() throws {
        let (dmg, _) = try makeUpdate(version: "2")
        let other = try Curve25519.Signing.PrivateKey().signature(for: Data(contentsOf: URL(fileURLWithPath: dmg)))
        let stage = try makeStage()

        XCTAssertThrowsError(try SelfUpdate.prepare(input(dmg, other, stage: stage, expected: "2", current: "1"),
                                                    validator: { _ in }))
        XCTAssertTrue(!FileManager.default.fileExists(atPath: stage + "/app"))
    }

    func test_prepare_refusesAChangedArchive() throws {
        let (dmg, signature) = try makeUpdate(version: "2")
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: dmg))
        try handle.seekToEnd()
        handle.write(Data([0]))
        try handle.close()

        XCTAssertThrowsError(try SelfUpdate.prepare(input(dmg, signature, stage: try makeStage(), expected: "2", current: "1"),
                                                    validator: { _ in }))
    }

    func test_prepare_refusesAVersionTheFeedDidNotAdvertise() throws {
        let (dmg, signature) = try makeUpdate(version: "2")

        XCTAssertThrowsError(try SelfUpdate.prepare(input(dmg, signature, stage: try makeStage(), expected: "3", current: "1"),
                                                    validator: { _ in }))
    }

    func test_prepare_refusesAnUpdateThatIsNotNewer() throws {
        let (dmg, signature) = try makeUpdate(version: "2")

        XCTAssertThrowsError(try SelfUpdate.prepare(input(dmg, signature, stage: try makeStage(), expected: "2", current: "2"),
                                                    validator: { _ in }))
    }

    func test_prepare_refusesABuildWithoutAnUpdateKey() throws {
        let (dmg, signature) = try makeUpdate(version: "2", withUpdateKey: false)

        XCTAssertThrowsError(try SelfUpdate.prepare(input(dmg, signature, stage: try makeStage(), expected: "2", current: "1"),
                                                    validator: { _ in }))
    }

    func test_prepare_refusesAnAppWithAnotherIdentifier() throws {
        let (dmg, signature) = try makeUpdate(version: "2", identifier: "com.example.other")

        XCTAssertThrowsError(try SelfUpdate.prepare(input(dmg, signature, stage: try makeStage(), expected: "2", current: "1"),
                                                    validator: { _ in }))
    }

    func test_prepare_refusesWhenTheCodeSignatureCheckFails() throws {
        let (dmg, signature) = try makeUpdate(version: "2")
        let validator = try XCTUnwrap(SelfUpdate.requirementValidator(#"identifier "com.example.someoneelse""#))

        XCTAssertThrowsError(try SelfUpdate.prepare(input(dmg, signature, stage: try makeStage(), expected: "2", current: "1"),
                                                    validator: validator))
    }

    func test_requirementValidator_acceptsASignedAppWithThatIdentifier() throws {
        let app = try makeApp(in: try scratch(), version: "1")
        let validator = try XCTUnwrap(SelfUpdate.requirementValidator("identifier \"\(identifier)\""))

        try validator(app)
    }

    // MARK: Swap

    func test_swap_putsTheNewContentsInPlace_inAFolderTheUserCannotWrite() throws {
        let root = try scratch()
        let applications = root + "/Applications"
        try FileManager.default.createDirectory(atPath: applications, withIntermediateDirectories: true)
        let installed = try makeApp(in: applications, version: "1")
        let staged = try prepared(version: "2")
        _ = shell("/bin/chmod", ["555", applications])

        try SelfUpdate.swap(bundlePath: installed, stagedApp: staged, validator: { _ in })

        XCTAssertEqual(try version(of: installed), "2")
        XCTAssertEqual(try version(of: staged), "1")
    }

    func test_swap_putsTheOldContentsBack_whenTheNewOnesFailTheCheck() throws {
        let installed = try makeApp(in: try scratch(), version: "1")
        let staged = try prepared(version: "2")

        XCTAssertThrowsError(try SelfUpdate.swap(bundlePath: installed, stagedApp: staged,
                                                 validator: { _ in throw SelfUpdate.Failure("rejected") }))

        XCTAssertEqual(try version(of: installed), "1")
        XCTAssertEqual(try version(of: staged), "2")
    }

    func test_swap_refusesWhenTheStagedUpdateIsMissing() throws {
        let installed = try makeApp(in: try scratch(), version: "1")
        let empty = try makeStage()

        XCTAssertThrowsError(try SelfUpdate.swap(bundlePath: installed, stagedApp: empty, validator: { _ in }))
        XCTAssertEqual(try version(of: installed), "1")
    }

    // MARK: Helpers

    private func scratch() throws -> String {
        let path = NSTemporaryDirectory() + "SelfUpdateTests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        folders.append(path)
        return path
    }

    private func makeStage() throws -> String { try scratch() }

    @discardableResult
    private func shell(_ tool: String, _ arguments: [String]) -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
        return task.terminationStatus
    }

    /// A signed stand-in app with the given version.
    private func makeApp(in folder: String, version: String, identifier: String? = nil,
                         withUpdateKey: Bool = true) throws -> String {
        let app = folder + "/Stand In.app"
        let files = FileManager.default
        try files.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
        var plist: [String: Any] = [
            "CFBundleIdentifier": identifier ?? self.identifier,
            "CFBundleExecutable": "StandIn",
            "CFBundleVersion": version,
            "CFBundleShortVersionString": version,
            "CFBundlePackageType": "APPL",
        ]
        if withUpdateKey { plist["SUPublicEDKey"] = Data(repeating: 9, count: 32).base64EncodedString() }
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: app + "/Contents/Info.plist"))
        try "#!/bin/sh\nexit 0\n".write(toFile: app + "/Contents/MacOS/StandIn", atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app + "/Contents/MacOS/StandIn")
        XCTAssertEqual(shell("/usr/bin/codesign", ["--force", "--sign", "-", app]), 0)
        return app
    }

    /// A disk image holding a stand-in app, and the Ed25519 signature of its bytes.
    private func makeUpdate(version: String, identifier: String? = nil,
                            withUpdateKey: Bool = true) throws -> (dmg: String, signature: Data) {
        let source = try scratch()
        _ = try makeApp(in: source, version: version, identifier: identifier, withUpdateKey: withUpdateKey)
        let dmg = try scratch() + "/update.dmg"
        XCTAssertEqual(shell("/usr/bin/hdiutil", ["create", "-quiet", "-volname", "Stand In", "-srcfolder", source,
                                                  "-format", "UDZO", dmg]), 0)
        let signature = try signingKey.signature(for: Data(contentsOf: URL(fileURLWithPath: dmg)))
        return (dmg, signature)
    }

    private func input(_ dmg: String, _ signature: Data, stage: String, expected: String,
                       current: String) -> SelfUpdate.Input {
        SelfUpdate.Input(archivePath: dmg, signature: signature,
                         publicKey: signingKey.publicKey.rawRepresentation, bundleIdentifier: identifier,
                         expectedVersion: expected, currentVersion: current, stageDirectory: stage)
    }

    /// A staged app of the given version, as `prepare` leaves it.
    private func prepared(version: String) throws -> String {
        let (dmg, signature) = try makeUpdate(version: version)
        return try SelfUpdate.prepare(input(dmg, signature, stage: try makeStage(), expected: version, current: "0"),
                                      validator: { _ in })
    }

    private func version(of app: String) throws -> String {
        let data = try Data(contentsOf: URL(fileURLWithPath: app + "/Contents/Info.plist"))
        let plist = try XCTUnwrap(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        return try XCTUnwrap(plist["CFBundleVersion"] as? String)
    }
}

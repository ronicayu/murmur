import XCTest
@testable import Murmur

final class UpdateServiceTests: XCTestCase {
    private let key = Data(repeating: 7, count: 32).base64EncodedString()

    func test_isConfigured_whenFeedIsHttpsAndKeyIsAnEd25519PublicKey() {
        XCTAssertTrue(UpdateService.isConfigured(infoDictionary: [
            "SUFeedURL": "https://example.com/appcast.xml",
            "SUPublicEDKey": key,
        ]))
    }

    func test_isNotConfigured_withoutAFeedOrKey() {
        XCTAssertFalse(UpdateService.isConfigured(infoDictionary: nil))
        XCTAssertFalse(UpdateService.isConfigured(infoDictionary: [:]))
        XCTAssertFalse(UpdateService.isConfigured(infoDictionary: ["SUFeedURL": "https://example.com/a.xml"]))
        XCTAssertFalse(UpdateService.isConfigured(infoDictionary: ["SUPublicEDKey": key]))
    }

    func test_isNotConfigured_forAPlainHttpFeed() {
        XCTAssertFalse(UpdateService.isConfigured(infoDictionary: [
            "SUFeedURL": "http://example.com/appcast.xml",
            "SUPublicEDKey": key,
        ]))
    }

    func test_isNotConfigured_forAKeyThatIsNotThirtyTwoBytes() {
        XCTAssertFalse(UpdateService.isConfigured(infoDictionary: [
            "SUFeedURL": "https://example.com/appcast.xml",
            "SUPublicEDKey": Data(repeating: 7, count: 16).base64EncodedString(),
        ]))
        XCTAssertFalse(UpdateService.isConfigured(infoDictionary: [
            "SUFeedURL": "https://example.com/appcast.xml",
            "SUPublicEDKey": "not base64",
        ]))
    }

    @MainActor
    func test_aBundleWithoutAFeed_offersNoUpdateCheck() {
        let service = UpdateService(bundle: Bundle(for: UpdateServiceTests.self))

        XCTAssertFalse(service.isAvailable)
        XCTAssertFalse(service.canCheckForUpdates)
    }
}

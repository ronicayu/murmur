import Combine
import Foundation
import Sparkle

/// Finds and installs new versions of Murmur with Sparkle.
///
/// Sparkle only starts when the bundle names a feed over HTTPS and carries the
/// key that signs the updates. A `swift run` build and the test process have
/// neither, so they never contact the feed.
@MainActor
final class UpdateService: ObservableObject {
    @Published private(set) var canCheckForUpdates = false

    private let controller: SPUStandardUpdaterController?
    private var observation: AnyCancellable?

    init(bundle: Bundle = .main) {
        guard Self.isConfigured(infoDictionary: bundle.infoDictionary) else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        observation = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canCheckForUpdates = $0 }
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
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
}

import Sparkle

/// Sparkle auto-updates, fed from the appcast attached to each GitHub release.
@MainActor
final class Updater {
    private let controller = SPUStandardUpdaterController(
        // Debug builds aren't signed for updates.
        startingUpdater: _isDebugAssertConfiguration() == false,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

    var checksAutomatically: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() { controller.checkForUpdates(nil) }
}

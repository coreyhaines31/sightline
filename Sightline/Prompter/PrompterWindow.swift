import AppKit
import SightlineCore

/// Covers the teleprompter's display without taking focus from the recording app.
///
/// Updates its canvas directly: macOS pauses SwiftUI in windows it considers covered, and it
/// counts this one as covered while the main display shows the desktop.
@MainActor
final class PrompterWindow {
    private let canvas = PrompterCanvasView()
    private var panel: NSPanel?

    func show(on screen: NSScreen?) {
        guard let screen else { return hide() }
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
    }

    func update(follower: ScriptFollower, settings: PrompterSettings, canvasSize: CGSize, cue: PrompterCue) {
        canvas.isMirrored = settings.isMirrored
        canvas.update(follower: follower, settings: settings, canvasSize: canvasSize, cue: cue)
    }

    func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        // Hiding Say The Lines (⌘H) to see the recording app must not blank the teleprompter.
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .black
        panel.contentView = canvas
        return panel
    }
}

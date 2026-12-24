import AppKit
import SightlineCore
import SwiftUI

enum PrompterCue: Equatable {
    case live, noSound, paused, countdown(Int)
}

/// Draws the script as the teleprompter shows it. The desk preview uses the same view scaled down,
/// so both always break lines and scroll identically.
struct PrompterCanvas: NSViewRepresentable {
    let follower: ScriptFollower
    let settings: PrompterSettings
    let canvasSize: CGSize
    let cue: PrompterCue
    var onClickCharacter: ((Int) -> Void)?

    func makeNSView(context: Context) -> PrompterCanvasView { PrompterCanvasView() }

    func updateNSView(_ view: PrompterCanvasView, context: Context) {
        view.onClickCharacter = onClickCharacter
        view.update(follower: follower, settings: settings, canvasSize: canvasSize, cue: cue)
    }
}

final class PrompterCanvasView: NSView {
    var isMirrored = false { didSet { if isMirrored != oldValue { needsDisplay = true } } }
    var onClickCharacter: ((Int) -> Void)?

    private let storage = NSTextStorage()
    private let layout = NSLayoutManager()
    private let container = NSTextContainer()
    private var script = ScriptText("")
    private var words: [ScriptText.Word] { script.words }
    private var cue = PrompterCue.live
    private var position = 0
    private var canvasSize = CGSize(width: 1280, height: 720)
    private var textWidth = 0.75
    private var readingLine = 0.42
    private var fontSize = 0.0
    /// Optical middle of the current line's lowercase letters, in text coordinates.
    private var lineMiddle: CGFloat = 0
    /// The part of the text on the reading line, eased toward `lineMiddle`.
    private var scroll: CGFloat?
    private var displayLink: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(follower: ScriptFollower, settings: PrompterSettings, canvasSize: CGSize, cue: PrompterCue) {
        if self.cue != cue {
            self.cue = cue
            needsDisplay = true
        }
        let textChanged = storage.string != follower.script.text
        let layoutChanged = textChanged || fontSize != settings.fontSize || self.canvasSize != canvasSize
            || textWidth != settings.textWidth || readingLine != settings.readingLine
        guard layoutChanged || position != follower.position else { return }

        if layoutChanged {
            script = follower.script
            fontSize = settings.fontSize
            textWidth = settings.textWidth
            readingLine = settings.readingLine
            self.canvasSize = canvasSize
            container.size = CGSize(width: canvasSize.width * textWidth, height: .greatestFiniteMagnitude)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = 1.12
            storage.setAttributedString(NSAttributedString(string: follower.script.text, attributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .paragraphStyle: paragraph
            ]))
            let headingFont = NSFont.systemFont(ofSize: fontSize * 0.45, weight: .bold)
            for section in script.sections {
                storage.addAttribute(.font, value: headingFont, range: section.range)
                // Keep the # marks in the text, so clicks land on the right word, but take up no room.
                let marker = NSRange(location: section.range.location, length: section.markerLength)
                storage.addAttribute(.font, value: NSFont.systemFont(ofSize: 0.1), range: marker)
            }
            layout.ensureLayout(for: container)
        }
        position = follower.position
        highlight()
        if textChanged || scroll == nil { scroll = lineMiddle }
        needsDisplay = true
        animate()
    }

    private func highlight() {
        guard !words.isEmpty else { return }
        let word = words[min(position, words.count - 1)].range
        let glyph = layout.glyphIndexForCharacter(at: word.location)
        var lineGlyphs = NSRange()
        let lineRect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &lineGlyphs)
        let baseline = lineRect.minY + layout.location(forGlyphAt: glyph).y
        lineMiddle = baseline - NSFont.systemFont(ofSize: fontSize, weight: .semibold).xHeight / 2
        let line = layout.characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil)

        storage.beginEditing()
        let all = NSRange(location: 0, length: storage.length)
        let alreadyRead = NSRange(location: 0, length: line.location)
        storage.addAttribute(.foregroundColor, value: NSColor(white: 0.62, alpha: 1), range: all)
        storage.addAttribute(.foregroundColor, value: NSColor(white: 0.36, alpha: 1), range: alreadyRead)
        storage.addAttribute(.foregroundColor, value: NSColor.white, range: line)
        for aside in script.notes + script.sections.map(\.range) {
            storage.addAttribute(.foregroundColor, value: NSColor.aside, range: aside)
        }
        if position < words.count {
            storage.addAttribute(.foregroundColor, value: NSColor.sightline, range: word)
        }
        storage.endEditing()
    }

    // MARK: - Drawing

    private var scale: CGFloat { bounds.width / canvasSize.width }

    private var textOrigin: CGPoint {
        CGPoint(x: canvasSize.width * (1 - textWidth) / 2, y: canvasSize.height * readingLine - (scroll ?? 0))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, canvasSize.width > 0 else { return }
        NSColor.black.setFill()
        bounds.fill()
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: scale, y: scale)
        if isMirrored {
            context.translateBy(x: canvasSize.width, y: 0)
            context.scaleBy(x: -1, y: 1)
        }

        let origin = textOrigin
        let visible = CGRect(x: 0, y: -origin.y, width: container.size.width, height: canvasSize.height)
        layout.drawGlyphs(forGlyphRange: layout.glyphRange(forBoundingRect: visible, in: container), at: origin)

        // Marker beside the reading line.
        let size = fontSize * 0.32
        let middle = canvasSize.height * readingLine
        let marker = NSBezierPath()
        marker.move(to: CGPoint(x: origin.x - size * 2, y: middle - size))
        marker.line(to: CGPoint(x: origin.x - size * 0.7, y: middle))
        marker.line(to: CGPoint(x: origin.x - size * 2, y: middle + size))
        marker.close()
        // The speaker only sees the glass, so this is where they learn it stopped following.
        (cue == .live ? NSColor.sightline : NSColor(white: 0.45, alpha: 1)).setFill()
        marker.fill()

        let fade = canvasSize.height * 0.12
        let gradient = NSGradient(starting: .black, ending: .black.withAlphaComponent(0))
        gradient?.draw(in: CGRect(x: 0, y: 0, width: canvasSize.width, height: fade), angle: 90)
        gradient?.draw(in: CGRect(x: 0, y: canvasSize.height - fade, width: canvasSize.width, height: fade), angle: -90)
        if case .countdown(let count) = cue { draw(count: count) }
        if cue == .noSound { drawNoSound() }
    }

    /// At the bottom edge, away from the line being read.
    private func drawNoSound() {
        let height = canvasSize.height * 0.085
        let text = NSAttributedString(string: "No sound. Check your microphone.", attributes: [
            .font: NSFont.systemFont(ofSize: height * 0.5, weight: .semibold), .foregroundColor: NSColor.black
        ])
        let size = text.size()
        let banner = CGRect(
            x: (canvasSize.width - size.width) / 2 - height * 0.5, y: canvasSize.height - height * 1.4,
            width: size.width + height, height: height
        )
        NSColor.sightline.setFill()
        NSBezierPath(roundedRect: banner, xRadius: height / 2, yRadius: height / 2).fill()
        text.draw(at: CGPoint(x: banner.midX - size.width / 2, y: banner.midY - size.height / 2))
    }

    private func draw(count: Int) {
        NSColor.black.withAlphaComponent(0.7).setFill()
        CGRect(origin: .zero, size: canvasSize).fill()
        let text = NSAttributedString(string: "\(count)", attributes: [
            .font: NSFont.systemFont(ofSize: canvasSize.height * 0.4, weight: .bold), .foregroundColor: NSColor.sightline
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: (canvasSize.width - size.width) / 2, y: canvasSize.height * readingLine - size.height / 2))
    }

    // MARK: - Scrolling

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let screenChanged = NSWindow.didChangeScreenNotification
        NotificationCenter.default.removeObserver(self, name: screenChanged, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(linkToScreen), name: screenChanged, object: window
            )
        }
        linkToScreen()
    }

    /// Follows the screen's refresh rather than the view's, which stops when macOS considers the window covered.
    @objc private func linkToScreen() {
        displayLink?.invalidate()
        displayLink = window?.screen?.displayLink(target: self, selector: #selector(step))
        displayLink?.add(to: .main, forMode: .common)
        lastFrame = 0
    }

    private func animate() {
        guard let displayLink, scroll != lineMiddle else { return }
        if displayLink.isPaused { lastFrame = 0 }
        displayLink.isPaused = false
    }

    @objc private func step(_ link: CADisplayLink) {
        let elapsed = lastFrame == 0 ? link.duration : link.timestamp - lastFrame
        lastFrame = link.timestamp
        let target = lineMiddle
        let next = (scroll ?? target) + (target - (scroll ?? target)) * (1 - exp(-elapsed * 7))
        if abs(target - next) < 0.3 {
            scroll = target
            link.isPaused = true
        } else {
            scroll = next
        }
        needsDisplay = true
    }

    // MARK: - Clicking a word

    override func mouseDown(with event: NSEvent) {
        guard let onClickCharacter, storage.length > 0 else { return }
        let point = convert(event.locationInWindow, from: nil)
        let origin = textOrigin
        let inText = CGPoint(x: point.x / scale - origin.x, y: point.y / scale - origin.y)
        onClickCharacter(layout.characterIndex(for: inText, in: container, fractionOfDistanceBetweenInsertionPoints: nil))
    }
}

extension NSColor {
    /// Notes and section names, which aren't read aloud.
    static let aside = NSColor(srgbRed: 0.45, green: 0.62, blue: 0.78, alpha: 1)
    static let sightline = NSColor(srgbRed: 1, green: 0.79, blue: 0.28, alpha: 1)
}

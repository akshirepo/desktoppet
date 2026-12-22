#if canImport(AppKit)
import AppKit
import SpriteKit

protocol SceneInputHandler: AnyObject {
    func mouseDown(at global: CGPoint)
    func mouseDragged(to global: CGPoint)
    func mouseUp(at global: CGPoint)
    func rightMouseDown(_ event: NSEvent, in view: NSView)
}

final class OverlayScene: SKScene {
    weak var input: SceneInputHandler?

    override func mouseDown(with event: NSEvent) { input?.mouseDown(at: NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { input?.mouseDragged(to: NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { input?.mouseUp(at: NSEvent.mouseLocation) }
    override func rightMouseDown(with event: NSEvent) {
        if let view { input?.rightMouseDown(event, in: view) }
    }
}

/// Accepts the click that would otherwise only activate the inactive panel.
final class OverlaySKView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Transparent, borderless, always-on-top panel covering one screen.
final class OverlayWindow: NSPanel {
    let skView: OverlaySKView
    let scene: OverlayScene

    /// Drawing on a whole screen takes three pictures the size of it, over 100 MB on a Retina display. With nothing on
    /// it the display's view shrinks to a speck in the corner, which gives those back. The scene keeps its corner at
    /// the screen's, so whatever is placed on it lands where it should once it's awake again.
    var isResting = false {
        didSet {
            guard isResting != oldValue, let whole = contentView?.bounds.size else { return }
            skView.setFrameSize(isResting ? Self.speck : whole)
        }
    }
    private static let speck = NSSize(width: 16, height: 16)

    init(screen: NSScreen) {
        let frame = screen.frame
        skView = OverlaySKView(frame: NSRect(origin: .zero, size: frame.size))
        scene = OverlayScene(size: frame.size)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        skView.allowsTransparency = true
        scene.backgroundColor = .clear
        scene.scaleMode = .resizeFill
        skView.presentScene(scene)
        contentView = NSView(frame: skView.frame)
        contentView?.addSubview(skView)
        setFrame(frame, display: false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
#endif

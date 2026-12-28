#if canImport(AppKit)
import CorgiCore
import SpriteKit

protocol AnimationBackend: AnimationPlaybackBackend {
    /// Root node. Its origin is the corgi's feet.
    var node: SKNode { get }
    /// Idle canvas size in points, used to position effects.
    var size: CGSize { get }
    /// The pose it's in, relative to the feet, including its anchor and facing.
    var spriteBounds: CGRect { get }
    /// Stable envelope for normal movement, excluding window grips and transient effects.
    var movementBounds: CGRect { get }
    /// Unmirrored canvas for a resolved pose, used to validate a window grip.
    func bounds(for state: AnimState) -> CGRect
    /// Posture of each pose for this pet, used to route transitions.
    var postures: [AnimState: Posture] { get }
    var available: Set<AnimState> { get }
    /// Named transition animations the pack has ("stand>sit", "enter:watch", ...).
    var bridgeNames: Set<String> { get }
    var directPairs: Set<[AnimState]> { get }
    var spriteNode: SKSpriteNode { get }
    var lastSetSize: String { get }
    /// The size the sprite was last given, before the node's display scale.
    var expectedSpriteSize: CGSize { get }
    /// How fast the current loop plays: legs go as fast as the pet does. Back to 1 with every new pose.
    var pace: Double { get set }
    /// Moves everything on by `dt`: the frames, and the weight of `body` behind them.
    func advance(dt: TimeInterval, body: Body)
    /// What's on plays once, and has: it stays on its last picture.
    var isPlayedOut: Bool { get }
    /// It stays on the first picture of what it's in from the next still moment on, ready to start at a word.
    func holdStill(_ on: Bool)
    var isWaiting: Bool { get }
    /// Where it touches the other pet or the ball in this pose, relative to the feet and facing right, and how long after
    /// it starts. Nil when it has no art for that.
    func meeting(in state: AnimState) -> (at: CGPoint, after: TimeInterval)?
    /// It does that act of the pose it's in as soon as it can.
    func want(_ act: String)
    /// The cursor came by on that side.
    func notice(_ toward: Toward)
    /// You're talking: it looks up and listens until you're done, if its pose has a way to.
    func listen(_ on: Bool)
    func setFacing(right: Bool, animated: Bool, dt: TimeInterval)
    /// How far below its feet the floor it casts a shadow on is. Nil for none.
    func setShadow(drop: CGFloat?)
    /// Where a pose that says so has things rising from it, like a sleeper's Zzz. Relative to the feet, as it faces now.
    var puffPoint: CGPoint? { get }
    /// The ball it plays with. Nil when its pack has no picture of one.
    var ball: BallArt? { get }
    /// What's on screen has the caught ball drawn in it.
    var drawsBall: Bool { get }
    /// The screen of the TV it's watching, relative to the feet, as it faces now. Nil when there's none on.
    var tv: CGRect? { get }
    /// Puts the next thing on it.
    func zap()
    /// Height above the feet where speech and thought bubbles start.
    var bubbleHeight: CGFloat { get }
}

struct BallArt {
    let texture: SKTexture
    let size: CGSize
    /// Where the catch puts it, facing right and relative to the feet.
    let held: CGPoint
}

extension AnimationBackend {
    func setFacing(right: Bool) { setFacing(right: right, animated: false, dt: 0) }
    var ball: BallArt? { nil }
    var drawsBall: Bool { true }
    var puffPoint: CGPoint? { nil }
    var bubbleHeight: CGFloat { size.height }
}
#endif

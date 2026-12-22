#if canImport(AppKit)
import Foundation

/// Where the art, sounds, fonts and lines are: the app's Resources folder. Tests point it at Assets/, which has the
/// same layout. Nothing is there with `swift run`, so everything that looks here has a fallback.
enum Resources {
    static var root = Bundle.main.resourceURL
    static func url(_ path: String) -> URL? { root?.appendingPathComponent(path) }
}
#endif

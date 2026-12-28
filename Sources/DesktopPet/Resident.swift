#if canImport(AppKit)
import AppKit
import CorgiCore

/// A pet that's out, with its own save file: how it feels, how far it has come, since when you're together.
final class Resident {
    let character: Character
    let needs: NeedsEngine
    let pet: PetController
    /// How long it has been since it was last out.
    let awaySeconds: TimeInterval
    private let store: StateStore

    init(_ character: Character, in household: Household) {
        self.character = character
        store = StateStore(directory: StateStore.defaultDirectory, character: character)
        var saved: NeedsState?
        do {
            saved = try store.load()
        } catch {
            NSLog("DesktopPet: state file was corrupt, starting fresh: \(error)")
        }
        needs = NeedsEngine(state: saved ?? .fresh(at: Date()), clock: SystemClock())
        awaySeconds = saved == nil ? 0 : needs.catchUpOffline()
        pet = PetController(character, needs: needs, backend: Self.art(for: character), in: household)
    }

    func save() {
        needs.markSaved()
        do { try store.save(needs.state) } catch { NSLog("DesktopPet: save failed: \(error)") }
    }

    // MARK: Its art

    /// A pack in ~/Library/Application Support/DesktopPet overrides the art bundled in the app.
    private static func pack(for character: Character) -> URL {
        let custom = StateStore.defaultDirectory.appendingPathComponent(character.packFolderName)
        if hasArt(in: custom) { return custom }
        return Resources.url("Packs/\(character.packFolderName)") ?? custom
    }

    private static func hasArt(in pack: URL) -> Bool {
        FileManager.default.fileExists(atPath: pack.appendingPathComponent("manifest.json").path)
    }

    static func hasArt(for character: Character) -> Bool { hasArt(in: pack(for: character)) }

    /// Falls back to the corgi if a custom pack is broken.
    private static func art(for character: Character) -> AnimationBackend {
        for candidate in [character, .corgi] {
            do {
                return try FrameSequenceBackend(packURL: pack(for: candidate),
                                                shows: StateStore.defaultDirectory.appendingPathComponent("TV"))
            } catch {
                NSLog("DesktopPet: could not load \(candidate.packFolderName): \(error)")
            }
        }
        fatalError("DesktopPet: no pet art found; build the app with scripts/bundle.sh so the packs are included")
    }
}
#endif

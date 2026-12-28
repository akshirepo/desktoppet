#if canImport(AppKit)
import CorgiCore
import SwiftUI

struct StatsView: View {
    struct Pet {
        let name: String
        let level: Int
        let state: NeedsState
    }
    let pets: [Pet]

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach(pets.indices, id: \.self) { column(pets[$0]) }
        }
        .padding(16)
    }

    private func column(_ pet: Pet) -> some View {
        let state = pet.state
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(pet.name) · Level \(pet.level)").font(.headline)
            bar("feed", "🍖", "Hunger", state.hunger)
            bar("hydration", "💧", "Thirst", state.thirst)
            bar("affection", "❤️", "Happiness", state.happiness)
            bar("sleep", "⚡️", "Energy", state.energy)
            bar("play", "🫧", "Cleanliness", state.cleanliness)
            Text("Together since \(state.firstMet.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 208)
    }

    private func bar(_ icon: String, _ fallback: String, _ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if let img = Doodles.colorIcon(icon, size: 14) {
                    Image(nsImage: img)
                } else {
                    Text(fallback)
                }
                Text("\(label)  \(Int(value.rounded()))")
            }
            .font(.caption)
            ProgressView(value: value, total: 100)
                .tint(value < 30 ? .red : .accentColor)
        }
    }
}
#endif

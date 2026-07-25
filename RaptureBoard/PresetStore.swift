import Foundation

/// A few messages worth keeping to hand. Local-only by design — the guide keeps
/// history off the sync path in the first pass.
struct Preset: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var symbol: String
    var text: String

    init(id: UUID = UUID(), symbol: String, text: String) {
        self.id = id
        self.symbol = symbol
        self.text = text
    }

    /// Character count shown on the preset card.
    var characterCount: Int { text.count }
}

@Observable
@MainActor
final class PresetStore {

    private static let storageKey = "presets.v1"

    private(set) var presets: [Preset] = []

    static let starters: [Preset] = [
        Preset(symbol: "book.closed", text: "Be kind"),
        Preset(symbol: "film", text: "Lights. Camera. Rapture."),
        Preset(symbol: "leaf", text: "The best is yet to come"),
        Preset(symbol: "house", text: "Welcome home"),
        Preset(symbol: "birthday.cake", text: "Happy birthday"),
    ]

    init() {
        load()
    }

    private func load() {
        guard
            let data = UserDefaults.standard.data(forKey: Self.storageKey),
            let decoded = try? JSONDecoder().decode([Preset].self, from: data)
        else {
            presets = Self.starters
            return
        }
        presets = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    func add(_ preset: Preset) {
        presets.append(preset)
        persist()
    }

    func remove(_ preset: Preset) {
        presets.removeAll { $0.id == preset.id }
        persist()
    }

    func resetToStarters() {
        presets = Self.starters
        persist()
    }
}

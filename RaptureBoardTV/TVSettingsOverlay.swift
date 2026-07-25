import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Compact, remote-friendly status card: iCloud state, last update, sound
/// toggle, refresh. The only interface chrome the TV ever shows.
struct TVSettingsOverlay: View {
    @Bindable var model: BoardViewModel
    let dismiss: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.35).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 24) {
                Text("BOARD STATUS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BoardPalette.glyph.opacity(0.6))

                HStack(spacing: 12) {
                    Image(systemName: model.syncError == nil ? "icloud" : "icloud.slash")
                        .foregroundStyle(
                            model.syncError == nil ? BoardPalette.connected : BoardPalette.primaryAction
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.syncError == nil ? "iCloud Connected" : "iCloud Unavailable")
                            .font(.headline)
                        Text(model.statusLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: $model.soundEnabled) {
                    Label(
                        "Sound",
                        systemImage: model.soundEnabled ? "speaker.wave.2" : "speaker.slash"
                    )
                }

                Button {
                    Task { await model.refresh() }
                } label: {
                    Label(
                        model.isRefreshing ? "Refreshing…" : "Refresh",
                        systemImage: "arrow.clockwise"
                    )
                }
                .disabled(model.isRefreshing)
            }
            .frame(width: 460, alignment: .leading)
            .padding(36)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(BoardPalette.surface)
            )
            .foregroundStyle(BoardPalette.glyph)
            .padding(.trailing, 60)
        }
        .onExitCommand(perform: dismiss)
        .onPlayPauseCommand(perform: dismiss)
    }
}

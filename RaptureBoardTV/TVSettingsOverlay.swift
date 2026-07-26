import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// The TV's settings menu. Everything the phone can set, settable from the
/// remote — because the TV should not depend on someone finding their phone.
///
/// Still the only interface chrome the board ever shows: opened with
/// Play/Pause, dismissed with Menu.
struct TVSettingsOverlay: View {

    @Bindable var model: BoardViewModel
    let dismiss: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.55).ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    statusSection
                    Divider().overlay(BoardPalette.glyph.opacity(0.15))
                    ambientSection
                    if model.ambient.policy.isAmbientEnabled {
                        categoriesSection
                        rotationSection
                    }
                    Divider().overlay(BoardPalette.glyph.opacity(0.15))
                    soundSection
                }
                .padding(40)
            }
            .frame(width: 720)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(BoardPalette.surface)
            )
            .padding(.trailing, 60)
            .padding(.vertical, 60)
        }
        .foregroundStyle(BoardPalette.glyph)
        .onExitCommand(perform: dismiss)
    }

    // MARK: Status

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("BOARD STATUS")

            HStack(spacing: 14) {
                Image(systemName: model.syncError == nil ? "icloud" : "icloud.slash")
                    .font(.title2)
                    .foregroundStyle(
                        model.syncError == nil ? BoardPalette.connected : BoardPalette.primaryAction
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.syncError == nil ? "iCloud Connected" : "iCloud Unavailable")
                        .font(.headline)
                    Text(model.statusLine)
                        .font(.subheadline)
                        .foregroundStyle(BoardPalette.glyph.opacity(0.6))
                }
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 14) {
                Image(systemName: "bolt.horizontal")
                    .font(.title3)
                    .foregroundStyle(BoardPalette.glyph.opacity(0.5))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Live Updates").font(.subheadline.weight(.medium))
                    Text(model.liveUpdatesDescription)
                        .font(.caption)
                        .foregroundStyle(BoardPalette.glyph.opacity(0.55))
                }
            }
            .accessibilityElement(children: .combine)

            Button {
                Task { await model.refresh() }
            } label: {
                Label(model.isRefreshing ? "Refreshing…" : "Refresh Now", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .disabled(model.isRefreshing)
        }
    }

    // MARK: Ambient

    private var ambientSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("AMBIENT MODE")
            Toggle(isOn: ambientEnabledBinding) {
                Text("Rotate quotes when idle")
            }
            Text("Messages you send always take priority and stay until cleared.")
                .font(.footnote)
                .foregroundStyle(BoardPalette.glyph.opacity(0.55))
        }
    }

    private var ambientEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.ambient.policy.isAmbientEnabled },
            set: { model.setAmbientEnabled($0) }
        )
    }

    // MARK: Categories

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("CATEGORIES")
            // Two columns keep every chip reachable with up/down on the remote
            // rather than a long single row.
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(QuoteCategory.allCases, id: \.self) { category in
                    categoryButton(category)
                }
            }
            if model.ambient.categories.isEmpty {
                Text("Pick at least one category, or the board will stay on its last message.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func categoryButton(_ category: QuoteCategory) -> some View {
        let selected = model.ambient.categories.contains(category)
        let count = model.ambient.quoteCount(in: category)
        return Button {
            model.toggleCategory(category)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? BoardPalette.connected : BoardPalette.glyph.opacity(0.4))
                Text(category.displayName)
                Spacer(minLength: 0)
                Text(count == 0 ? "none" : "\(count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(count == 0 ? .orange : BoardPalette.glyph.opacity(0.45))
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }

    // MARK: Rotation

    private var rotationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("ROTATION")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(AmbientPolicy.intervalChoices, id: \.self) { seconds in
                    intervalButton(seconds)
                }
            }
        }
    }

    private func intervalButton(_ seconds: Int) -> some View {
        let selected = Int(model.ambient.policy.rotationInterval) == seconds
        return Button {
            model.setRotationInterval(seconds: seconds)
        } label: {
            Text(AmbientPolicy.intervalLabel(seconds: seconds))
                .font(.callout)
                .frame(maxWidth: .infinity)
                .foregroundStyle(selected ? BoardPalette.primaryAction : BoardPalette.glyph)
        }
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }

    // MARK: Sound

    private var soundSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("SOUND")
            Toggle(isOn: $model.soundEnabled) {
                Label(
                    "Mechanical sound",
                    systemImage: model.soundEnabled ? "speaker.wave.2" : "speaker.slash"
                )
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(BoardPalette.glyph.opacity(0.45))
    }
}

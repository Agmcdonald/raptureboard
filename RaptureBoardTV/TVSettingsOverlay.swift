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

    @Namespace private var focusNamespace
    @FocusState private var doneFocused: Bool

    /// An explicit way out.
    ///
    /// Menu alone is not enough: at the root of a tvOS app the system treats it
    /// as "leave the app", and it was quitting to the Home screen instead of
    /// closing this panel. A visible Done button is unambiguous, and it takes
    /// initial focus so the way out is the first thing under your thumb.
    private var doneButton: some View {
        Button {
            dismiss()
        } label: {
            HStack {
                Label("Done", systemImage: "chevron.left")
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(BoardMenuButtonStyle(isSelected: true))
        .focused($doneFocused)
        .prefersDefaultFocus(in: focusNamespace)
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.55).ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    doneButton
                    statusSection
                    Divider().overlay(BoardPalette.glyph.opacity(0.15))
                    ambientSection
                    if model.ambient.policy.isAmbientEnabled {
                        categoriesSection
                        rotationSection
                    }
                    Divider().overlay(BoardPalette.glyph.opacity(0.15))
                    colorSection
                    Divider().overlay(BoardPalette.glyph.opacity(0.15))
                    soundSection
                }
                .padding(40)
            }
            .frame(width: 720)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(BoardPalette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(BoardPalette.glyph.opacity(0.08), lineWidth: 1)
                    )
            )
            .padding(.trailing, 60)
            .padding(.vertical, 60)
        }
        .foregroundStyle(BoardPalette.glyph)
        // Keeps the panel's focus self-contained, which is also what lets the
        // exit command reach this handler instead of the system.
        .focusSection()
        .focusScope(focusNamespace)
        .onExitCommand(perform: dismiss)
        .onAppear { doneFocused = true }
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
            }
            .buttonStyle(BoardMenuButtonStyle())
            .disabled(model.isRefreshing)
        }
    }

    // MARK: Ambient

    private var ambientSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("AMBIENT MODE")
            Button {
                model.setAmbientEnabled(!model.ambient.policy.isAmbientEnabled)
            } label: {
                HStack {
                    Text("Rotate quotes when idle")
                    Spacer(minLength: 0)
                    Text(model.ambient.policy.isAmbientEnabled ? "On" : "Off")
                        .foregroundStyle(
                            model.ambient.policy.isAmbientEnabled
                                ? BoardPalette.connected : BoardPalette.glyph.opacity(0.5)
                        )
                }
            }
            .buttonStyle(BoardMenuButtonStyle(isSelected: model.ambient.policy.isAmbientEnabled))
            .accessibilityValue(model.ambient.policy.isAmbientEnabled ? "On" : "Off")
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
        }
        .buttonStyle(BoardMenuButtonStyle(isSelected: selected))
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
            HStack(spacing: 8) {
                if selected {
                    Image(systemName: "checkmark").font(.caption)
                }
                Text(AmbientPolicy.intervalLabel(seconds: seconds))
            }
        }
        .buttonStyle(BoardMenuButtonStyle(isSelected: selected))
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }

    // MARK: Colour

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("TILE COLOUR")
            ForEach(TileColorScheme.allCases, id: \.self) { scheme in
                let selected = model.tileColorScheme == scheme
                Button {
                    model.setTileColorScheme(scheme)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? BoardPalette.connected : BoardPalette.glyph.opacity(0.4))
                        Text(scheme.displayName)
                        Spacer(minLength: 0)
                        if scheme != .charcoal {
                            HStack(spacing: 4) {
                                ForEach(TileColor.allCases, id: \.self) { color in
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(BoardPalette.tile(color))
                                        .frame(width: 18, height: 18)
                                }
                            }
                        }
                    }
                }
                .buttonStyle(BoardMenuButtonStyle(isSelected: selected))
                .accessibilityValue(selected ? "Selected" : "Not selected")
            }

            Button {
                model.setDecorationEnabled(!model.isDecorationEnabled)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Colour the empty tiles")
                        Text("Silently flips a few unused tiles now and then. Helps protect OLED panels.")
                            .font(.caption)
                            .foregroundStyle(BoardPalette.glyph.opacity(0.5))
                    }
                    Spacer(minLength: 0)
                    Text(model.isDecorationEnabled ? "On" : "Off")
                        .foregroundStyle(
                            model.isDecorationEnabled
                                ? BoardPalette.connected : BoardPalette.glyph.opacity(0.5)
                        )
                }
            }
            .buttonStyle(BoardMenuButtonStyle(isSelected: model.isDecorationEnabled))
            .accessibilityValue(model.isDecorationEnabled ? "On" : "Off")
        }
    }

    // MARK: Sound

    private var soundSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("SOUND")
            Button {
                model.soundEnabled.toggle()
            } label: {
                HStack {
                    Label(
                        "Mechanical sound",
                        systemImage: model.soundEnabled ? "speaker.wave.2" : "speaker.slash"
                    )
                    Spacer(minLength: 0)
                    Text(model.soundEnabled ? "On" : "Off")
                        .foregroundStyle(
                            model.soundEnabled ? BoardPalette.connected : BoardPalette.glyph.opacity(0.5)
                        )
                }
            }
            .buttonStyle(BoardMenuButtonStyle(isSelected: model.soundEnabled))
            .accessibilityValue(model.soundEnabled ? "On" : "Off")
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(BoardPalette.glyph.opacity(0.45))
    }
}

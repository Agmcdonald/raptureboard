import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Ambient mode controls: what rotates on the TV when nothing is pinned, how
/// often, and how long a sent message holds the board.
struct AmbientSettingsView: View {

    @Bindable var model: ComposerViewModel
    @Environment(\.dismiss) private var dismiss


    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ambientToggle
                    if model.ambientEnabled {
                        categoriesSection
                        rotationRow
                    }
                    pinRow
                    tileColorSection
                    chipHint
                    infoBanner
                }
                .padding(20)
            }
            .background(BoardPalette.background.ignoresSafeArea())
            .navigationTitle("Ambient Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        // Apply on Done rather than on every toggle, so
                        // dragging a picker doesn't write once per value.
                        Task { await model.commitAmbientSettings() }
                        dismiss()
                    }
                }
            }
            // Open showing what's actually in force, including anything changed
            // on the TV itself.
            .task { await model.loadRemoteSettings() }
        }
        .tint(BoardPalette.primaryAction)
    }

    private var ambientToggle: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $model.ambientEnabled) {
                Text("Ambient Mode").font(.headline)
            }
            .tint(BoardPalette.connected)
            .padding(16)
            .background(card)

            Text("When on, your board displays rotating messages when idle.")
                .font(.footnote)
                .foregroundStyle(BoardPalette.glyph.opacity(0.6))
                .padding(.horizontal, 4)
        }
        .foregroundStyle(BoardPalette.glyph)
    }

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Categories")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BoardPalette.glyph.opacity(0.75))

            // Wraps naturally so larger Dynamic Type sizes don't clip.
            FlowLayout(spacing: 8) {
                ForEach(QuoteCategory.allCases, id: \.self) { category in
                    categoryChip(category)
                }
            }

            if model.categories.isEmpty {
                Text("Pick at least one category, or the board will stay on your last message.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func categoryChip(_ category: QuoteCategory) -> some View {
        let selected = model.categories.contains(category)
        let empty = Self.emptyCategories.contains(category)
        return Button {
            if selected { model.categories.remove(category) } else { model.categories.insert(category) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: Self.symbol(for: category))
                Text(category.displayName)
                if empty {
                    Image(systemName: "exclamationmark.circle")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                Capsule().fill(selected ? BoardPalette.primaryAction : BoardPalette.surface)
            )
            .foregroundStyle(selected ? .white : BoardPalette.glyph.opacity(0.9))
        }
        .accessibilityLabel(category.displayName)
        .accessibilityValue(selected ? "Selected" : "Not selected")
        .accessibilityHint(empty ? "No quotes are bundled in this category yet" : "")
    }

    /// Film and TV ship with no entries by design (Design/QUOTE-POLICY.md), so
    /// the UI says so rather than letting someone select an empty pool and
    /// wonder why nothing changed.
    private static let emptyCategories: Set<QuoteCategory> = [.movies, .tv]

    private static func symbol(for category: QuoteCategory) -> String {
        switch category {
        case .books: return "book.closed"
        case .movies: return "film"
        case .tv: return "tv"
        case .people: return "person"
        case .proverbs: return "quote.opening"
        }
    }

    private var rotationRow: some View {
        HStack {
            Label("Rotation", systemImage: "clock")
            Spacer()
            Picker("Rotation", selection: $model.rotationSeconds) {
                ForEach(AmbientPolicy.intervalChoices, id: \.self) { seconds in
                    Text(AmbientPolicy.intervalLabel(seconds: seconds)).tag(seconds)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
        .padding(16)
        .background(card)
        .foregroundStyle(BoardPalette.glyph)
    }

    private var pinRow: some View {
        HStack {
            Label("Pin messages", systemImage: "pin")
            Spacer()
            Picker("Pin messages", selection: pinSelection) {
                ForEach(PinBehavior.choices, id: \.rawValue) { behavior in
                    Text(behavior.displayName).tag(behavior.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
        .padding(16)
        .background(card)
        .foregroundStyle(BoardPalette.glyph)
    }

    private var pinSelection: Binding<String> {
        Binding(
            get: { model.pinBehavior.rawValue },
            set: { if let behavior = PinBehavior(rawValue: $0) { model.pinBehavior = behavior } }
        )
    }

    // MARK: Tile colour

    private var tileColorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Tile colour", systemImage: "paintpalette")
                Spacer()
                Picker("Tile colour", selection: $model.tileColorScheme) {
                    ForEach(TileColorScheme.allCases, id: \.self) { scheme in
                        Text(scheme.displayName).tag(scheme)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            Divider().overlay(BoardPalette.glyph.opacity(0.12))

            VStack(alignment: .leading, spacing: 10) {
                Text("Empty tiles")
                    .font(.subheadline)
                Text("The tiles around your message. Independent of the colour above.")
                    .font(.caption)
                    .foregroundStyle(BoardPalette.glyph.opacity(0.5))
                FlowLayout(spacing: 8) {
                    blankSwatch(nil)
                    ForEach(TileColor.allCases, id: \.self) { blankSwatch($0) }
                }
            }
        }
        .padding(16)
        .background(card)
        .foregroundStyle(BoardPalette.glyph)
    }

    private func blankSwatch(_ color: TileColor?) -> some View {
        let selected = model.blankTileColor == color
        return Button {
            model.blankTileColor = color
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.map(BoardPalette.tile) ?? BoardPalette.tile)
                .frame(width: 44, height: 34)
                .overlay(
                    // The "none" swatch is the default charcoal, so it needs a
                    // label to distinguish it from a colour choice.
                    Group {
                        if color == nil {
                            Image(systemName: "slash.circle")
                                .font(.caption)
                                .foregroundStyle(BoardPalette.glyph.opacity(0.6))
                        }
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            selected ? BoardPalette.glyph : Color.white.opacity(0.12),
                            lineWidth: selected ? 2 : 1
                        )
                )
        }
        .accessibilityLabel(color?.displayName ?? "No colour")
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }

    /// Colour chips are just emoji, so this is guidance rather than a control.
    private var chipHint: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "square.grid.2x2").foregroundStyle(BoardPalette.informational)
            VStack(alignment: .leading, spacing: 4) {
                Text("Build with colour tiles")
                    .font(.subheadline.weight(.medium))
                Text("Type 🟥 🟧 🟨 🟩 🟦 🟪 in a message and each becomes a solid colour tile — enough for flags or simple pictures.")
                    .font(.caption)
                    .foregroundStyle(BoardPalette.glyph.opacity(0.6))
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(card)
        .foregroundStyle(BoardPalette.glyph)
        .accessibilityElement(children: .combine)
    }

    private var infoBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(BoardPalette.informational)
            Text("Ambient Mode shows a rotating selection from your chosen categories. Messages you send always take priority and stay until they're cleared.")
                .font(.footnote)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BoardPalette.informational.opacity(0.12))
        )
        .foregroundStyle(BoardPalette.glyph.opacity(0.9))
        .accessibilityElement(children: .combine)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BoardPalette.surface)
    }
}

/// Minimal wrapping layout for the category chips — keeps them readable at
/// large Dynamic Type sizes instead of clipping a fixed row.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

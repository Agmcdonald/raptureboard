import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Draw on the board with a finger.
///
/// The grid is the same 22×6 the TV shows, so what you paint is literally what
/// arrives — no scaling, no interpretation. A drawing becomes ordinary message
/// content (colour-chip characters), which is why it sends, syncs and caches
/// through exactly the same path as a typed message.
struct BoardDrawingView: View {

    @Bindable var model: ComposerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var canvas: BoardCanvas
    @State private var selected: TileColor? = .red
    @State private var isErasing = false
    @State private var showMessage: Bool

    init(model: ComposerViewModel) {
        self.model = model
        // Reopen whatever is already drawn rather than starting blank.
        _canvas = State(initialValue: BoardCanvas(content: model.draft.board.flatCells))
        _showMessage = State(initialValue: !model.text.isEmpty)
    }

    /// The message the drawing sits behind, or nothing when drawing on a clear
    /// board.
    private var messageCells: [Character] {
        showMessage ? model.draft.board.flatCells.map { TileColor.isChip($0) ? " " : $0 } : []
    }

    private var mergedCells: [Character] { canvas.merged(withMessage: messageCells) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                grid
                palette
                if !model.text.isEmpty {
                    Toggle("Keep my message on top", isOn: $showMessage)
                        .font(.subheadline)
                        .tint(BoardPalette.connected)
                        .padding(.horizontal, 4)
                }
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(BoardPalette.glyph.opacity(0.5))
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding(20)
            .background(BoardPalette.background.ignoresSafeArea())
            .foregroundStyle(BoardPalette.glyph)
            .navigationTitle("Draw")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        canvas.clear()
                        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                    }
                    .disabled(canvas.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        // The drawing becomes the message, so sending it is the
                        // ordinary Send on the composer.
                        model.text = String(mergedCells)
                        dismiss()
                    }
                }
            }
        }
        .tint(BoardPalette.primaryAction)
    }

    private var hint: String {
        canvas.isEmpty
            ? "Pick a colour, then drag across the board to place tiles."
            : "\(canvas.paintedCount) tile\(canvas.paintedCount == 1 ? "" : "s") placed."
    }

    // MARK: Grid

    private var grid: some View {
        GeometryReader { proxy in
            BoardGridView(cells: rows)
                .contentShape(Rectangle())
                .gesture(
                    // minimumDistance 0 so a single tap paints, and dragging
                    // continues painting without lifting.
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in paint(at: value.location, in: proxy.size) }
                )
        }
        .aspectRatio(
            BoardLayout.aspect(columns: BoardConfiguration.standard.columns,
                               rows: BoardConfiguration.standard.rows),
            contentMode: .fit
        )
        .accessibilityLabel("Drawing board, 22 by 6 tiles")
    }

    private var rows: [[Character]] {
        let cells = mergedCells
        let columns = BoardConfiguration.standard.columns
        return stride(from: 0, to: cells.count, by: columns).map {
            Array(cells[$0..<min($0 + columns, cells.count)])
        }
    }

    private func paint(at point: CGPoint, in size: CGSize) {
        // The grid letterboxes inside the available space, so hit-testing has
        // to use the drawn rect rather than the container.
        let aspect = BoardLayout.aspect(
            columns: BoardConfiguration.standard.columns,
            rows: BoardConfiguration.standard.rows
        )
        var drawn = size
        if size.width / size.height > aspect {
            drawn.width = size.height * aspect
        } else {
            drawn.height = size.width / aspect
        }
        let origin = CGPoint(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2)
        let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)

        guard let index = canvas.index(at: local, in: drawn) else { return }
        let color = isErasing ? nil : selected
        guard canvas.colors[index] != color else { return }
        canvas.paint(index, with: color)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: Palette

    private var palette: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Colours")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BoardPalette.glyph.opacity(0.7))
            FlowLayout(spacing: 10) {
                ForEach(TileColor.allCases, id: \.self) { swatch($0) }
                eraser
            }
        }
    }

    private func swatch(_ color: TileColor) -> some View {
        let isSelected = !isErasing && selected == color
        return Button {
            selected = color
            isErasing = false
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(BoardPalette.tile(color))
                .frame(width: 48, height: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isSelected ? BoardPalette.glyph : Color.white.opacity(0.15),
                            lineWidth: isSelected ? 3 : 1
                        )
                )
        }
        .accessibilityLabel(color.displayName)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    private var eraser: some View {
        Button {
            isErasing = true
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(BoardPalette.surface)
                .frame(width: 48, height: 40)
                .overlay(Image(systemName: "eraser").font(.subheadline))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isErasing ? BoardPalette.glyph : Color.white.opacity(0.15),
                            lineWidth: isErasing ? 3 : 1
                        )
                )
        }
        .accessibilityLabel("Eraser")
        .accessibilityValue(isErasing ? "Selected" : "Not selected")
    }
}

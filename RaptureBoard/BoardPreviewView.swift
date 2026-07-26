import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// The exact 22×6 the Apple TV will show. Renders through the same
/// `BoardGridView` and the same `.message` options as the TV, so "preview"
/// means preview rather than approximation.
struct BoardPreviewView: View {
    let draft: MessageDraft
    var coloring: TileColoring = TileColoring()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Preview")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(BoardPalette.glyph.opacity(0.75))
                Spacer()
                Text("22 × 6")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(BoardPalette.glyph.opacity(0.45))
            }

            BoardGridView(cells: draft.board.rows, coloring: coloring)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Board preview")
                .accessibilityValue(
                    draft.board.accessibilityText.isEmpty
                        ? "Empty board"
                        : draft.board.accessibilityText.replacingOccurrences(of: "\n", with: ", ")
                )
        }
    }
}

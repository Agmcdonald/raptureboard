import RaptureBoardUI
import SwiftUI

/// A button that shows nothing at all when focused.
///
/// tvOS draws a light plate behind a focused button by default, which on a
/// full-screen ambient board turned the whole charcoal field white. The board
/// is only a button so that clicking opens settings — it must never look like
/// one.
struct InvisibleFocusButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

/// Menu rows and chips in the board's own palette.
///
/// The stock tvOS styles are light by design, which reads as a system sheet
/// dropped on top of the board rather than part of it. Focus is shown with the
/// ember accent and a small lift instead.
struct BoardMenuButtonStyle: ButtonStyle {
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        BoardMenuButton(configuration: configuration, isSelected: isSelected)
    }

    private struct BoardMenuButton: View {
        let configuration: Configuration
        let isSelected: Bool
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .font(.callout)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(background)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isFocused ? BoardPalette.primaryAction : Color.clear,
                            lineWidth: 2
                        )
                )
                .foregroundStyle(isSelected ? BoardPalette.glyph : BoardPalette.glyph.opacity(0.75))
                .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.03 : 1))
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }

        private var background: Color {
            if isFocused { return BoardPalette.primaryAction.opacity(0.22) }
            if isSelected { return BoardPalette.tile }
            return Color.white.opacity(0.05)
        }
    }
}

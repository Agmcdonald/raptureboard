import Foundation

extension BoardFormatter.Options {
    /// The one option set both platforms use for board messages.
    ///
    /// The iPhone preview and the Apple TV render must agree exactly, so
    /// neither side is allowed its own layout choice — they share this. Change
    /// it here and both move together.
    public static let message = BoardFormatter.Options(
        horizontalAlignment: .center,
        verticalAlignment: .middle
    )
}

/// What the composer knows about the message being typed: how it will look,
/// whether it can be sent, and everything the user deserves to be told before
/// sending.
public struct MessageDraft: Equatable, Sendable {

    /// Something the user should see before sending. Never a silent change.
    public enum Notice: Equatable, Sendable {
        /// Characters the board cannot show at all, replaced by the fallback
        /// glyph. The one the guide insists must never pass unnoticed.
        case replacedCharacters([Character])
        /// Typography quietly mapped to a supported equivalent — smart quotes,
        /// em dashes, accents. Worth mentioning, not worth alarming about.
        case normalizedTypography
        /// Content did not fit and was dropped.
        case truncated
    }

    public let text: String
    public let board: BoardFormatter.Result
    /// Cells the message occupies, for the "27 / 132" style counter.
    public let usedCells: Int
    public let capacity: Int
    public let notices: [Notice]

    public var remainingCells: Int { max(0, capacity - usedCells) }

    /// True only for genuine errors. A message that merely needs wrapping or
    /// normalising still sends — the preview already shows exactly what the
    /// board will display.
    public var isSendable: Bool { usedCells > 0 }

    /// The board cannot show these at all; surfaced prominently in the UI.
    public var replacedCharacters: [Character] {
        for case .replacedCharacters(let chars) in notices { return chars }
        return []
    }

    public var isTruncated: Bool { notices.contains(.truncated) }

    public init(text: String, configuration: BoardConfiguration = .standard) {
        let formatter = BoardFormatter(configuration: configuration)
        let board = formatter.format(text, options: .message)

        self.text = text
        self.board = board
        self.capacity = configuration.cellCount
        // Count the message as laid out, not as typed: wrapping and trimming
        // are what actually consume cells.
        self.usedCells = board.accessibilityText.count

        var notices: [Notice] = []
        if !board.replacedCharacters.isEmpty {
            notices.append(.replacedCharacters(board.replacedCharacters))
        }
        if Self.wasTypographyNormalized(text, configuration: configuration) {
            notices.append(.normalizedTypography)
        }
        if board.truncated {
            notices.append(.truncated)
        }
        self.notices = notices
    }

    /// True when some character had to be mapped to a different supported
    /// glyph — a smart quote, an em dash, an accented letter. Case changes
    /// don't count: the board is always uppercase, and saying so on every
    /// keystroke would be noise rather than information.
    private static func wasTypographyNormalized(
        _ text: String,
        configuration: BoardConfiguration
    ) -> Bool {
        for character in text {
            if character.isNewline || character.isWhitespace { continue }
            let upper = Character(String(character).uppercased())
            // Already renderable as-is (allowing for case) — nothing was mapped.
            if configuration.allowedGlyphs.contains(upper) { continue }
            // Unsupported outright is a replacement, reported separately.
            let folded = String(character)
                .folding(options: [.diacriticInsensitive], locale: nil)
                .uppercased()
            let isMappable = !folded.isEmpty && folded.allSatisfy(configuration.allowedGlyphs.contains)
            if isMappable { return true }
        }
        return false
    }
}

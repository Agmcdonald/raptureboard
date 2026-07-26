import Foundation

/// Deterministic, pure formatting engine: turns arbitrary user input into
/// exactly `rows × columns` predictable cells. No SwiftUI, no CloudKit.
public struct BoardFormatter: Sendable {

    public enum HorizontalAlignment: Sendable {
        case leading
        case center
    }

    public enum VerticalAlignment: Sendable {
        case top
        case middle
    }

    public struct Options: Sendable {
        public var horizontalAlignment: HorizontalAlignment
        public var verticalAlignment: VerticalAlignment

        public init(
            horizontalAlignment: HorizontalAlignment = .leading,
            verticalAlignment: VerticalAlignment = .top
        ) {
            self.horizontalAlignment = horizontalAlignment
            self.verticalAlignment = verticalAlignment
        }
    }

    /// The full, deterministic outcome of formatting one message.
    public struct Result: Equatable, Sendable {
        /// Exactly `configuration.rows` rows of exactly `configuration.columns` cells.
        public let rows: [[Character]]
        /// The same cells flattened row-major; count == `configuration.cellCount`.
        public let flatCells: [Character]
        /// Original characters that had to be replaced (not merely normalized).
        public let replacedCharacters: [Character]
        /// True when input did not fit and trailing content was dropped.
        public let truncated: Bool
        /// Human-readable single string for VoiceOver: content lines joined by
        /// newlines, without alignment padding.
        public let accessibilityText: String
    }

    public let configuration: BoardConfiguration

    public init(configuration: BoardConfiguration = .standard) {
        self.configuration = configuration
    }

    public func format(_ text: String, options: Options = Options()) -> Result {
        var replaced: [Character] = []
        let normalized = normalize(text, recordingReplacementsIn: &replaced)
        let lines = contentLines(from: normalized)

        var wrapped = lines.flatMap(wrap)
        let truncated = wrapped.count > configuration.rows
        if truncated {
            wrapped = Array(wrapped.prefix(configuration.rows))
        }

        let contentRows = wrapped.map { pad(line: $0, alignment: options.horizontalAlignment) }
        let rows = place(contentRows, alignment: options.verticalAlignment)

        return Result(
            rows: rows,
            flatCells: rows.flatMap { $0 },
            replacedCharacters: replaced,
            truncated: truncated,
            accessibilityText: wrapped.joined(separator: "\n")
        )
    }

    // MARK: - Normalization

    /// Substitutions that turn common typography into board-supported glyphs.
    private static let substitutions: [Character: String] = [
        "\u{2018}": "'", "\u{2019}": "'", "\u{201A}": "'", "`": "'",
        "\u{201C}": "\"", "\u{201D}": "\"", "\u{201E}": "\"",
        "\u{2013}": "-", "\u{2014}": "-", "\u{2015}": "-", "\u{2212}": "-",
        "\u{2026}": "...",
    ]

    /// Uppercases, strips diacritics, maps smart typography, and replaces
    /// anything still unsupported — recording the original character.
    private func normalize(_ text: String, recordingReplacementsIn replaced: inout [Character]) -> String {
        var output = ""
        output.reserveCapacity(text.count)
        // Unify line endings first so \r\n is a single break.
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        for character in unified {
            if character == "\n" {
                output.append("\n")
                continue
            }
            if character.isWhitespace {
                output.append(" ")
                continue
            }
            // Emoji pass through untouched: not uppercased, not folded, and
            // never split. A grapheme cluster is one tile, however many scalars
            // it contains.
            if configuration.allowsEmoji, character.isEmojiGlyph {
                output.append(character)
                continue
            }
            let mapped = Self.substitutions[character]
                ?? String(character)
                    .folding(options: [.diacriticInsensitive], locale: nil)
                    .uppercased()
            for glyph in mapped {
                if configuration.allowedGlyphs.contains(glyph) {
                    output.append(glyph)
                } else {
                    output.append(configuration.replacementGlyph)
                    replaced.append(character)
                }
            }
        }
        return output
    }

    /// Splits into logical lines, trims each, collapses space runs, and drops
    /// leading/trailing blank lines (internal blank lines are content).
    private func contentLines(from normalized: String) -> [String] {
        let rawLines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                line.split(separator: " ", omittingEmptySubsequences: true)
                    .joined(separator: " ")
            }
        var lines = rawLines
        while let first = lines.first, first.isEmpty { lines.removeFirst() }
        while let last = lines.last, last.isEmpty { lines.removeLast() }
        return lines
    }

    // MARK: - Layout

    /// Greedy word wrap; words longer than a row hard-wrap mid-word.
    private func wrap(_ line: String) -> [String] {
        let width = configuration.columns
        guard !line.isEmpty else { return [""] }

        var rows: [String] = []
        var current = ""
        for word in line.split(separator: " ") {
            var word = Substring(word)
            // Hard-split any word that can never fit on one row.
            while word.count > width {
                if !current.isEmpty {
                    rows.append(current)
                    current = ""
                }
                rows.append(String(word.prefix(width)))
                word = word.dropFirst(width)
            }
            if current.isEmpty {
                current = String(word)
            } else if current.count + 1 + word.count <= width {
                current += " " + word
            } else {
                rows.append(current)
                current = String(word)
            }
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    private func pad(line: String, alignment: HorizontalAlignment) -> [Character] {
        let width = configuration.columns
        let slack = width - line.count
        let leading: Int
        switch alignment {
        case .leading: leading = 0
        case .center: leading = slack / 2
        }
        var cells = [Character](repeating: " ", count: width)
        for (offset, glyph) in line.enumerated() {
            cells[leading + offset] = glyph
        }
        return cells
    }

    private func place(_ contentRows: [[Character]], alignment: VerticalAlignment) -> [[Character]] {
        let blank = [Character](repeating: " ", count: configuration.columns)
        var rows = [[Character]](repeating: blank, count: configuration.rows)
        let slack = configuration.rows - contentRows.count
        let top: Int
        switch alignment {
        case .top: top = 0
        case .middle: top = slack / 2
        }
        for (offset, row) in contentRows.enumerated() {
            rows[top + offset] = row
        }
        return rows
    }
}

import Foundation

public enum QuoteCategory: String, Codable, CaseIterable, Sendable {
    case books, movies, tv, people, proverbs

    /// Presentation name. `capitalized` would render "tv" as "Tv".
    public var displayName: String {
        switch self {
        case .books: return "Books"
        case .movies: return "Movies"
        case .tv: return "TV"
        case .people: return "People"
        case .proverbs: return "Proverbs"
        }
    }
}

/// When a quote is in season. A tag with only a month covers that whole month
/// (October → spooky, December → winter). Adding a day makes it a fixed date,
/// and the quote then appears *only* on that day.
///
/// Deliberately not a holiday calendar engine — the guide keeps v1 to
/// month tags plus a handful of fixed dates.
public struct SeasonalTag: Codable, Equatable, Sendable {
    public let month: Int
    public let day: Int?

    public init(month: Int, day: Int? = nil) {
        self.month = month
        self.day = day
    }

    public var isFixedDate: Bool { day != nil }

    public func matches(_ date: Date, calendar: Calendar = .current) -> Bool {
        let components = calendar.dateComponents([.month, .day], from: date)
        guard components.month == month else { return false }
        guard let day else { return true }
        return components.day == day
    }
}

public struct Quote: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let text: String
    public let attribution: String
    public let categories: [QuoteCategory]
    /// Provenance marker, audited in Design/QUOTE-POLICY.md: "public-domain",
    /// "traditional", "original", or "short-quotation".
    public let rights: String
    public let seasonal: SeasonalTag?

    public init(
        id: String,
        text: String,
        attribution: String,
        categories: [QuoteCategory],
        rights: String,
        seasonal: SeasonalTag? = nil
    ) {
        self.id = id
        self.text = text
        self.attribution = attribution
        self.categories = categories
        self.rights = rights
        self.seasonal = seasonal
    }

    /// Exactly what goes on the board: the quote, a blank row, then the
    /// attribution line. Attribution is never optional — an unattributed quote
    /// on a screen in someone's living room is how misattribution spreads.
    public var boardText: String {
        "\(text)\n\n- \(attribution)"
    }
}

public struct QuoteCatalog: Codable, Sendable {
    public let version: Int
    public let entries: [Quote]

    public init(version: Int, entries: [Quote]) {
        self.version = version
        self.entries = entries
    }

    public enum CatalogError: Error {
        case resourceMissing
    }

    /// The catalog shipped inside the shared module, so the apps and the
    /// package's own validation tests read the same bytes.
    public static func bundled() throws -> QuoteCatalog {
        guard let url = Bundle.module.url(forResource: "QuoteCatalog", withExtension: "json") else {
            throw CatalogError.resourceMissing
        }
        return try JSONDecoder().decode(QuoteCatalog.self, from: Data(contentsOf: url))
    }

    /// Quotes that may appear on `date`, limited to `categories`.
    ///
    /// Non-seasonal quotes are always eligible. A month-tagged quote joins the
    /// pool for that month. A fixed-date quote appears only on its exact day,
    /// which is what keeps it feeling like an occasion.
    public func eligible(
        on date: Date,
        categories: Set<QuoteCategory> = Set(QuoteCategory.allCases),
        calendar: Calendar = .current
    ) -> [Quote] {
        entries.filter { quote in
            guard quote.categories.contains(where: categories.contains) else { return false }
            guard let seasonal = quote.seasonal else { return true }
            return seasonal.matches(date, calendar: calendar)
        }
    }
}

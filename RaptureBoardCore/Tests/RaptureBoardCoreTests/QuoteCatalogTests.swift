import Foundation
import Testing
@testable import RaptureBoardCore

/// The build-time gate the guide asks for: a quote that cannot render is a
/// build failure, never a mangled board in someone's living room.
struct QuoteCatalogValidationTests {

    let formatter = BoardFormatter()
    let config = BoardConfiguration.standard

    static let catalog: QuoteCatalog? = try? QuoteCatalog.bundled()

    private func loadedCatalog() throws -> QuoteCatalog {
        try #require(Self.catalog)
    }

    @Test func catalogLoadsFromTheBundle() throws {
        let catalog = try loadedCatalog()
        #expect(catalog.version == 1)
        #expect(catalog.entries.count >= 100)
    }

    @Test func everyEntryFitsTheBoardWithoutTruncation() throws {
        var overflowing: [String] = []
        for quote in try loadedCatalog().entries {
            let board = formatter.format(
                quote.boardText,
                options: .init(horizontalAlignment: .center, verticalAlignment: .middle)
            )
            if board.truncated {
                overflowing.append("\(quote.id) (\(quote.boardText.count) chars)")
            }
        }
        #expect(overflowing.isEmpty, "Quotes overflow the 22x6 board: \(overflowing.joined(separator: ", "))")
    }

    @Test func noEntryUsesUnsupportedGlyphs() throws {
        var offenders: [String] = []
        for quote in try loadedCatalog().entries {
            let board = formatter.format(quote.boardText)
            if !board.replacedCharacters.isEmpty {
                offenders.append("\(quote.id) -> \(String(board.replacedCharacters))")
            }
        }
        #expect(offenders.isEmpty, "Quotes contain glyphs the board cannot show: \(offenders.joined(separator: ", "))")
    }

    @Test func everyEntryRendersExactBoardGeometry() throws {
        for quote in try loadedCatalog().entries {
            let board = formatter.format(quote.boardText)
            #expect(board.flatCells.count == config.cellCount)
            #expect(board.rows.count == config.rows)
        }
    }

    @Test func everyEntryHasAnAttribution() throws {
        for quote in try loadedCatalog().entries {
            #expect(!quote.attribution.trimmingCharacters(in: .whitespaces).isEmpty, "\(quote.id) is unattributed")
            #expect(!quote.text.trimmingCharacters(in: .whitespaces).isEmpty, "\(quote.id) has no text")
        }
    }

    @Test func identifiersAreUnique() throws {
        let ids = try loadedCatalog().entries.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func everyEntryDeclaresAuditedProvenance() throws {
        let allowed: Set<String> = ["public-domain", "traditional", "original", "short-quotation"]
        for quote in try loadedCatalog().entries {
            #expect(allowed.contains(quote.rights), "\(quote.id) has unrecognised rights '\(quote.rights)'")
        }
    }

    @Test func everyEntryHasAtLeastOneCategory() throws {
        for quote in try loadedCatalog().entries {
            #expect(!quote.categories.isEmpty, "\(quote.id) has no category")
        }
    }

    @Test func seasonalTagsAreValidDates() throws {
        for quote in try loadedCatalog().entries {
            guard let seasonal = quote.seasonal else { continue }
            #expect((1...12).contains(seasonal.month), "\(quote.id) has month \(seasonal.month)")
            if let day = seasonal.day {
                #expect((1...31).contains(day), "\(quote.id) has day \(day)")
            }
        }
    }

    @Test func catalogCoversTheDefaultCategoriesRichly() throws {
        // A fresh install must have plenty to show without an iPhone.
        let catalog = try loadedCatalog()
        for category in [QuoteCategory.people, .books, .proverbs] {
            let count = catalog.entries.filter { $0.categories.contains(category) }.count
            #expect(count >= 20, "\(category) has only \(count) entries")
        }
    }
}

struct SeasonalTagTests {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    @Test func monthTagMatchesAnyDayThatMonth() {
        let october = SeasonalTag(month: 10)
        #expect(october.matches(date(10, 1), calendar: calendar))
        #expect(october.matches(date(10, 31), calendar: calendar))
        #expect(!october.matches(date(9, 30), calendar: calendar))
        #expect(!october.matches(date(11, 1), calendar: calendar))
    }

    @Test func fixedDateMatchesOnlyThatDay() {
        let christmas = SeasonalTag(month: 12, day: 25)
        #expect(christmas.matches(date(12, 25), calendar: calendar))
        #expect(!christmas.matches(date(12, 24), calendar: calendar))
        #expect(!christmas.matches(date(12, 26), calendar: calendar))
    }

    @Test func fixedDateIsDistinguishableFromMonthTag() {
        #expect(SeasonalTag(month: 12, day: 25).isFixedDate)
        #expect(!SeasonalTag(month: 12).isFixedDate)
    }
}

struct QuoteEligibilityTests {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    private func quote(
        _ id: String,
        categories: [QuoteCategory] = [.proverbs],
        seasonal: SeasonalTag? = nil
    ) -> Quote {
        Quote(id: id, text: "TEXT", attribution: "ANON", categories: categories, rights: "traditional", seasonal: seasonal)
    }

    private func catalog(_ quotes: [Quote]) -> QuoteCatalog {
        QuoteCatalog(version: 1, entries: quotes)
    }

    @Test func nonSeasonalQuotesAreAlwaysEligible() {
        let c = catalog([quote("always")])
        for month in 1...12 {
            #expect(c.eligible(on: date(month, 15), calendar: calendar).map(\.id) == ["always"])
        }
    }

    @Test func monthTaggedQuotesJoinThePoolInSeason() {
        let c = catalog([quote("always"), quote("spooky", seasonal: SeasonalTag(month: 10))])
        #expect(Set(c.eligible(on: date(10, 5), calendar: calendar).map(\.id)) == ["always", "spooky"])
        #expect(c.eligible(on: date(5, 5), calendar: calendar).map(\.id) == ["always"])
    }

    @Test func fixedDateQuotesAppearOnlyOnTheirDay() {
        let c = catalog([quote("always"), quote("xmas", seasonal: SeasonalTag(month: 12, day: 25))])
        #expect(Set(c.eligible(on: date(12, 25), calendar: calendar).map(\.id)) == ["always", "xmas"])
        #expect(c.eligible(on: date(12, 24), calendar: calendar).map(\.id) == ["always"])
    }

    @Test func categoryFilteringExcludesDisabledCategories() {
        let c = catalog([
            quote("a-proverb", categories: [.proverbs]),
            quote("a-book", categories: [.books]),
        ])
        #expect(c.eligible(on: date(6, 1), categories: [.books], calendar: calendar).map(\.id) == ["a-book"])
        #expect(c.eligible(on: date(6, 1), categories: [.proverbs], calendar: calendar).map(\.id) == ["a-proverb"])
    }

    @Test func quoteWithAnyEnabledCategoryQualifies() {
        let c = catalog([quote("multi", categories: [.books, .people])])
        #expect(c.eligible(on: date(6, 1), categories: [.people], calendar: calendar).count == 1)
    }

    @Test func noEnabledCategoriesYieldsEmptyPool() {
        let c = catalog([quote("a"), quote("b")])
        #expect(c.eligible(on: date(6, 1), categories: [], calendar: calendar).isEmpty)
    }

    @Test func bundledCatalogHasContentEveryDayOfTheYear() throws {
        // The board must never run dry, whatever the date.
        let c = try #require(QuoteCatalogValidationTests.catalog)
        for month in 1...12 {
            let pool = c.eligible(on: date(month, 15), calendar: calendar)
            #expect(pool.count >= 50, "month \(month) only has \(pool.count) quotes")
        }
    }
}

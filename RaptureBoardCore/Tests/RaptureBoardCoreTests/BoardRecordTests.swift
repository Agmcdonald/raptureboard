import Foundation
import Testing
@testable import RaptureBoardCore

struct BoardRecordTests {

    let epoch = Date(timeIntervalSinceReferenceDate: 500_000)

    private func record(
        content: String = "HELLO",
        revision: Int64 = 1,
        updatedAt: Date? = nil,
        writer: String = "device-a"
    ) -> BoardRecord {
        BoardRecord(
            content: content,
            revision: revision,
            updatedAt: updatedAt ?? epoch,
            writerDeviceID: writer
        )
    }

    // MARK: Identity constants

    @Test func usesADeterministicSingletonRecordInACustomZone() {
        // Deterministic IDs are what prevent duplicate active records.
        #expect(BoardRecord.activeRecordName == "active-board")
        #expect(BoardRecord.zoneName == "BoardZone")
        #expect(BoardRecord.recordType == "Board")
    }

    // MARK: Revision generation

    @Test func nextRevisionBeatsBothLocalAndServer() {
        #expect(BoardRecord.nextRevision(local: 3, server: 7) == 8)
        #expect(BoardRecord.nextRevision(local: 9, server: 2) == 10)
        #expect(BoardRecord.nextRevision(local: 4, server: 4) == 5)
    }

    @Test func nextRevisionHandlesAbsentServerRecord() {
        #expect(BoardRecord.nextRevision(local: 0, server: nil) == 1)
        #expect(BoardRecord.nextRevision(local: 6, server: nil) == 7)
    }

    // MARK: Newest-wins

    @Test func higherRevisionWins() {
        let older = record(content: "OLD", revision: 4)
        let newer = record(content: "NEW", revision: 5)
        #expect(BoardRecord.resolve(older, newer).content == "NEW")
        #expect(BoardRecord.resolve(newer, older).content == "NEW")
    }

    @Test func tiedRevisionsAreBrokenByServerUpdatedAt() {
        // The rule the guide calls out explicitly.
        let early = record(content: "EARLY", revision: 7, updatedAt: epoch)
        let late = record(content: "LATE", revision: 7, updatedAt: epoch.addingTimeInterval(60))
        #expect(BoardRecord.resolve(early, late).content == "LATE")
        #expect(BoardRecord.resolve(late, early).content == "LATE")
    }

    @Test func fullyTiedRecordsResolveDeterministically() {
        // Two devices writing in the same instant must still converge on the
        // same answer, or each keeps its own copy forever.
        let a = record(content: "FROM A", revision: 7, writer: "device-a")
        let b = record(content: "FROM B", revision: 7, writer: "device-b")
        let ab = BoardRecord.resolve(a, b)
        let ba = BoardRecord.resolve(b, a)
        #expect(ab == ba)
    }

    @Test func resolutionIsCommutativeAcrossManyCombinations() {
        let candidates = [
            record(content: "A", revision: 1, updatedAt: epoch, writer: "d1"),
            record(content: "B", revision: 2, updatedAt: epoch, writer: "d2"),
            record(content: "C", revision: 2, updatedAt: epoch.addingTimeInterval(10), writer: "d3"),
            record(content: "D", revision: 2, updatedAt: epoch.addingTimeInterval(10), writer: "d0"),
        ]
        for x in candidates {
            for y in candidates {
                #expect(BoardRecord.resolve(x, y) == BoardRecord.resolve(y, x))
            }
        }
    }

    @Test func resolvingARecordWithItselfIsIdentity() {
        let r = record()
        #expect(BoardRecord.resolve(r, r) == r)
    }

    @Test func supersedesFollowsTheSameOrdering() {
        let older = record(revision: 4)
        let newer = record(revision: 5)
        #expect(newer.supersedes(older))
        #expect(!older.supersedes(newer))
        #expect(!older.supersedes(older))
    }

    @Test func supersedesUsesUpdatedAtOnTiedRevisions() {
        let early = record(revision: 3, updatedAt: epoch)
        let late = record(revision: 3, updatedAt: epoch.addingTimeInterval(1))
        #expect(late.supersedes(early))
        #expect(!early.supersedes(late))
    }

    // MARK: Ambient settings round-trip

    @Test func categoriesEncodeAsAJSONArray() {
        var r = record()
        r.ambientCategories = [.books, .people]
        #expect(r.encodedCategories == "[\"books\",\"people\"]")
    }

    @Test func categoriesRoundTrip() {
        var r = record()
        r.ambientCategories = [.proverbs, .books, .tv]
        #expect(BoardRecord.decodeCategories(r.encodedCategories) == r.ambientCategories)
    }

    @Test func categoryEncodingIsStableRegardlessOfSetOrder() {
        var a = record(); a.ambientCategories = [.books, .people, .proverbs]
        var b = record(); b.ambientCategories = [.proverbs, .books, .people]
        // An unstable encoding would cause spurious CloudKit writes forever.
        #expect(a.encodedCategories == b.encodedCategories)
    }

    @Test func malformedCategoriesFallBackToTheDefaults() {
        for raw in ["", "not json", "[123]", "{}"] {
            let decoded = BoardRecord.decodeCategories(raw)
            #expect(!decoded.isEmpty, "'\(raw)' produced an empty pool")
        }
        #expect(BoardRecord.decodeCategories(nil) == [.books, .people, .proverbs])
    }

    @Test func unknownCategoryNamesAreDroppedNotFatal() {
        // Forward compatibility: a newer build may add a category.
        #expect(BoardRecord.decodeCategories("[\"books\",\"holograms\"]") == [.books])
    }

    @Test func pinBehaviourSurvivesTheWireForm() {
        for behavior: PinBehavior in [.forever, .hours(4), .untilNextRotation] {
            #expect(PinBehavior(rawValue: behavior.rawValue) == behavior)
        }
    }
}

// MARK: Schedule round-trip
//
// The brief's own test snippet constructs these with `BoardRecord(content:
// "HELLO")`, but the memberwise init has never had defaults for `revision`,
// `updatedAt`, or `writerDeviceID` (every existing call site passes them
// explicitly), so that literally doesn't compile. Adding a default
// `updatedAt: Date = Date()` to fix it would violate this plan's "never use
// Date() implicitly" constraint, so per the coordinator these three tests use
// the file's existing private `record(...)` helper instead. The assertions
// are unchanged from the brief.
extension BoardRecordTests {

    @Test func defaultsToAnEmptySchedule() {
        let r = record()
        #expect(r.schedule.isEmpty)
    }

    @Test func carriesAScheduleThroughItsEncodedForm() {
        var r = record()
        r.schedule = Schedule(rules: [
            ScheduleRule(recurrence: .daily(days: .weekdays, minuteOfDay: 420),
                         action: .show("TRASH DAY"))
        ])
        #expect(Schedule.decode(r.encodedSchedule) == r.schedule)
    }

    /// A record written before scheduling existed must still load.
    @Test func treatsAMissingScheduleFieldAsEmpty() {
        #expect(Schedule.decode(nil).isEmpty)
    }
}

struct InstallIdentityTests {

    private func freshDefaults() -> UserDefaults {
        let suite = "install-identity-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func identifierIsStableAcrossCalls() {
        let defaults = freshDefaults()
        let first = InstallIdentity.current(defaults: defaults)
        #expect(InstallIdentity.current(defaults: defaults) == first)
    }

    @Test func identifierIsAFreshUUIDPerInstall() {
        let a = InstallIdentity.current(defaults: freshDefaults())
        let b = InstallIdentity.current(defaults: freshDefaults())
        #expect(a != b)
        #expect(UUID(uuidString: a) != nil)
    }
}

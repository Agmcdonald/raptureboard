import CloudKit
import Foundation
import Testing
@testable import RaptureBoardCore

/// CKRecord mapping is testable without a network or an account: records can be
/// built locally. This covers the layer where a typo silently loses a field.
struct CloudKitMappingTests {

    private func emptyRecord() -> CKRecord {
        CKRecord(
            recordType: BoardRecord.recordType,
            recordID: CKRecord.ID(
                recordName: BoardRecord.activeRecordName,
                zoneID: CKRecordZone.ID(zoneName: BoardRecord.zoneName, ownerName: CKCurrentUserDefaultName)
            )
        )
    }

    private func sample() -> BoardRecord {
        BoardRecord(
            content: "ARRIVING NOW",
            revision: 42,
            updatedAt: Date(timeIntervalSinceReferenceDate: 700_000),
            writerDeviceID: "device-xyz",
            formatVersion: 1,
            pinBehavior: .hours(4),
            ambientEnabled: false,
            ambientCategories: [.books, .proverbs],
            rotationSeconds: 30 * 60,
            soundEnabled: true,
            schedule: Schedule(rules: [
                ScheduleRule(
                    id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
                    recurrence: .daily(days: .weekdays, minuteOfDay: 7 * 60),
                    action: .show("TRASH DAY")
                )
            ])
        )
    }

    @Test func everyFieldSurvivesARoundTrip() {
        let original = sample()
        let ck = emptyRecord()
        CloudBoardRepository.encode(original, into: ck)
        let decoded = CloudBoardRepository.decode(ck)
        #expect(decoded == original)
    }

    @Test func ambientSettingsTravelWithTheContent() {
        // The guide requires settings to sync alongside the board, not separately.
        let ck = emptyRecord()
        CloudBoardRepository.encode(sample(), into: ck)
        #expect(ck["pinBehavior"] as? String == "minutes-240")
        #expect(ck["ambientEnabled"] as? Int64 == 0)
        #expect(ck["rotationSeconds"] as? Int64 == 1800)
        #expect(ck["ambientCategories"] as? String == "[\"books\",\"proverbs\"]")
    }

    @Test func recordWithoutContentDecodesToNil() {
        // A partially-written or foreign record must not masquerade as a board.
        #expect(CloudBoardRepository.decode(emptyRecord()) == nil)
    }

    @Test func missingOptionalFieldsFallBackToSaneDefaults() {
        let ck = emptyRecord()
        ck["content"] = "HELLO"
        let decoded = CloudBoardRepository.decode(ck)
        #expect(decoded?.content == "HELLO")
        #expect(decoded?.revision == 0)
        #expect(decoded?.pinBehavior == .defaultBehavior)
        #expect(decoded?.ambientEnabled == true)
        #expect(decoded?.rotationSeconds == 15 * 60)
        #expect(decoded?.soundEnabled == nil)
    }

    @Test func absentSoundPreferenceStaysAbsent() {
        // soundEnabled is optional by design: the TV owns it locally unless the
        // phone has explicitly expressed a preference.
        var record = sample()
        record.soundEnabled = nil
        let ck = emptyRecord()
        CloudBoardRepository.encode(record, into: ck)
        #expect(ck["soundEnabled"] == nil)
        #expect(CloudBoardRepository.decode(ck)?.soundEnabled == nil)
    }

    @Test func emptyContentIsAValidClearedBoard() {
        let ck = emptyRecord()
        ck["content"] = ""
        ck["revision"] = Int64(9)
        let decoded = CloudBoardRepository.decode(ck)
        #expect(decoded?.content == "")
        #expect(decoded?.revision == 9)
    }

    @Test func repositoryTargetsTheDeterministicSingleton() {
        let ck = emptyRecord()
        #expect(ck.recordID.recordName == "active-board")
        #expect(ck.recordID.zoneID.zoneName == "BoardZone")
    }
}

/// Regression coverage for the mechanism behind the Critical finding: a plain
/// message send builds `desired` from just a handful of parameters (content,
/// pin behaviour, ambient flag, categories, rotation) and leaves everything
/// else at `BoardRecord`'s memberwise default. `CloudBoardRepository.saveActiveBoard`
/// and `mergeAndRetry` must carry the fields that call does not own forward
/// from the existing/server record before writing — otherwise `.changedKeys`
/// happily uploads those defaults and wipes whatever was really there
/// (this already silently reset `tileColorScheme`/`blankTileColor` on every
/// send before scheduling existed, and would have wiped `schedule` too).
struct BoardRecordFieldPreservationTests {

    private func existingRecordWithRealSettings() -> BoardRecord {
        BoardRecord(
            content: "OLD MESSAGE",
            revision: 5,
            updatedAt: Date(timeIntervalSinceReferenceDate: 100),
            writerDeviceID: "device-a",
            tileColorScheme: .randomPerTile,
            blankTileColor: .blue,
            schedule: Schedule(rules: [
                ScheduleRule(
                    recurrence: .daily(days: .everyday, minuteOfDay: 23 * 60),
                    action: .blank
                )
            ])
        )
    }

    /// A bare `BoardRecord(content:revision:updatedAt:writerDeviceID:)` is
    /// exactly what `saveActiveBoard` builds before any preservation step —
    /// `schedule` lands on `.empty` purely from the memberwise default.
    private func desiredFromASend(existing: BoardRecord) -> BoardRecord {
        var desired = BoardRecord(
            content: "NEW MESSAGE",
            revision: existing.revision + 1,
            updatedAt: Date(timeIntervalSinceReferenceDate: 200),
            writerDeviceID: existing.writerDeviceID
        )
        desired.preserveFieldsNotOwnedByThisWrite(from: existing)
        return desired
    }

    @Test func sendingAMessageWithNoScheduleOpinionPreservesTheExistingSchedule() {
        let existing = existingRecordWithRealSettings()
        let desired = desiredFromASend(existing: existing)
        #expect(!desired.schedule.isEmpty)
        #expect(desired.schedule == existing.schedule)
    }

    @Test func sendingAMessageWithNoTileColorOpinionPreservesTheExistingTileColoring() {
        let existing = existingRecordWithRealSettings()
        let desired = desiredFromASend(existing: existing)
        #expect(desired.tileColorScheme == existing.tileColorScheme)
        #expect(desired.blankTileColor == existing.blankTileColor)
    }

    /// The fields the write *does* own must still change — preservation must
    /// not accidentally clobber the parameters the caller actually passed.
    @Test func preservationDoesNotTouchTheFieldsThisWriteDoesOwn() {
        let existing = existingRecordWithRealSettings()
        let desired = desiredFromASend(existing: existing)
        #expect(desired.content == "NEW MESSAGE")
        #expect(desired.revision == existing.revision + 1)
    }
}

struct InMemoryBoardRepositoryTests {

    private func fastRepository() -> InMemoryBoardRepository {
        InMemoryBoardRepository(latency: .milliseconds(1))
    }

    @Test func startsEmpty() async throws {
        let repo = fastRepository()
        #expect(try await repo.fetchActiveBoard() == nil)
    }

    @Test func savedBoardIsFetchedBack() async throws {
        let repo = fastRepository()
        try await repo.saveActiveBoard(
            content: "HELLO",
            pinBehavior: .forever,
            ambientEnabled: true,
            ambientCategories: [.books],
            rotationSeconds: 15 * 60
        )
        let fetched = try await repo.fetchActiveBoard()
        #expect(fetched?.content == "HELLO")
        #expect(fetched?.ambientCategories == [.books])
    }

    @Test func repeatedSendsUpdateOneRecordWithRisingRevisions() async throws {
        // Definition of done: repeated sends must not create duplicates.
        let repo = fastRepository()
        var revisions: [Int64] = []
        for text in ["ONE", "TWO", "THREE"] {
            let saved = try await repo.saveActiveBoard(
                content: text, pinBehavior: .forever, ambientEnabled: true,
                ambientCategories: [.books], rotationSeconds: 15 * 60
            )
            revisions.append(saved.revision)
        }
        #expect(revisions == [1, 2, 3])
        #expect(try await repo.fetchActiveBoard()?.content == "THREE")
    }

    @Test func clearingLeavesEmptyContentButKeepsSettings() async throws {
        let repo = fastRepository()
        try await repo.saveActiveBoard(
            content: "PINNED", pinBehavior: .hours(4), ambientEnabled: false,
            ambientCategories: [.proverbs], rotationSeconds: 30 * 60
        )
        let cleared = try await repo.clearActiveBoard()
        #expect(cleared.content == "")
        #expect(cleared.pinBehavior == .hours(4))
        #expect(cleared.rotationSeconds == 30 * 60)
    }

    @Test func injectedErrorSurfacesThenClears() async throws {
        let repo = fastRepository()
        await repo.setNextError(.networkUnavailable)
        await #expect(throws: SyncError.networkUnavailable) {
            try await repo.fetchActiveBoard()
        }
        // The next call succeeds: a one-shot failure, like a real blip.
        #expect(try await repo.fetchActiveBoard() == nil)
    }

    @Test func accountErrorIsReportedSeparatelyFromSaveErrors() async {
        let repo = fastRepository()
        #expect(await repo.accountStatus() == nil)
        await repo.setAccountError(.noAccount)
        #expect(await repo.accountStatus() == .noAccount)
    }
}

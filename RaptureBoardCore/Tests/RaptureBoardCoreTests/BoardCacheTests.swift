import Foundation
import Testing
@testable import RaptureBoardCore

struct CachedBoardStateTests {

    let config = BoardConfiguration.standard

    private func fullContent(_ fill: Character = "A") -> String {
        String(repeating: String(fill), count: config.cellCount)
    }

    private func state(
        content: String? = nil,
        revision: Int64 = 1,
        updatedAt: Date = Date(timeIntervalSinceReferenceDate: 1000),
        formatVersion: Int64 = CachedBoardState.currentFormatVersion
    ) -> CachedBoardState {
        CachedBoardState(
            content: content ?? fullContent(),
            revision: revision,
            updatedAt: updatedAt,
            formatVersion: formatVersion
        )
    }

    // MARK: Cells

    @Test func cellsReturnsExactBoardGeometry() {
        let cells = state().cells(for: config)
        #expect(cells?.count == config.cellCount)
        #expect(cells?.allSatisfy { $0 == "A" } == true)
    }

    @Test func cellsRejectsWrongLengthContent() {
        #expect(state(content: "TOO SHORT").cells(for: config) == nil)
        #expect(state(content: fullContent() + "X").cells(for: config) == nil)
    }

    @Test func cellsRejectsIncompatibleFormatVersion() {
        // A cache written by a build whose formatter behaved differently must
        // be discarded, not rendered.
        #expect(state(formatVersion: 999).cells(for: config) == nil)
        #expect(state(formatVersion: 0).cells(for: config) == nil)
    }

    @Test func buildingFromFormatterResultRoundTrips() {
        let board = BoardFormatter().format("HELLO WORLD")
        let cached = CachedBoardState(board: board, revision: 3)
        #expect(cached.cells(for: config) == board.flatCells)
        #expect(cached.revision == 3)
        #expect(cached.formatVersion == CachedBoardState.currentFormatVersion)
    }

    // MARK: Newest-wins

    @Test func higherRevisionSupersedes() {
        #expect(state(revision: 5).supersedes(state(revision: 4)))
        #expect(!state(revision: 4).supersedes(state(revision: 5)))
    }

    @Test func tiedRevisionsAreBrokenByUpdatedAt() {
        let early = state(revision: 7, updatedAt: Date(timeIntervalSinceReferenceDate: 100))
        let late = state(revision: 7, updatedAt: Date(timeIntervalSinceReferenceDate: 200))
        #expect(late.supersedes(early))
        #expect(!early.supersedes(late))
    }

    @Test func identicalStateDoesNotSupersede() {
        let s = state()
        #expect(!s.supersedes(s))
    }

    // MARK: Codable

    @Test func encodesAndDecodesLosslessly() throws {
        let original = state(revision: 42, updatedAt: Date(timeIntervalSinceReferenceDate: 12345))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CachedBoardState.self, from: data)
        #expect(decoded == original)
    }

    @Test func cacheFileStaysSmall() throws {
        // The whole point is a file cheap enough to read synchronously at launch.
        let data = try JSONEncoder().encode(state())
        #expect(data.count < 1024)
    }

    @Test func containsNoDeviceIdentifiers() throws {
        // Privacy: the cache holds board content only.
        let json = String(data: try JSONEncoder().encode(state()), encoding: .utf8) ?? ""
        for forbidden in ["deviceID", "writerDeviceID", "identifierForVendor", "serial"] {
            #expect(!json.contains(forbidden))
        }
    }
}

struct BoardCacheTests {

    let config = BoardConfiguration.standard

    /// Each test gets its own throwaway directory; nothing touches the real
    /// Application Support container.
    private func makeTempCache() -> (BoardCache, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("raptureboard-cache-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (BoardCache(directory: dir), dir)
    }

    private func sampleState(revision: Int64 = 1) -> CachedBoardState {
        CachedBoardState(
            board: BoardFormatter().format("CACHED BOARD"),
            revision: revision,
            updatedAt: Date(timeIntervalSinceReferenceDate: 500)
        )
    }

    @Test func loadReturnsNilWhenNothingSaved() {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(cache.load() == nil)
    }

    @Test func savedStateLoadsBackIdentically() throws {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let state = sampleState(revision: 9)
        try cache.save(state)
        #expect(cache.load() == state)
    }

    @Test func savingReplacesPreviousState() throws {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        try cache.save(sampleState(revision: 1))
        try cache.save(sampleState(revision: 2))
        #expect(cache.load()?.revision == 2)
    }

    @Test func corruptFileLoadsAsNilRatherThanThrowing() throws {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        try cache.save(sampleState())
        try Data("{ this is not valid json".utf8).write(to: cache.fileURL!)
        // A truncated or garbled cache must read as "no cache", so the app
        // falls back to its default board instead of an error screen.
        #expect(cache.load() == nil)
    }

    @Test func emptyFileLoadsAsNil() throws {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data().write(to: cache.fileURL!)
        #expect(cache.load() == nil)
    }

    @Test func clearRemovesTheCache() throws {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        try cache.save(sampleState())
        #expect(cache.load() != nil)
        cache.clear()
        #expect(cache.load() == nil)
    }

    @Test func clearOnMissingCacheIsHarmless() {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        cache.clear()
        cache.clear()
        #expect(cache.load() == nil)
    }

    @Test func cacheSurvivesDirectoryDeletionByReportingNil() throws {
        // tvOS may purge this storage at any time; that is a normal state.
        let (cache, dir) = makeTempCache()
        try cache.save(sampleState())
        try FileManager.default.removeItem(at: dir)
        #expect(cache.load() == nil)
    }

    @Test func roundTrippedCellsRenderTheOriginalBoard() throws {
        let (cache, dir) = makeTempCache()
        defer { try? FileManager.default.removeItem(at: dir) }
        let board = BoardFormatter().format("ARRIVING NOW")
        try cache.save(CachedBoardState(board: board, revision: 1))
        #expect(cache.load()?.cells(for: config) == board.flatCells)
    }
}

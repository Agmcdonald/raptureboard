import Foundation

/// Persists the last rendered board to a small JSON file.
///
/// Reads are **synchronous by design**: the file is a couple of hundred bytes,
/// and the board must be on screen in the first frame. Going async here would
/// show a blank board that snaps a moment later — exactly the startup flash
/// cache-first startup exists to avoid.
///
/// `UserDefaults` is deliberately not used: tvOS caps its per-app storage
/// tightly and reserves it for small flags. And tvOS may purge this file at
/// any time, so every read path treats a missing cache as normal, not an error.
public struct BoardCache: Sendable {

    public enum CacheError: Error, Equatable {
        case directoryUnavailable
    }

    static let fileName = "board-state.json"

    private let directory: URL?

    /// - Parameter directory: where to keep the file. Defaults to Application
    ///   Support. Injectable so tests never touch the real container.
    public init(directory: URL? = nil) {
        self.directory = directory ?? Self.defaultDirectory()
    }

    static func defaultDirectory() -> URL? {
        try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
    }

    public var fileURL: URL? {
        directory?.appendingPathComponent(Self.fileName)
    }

    /// The cached board, or nil when absent, unreadable, corrupt, or written by
    /// an incompatible format version. Never throws — a missing cache is a
    /// normal state, not a failure.
    public func load() -> CachedBoardState? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let state = try? decoder.decode(CachedBoardState.self, from: data) else { return nil }
        // A cache from an incompatible build is as good as no cache.
        guard state.formatVersion == CachedBoardState.currentFormatVersion else { return nil }
        return state
    }

    /// Writes atomically so a crash mid-write can't leave a truncated file that
    /// poisons the next launch.
    public func save(_ state: CachedBoardState) throws {
        guard let fileURL, let directory else { throw CacheError.directoryUnavailable }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Removes the cache. Used by diagnostics and tests.
    public func clear() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }
}

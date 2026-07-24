import Foundation

/// A user-authored message, stored as the raw text the user typed.
/// Formatting into cells always goes through `BoardFormatter` so the iOS
/// preview and tvOS renderer can never disagree.
public struct BoardMessage: Equatable, Codable, Sendable, Identifiable {
    public let id: UUID
    public let text: String
    public let createdAt: Date

    public init(id: UUID = UUID(), text: String, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

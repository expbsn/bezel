import Foundation
import CryptoKit

/// One flashcard: a front (question) and a back (answer).
public struct Card: Hashable, Sendable {
    public let deckID: String
    public let deckTitle: String
    public let front: String
    public let back: String
    /// Set for cards that come from Habbit: Habbit's own card id.
    public let externalID: String?

    public init(deckID: String, deckTitle: String, front: String, back: String, externalID: String? = nil) {
        self.deckID = deckID
        self.deckTitle = deckTitle
        self.front = front
        self.back = back
        self.externalID = externalID
    }

    /// Stable identifier, used to remember learning progress across launches.
    /// Editing a card's text starts it fresh, which is what you want after fixing a mistake.
    public var id: String {
        if let externalID { return externalID }
        let raw = deckTitle + "\u{1F}" + front + "\u{1F}" + back
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }
}

public struct Deck: Hashable, Sendable {
    /// `file name#deck title`, unique within the decks folder.
    public let id: String
    public let title: String
    public let fileName: String
    public var cards: [Card]

    public init(id: String, title: String, fileName: String, cards: [Card]) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.cards = cards
    }
}

/// Which side of a card is shown as the prompt.
public enum Side: String, Codable, Sendable {
    case front, back
}

/// A card asked in one direction.
public struct StudyItem: Hashable, Sendable {
    public let card: Card
    public let promptSide: Side

    public init(card: Card, promptSide: Side) {
        self.card = card
        self.promptSide = promptSide
    }

    public var key: String { card.id + (promptSide == .front ? ">" : "<") }
    public var prompt: String { promptSide == .front ? card.front : card.back }
    public var answer: String { promptSide == .front ? card.back : card.front }
}

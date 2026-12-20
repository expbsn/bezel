import Foundation

/// Learning together with Habbit (the iPhone app).
///
/// Both apps share a folder in Habbit's iCloud Drive container:
///
///     Habbit/Bezel/cards.json              written by Habbit: decks, cards and when each card is due
///     Habbit/Bezel/reviews/<…>.json        written by Bezel: one file per answer, read and deleted by Habbit
///
/// Habbit applies each answer to its card with the same scheduler (`Memory`) and books the
/// time as learning minutes for the city. Bezel only ever adds review files and Habbit only
/// ever deletes them, so the two never edit the same file.
public enum HabbitSync {
    public static let formatVersion = 1
    public static let folderName = "Bezel"
    public static let cardsFileName = "cards.json"
    public static let reviewsFolderName = "reviews"
    /// Time on one card counts up to this, as in Habbit's study sessions.
    public static let longestSeconds = 90

    /// Where iCloud Drive keeps Habbit's container on a Mac.
    public static var macContainerDocuments: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/iCloud~com~kianjain~stick/Documents", isDirectory: true)
    }

    // MARK: cards.json

    public struct CardsFile: Codable, Equatable, Sendable {
        public var version: Int
        public var exportedAt: Date
        public var decks: [DeckEntry]

        public init(version: Int = HabbitSync.formatVersion, exportedAt: Date, decks: [DeckEntry]) {
            self.version = version
            self.exportedAt = exportedAt
            self.decks = decks
        }
    }

    public struct DeckEntry: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var cards: [CardEntry]

        public init(id: String, title: String, cards: [CardEntry]) {
            self.id = id
            self.title = title
            self.cards = cards
        }
    }

    public struct CardEntry: Codable, Equatable, Sendable {
        public var id: String
        public var front: String
        public var back: String
        public var due: Date
        public var lastReview: Date?
        public var memory: Memory

        public init(id: String, front: String, back: String, due: Date, lastReview: Date?, memory: Memory) {
            self.id = id
            self.front = front
            self.back = back
            self.due = due
            self.lastReview = lastReview
            self.memory = memory
        }
    }

    // MARK: Reviews

    /// One answer given in Bezel. `recall == nil`: the card was only shown (show mode), so it counts as time but does not move the card.
    public struct ReviewEvent: Codable, Equatable, Sendable {
        public var version: Int
        public var id: String
        public var cardID: String
        public var deckID: String
        public var recall: Recall?
        public var at: Date
        public var seconds: Int
        public var device: String

        public init(id: String = UUID().uuidString, cardID: String, deckID: String, recall: Recall?,
                    at: Date, seconds: Int, device: String) {
            self.version = HabbitSync.formatVersion
            self.id = id
            self.cardID = cardID
            self.deckID = deckID
            self.recall = recall
            self.at = at
            self.seconds = min(max(seconds, 0), HabbitSync.longestSeconds)
            self.device = device
        }

        enum CodingKeys: String, CodingKey { case version, id, cardID = "card", deckID = "deck", recall, at, seconds, device }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
            id = try c.decode(String.self, forKey: .id)
            cardID = try c.decode(String.self, forKey: .cardID)
            deckID = try c.decodeIfPresent(String.self, forKey: .deckID) ?? ""
            recall = try c.decodeIfPresent(String.self, forKey: .recall).flatMap(Recall.init(name:))
            at = try c.decode(Date.self, forKey: .at)
            seconds = min(max(try c.decodeIfPresent(Int.self, forKey: .seconds) ?? 0, 0), HabbitSync.longestSeconds)
            device = try c.decodeIfPresent(String.self, forKey: .device) ?? ""
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(version, forKey: .version)
            try c.encode(id, forKey: .id)
            try c.encode(cardID, forKey: .cardID)
            try c.encode(deckID, forKey: .deckID)
            try c.encodeIfPresent(recall?.name, forKey: .recall)
            try c.encode(at, forKey: .at)
            try c.encode(seconds, forKey: .seconds)
            try c.encode(device, forKey: .device)
        }

        /// File name that sorts by time and never collides.
        public var fileName: String {
            let stamp = ISO8601DateFormatter.compact.string(from: at)
            return "\(stamp)-\(id).json"
        }
    }

    // MARK: Coding

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = ISO8601DateFormatter.plain.date(from: s) ?? ISO8601DateFormatter.fractional.date(from: s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not an ISO 8601 date: \(s)")
        }
        return d
    }()

    // MARK: Files

    public static func readCards(in folder: URL) throws -> CardsFile {
        let data = try coordinatedRead(folder.appendingPathComponent(cardsFileName))
        return try decoder.decode(CardsFile.self, from: data)
    }

    public static func writeCards(_ file: CardsFile, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try coordinatedWrite(try encoder.encode(file), to: folder.appendingPathComponent(cardsFileName))
    }

    public static func writeReview(_ event: ReviewEvent, in folder: URL) throws {
        let dir = folder.appendingPathComponent(reviewsFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try coordinatedWrite(try encoder.encode(event), to: dir.appendingPathComponent(event.fileName))
    }

    /// All review files with their events, oldest first. Files that cannot be read yet (still downloading) are skipped.
    public static func readReviews(in folder: URL) -> [(url: URL, event: ReviewEvent)] {
        let dir = folder.appendingPathComponent(reviewsFolderName, isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> (url: URL, event: ReviewEvent)? in
                guard let data = try? coordinatedRead(url), let event = try? decoder.decode(ReviewEvent.self, from: data) else { return nil }
                return (url, event)
            }
            .enumerated()
            .sorted { ($0.element.event.at, $0.offset) < ($1.element.event.at, $1.offset) }
            .map(\.element)
    }

    public static func deleteReview(at url: URL) {
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &error) { url in
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func coordinatedRead(_ url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
            do { try data.write(to: url, options: .atomic) } catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }
}

extension ISO8601DateFormatter {
    static let plain: ISO8601DateFormatter = ISO8601DateFormatter()
    static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let compact: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withYear, .withMonth, .withDay, .withTime]
        return f
    }()
}

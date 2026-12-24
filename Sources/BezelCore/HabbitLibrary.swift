import Foundation

/// Cards from Habbit, scheduled the way Habbit schedules them.
///
/// Answers are written as review files for Habbit to pick up. Until Habbit has taken an
/// answer in and written a new `cards.json`, Bezel keeps its own copy of the card's new
/// schedule (the overlay), so it does not ask the same card again.
public final class HabbitLibrary {
    public struct Overlay: Codable, Equatable, Sendable {
        public var memory: Memory
        public var due: Date
        public var reviewedAt: Date
    }

    public let folder: URL
    private let overlayURL: URL?
    public private(set) var file: HabbitSync.CardsFile?
    public private(set) var decks: [Deck] = []
    private var entries: [String: HabbitSync.CardEntry] = [:]
    private var overlay: [String: Overlay] = [:]
    private var lastModified: Date?

    public init(folder: URL, overlayURL: URL?) {
        self.folder = folder
        self.overlayURL = overlayURL
        if let overlayURL, let data = try? Data(contentsOf: overlayURL),
           let saved = try? HabbitSync.decoder.decode([String: Overlay].self, from: data) {
            overlay = saved
        }
    }

    public var cardsFileExists: Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(HabbitSync.cardsFileName).path)
    }

    /// Reads `cards.json` again if it changed. Returns false if there is none.
    @discardableResult
    public func reload() -> Bool {
        let url = folder.appendingPathComponent(HabbitSync.cardsFileName)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            file = nil; decks = []; entries = [:]
            return false
        }
        let modified = attributes[.modificationDate] as? Date
        if file != nil, modified == lastModified { return true }
        guard let loaded = try? HabbitSync.readCards(in: folder) else { return file != nil }
        lastModified = modified
        apply(loaded)
        return true
    }

    /// Uses an already decoded file (tests).
    public func apply(_ loaded: HabbitSync.CardsFile) {
        file = loaded
        entries = [:]
        decks = loaded.decks.map { deck in
            Deck(id: "habbit:" + deck.id, title: deck.title, fileName: "Habbit",
                 cards: deck.cards.map { entry in
                     entries[entry.id] = entry
                     return Card(deckID: "habbit:" + deck.id, deckTitle: deck.title, front: entry.front, back: entry.back, externalID: entry.id)
                 })
        }
        // Drop overlay entries that Habbit has caught up with.
        overlay = overlay.filter { id, o in
            guard let entry = entries[id] else { return false }
            return o.reviewedAt > (entry.lastReview ?? .distantPast)
        }
        saveOverlay()
    }

    /// When the card is due, taking answers not yet seen by Habbit into account.
    public func schedule(of cardID: String) -> (memory: Memory, due: Date)? {
        guard let entry = entries[cardID] else { return nil }
        if let o = overlay[cardID], o.reviewedAt > (entry.lastReview ?? .distantPast) { return (o.memory, o.due) }
        return (entry.memory, entry.due)
    }

    public func dueCount(in deck: Deck, now: Date = Date()) -> Int {
        deck.cards.filter { (schedule(of: $0.id)?.due ?? .distantFuture) <= now }.count
    }

    /// The card to ask next, or nil if nothing is due: one that is just being learnt, so it is not
    /// forgotten behind the others, then the most overdue. The same order as in Habbit.
    public func next<R: RandomNumberGenerator>(from decks: [Deck], direction: Direction, now: Date = Date(),
                                               avoiding lastCardID: String? = nil, using rng: inout R) -> StudyItem? {
        let due = decks.flatMap(\.cards).compactMap { card -> (Card, Date, learning: Bool)? in
            guard let s = schedule(of: card.id), s.due <= now else { return nil }
            return (card, s.due, s.memory.isLearning && lastReview(of: card.id) != nil)
        }
        let pool = due.count > 1 ? due.filter { $0.0.id != lastCardID } : due
        guard let card = pool.min(by: { $0.learning == $1.learning ? $0.1 < $1.1 : $0.learning })?.0 else { return nil }
        return Self.item(card, direction: direction, using: &rng)
    }

    /// When a card was last answered, here or in Habbit.
    public func lastReview(of cardID: String) -> Date? {
        let habbit = entries[cardID]?.lastReview
        guard let here = overlay[cardID]?.reviewedAt else { return habbit }
        return max(here, habbit ?? .distantPast)
    }

    /// Cards answered this recently are left out of practice, so it moves on and a card
    /// is not pushed out again and again on the same day.
    public static let practicePause: TimeInterval = 12 * 3600

    /// For when nothing is due: one of the least known cards (shortest interval, fewest
    /// repetitions, most lapses), picked at random among the weakest few so it does not repeat.
    public func weakest<R: RandomNumberGenerator>(from decks: [Deck], direction: Direction, now: Date = Date(),
                                                  avoiding lastCardID: String? = nil, using rng: inout R) -> StudyItem? {
        let ranked = decks.flatMap(\.cards).compactMap { card -> (Card, Memory, Date)? in
            schedule(of: card.id).map { (card, $0.memory, lastReview(of: card.id) ?? .distantPast) }
        }.sorted { a, b in
            if a.1.interval != b.1.interval { return a.1.interval < b.1.interval }
            if a.1.repetitions != b.1.repetitions { return a.1.repetitions < b.1.repetitions }
            if a.1.lapses != b.1.lapses { return a.1.lapses > b.1.lapses }
            if a.1.ease != b.1.ease { return a.1.ease < b.1.ease }
            return a.2 < b.2
        }
        let rested = ranked.filter { now.timeIntervalSince($0.2) >= Self.practicePause }
        // Everything answered lately: take the ones answered longest ago.
        let candidates = rested.isEmpty ? ranked.sorted { $0.2 < $1.2 } : rested
        let pool = candidates.count > 1 ? candidates.filter { $0.0.id != lastCardID } : candidates
        guard let card = pool.prefix(5).randomElement(using: &rng)?.0 else { return nil }
        return Self.item(card, direction: direction, using: &rng)
    }

    public func weakest(from decks: [Deck], direction: Direction, now: Date = Date(), avoiding lastCardID: String? = nil) -> StudyItem? {
        var rng = SystemRandomNumberGenerator()
        return weakest(from: decks, direction: direction, now: now, avoiding: lastCardID, using: &rng)
    }

    private static func item<R: RandomNumberGenerator>(_ card: Card, direction: Direction, using rng: inout R) -> StudyItem {
        let side: Side
        switch direction {
        case .frontToBack: side = .front
        case .backToFront: side = .back
        case .mixed: side = Bool.random(using: &rng) ? .front : .back
        }
        return StudyItem(card: card, promptSide: side)
    }

    public func next(from decks: [Deck], direction: Direction, now: Date = Date(), avoiding lastCardID: String? = nil) -> StudyItem? {
        var rng = SystemRandomNumberGenerator()
        return next(from: decks, direction: direction, now: now, avoiding: lastCardID, using: &rng)
    }

    /// When the next card becomes due.
    public func nextDue(in decks: [Deck]) -> Date? {
        decks.flatMap(\.cards).compactMap { schedule(of: $0.id)?.due }.min()
    }

    /// Writes the answer for Habbit and updates the card's schedule here.
    public func record(_ item: StudyItem, recall: Recall?, seconds: Int, device: String, now: Date = Date()) throws {
        // The files hold whole seconds. With a fraction kept here, the answer would look newer than Habbit's
        // copy of the very same answer, and Bezel would hold on to its own plan until it is started again.
        let now = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        let event = HabbitSync.ReviewEvent(cardID: item.card.id, deckID: String(item.card.deckID.dropFirst("habbit:".count)),
                                           recall: recall, at: now, seconds: seconds, device: device)
        try HabbitSync.writeReview(event, in: folder)
        if let recall, let current = schedule(of: item.card.id) {
            let (memory, due) = Memory.outcome(current.memory, due: current.due, recall, at: now)
            overlay[item.card.id] = Overlay(memory: memory, due: due, reviewedAt: now)
            saveOverlay()
        }
    }

    private func saveOverlay() {
        guard let overlayURL else { return }
        try? FileManager.default.createDirectory(at: overlayURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? HabbitSync.encoder.encode(overlay).write(to: overlayURL, options: .atomic)
    }
}

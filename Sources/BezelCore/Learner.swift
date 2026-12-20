import Foundation

public enum StudyMode: String, CaseIterable, Sendable {
    /// Ask the prompt and wait for an answer.
    case quiz
    /// Show both sides; nothing to answer.
    case show
}

public enum Direction: String, CaseIterable, Sendable {
    case frontToBack, backToFront, mixed
}

/// Picks the next card and updates progress (a small Leitner system).
public enum Learner {
    /// Time until a card is due again, by box.
    /// Box 0 is for cards you just got wrong: they come back within minutes.
    public static let intervals: [TimeInterval] = [
        2 * 60, 10 * 60, 60 * 60, 5 * 3600, 24 * 3600,
        3 * 86400, 7 * 86400, 21 * 86400, 60 * 86400,
    ]
    /// A card counts as learned from this box on.
    public static let learnedBox = 3

    public static func items(from decks: [Deck], direction: Direction) -> [StudyItem] {
        decks.flatMap(\.cards).flatMap { card -> [StudyItem] in
            switch direction {
            case .frontToBack: return [StudyItem(card: card, promptSide: .front)]
            case .backToFront: return [StudyItem(card: card, promptSide: .back)]
            case .mixed: return [StudyItem(card: card, promptSide: .front), StudyItem(card: card, promptSide: .back)]
            }
        }
    }

    public static func next<R: RandomNumberGenerator>(
        from items: [StudyItem], store: ProgressStore, mode: StudyMode,
        now: Date = Date(), avoiding lastKey: String? = nil, using rng: inout R
    ) -> StudyItem? {
        guard !items.isEmpty else { return nil }
        var pool = items.filter { $0.key != lastKey && $0.card.id != lastKey.map { String($0.dropLast()) } }
        if pool.isEmpty { pool = items }

        if mode == .show {
            // Least recently shown first, with a little randomness.
            let unseen = pool.filter { store.seen[$0.key] == nil }
            if let pick = unseen.randomElement(using: &rng) { return pick }
            let sorted = pool.sorted { (store.seen[$0.key] ?? .distantPast) < (store.seen[$1.key] ?? .distantPast) }
            return sorted.prefix(max(1, sorted.count / 4)).randomElement(using: &rng)
        }

        // 1. Due cards: wrong ones (low box) first, then the most overdue.
        let due = pool.compactMap { item -> (StudyItem, CardProgress)? in
            guard let p = store.items[item.key], p.due <= now else { return nil }
            return (item, p)
        }
        if let first = due.min(by: { ($0.1.box, $0.1.due) < ($1.1.box, $1.1.due) }) {
            return first.0
        }

        // 2. A new card.
        let fresh = pool.filter { store.items[$0.key] == nil }
        if let pick = fresh.randomElement(using: &rng) { return pick }

        // 3. Everything learned and nothing due: review whatever is due soonest.
        return pool.min { (store.items[$0.key]?.due ?? .distantPast) < (store.items[$1.key]?.due ?? .distantPast) }
    }

    public static func next(from items: [StudyItem], store: ProgressStore, mode: StudyMode,
                            now: Date = Date(), avoiding lastKey: String? = nil) -> StudyItem? {
        var rng = SystemRandomNumberGenerator()
        return next(from: items, store: store, mode: mode, now: now, avoiding: lastKey, using: &rng)
    }

    public static func record(_ item: StudyItem, correct: Bool, store: ProgressStore, now: Date = Date()) {
        let existing = store.items[item.key]
        var p = existing ?? CardProgress(box: 0, due: now, lastSeen: now, correct: 0, wrong: 0)
        if correct {
            // Known on first sight: no need to see it again in 10 minutes.
            p.box = existing == nil ? 2 : min(p.box + 1, intervals.count - 1)
            p.correct += 1
        } else {
            p.box = 0
            p.wrong += 1
        }
        p.due = now.addingTimeInterval(intervals[p.box])
        p.lastSeen = now
        store.items[item.key] = p
        store.bumpStats(on: now) { correct ? ($0.correct += 1) : ($0.wrong += 1) }
        store.save()
    }

    public static func recordShown(_ item: StudyItem, store: ProgressStore, now: Date = Date()) {
        store.seen[item.key] = now
        store.bumpStats(on: now) { $0.shown += 1 }
        store.save()
    }

    /// Number of distinct cards of a deck that are learned (in any direction).
    public static func learnedCount(of deck: Deck, store: ProgressStore) -> Int {
        deck.cards.filter { card in
            [Side.front, .back].contains { side in
                (store.items[StudyItem(card: card, promptSide: side).key]?.box ?? 0) >= learnedBox
            }
        }.count
    }

    /// Number of items with a wrong answer still waiting to be repeated.
    public static func pendingRepeats(in items: [StudyItem], store: ProgressStore) -> Int {
        items.filter { (store.items[$0.key]?.box ?? -1) == 0 }.count
    }
}

import Foundation

/// How well an answer was known. Same values as in Habbit.
public enum Recall: Int, CaseIterable, Identifiable, Codable, Sendable {
    case again, hard, good, easy
    public var id: Int { rawValue }

    public var name: String {
        switch self {
        case .again: "again"
        case .hard: "hard"
        case .good: "good"
        case .easy: "easy"
        }
    }

    public init?(name: String) {
        guard let r = Recall.allCases.first(where: { $0.name == name }) else { return nil }
        self = r
    }
}

/// What a card's schedule depends on: a small form of SM-2.
///
/// A new card, or one that was forgotten, has to be known twice: once, then again ten minutes later.
/// Only then it moves to days: 1, 2, 4, and from there by its ease (10, 25, 63 …).
///
/// This is the scheduler Habbit uses; keep the two in step (see `HabbitCompatibilityTests`).
public struct Memory: Equatable, Codable, Sendable {
    /// Days until the next review; below 1 while the card is still being learnt
    public var interval: Double = 0
    public var ease: Double = 2.5
    public var repetitions: Int = 0
    public var lapses: Int = 0

    public init(interval: Double = 0, ease: Double = 2.5, repetitions: Int = 0, lapses: Int = 0) {
        self.interval = interval
        self.ease = ease
        self.repetitions = repetitions
        self.lapses = lapses
    }

    public static let minute: TimeInterval = 60, day: TimeInterval = 86_400
    /// The pause between the first and the second time a new card has to be known
    public static let step: TimeInterval = 10 * minute

    public var isLearning: Bool { interval < 1 }

    /// The new state and how many seconds until the card is due again
    public static func after(_ m: Memory, _ recall: Recall) -> (Memory, TimeInterval) {
        var n = m
        switch recall {
        case .again:
            n.repetitions = 0; n.interval = 0
            if m.repetitions > 0 { n.lapses += 1; n.ease = max(1.3, m.ease - 0.2) }
            return (n, minute)
        case .hard:
            if m.isLearning { return (n, step) }
            n.ease = max(1.3, m.ease - 0.15)
            n.interval = max(m.interval * 1.2, m.interval + 1)
        case .good:
            if m.repetitions == 0 {
                n.repetitions = 1; n.interval = step / day
                return (n, step)
            }
            n.interval = m.isLearning ? 1 : m.interval < 2 ? 2 : m.interval < 4 ? 4 : m.interval * m.ease
        case .easy:
            n.ease = m.ease + 0.15
            n.interval = m.isLearning ? 4 : max(m.interval * m.ease * 1.3, m.interval + 2)
        }
        n.interval = min(n.interval.rounded(), 3650)
        n.repetitions += 1
        return (n, n.interval * day)
    }

    /// What an answer does to a card that is due at `due`: the new state and when it comes back.
    /// Known before it was due (practice): the plan stays, or a card practised three times in one evening
    /// would be gone for weeks. Not known counts at any time. The same as `StudyCard.outcome` in Habbit.
    public static func outcome(_ m: Memory, due: Date, _ recall: Recall, at now: Date, calendar: Calendar = .current) -> (memory: Memory, due: Date) {
        if recall != .again, !m.isLearning, now < due { return (m, due) }
        let (next, wait) = after(m, recall)
        guard wait >= day else { return (next, now.addingTimeInterval(wait)) }
        // Days are whole days: due from the morning on, not at the minute it was learnt the last time
        let date = calendar.date(byAdding: .day, value: Int(next.interval), to: startOfStudyDay(now, calendar: calendar))
        return (next, date ?? now.addingTimeInterval(wait))
    }

    /// The learning day starts at four in the morning, so a late evening still belongs to the day before.
    static func startOfStudyDay(_ date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date.addingTimeInterval(-4 * 3600))
        return calendar.date(byAdding: .hour, value: 4, to: start) ?? start
    }
}

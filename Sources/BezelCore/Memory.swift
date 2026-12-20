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
/// This is the scheduler Habbit uses; keep the two in step (see `HabbitCompatibilityTests`).
public struct Memory: Equatable, Codable, Sendable {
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

    /// The new state and how many seconds until the card is due again
    public static func after(_ m: Memory, _ recall: Recall) -> (Memory, TimeInterval) {
        var n = m
        switch recall {
        case .again:
            n.repetitions = 0; n.interval = 0
            if m.repetitions > 0 { n.lapses += 1; n.ease = max(1.3, m.ease - 0.2) }
            return (n, minute)
        case .hard:
            if m.repetitions == 0 { return (n, 10 * minute) }
            n.ease = max(1.3, m.ease - 0.15)
            n.interval = max(m.interval * 1.2, m.interval + 1)
        case .good:
            n.interval = m.repetitions == 0 ? 1 : m.repetitions == 1 ? max(3, m.interval * m.ease) : m.interval * m.ease
        case .easy:
            n.ease = m.ease + 0.15
            n.interval = m.repetitions == 0 ? 4 : max(m.interval * m.ease * 1.3, m.interval + 2)
        }
        n.interval = min(n.interval.rounded(), 3650)
        n.repetitions += 1
        return (n, n.interval * day)
    }
}

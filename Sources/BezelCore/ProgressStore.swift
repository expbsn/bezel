import Foundation

public struct CardProgress: Codable, Equatable, Sendable {
    /// Leitner box: 0 = just got it wrong, higher = known for longer.
    public var box: Int
    public var due: Date
    public var lastSeen: Date
    public var correct: Int
    public var wrong: Int
}

public struct DayStats: Codable, Equatable, Sendable {
    public var correct = 0
    public var wrong = 0
    public var shown = 0
    /// Time spent answering, in seconds.
    public var seconds = 0

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        correct = try c.decodeIfPresent(Int.self, forKey: .correct) ?? 0
        wrong = try c.decodeIfPresent(Int.self, forKey: .wrong) ?? 0
        shown = try c.decodeIfPresent(Int.self, forKey: .shown) ?? 0
        seconds = try c.decodeIfPresent(Int.self, forKey: .seconds) ?? 0
    }
}

/// Learning progress, saved as JSON.
public final class ProgressStore {
    private struct File: Codable {
        var items: [String: CardProgress] = [:]
        var seen: [String: Date] = [:]
        var days: [String: DayStats] = [:]
    }

    public let url: URL?
    private var file = File()

    public var items: [String: CardProgress] {
        get { file.items }
        set { file.items = newValue }
    }
    /// When an item was last displayed in "show only" mode.
    public var seen: [String: Date] {
        get { file.seen }
        set { file.seen = newValue }
    }

    /// `url == nil` keeps everything in memory (tests).
    public init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder.iso.decode(File.self, from: data) {
            file = decoded
        }
    }

    public func save() {
        guard let url else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder.iso.encode(file)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("Bezel: could not save progress: \(error)")
        }
    }

    public func reset() {
        file = File()
        save()
    }

    public func stats(on date: Date) -> DayStats { file.days[Self.dayKey(date)] ?? DayStats() }

    public func bumpStats(on date: Date, _ change: (inout DayStats) -> Void) {
        let key = Self.dayKey(date)
        var s = file.days[key] ?? DayStats()
        change(&s)
        file.days[key] = s
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

private extension JSONEncoder {
    static var iso: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

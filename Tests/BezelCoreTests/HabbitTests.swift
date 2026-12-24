import XCTest
@testable import BezelCore

/// Same expectations as Habbit's `MemoryTests` and `MarkdownCardsTests`, so both apps behave alike.
final class HabbitCompatibilityTests: XCTestCase {
    func testMemoryMatchesHabbit() {
        var m = Memory()
        let (again, soon) = Memory.after(m, .again)
        XCTAssertTrue(soon == 60 && again.lapses == 0)
        var wait: TimeInterval
        // Known once: again ten minutes later. Known twice: days.
        (m, wait) = Memory.after(m, .good); XCTAssertTrue(m.isLearning && m.repetitions == 1 && wait == Memory.step)
        (m, wait) = Memory.after(m, .good); XCTAssertTrue(m.interval == 1 && wait == Memory.day)
        for days in [2.0, 4, 10, 25] { (m, wait) = Memory.after(m, .good); XCTAssertEqual(m.interval, days) }
        let (forgot, _) = Memory.after(m, .again)
        XCTAssertTrue(forgot.repetitions == 0 && forgot.lapses == 1 && forgot.ease < m.ease)
        let (easy, _) = Memory.after(Memory(), .easy)
        XCTAssertTrue(easy.interval == 4 && easy.ease > 2.5)
        let (hard, later) = Memory.after(Memory(), .hard)
        XCTAssertTrue(hard.isLearning && later == Memory.step)
    }

    /// Same dates as Habbit's `practiceKeepsThePlan` and `dayStartsAtFour`
    func testPlanMatchesHabbit() throws {
        let c = Calendar.current
        func date(_ day: Int, _ hour: Int) throws -> Date { try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))) }
        let noon = try date(23, 12)
        var (m, due) = Memory.outcome(Memory(), due: noon, .good, at: noon)
        XCTAssertEqual(due, noon.addingTimeInterval(Memory.step))
        (m, due) = Memory.outcome(m, due: due, .good, at: noon.addingTimeInterval(300))
        XCTAssertTrue(try m.interval == 1 && due == date(24, 4))
        // Known before it is due: nothing moves. Not known: it does.
        let early = Memory.outcome(m, due: due, .good, at: noon.addingTimeInterval(3600))
        XCTAssertTrue(early.memory == m && early.due == due)
        XCTAssertEqual(Memory.outcome(m, due: due, .again, at: noon.addingTimeInterval(3600)).memory.interval, 0)
        // Half past midnight still belongs to the day before
        XCTAssertEqual(Memory.outcome(m, due: due, .easy, at: due).memory.interval, 3)
        let night = try date(25, 0).addingTimeInterval(1800)
        XCTAssertEqual(Memory.outcome(m, due: due, .good, at: night).due, try date(26, 4))
    }

    func testParsesHabbitsExample() {
        let text = """
        ```markdown
        # Biologie
        ## Was ist eine Zelle?
        Die kleinste Einheit
        des Lebens.

        Mitochondrium :: Kraftwerk der Zelle
        ## Leere Frage

        # Informatik
        ### Was macht std::vector?
        Ein Feld, das wachsen kann: std::vector<int>
        ```
        """
        let decks = DeckParser.parse(text, fileName: "import.md")
        XCTAssertEqual(decks.map(\.title), ["Biologie", "Informatik"])
        XCTAssertEqual(decks[0].cards.map(\.front), ["Was ist eine Zelle?", "Mitochondrium"])
        XCTAssertEqual(decks[0].cards[0].back, "Die kleinste Einheit\ndes Lebens.")
        XCTAssertEqual(decks[1].cards.map(\.back), ["Ein Feld, das wachsen kann: std::vector<int>"])
    }
}

final class HabbitSyncTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("bezel-sync-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func sampleFile(now: Date) -> HabbitSync.CardsFile {
        HabbitSync.CardsFile(exportedAt: now, decks: [
            .init(id: "D1", title: "Spanisch", cards: [
                .init(id: "C1", front: "la casa", back: "das Haus", due: now.addingTimeInterval(-600), lastReview: nil, memory: Memory()),
                .init(id: "C2", front: "el perro", back: "der Hund", due: now.addingTimeInterval(-60), lastReview: nil, memory: Memory()),
                .init(id: "C3", front: "el gato", back: "die Katze", due: now.addingTimeInterval(3600), lastReview: nil, memory: Memory()),
            ]),
        ])
    }

    func testCardsFileRoundTrip() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try HabbitSync.writeCards(sampleFile(now: now), in: folder)
        XCTAssertEqual(try HabbitSync.readCards(in: folder), sampleFile(now: now))
    }

    func testPicksTheMostOverdueCardAndRecordsAnswers() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let library = HabbitLibrary(folder: folder, overlayURL: nil)
        library.apply(sampleFile(now: now))

        let first = try XCTUnwrap(library.next(from: library.decks, direction: .frontToBack, now: now))
        XCTAssertEqual(first.card.id, "C1")
        XCTAssertEqual(first.prompt, "la casa")

        try library.record(first, recall: .good, seconds: 500, device: "Test", now: now)
        // C1 comes back in ten minutes, so C2 comes next; C3 is not due.
        XCTAssertEqual(library.next(from: library.decks, direction: .frontToBack, now: now)?.card.id, "C2")
        try library.record(StudyItem(card: library.decks[0].cards[1], promptSide: .front), recall: .again, seconds: 5, device: "Test", now: now.addingTimeInterval(1))
        XCTAssertNil(library.next(from: library.decks, direction: .frontToBack, now: now.addingTimeInterval(11), avoiding: nil))
        XCTAssertEqual(library.next(from: library.decks, direction: .frontToBack, now: now.addingTimeInterval(62))?.card.id, "C2")

        let reviews = HabbitSync.readReviews(in: folder).map(\.event)
        XCTAssertEqual(reviews.map(\.cardID), ["C1", "C2"])
        XCTAssertEqual(reviews.map(\.recall), [.good, .again])
        XCTAssertEqual(reviews[0].seconds, HabbitSync.longestSeconds) // capped
        XCTAssertEqual(reviews[0].deckID, "D1")
    }

    func testPractisesTheWeakestCardsWhenNothingIsDue() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var file = sampleFile(now: now)
        var strong = Memory(); strong.interval = 20; strong.repetitions = 5
        var shaky = Memory(); shaky.interval = 1; shaky.repetitions = 1; shaky.lapses = 3
        var known = Memory(); known.interval = 1; known.repetitions = 1
        for (i, m) in [strong, shaky, known].enumerated() {
            file.decks[0].cards[i].memory = m
            file.decks[0].cards[i].due = now.addingTimeInterval(86400)
        }
        let library = HabbitLibrary(folder: folder, overlayURL: nil)
        library.apply(file)
        XCTAssertNil(library.next(from: library.decks, direction: .frontToBack, now: now))

        // All three are among the weakest few here; the card just shown is left out.
        var counts: [String: Int] = [:]
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let id = try XCTUnwrap(library.weakest(from: library.decks, direction: .frontToBack, avoiding: "C1", using: &rng)).card.id
            counts[id, default: 0] += 1
        }
        XCTAssertNil(counts["C1"]) // avoided
        XCTAssertEqual(Set(counts.keys), ["C2", "C3"])
    }

    func testPracticeMovesOnAfterAnAnswer() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var file = sampleFile(now: now)
        // Five weak cards and one strong one, nothing due.
        let weak = Memory(interval: 1, ease: 2.15, repetitions: 1, lapses: 1)
        file.decks[0].cards = (1...6).map { i in
            .init(id: "W\(i)", front: "f\(i)", back: "b\(i)", due: now.addingTimeInterval(86400),
                  lastReview: now.addingTimeInterval(-86400), memory: i == 6 ? Memory(interval: 30, repetitions: 6) : weak)
        }
        let library = HabbitLibrary(folder: folder, overlayURL: nil)
        library.apply(file)

        // Answer every card practice offers: none comes back while others have rested longer.
        var seen: [String] = []
        var t = now
        for _ in 0..<6 {
            let item = try XCTUnwrap(library.weakest(from: library.decks, direction: .frontToBack, now: t, avoiding: seen.last))
            seen.append(item.card.id)
            try library.record(item, recall: .good, seconds: 5, device: "Test", now: t)
            t = t.addingTimeInterval(600)
        }
        XCTAssertEqual(Set(seen).count, 6, "\(seen)")
        // Known before it was due: the plan stays.
        XCTAssertEqual(library.schedule(of: "W1")?.memory.interval, 1)
        XCTAssertEqual(library.schedule(of: "W1")?.due, now.addingTimeInterval(86400))
    }

    func testOverlayIsDroppedOnceHabbitCaughtUp() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let library = HabbitLibrary(folder: folder, overlayURL: nil)
        library.apply(sampleFile(now: now))
        let item = try XCTUnwrap(library.next(from: library.decks, direction: .frontToBack, now: now))
        try library.record(item, recall: .good, seconds: 10, device: "Test", now: now)

        // Habbit took the answer in and moved the card three days out.
        var updated = sampleFile(now: now)
        updated.decks[0].cards[0].lastReview = now.addingTimeInterval(1)
        updated.decks[0].cards[0].due = now.addingTimeInterval(3 * 86400)
        library.apply(updated)
        XCTAssertEqual(library.schedule(of: "C1")?.due, now.addingTimeInterval(3 * 86400))
    }

    /// Answers never fall on a whole second, the files only know whole ones: Habbit's plan must win all the same.
    func testHabbitsPlanWinsForTheSameAnswer() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000.6)
        let library = HabbitLibrary(folder: folder, overlayURL: nil)
        library.apply(sampleFile(now: now))
        let item = try XCTUnwrap(library.next(from: library.decks, direction: .frontToBack, now: now))
        try library.record(item, recall: .good, seconds: 10, device: "Test", now: now)
        let at = HabbitSync.readReviews(in: folder)[0].event.at
        var updated = sampleFile(now: now)
        updated.decks[0].cards[0].lastReview = at
        updated.decks[0].cards[0].due = at.addingTimeInterval(1234)
        library.apply(updated)
        XCTAssertEqual(library.schedule(of: "C1")?.due, at.addingTimeInterval(1234))
    }

    /// A card known once comes back before the others that are due, however late they are.
    func testCardsBeingLearntComeFirst() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let library = HabbitLibrary(folder: folder, overlayURL: nil)
        library.apply(sampleFile(now: now))
        try library.record(StudyItem(card: library.decks[0].cards[1], promptSide: .front), recall: .good, seconds: 5, device: "Test", now: now)
        XCTAssertEqual(library.next(from: library.decks, direction: .frontToBack, now: now.addingTimeInterval(300))?.card.id, "C1")
        XCTAssertEqual(library.next(from: library.decks, direction: .frontToBack, now: now.addingTimeInterval(601))?.card.id, "C2")
    }

    /// Exactly what Habbit's `BezelExchange` writes: no `lastReview` for new cards, whole-second dates.
    func testReadsHabbitsCardsFile() throws {
        let json = """
        {
          "decks" : [
            {
              "cards" : [
                {
                  "back" : "das Haus",
                  "due" : "2026-12-20T10:00:00Z",
                  "front" : "la casa",
                  "id" : "8C1F5E2A-0000-0000-0000-000000000001",
                  "memory" : { "ease" : 2.5, "interval" : 0, "lapses" : 0, "repetitions" : 0 }
                },
                {
                  "back" : "der Hund",
                  "due" : "2026-12-23T10:00:00Z",
                  "front" : "el perro",
                  "id" : "8C1F5E2A-0000-0000-0000-000000000002",
                  "lastReview" : "2026-12-20T10:00:00Z",
                  "memory" : { "ease" : 2.5, "interval" : 3, "lapses" : 0, "repetitions" : 2 }
                }
              ],
              "id" : "D1",
              "title" : "Spanisch"
            }
          ],
          "exportedAt" : "2026-12-20T11:00:00Z",
          "version" : 1
        }
        """
        let file = try HabbitSync.decoder.decode(HabbitSync.CardsFile.self, from: Data(json.utf8))
        let library = HabbitLibrary(folder: folder, overlayURL: nil)
        library.apply(file)
        let at = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-20T12:00:00Z"))
        XCTAssertEqual(library.next(from: library.decks, direction: .frontToBack, now: at)?.prompt, "la casa")
        XCTAssertEqual(library.schedule(of: "8C1F5E2A-0000-0000-0000-000000000002")?.memory.interval, 3)
    }

    func testReviewEventFormat() throws {
        let event = HabbitSync.ReviewEvent(id: "E1", cardID: "C1", deckID: "D1", recall: .hard,
                                           at: Date(timeIntervalSince1970: 1_800_000_000), seconds: 12, device: "Mac")
        let json = String(data: try HabbitSync.encoder.encode(event), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"recall\" : \"hard\""))
        XCTAssertTrue(json.contains("\"card\" : \"C1\""))
        XCTAssertEqual(try HabbitSync.decoder.decode(HabbitSync.ReviewEvent.self, from: Data(json.utf8)), event)
        XCTAssertTrue(event.fileName.hasSuffix("-E1.json"), event.fileName)
        // Shown-only events have no recall.
        let shown = HabbitSync.ReviewEvent(id: "E2", cardID: "C1", deckID: "D1", recall: nil, at: Date(), seconds: 3, device: "Mac")
        XCTAssertNil(try HabbitSync.decoder.decode(HabbitSync.ReviewEvent.self, from: HabbitSync.encoder.encode(shown)).recall)
    }
}

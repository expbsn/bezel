import XCTest
@testable import BezelCore

final class DeckParserTests: XCTestCase {
    func testParsesHeadingsAndShortCards() {
        let md = """
        # Spanish

        Some intro text that is ignored.

        ## el perro
        the dog

        ## la casa
        the house
        Plural: las casas

        hola :: hello
        - adiós :: goodbye
        """
        let decks = DeckParser.parse(md, fileName: "spanish.md")
        XCTAssertEqual(decks.count, 1)
        let deck = decks[0]
        XCTAssertEqual(deck.title, "Spanish")
        XCTAssertEqual(deck.cards.map(\.front), ["el perro", "la casa", "hola", "adiós"])
        XCTAssertEqual(deck.cards[1].back, "the house\nPlural: las casas")
        XCTAssertEqual(deck.cards[3].back, "goodbye")
    }

    func testSeveralDecksAndFallbackTitle() {
        let md = """
        a :: b

        # One
        ## Q1
        A1

        # Two
        c :: d
        """
        let decks = DeckParser.parse(md, fileName: "mixed.md")
        XCTAssertEqual(decks.map(\.title), ["mixed", "One", "Two"])
        XCTAssertEqual(decks.map(\.cards.count), [1, 1, 1])
    }

    func testCodeFencesAndFrontMatter() {
        let md = """
        ---
        tags: test
        ---
        # Code
        ## Print in Python?
        ```python
        # not a heading
        print("x :: y")
        ```
        """
        let deck = DeckParser.parse(md, fileName: "code.md")[0]
        XCTAssertEqual(deck.cards.count, 1)
        XCTAssertTrue(deck.cards[0].back.contains("# not a heading"))
    }

    func testCardsWithoutAnswerAreSkipped() {
        let deck = DeckParser.parse("# D\n## Empty\n\n## Full\nyes\n", fileName: "d.md")[0]
        XCTAssertEqual(deck.cards.map(\.front), ["Full"])
    }
}

final class AnswerCheckerTests: XCTestCase {
    func testExactAndCaseInsensitive() {
        XCTAssertEqual(AnswerChecker.check("The Dog", against: "the dog"), .correct)
        XCTAssertEqual(AnswerChecker.check("  the dog. ", against: "the dog"), .correct)
    }

    func testAlternatives() {
        XCTAssertEqual(AnswerChecker.check("house", against: "house, home"), .correct)
        XCTAssertEqual(AnswerChecker.check("run", against: "(to) run"), .correct)
        XCTAssertEqual(AnswerChecker.check("hello", against: "hi / hello"), .correct)
    }

    func testTyposAndAccents() {
        XCTAssertEqual(AnswerChecker.check("adios", against: "adiós"), .almost)
        XCTAssertEqual(AnswerChecker.check("hosue", against: "house"), .almost)
        XCTAssertEqual(AnswerChecker.check("strasse", against: "Straße"), .almost)
        XCTAssertEqual(AnswerChecker.check("cat", against: "dog"), .wrong)
        XCTAssertEqual(AnswerChecker.check("", against: "dog"), .wrong)
        XCTAssertEqual(AnswerChecker.check("ox", against: "on"), .wrong)
    }
}

final class LearnerTests: XCTestCase {
    private func makeItems(_ n: Int) -> [StudyItem] {
        let cards = (0..<n).map { Card(deckID: "d", deckTitle: "D", front: "f\($0)", back: "b\($0)") }
        return Learner.items(from: [Deck(id: "d", title: "D", fileName: "d.md", cards: cards)], direction: .frontToBack)
    }

    func testWrongCardComesBackSoon() {
        let store = ProgressStore(url: nil)
        let items = makeItems(20)
        let now = Date()
        let missed = items[5]
        Learner.record(missed, correct: false, store: store, now: now)

        // Not due yet, so a new card comes first.
        XCTAssertNotEqual(Learner.next(from: items, store: store, mode: .quiz, now: now.addingTimeInterval(30))?.key, missed.key)
        // A few minutes later the missed card is due and wins over new cards.
        let later = now.addingTimeInterval(Learner.intervals[0] + 1)
        XCTAssertEqual(Learner.next(from: items, store: store, mode: .quiz, now: later)?.key, missed.key)
    }

    func testCorrectAnswersPushCardsFurtherOut() {
        let store = ProgressStore(url: nil)
        let item = makeItems(1)[0]
        let now = Date()
        Learner.record(item, correct: true, store: store, now: now)
        XCTAssertEqual(store.items[item.key]?.box, 2)
        Learner.record(item, correct: true, store: store, now: now)
        XCTAssertEqual(store.items[item.key]?.box, 3)
        Learner.record(item, correct: false, store: store, now: now)
        XCTAssertEqual(store.items[item.key]?.box, 0)
        XCTAssertEqual(store.stats(on: now).correct, 2)
        XCTAssertEqual(store.stats(on: now).wrong, 1)
    }

    func testDoesNotRepeatTheSameCardTwiceInARow() {
        let store = ProgressStore(url: nil)
        let items = makeItems(2)
        for _ in 0..<20 {
            let pick = Learner.next(from: items, store: store, mode: .quiz, avoiding: items[0].key)
            XCTAssertEqual(pick?.key, items[1].key)
        }
    }

    func testMixedDirectionMakesTwoItemsPerCard() {
        let cards = [Card(deckID: "d", deckTitle: "D", front: "a", back: "b")]
        let items = Learner.items(from: [Deck(id: "d", title: "D", fileName: "d.md", cards: cards)], direction: .mixed)
        XCTAssertEqual(items.map(\.prompt), ["a", "b"])
        XCTAssertEqual(items.map(\.answer), ["b", "a"])
    }
}

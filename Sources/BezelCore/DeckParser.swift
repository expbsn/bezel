import Foundation

/// Parses Markdown decks:
///
///     # Deck name
///
///     ## Question on the front
///     Answer on the back. It may take several lines.
///
///     Term :: Explanation
///
/// A file can hold several decks (one per `# ` heading). Cards that appear before
/// any `# ` heading belong to a deck named after the file. `### ` also starts a card.
/// The same format as Habbit's import.
public enum DeckParser {
    public static func parse(_ text: String, fileName: String) -> [Deck] {
        let fallbackTitle = (fileName as NSString).deletingPathExtension
        var decks: [Deck] = []
        var deckTitle: String?
        var cards: [Card] = []

        var front: String?
        var backLines: [String] = []
        var inFence = false

        func deckID(_ title: String) -> String { fileName + "#" + title }
        var currentTitle: String { deckTitle ?? fallbackTitle }

        func finishCard() {
            defer { front = nil; backLines = [] }
            guard let f = front else { return }
            let back = trimBlankLines(backLines).joined(separator: "\n")
            guard !f.isEmpty, !back.isEmpty else { return }
            cards.append(Card(deckID: deckID(currentTitle), deckTitle: currentTitle, front: f, back: back))
        }

        func finishDeck() {
            finishCard()
            if !cards.isEmpty {
                decks.append(Deck(id: deckID(currentTitle), title: currentTitle, fileName: fileName, cards: cards))
            }
            cards = []
        }

        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        lines = stripFrontMatter(lines)
        lines = stripWrappingFence(lines)

        for raw in lines {
            let line = raw.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                if front != nil { backLines.append(line) }
                continue
            }
            if inFence {
                if front != nil { backLines.append(line) }
                continue
            }

            if let title = heading(trimmed, level: 1) {
                finishDeck()
                deckTitle = title
            } else if let question = heading(trimmed, level: 2) ?? heading(trimmed, level: 3) {
                finishCard()
                front = question
            } else if let range = trimmed.range(of: " :: ") {
                finishCard()
                let term = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let explanation = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !term.isEmpty, !explanation.isEmpty {
                    cards.append(Card(deckID: deckID(currentTitle), deckTitle: currentTitle,
                                      front: stripListMarker(term), back: explanation))
                }
            } else if front != nil {
                backLines.append(line)
            }
        }
        finishDeck()
        return decks
    }

    /// Returns the heading text if `line` is an ATX heading of exactly `level`.
    private static func heading(_ line: String, level: Int) -> String? {
        let marker = String(repeating: "#", count: level) + " "
        guard line.hasPrefix(marker) else { return nil }
        var text = String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
        // Allow closing hashes: "## Question ##"
        while text.hasSuffix("#") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    private static func stripListMarker(_ s: String) -> String {
        s.replacingOccurrences(of: #"^([-*+]|\d+[.)])\s+"#, with: "", options: .regularExpression)
    }

    private static func trimBlankLines(_ lines: [String]) -> [String] {
        var l = lines[...]
        while let first = l.first, first.trimmingCharacters(in: .whitespaces).isEmpty { l = l.dropFirst() }
        while let last = l.last, last.trimmingCharacters(in: .whitespaces).isEmpty { l = l.dropLast() }
        return Array(l)
    }

    /// Decks copied out of a chat often arrive inside one big ```markdown block.
    private static func stripWrappingFence(_ lines: [String]) -> [String] {
        let nonEmpty = lines.indices.filter { !lines[$0].trimmingCharacters(in: .whitespaces).isEmpty }
        guard let first = nonEmpty.first, let last = nonEmpty.last, first < last,
              lines[first].trimmingCharacters(in: .whitespaces).hasPrefix("```"),
              lines[last].trimmingCharacters(in: .whitespaces) == "```" else { return lines }
        // Only if the block holds headings or :: cards, i.e. it is the deck itself.
        let inner = lines[(first + 1)..<last]
        guard inner.contains(where: { $0.hasPrefix("# ") || $0.hasPrefix("## ") || $0.contains(" :: ") }) else { return lines }
        return Array(inner)
    }

    private static func stripFrontMatter(_ lines: [String]) -> [String] {
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return lines }
        if let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            return Array(lines[(end + 1)...])
        }
        return lines
    }
}

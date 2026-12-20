import Foundation

/// Compares a typed answer with the card's answer, forgiving case, punctuation and small typos.
public enum AnswerChecker {
    public enum Verdict: Equatable, Sendable {
        case correct
        /// Right word, slightly misspelled or missing accents. Counts as correct.
        case almost
        case wrong
    }

    public static func check(_ input: String, against answer: String) -> Verdict {
        let typed = normalize(input)
        guard !typed.isEmpty else { return .wrong }

        let options = acceptedAnswers(answer)
        if options.contains(where: { normalize($0) == typed }) { return .correct }

        let typedFolded = normalize(input, foldDiacritics: true)
        for option in options {
            let target = normalize(option, foldDiacritics: true)
            guard !target.isEmpty else { continue }
            if target == typedFolded { return .almost }
            let tolerance = target.count >= 9 ? 2 : (target.count >= 4 ? 1 : 0)
            if tolerance > 0, levenshtein(typedFolded, target) <= tolerance { return .almost }
        }
        return .wrong
    }

    /// The whole answer, each line, each part separated by `,` `;` `/` `|`,
    /// and every one of those with `(parenthesised)` text removed.
    static func acceptedAnswers(_ answer: String) -> [String] {
        var result: [String] = [answer]
        let lines = answer.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        for line in lines {
            result.append(line)
            let parts = line.components(separatedBy: CharacterSet(charactersIn: ",;/|"))
            if parts.count > 1 { result.append(contentsOf: parts) }
        }
        let withoutParens = result.map {
            $0.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        }
        result.append(contentsOf: withoutParens)
        return result
    }

    static func normalize(_ s: String, foldDiacritics: Bool = false) -> String {
        var t = s.lowercased()
        if foldDiacritics {
            t = t.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
                .replacingOccurrences(of: "ß", with: "ss")
        }
        t = t.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// Edit distance where swapping two neighbouring letters counts as one typo.
    static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var d = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[a.count][b.count]
    }
}

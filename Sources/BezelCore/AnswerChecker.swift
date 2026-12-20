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
        // Spaces don't separate words in Japanese or Chinese: 着く is 着 く.
        let typedCompact = compact(typed)
        if options.contains(where: { compact(normalize($0)) == typedCompact }) { return .correct }

        // Romaji for an answer in kana: tsuku for つく (or 着(つ)く), konshuu or konshū for こんしゅう.
        let romajiTargets = isLatin(input) ? options.compactMap(romajiKey(ofKana:)) : []
        let typedRomaji = romajiTargets.isEmpty ? "" : romajiKey(ofLatin: input)
        if !typedRomaji.isEmpty, romajiTargets.contains(typedRomaji) { return .correct }

        let typedFolded = normalize(input, foldDiacritics: true)
        for target in romajiTargets where !typedRomaji.isEmpty {
            let tolerance = target.count >= 10 ? 2 : (target.count >= 5 ? 1 : 0)
            if tolerance > 0, levenshtein(typedRomaji, target) <= tolerance { return .almost }
        }
        for option in options {
            let target = normalize(option, foldDiacritics: true)
            guard !target.isEmpty else { continue }
            if compact(target) == compact(typedFolded) { return .almost }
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
        // Furigana: 食(た)べ物(もの) can also be answered with its reading たべもの.
        let readings = result.compactMap { reading(of: $0) }
        result.append(contentsOf: withoutParens)
        result.append(contentsOf: readings)
        return result
    }

    /// The kana reading of text with furigana in brackets, or nil if there is none:
    /// every run of kanji followed by `(kana)` is replaced by that kana.
    static func reading(of text: String) -> String? {
        let pattern = #"[\p{Han}々〆ヶ]+[(（]([\p{Hiragana}\p{Katakana}ー]+)[)）]"#
        guard text.range(of: pattern, options: .regularExpression) != nil else { return nil }
        let replaced = text.replacingOccurrences(of: pattern, with: "$1", options: .regularExpression)
        // Only a full reading: kanji without furigana left over means no reading.
        guard replaced.range(of: #"\p{Han}"#, options: .regularExpression) == nil else { return nil }
        return replaced
    }

    // MARK: Romaji

    static func isLatin(_ s: String) -> Bool {
        s.range(of: #"\p{Latin}"#, options: .regularExpression) != nil
            && s.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) == nil
    }

    /// The comparable romaji of an answer written only in kana, or nil.
    static func romajiKey(ofKana option: String) -> String? {
        let kana = normalize(option) // katakana → hiragana, punctuation gone
        guard !kana.isEmpty,
              kana.range(of: #"\p{Hiragana}"#, options: .regularExpression) != nil,
              kana.range(of: #"[\p{Han}\p{Latin}]"#, options: .regularExpression) == nil,
              let latin = kana.applyingTransform(.latinToHiragana, reverse: true) else { return nil }
        let key = simplifyRomaji(latin)
        return key.isEmpty ? nil : key
    }

    /// Typed romaji in the same form: Kunrei and Hepburn spellings, long vowels written
    /// as ō, oo or ou, and n' all come out the same.
    static func romajiKey(ofLatin typed: String) -> String {
        var t = typed.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        t = t.replacingOccurrences(of: #"[^a-z]"#, with: "", options: .regularExpression)
        for (kunrei, hepburn) in [("sy", "sh"), ("ty", "ch"), ("zy", "j"), ("jy", "j"), ("dy", "j"),
                                  ("si", "shi"), ("ti", "chi"), ("tu", "tsu"), ("zi", "ji"), ("di", "ji"), ("du", "zu")] {
            t = t.replacingOccurrences(of: kunrei, with: hepburn)
        }
        t = t.replacingOccurrences(of: #"(?<![sc])hu"#, with: "fu", options: .regularExpression)
        // っち is written tch in Hepburn (matcha), cch by the system transform
        t = t.replacingOccurrences(of: "tch", with: "cch")
        return simplifyRomaji(t)
    }

    private static func simplifyRomaji(_ s: String) -> String {
        var t = s.lowercased().folding(options: [.diacriticInsensitive], locale: nil)
        t = t.replacingOccurrences(of: #"[^a-z]"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"m(?=[bpm])"#, with: "n", options: .regularExpression)
        t = t.replacingOccurrences(of: "ou", with: "o")
        t = t.replacingOccurrences(of: #"([aiueo])\1+"#, with: "$1", options: .regularExpression)
        return t
    }

    static func compact(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "") }

    static func normalize(_ s: String, foldDiacritics: Bool = false) -> String {
        // Katakana and hiragana are the same answer (ツク = つく), as are full- and half-width forms.
        var t = (s.applyingTransform(.hiraganaToKatakana, reverse: true) ?? s).lowercased()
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

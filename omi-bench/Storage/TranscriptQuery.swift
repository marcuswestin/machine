import Foundation
import NaturalLanguage

// One query scans the loaded library. Share word comparisons across runs
// and group excerpts only for the duration of this search.
final class TranscriptQuery {
    struct Match {
        let indices: Range<Int>
        let score: Int
    }

    private let tokenizer = NLTokenizer(unit: .word)
    private let text: String
    private var terms: [String] = []
    private var distances: [String: [Int]] = [:]
    var isEmpty: Bool { text.isEmpty }

    init(_ input: String) {
        text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for word in words(in: text) where !terms.contains(word) {
            terms.append(word)
        }
    }

    private func words(in value: String) -> [String] {
        tokenizer.string = value
        return tokenizer.tokens(for: value.startIndex..<value.endIndex).map {
            value[$0].folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }
    }

    private func costs(in value: String) -> [Int] {
        var best = Array(repeating: Int.max, count: terms.count)
        for word in words(in: value) {
            let costs = distances[word] ?? terms.map { Self.cost($0, word) }
            distances[word] = costs
            for index in terms.indices {
                best[index] = min(best[index], costs[index])
            }
        }
        return best
    }

    // Lower scores win. Preserve literal substring matches, then prefer
    // complete sets of words with the fewest corrections.
    private func score(_ costs: [Int]) -> Int? {
        guard !costs.isEmpty, !costs.contains(Int.max) else { return nil }
        return 1 + costs.reduce(0, +)
    }

    func score(for value: String) -> Int? {
        if isEmpty || value.localizedStandardContains(text) { return 0 }
        return score(costs(in: value))
    }

    func matches(in lines: [String]) -> [Match] {
        guard !isEmpty else { return [] }
        var matches: [Match] = []
        var previous: [Int]?
        for (index, line) in lines.enumerated() {
            guard !Task.isCancelled else { return [] }
            let prior = previous
            previous = nil
            if line.localizedStandardContains(text) {
                matches.append(Match(indices: index..<(index + 1), score: 0))
                continue
            }
            let current = costs(in: line)
            if let score = score(current) {
                matches.append(Match(indices: index..<(index + 1), score: score))
                continue
            }
            // A phrase can cross a speaker turn or a clip boundary. Only
            // join neighboring partial matches in the same group or run.
            guard terms.count > 1, current.contains(where: { $0 != Int.max }) else { continue }
            if let prior, let score = score(zip(prior, current).map(min)) {
                matches.append(Match(indices: (index - 1)..<(index + 1), score: score))
            }
            previous = current
        }
        return matches
    }

    private static func cost(_ term: String, _ word: String) -> Int {
        if word.contains(term) { return 0 }
        // Keep short words and numbers literal. Allow one typo from four
        // letters and two from eight, including adjacent transpositions.
        let length = min(term.count, word.count)
        guard length >= 4, term.allSatisfy(\.isLetter), word.allSatisfy(\.isLetter) else { return Int.max }
        let limit = length >= 8 ? 2 : 1
        guard abs(term.count - word.count) <= limit else { return Int.max }
        for edits in 1...limit where within(edits, term[...], word[...]) {
            return edits
        }
        return Int.max
    }

    // Skip the shared prefix and branch only at the first mismatch.
    // The edit budget bounds recursion independently of word length.
    private static func within(_ edits: Int, _ left: Substring, _ right: Substring) -> Bool {
        var a = left
        var b = right
        while let first = a.first, first == b.first {
            a.removeFirst()
            b.removeFirst()
        }
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) <= edits }
        guard edits > 0 else { return false }
        let next = edits - 1
        if a.dropFirst().first == b.first, b.dropFirst().first == a.first,
           within(next, a.dropFirst(2), b.dropFirst(2)) { return true }
        return within(next, a.dropFirst(), b.dropFirst()) ||
            within(next, a.dropFirst(), b) || within(next, a, b.dropFirst())
    }
}

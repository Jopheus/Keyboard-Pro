//
//  PinyinEngine.swift
//  Turns typed Pinyin letters into Chinese: "nihao" -> 你好.
//
//  The letters are split into syllables in every possible way, and each run of
//  one to four syllables is looked up in the dictionary. The first candidate is
//  the most likely sentence for everything typed; after it come the words for
//  the start of the input, longest first. Unfinished syllables ("zhongg") and
//  bare initials ("nh" for 你好) work too.
//

import Foundation

final class PinyinEngine {
    struct Candidate {
        let text: String
        let length: Int         // how many typed letters it stands for
    }

    /// Letters typed but not converted yet, with ' between syllables if typed.
    private(set) var letters: [UInt8] = []
    /// Words already picked for the start of the input.
    private(set) var confirmed = ""
    private(set) var candidates: [Candidate] = []

    private let dictionary: SortedLines
    private let syllables: [[UInt8]]
    private let syllableSet: Set<[UInt8]>

    private static let apostrophe = UInt8(ascii: "'")
    private static let space = UInt8(ascii: " ")
    private static let maxLetters = 40
    /// Natural log of all word counts in the dictionary added up.
    private static let logTotal = 18.37
    /// How much less likely an unfinished syllable is than a whole one.
    private static let partialPenalty = 2.5
    /// A letter that fits nowhere is kept as it is, as a last resort.
    private static let rawLetterPenalty = 40.0
    /// Bare initials can stand for many syllables; stop before it gets slow.
    private static let maxKeys = 1000

    init?(dictionary url: URL?) {
        guard let lines = SortedLines(url: url) else { return nil }
        dictionary = lines
        var found: [[UInt8]] = []
        lines.forEach(prefix: []) { key, _ in
            if !key.contains(" ") { found.append(Array(key.utf8)) }
        }
        syllables = found
        syllableSet = Set(found)
    }

    // MARK: Editing

    var isEmpty: Bool { letters.isEmpty && confirmed.isEmpty }

    /// What the text field shows while typing.
    var marked: String { confirmed + String(decoding: letters, as: UTF8.self) }

    /// Everything typed, converted with the best guess.
    var best: String { confirmed + (candidates.first?.text ?? "") }

    /// Adds a letter a–z, or ' to split syllables ("xi'an").
    func append(_ letter: UInt8) {
        guard letters.count < Self.maxLetters else { return }
        if letter == Self.apostrophe, letters.isEmpty || letters.last == Self.apostrophe { return }
        letters.append(letter)
        update()
    }

    func deleteLast() {
        if !letters.isEmpty { letters.removeLast() }
        update()
    }

    func clear() {
        letters = []
        confirmed = ""
        candidates = []
    }

    /// Uses a candidate. Returns the finished text once nothing is left to convert.
    func choose(_ index: Int) -> String? {
        guard index < candidates.count else { return nil }
        let choice = candidates[index]
        confirmed += choice.text
        letters.removeFirst(min(choice.length, letters.count))
        if letters.isEmpty {
            let done = confirmed
            clear()
            return done
        }
        update()
        return nil
    }

    // MARK: Converting

    private struct Step {
        let end: Int
        let syllables: [[UInt8]]
        let partial: Bool
    }

    private struct Edge: Hashable {
        let end: Int
        let word: String
    }

    private func update() {
        candidates = letters.isEmpty ? [] : convert(Self.normalised(letters))
    }

    /// The dictionary writes lüe and nüe as "lue" and "nue"; people also type "lve", "nve".
    private static func normalised(_ letters: [UInt8]) -> [UInt8] {
        var text = letters
        for i in text.indices.dropFirst() where i + 1 < text.count {
            let before = text[i - 1]
            if text[i] == UInt8(ascii: "v"), text[i + 1] == UInt8(ascii: "e"),
               before == UInt8(ascii: "l") || before == UInt8(ascii: "n") {
                text[i] = UInt8(ascii: "u")
            }
        }
        return text
    }

    private func convert(_ text: [UInt8]) -> [Candidate] {
        let count = text.count
        var steps: [Int: [Step]] = [:]
        var firstWords: [Edge: Double] = [:]

        // The most likely way to reach each position, built from left to right.
        var best: [(score: Double, text: String)?] = Array(repeating: nil, count: count + 1)
        best[0] = (0, "")
        for i in 0..<count {
            guard let here = best[i] else { continue }
            // Later words only need the most used one per spelling.
            let words = self.words(from: i, in: text, onlyMostUsed: i > 0, steps: &steps)
            if i == 0 { firstWords = words }
            for (edge, score) in words where here.score + score > (best[edge.end]?.score ?? -.infinity) {
                best[edge.end] = (here.score + score, here.text + edge.word)
            }
            let raw = here.score - Self.rawLetterPenalty
            if raw > (best[i + 1]?.score ?? -.infinity) {
                best[i + 1] = (raw, here.text + String(decoding: [text[i]], as: UTF8.self))
            }
        }

        let sentence = best[count]?.text ?? ""
        var result = [Candidate(text: sentence, length: count)]
        var seen: Set<String> = [sentence]
        let sorted = firstWords.sorted {
            if $0.key.end != $1.key.end { return $0.key.end > $1.key.end }
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key.word < $1.key.word
        }
        for (edge, _) in sorted where seen.insert(edge.word).inserted {
            result.append(Candidate(text: edge.word, length: edge.end))
        }
        return result
    }

    /// Every dictionary word that can start at `start`, with its log likelihood.
    private func words(from start: Int, in text: [UInt8], onlyMostUsed: Bool,
                       steps: inout [Int: [Step]]) -> [Edge: Double] {
        var found: [Edge: Double] = [:]

        func walk(_ position: Int, _ keys: [[UInt8]], _ partials: Int, _ depth: Int) {
            let here = steps[position] ?? self.steps(in: text, at: position)
            steps[position] = here
            for step in here {
                guard keys.count * step.syllables.count <= Self.maxKeys else { continue }
                let partialsNow = partials + (step.partial ? 1 : 0)
                var end = step.end
                while end < text.count, text[end] == Self.apostrophe { end += 1 }

                var alive: [[UInt8]] = []
                for key in keys {
                    for syllable in step.syllables {
                        let longer = key.isEmpty ? syllable : key + [Self.space] + syllable
                        add(longer, end: end, partials: partialsNow)
                        if depth < 4, end < text.count,
                           dictionary.hasKey(withPrefix: longer + [Self.space]) {
                            alive.append(longer)
                        }
                    }
                }
                if !alive.isEmpty { walk(end, alive, partialsNow, depth + 1) }
            }
        }

        func add(_ key: [UInt8], end: Int, partials: Int) {
            guard let value = dictionary.value(for: key) else { return }
            // "你好 20728 拟好 12", most used first.
            let parts = value.split(separator: " ", maxSplits: onlyMostUsed ? 2 : Int.max)
            var i = 0
            while i + 1 < parts.count {
                let score = log(Double(parts[i + 1]) ?? 1) - Self.logTotal
                    - Self.partialPenalty * Double(partials)
                let edge = Edge(end: end, word: String(parts[i]))
                if score > (found[edge] ?? -.infinity) { found[edge] = score }
                if onlyMostUsed { return }
                i += 2
            }
        }

        walk(start, [[]], 0, 1)
        return found
    }

    /// The syllables that can come next at `start`.
    private func steps(in text: [UInt8], at start: Int) -> [Step] {
        let end = text[start...].firstIndex(of: Self.apostrophe) ?? text.count
        guard start < end else { return [] }
        let rest = Array(text[start..<end])
        var result: [Step] = []
        for length in 1...min(6, rest.count) {
            let syllable = Array(rest[..<length])
            if syllableSet.contains(syllable) {
                result.append(Step(end: start + length, syllables: [syllable], partial: false))
            }
        }

        // An unfinished syllable at the end, or an initial on its own ("n" and "h" in "nh").
        var unfinished = [rest]
        let hasTwoLetterInitial = rest.count > 1 && rest[1] == UInt8(ascii: "h")
            && [UInt8(ascii: "z"), UInt8(ascii: "c"), UInt8(ascii: "s")].contains(rest[0])
        let initial = Array(rest.prefix(hasTwoLetterInitial ? 2 : 1))
        if initial.count < rest.count, !Array("aeiouv".utf8).contains(rest[initial.count]) {
            unfinished.append(initial)
        }
        for prefix in unfinished {
            let possible = syllables.filter { $0.count > prefix.count && $0.starts(with: prefix) }
            if !possible.isEmpty {
                result.append(Step(end: start + prefix.count, syllables: possible, partial: true))
            }
        }
        return result
    }
}

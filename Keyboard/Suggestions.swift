//
//  Suggestions.swift
//  Word completion, spelling correction and learning from typing history.
//  Everything stays on the phone; nothing is sent anywhere.
//

import UIKit

struct Suggestion {
    let title: String     // what the bar shows
    let text: String      // the word itself
    let isAdd: Bool       // true = "add this word to my dictionary"
    var isPaste = false   // true = "paste the code I copied"
    var isEmoji = false   // true = an emoji for the word just typed
    var isShortcut = false // true = the user's text replacement ("omw" -> "On my way!")
    var isEmail = false    // true = a saved email address
    var isCalc = false    // true = the answer to a sum typed before the cursor ("4+5" -> "9")
    var calcDelete = 0     // characters of the sum to replace with the answer
}

final class SuggestionEngine {
    private struct Store: Codable {
        var words: [String: Int] = [:]              // word -> times typed
        var next: [String: [String: Int]] = [:]     // word -> words typed after it
    }

    private let checker = UITextChecker()
    private let language: String
    /// Words of languages the iPhone's spell checker doesn't know: "makan<tab>12345".
    private let wordList: SortedLines?
    private var store = Store()
    private var unsavedChanges = 0

    private static let folder: URL? = {
        let fm = FileManager.default
        guard let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    /// Each language learns separately. English keeps the original file name.
    private static func fileURL(for id: String) -> URL? {
        folder?.appendingPathComponent(id == LanguagePack.english.id ? "typing-history.json"
                                                                      : "typing-history-\(id).json")
    }
    private let fileURL: URL?

    init(pack: LanguagePack) {
        fileURL = Self.fileURL(for: pack.id)
        wordList = pack.engine == .direct ? SortedLines(url: pack.dictionaryURL) : nil
        let available = UITextChecker.availableLanguages
        language = available.contains("en_US") ? "en_US"
            : (available.first { $0.hasPrefix("en") } ?? available.first ?? "en_US")
        if let url = fileURL, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode(Store.self, from: data) {
            store = saved
        }
    }

    // MARK: Spelling

    private func isMisspelled(_ word: String) -> Bool {
        let range = NSRange(location: 0, length: (word as NSString).length)
        let found = checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0,
                                                  wrap: false, language: language)
        return found.location != NSNotFound
    }

    /// True for dictionary words, the user's custom words and words they type often.
    func isKnown(_ word: String, custom: [String]) -> Bool {
        let lower = word.lowercased()
        if custom.contains(where: { $0.lowercased() == lower }) { return true }
        if (store.words[lower] ?? 0) >= 3 { return true }
        if count(lower) > 0 { return true }     // English words are fine too, see below
        return !isMisspelled(word)
    }

    /// The corrected spelling, or nil when the word should be left alone.
    func correction(for word: String, custom: [String]) -> String? {
        guard word.count >= 2, word.allSatisfy({ $0.isLetter }) else { return nil }
        // Leave names and acronyms (capitals after the first letter) alone.
        guard !word.dropFirst().contains(where: { $0.isUppercase }) else { return nil }
        if isKnown(word, custom: custom) { return nil }
        if wordList != nil { return listCorrection(for: word).map { matchCase($0, to: word) } }

        let range = NSRange(location: 0, length: (word as NSString).length)
        guard let guess = checker.guesses(forWordRange: range, in: word, language: language)?.first,
              !guess.contains(" ") else { return nil }
        return matchCase(guess, to: word)
    }

    // MARK: Word list

    /// How often the word list has seen a word (0 = not in the list).
    private func count(_ word: String) -> Int {
        wordList?.value(for: Array(word.utf8)).flatMap { Int($0) } ?? 0
    }

    /// The most common words that start with `prefix`.
    private func listCompletions(_ prefix: String) -> [String] {
        var top: [(word: String, count: Int)] = []
        wordList?.forEach(prefix: Array(prefix.utf8)) { word, value in
            let count = Int(value) ?? 0
            if word == prefix || (top.count == 3 && count <= top[2].count) { return }
            top.append((word, count))
            top.sort { $0.count > $1.count }
            if top.count > 3 { top.removeLast() }
        }
        return top.map { $0.word }
    }

    /// The most common word one slip away: a letter missing, extra, wrong or
    /// swapped with the next. Careful on purpose: short words are often SMS
    /// spellings ("yg", "dgn"), and the first letter is taken as right.
    private func listCorrection(for word: String) -> String? {
        let typed = Array(word.lowercased().utf8)
        let letters = UInt8(ascii: "a")...UInt8(ascii: "z")
        guard typed.count >= 4, typed.count <= 20, typed.allSatisfy({ letters.contains($0) }) else { return nil }
        var best: (word: [UInt8], count: Int)?
        func consider(_ candidate: [UInt8]) {
            guard let value = wordList?.value(for: candidate), let count = Int(value),
                  count >= 200, count > (best?.count ?? 0) else { return }
            best = (candidate, count)
        }
        for i in 1...typed.count {
            for letter in letters {
                consider(Array(typed[..<i]) + [letter] + Array(typed[i...]))
                if i < typed.count {
                    consider(Array(typed[..<i]) + [letter] + Array(typed[(i + 1)...]))
                }
            }
            if i < typed.count { consider(Array(typed[..<i]) + Array(typed[(i + 1)...])) }
            if i + 1 < typed.count {
                var swapped = typed
                swapped.swapAt(i, i + 1)
                consider(swapped)
            }
        }
        return best.map { String(decoding: $0.word, as: UTF8.self) }
    }

    // MARK: Suggestions

    /// Up to three words for the suggestion bar.
    /// `prefix` is the word being typed ("" right after a space).
    func suggestions(prefix: String, previous: String?, custom: [String],
                     useHistory: Bool) -> [String] {
        var result: [String] = []
        let lower = prefix.lowercased()

        func add(_ word: String) {
            let w = word.lowercased()
            guard result.count < 3, w != lower,
                  !result.contains(where: { $0.lowercased() == w }) else { return }
            result.append(matchCase(word, to: prefix))
        }

        // After a space: guess the next word from history.
        if prefix.isEmpty {
            guard useHistory, let prev = previous?.lowercased(),
                  let followers = store.next[prev] else { return [] }
            followers.sorted { $0.value > $1.value }.prefix(3).forEach { add($0.key) }
            return result
        }

        for word in custom where word.lowercased().hasPrefix(lower) { add(word) }

        if useHistory {
            store.words
                .filter { $0.value >= 2 && $0.key.hasPrefix(lower) }
                .sorted { $0.value > $1.value }
                .prefix(3)
                .forEach { add($0.key) }
        }

        if wordList != nil {
            listCompletions(lower).forEach { add($0) }
            if result.count < 3, !isKnown(prefix, custom: custom), let fix = listCorrection(for: prefix) {
                add(fix)
            }
            return result
        }

        let range = NSRange(location: 0, length: (prefix as NSString).length)
        if result.count < 3,
           let completions = checker.completions(forPartialWordRange: range, in: prefix,
                                                 language: language) {
            completions.prefix(3).forEach { add($0) }
        }
        if result.count < 3, prefix.count >= 2, isMisspelled(prefix),
           let guesses = checker.guesses(forWordRange: range, in: prefix, language: language) {
            guesses.prefix(3).forEach { add($0) }
        }
        return result
    }

    private func matchCase(_ word: String, to typed: String) -> String {
        guard typed.first?.isUppercase == true, let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }

    // MARK: Learning

    func learn(_ word: String, previous: String?) {
        let w = word.lowercased()
        guard w.count >= 2, w.count <= 24, w.allSatisfy({ $0.isLetter }) else { return }
        store.words[w, default: 0] += 1
        if let prev = previous?.lowercased(), prev.allSatisfy({ $0.isLetter }), !prev.isEmpty {
            store.next[prev, default: [:]][w, default: 0] += 1
        }
        // Keep the history small: forget words typed only once when it grows.
        if store.words.count > 4000 {
            store.words = store.words.filter { $0.value > 1 }
        }
        if store.next.count > 2000 {
            store.next = store.next.filter { $0.value.values.reduce(0, +) > 1 }
        }
        unsavedChanges += 1
        if unsavedChanges >= 40 { save() }
    }

    func save() {
        guard unsavedChanges > 0, let url = fileURL,
              let data = try? JSONEncoder().encode(store) else { return }
        try? data.write(to: url, options: .atomic)
        unsavedChanges = 0
    }

    /// Forgets what was typed in every language.
    func clearHistory() {
        store = Store()
        unsavedChanges = 0
        for pack in LanguagePack.all {
            if let url = Self.fileURL(for: pack.id) { try? FileManager.default.removeItem(at: url) }
        }
    }
}

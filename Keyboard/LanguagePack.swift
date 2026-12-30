//
//  LanguagePack.swift
//  What the keyboard needs to know about a language. Used by the keyboard and
//  the Keyboard Pro app (which only lists the names).
//
//  English is built in. Every other language is a "<id>.language.json" file in
//  Keyboard/Languages, plus a word file made by scripts/make_languages.py. A new
//  language that uses an existing engine needs no code.
//

import Foundation

struct LanguagePack: Decodable {
    enum Engine: String, Decodable {
        case direct         // keys type letters; words are suggested and corrected
        case pinyin         // letters are converted; the user picks a candidate
    }

    let id: String                          // "zh-Hans"
    let name: String                        // "简体中文", shown on the space bar
    let englishName: String                 // "Chinese, Simplified"
    let shortName: String                   // "中", shown in the corner of the ?123 key
    let engine: Engine
    let rows: [[String]]                    // the three letter rows
    /// Letters offered after the symbol when a key is held.
    var accents: [String: [String]]?
    /// Typed instead of the key's own symbol ("." -> "。"). Two characters are
    /// an opening and a closing mark.
    var punctuation: [String: String]?
    /// false for scripts without capital letters.
    var autocapitalize: Bool?
    /// Words offered at the start of a sentence.
    var starters: [String]?
    /// Name of the word file, without ".txt". nil = use the iPhone's spell checker.
    var dictionary: String?

    var dictionaryURL: URL? {
        dictionary.flatMap { Bundle.main.url(forResource: $0, withExtension: "txt") }
    }

    static let english = LanguagePack(
        id: "en", name: "English", englishName: "English", shortName: "EN", engine: .direct,
        rows: [
            ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
            ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
            ["z", "x", "c", "v", "b", "n", "m"],
        ],
        accents: [
            "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"],
            "c": ["ç", "ć", "č"],
            "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"],
            "i": ["î", "ï", "í", "ī", "į", "ì"],
            "l": ["ł"],
            "n": ["ñ", "ń"],
            "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"],
            "s": ["ß", "ś", "š"],
            "u": ["û", "ü", "ù", "ú", "ū"],
            "y": ["ÿ"],
            "z": ["ž", "ź", "ż"],
        ],
        punctuation: nil, autocapitalize: nil,
        starters: ["I", "The", "Thanks"], dictionary: nil)

    /// English first, then the bundled packs.
    static let all: [LanguagePack] = {
        let files = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let packs = files
            .filter { $0.lastPathComponent.hasSuffix(".language.json") }
            .compactMap { try? JSONDecoder().decode(LanguagePack.self, from: Data(contentsOf: $0)) }
        return [english] + packs.sorted { $0.englishName < $1.englishName }
    }()

    /// The languages the user turned on. English is always on.
    static func enabled(_ settings: KBSettings) -> [LanguagePack] {
        let ids = settings.enabledLanguages
        return all.filter { $0.id == english.id || ids.contains($0.id) }
    }

    /// The language last used, if it is still turned on.
    static func current(_ settings: KBSettings) -> LanguagePack {
        enabled(settings).first { $0.id == settings.currentLanguage } ?? english
    }
}

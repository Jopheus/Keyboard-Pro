//
//  Settings.swift
//  Everything the user can change, saved on the phone.
//
//  Used by both the keyboard and the Keyboard Pro app. They share one store
//  (an "App Group") so a change made in the app shows up in the keyboard.
//  If the App Group is not available (for example the app was installed
//  without it), each side falls back to its own private store.
//

import UIKit

final class KBSettings {
    static let shared = KBSettings()

    /// Must match com.apple.security.application-groups in project.yml.
    static let appGroup = "group.com.example.keyboardpro"

    /// The App Group this install can really use, or nil if it has none.
    ///
    /// Sideloading tools (AltStore, SideStore, Sideloadly …) re-sign the app
    /// with the user's Apple ID and usually rename the group, for example to
    /// "group.com.example.keyboardpro.ABCDE12345". So besides the name above,
    /// this also tries the groups listed in the install's provisioning profile
    /// and in AltStore's ALTAppGroups key. The app and the keyboard each read
    /// their own profile and pick by the same rule, so they land on the same group.
    static let resolvedGroup: String? = {
        let fm = FileManager.default
        return groupCandidates.first {
            fm.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }()

    /// Groups to try, best match first.
    private static var groupCandidates: [String] {
        var found = profileGroups
        found += (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String]) ?? []
        let others = Array(Set(found.filter { $0 != appGroup })).sorted()
        return [appGroup]
            + others.filter { $0.hasPrefix(appGroup) }
            + others.filter { !$0.hasPrefix(appGroup) && $0.lowercased().contains("keyboardpro") }
            + others.filter { !$0.lowercased().contains("keyboardpro") }
    }

    /// The App Groups granted in embedded.mobileprovision (the signing profile
    /// the installer put inside the app). Empty if there is no profile.
    static let profileGroups: [String] = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }()

    /// What was found, for the warning in the app when settings can't be shared.
    static var groupReport: String {
        let profile = profileGroups.isEmpty ? "none" : profileGroups.joined(separator: ", ")
        let hasProfile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil
        return "Looking for: \(appGroup)\nApp Groups in this install: \(profile)"
            + (hasProfile ? "" : " (no signing profile found)")
    }

    private let d: UserDefaults = {
        guard let name = KBSettings.resolvedGroup,
              let group = UserDefaults(suiteName: name) else { return .standard }
        KBSettings.copyOldSettings(into: group)
        return group
    }()

    /// True when the app and the keyboard share their settings.
    var isShared: Bool { d !== UserDefaults.standard }

    /// Every key stored here (used to move old settings into the shared store).
    private static let allKeys = [
        "longPressMs", "suggestionsOn", "autocorrectOn", "tapHaptic", "longHaptic", "theme",
        "soundPack", "pasteCodesOn", "leftKey", "rightKey", "rowKey", "leftKeyShown",
        "rightKeyShown", "rowKeyShown", "symbolMap", "historyOn", "heightScale", "showHints",
        "oneHanded", "smartPunctuationOn", "showNumberRow", "soundVolume", "emojiSuggestionsOn",
        "calculatorOn", "emailMemoryOn", "emailData", "adaptiveVariation", "adaptiveFast",
        "adaptiveQuiet", "adaptiveNight", "nightFrom", "nightTo", "compactKeys", "iosSymbolLayout", "recentEmoji", "myCombos", "customWords", "maxUnlocked", "wechatRemoved",
        "enabledLanguages", "currentLanguage",
    ]

    /// Settings saved before the shared store existed lived in this side's
    /// private store. Copy them over once, without overwriting anything the
    /// other side has already saved.
    private static func copyOldSettings(into group: UserDefaults) {
        let old = UserDefaults.standard
        guard !old.bool(forKey: "copiedToAppGroup") else { return }
        for key in allKeys where group.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { group.set(value, forKey: key) }
        }
        old.set(true, forKey: "copiedToAppGroup")
    }

    // MARK: Messages from the app to the keyboard

    /// Goes up by one each time the app changes a setting, so the keyboard
    /// knows to reload its look, sounds and size next time it appears.
    var revision: Int {
        get { int("revision", 0) }
        set { d.set(newValue, forKey: "revision") }
    }
    /// Goes up by one when the user clears the typing history in the app.
    /// The history file belongs to the keyboard, so the keyboard does the clearing.
    var historyClearRequest: Int {
        get { int("historyClearRequest", 0) }
        set { d.set(newValue, forKey: "historyClearRequest") }
    }

    /// Default long-press symbol for each letter.
    static let defaultSymbols: [String: String] = [
        "q": "%", "w": "=", "e": "[", "r": "]", "t": "<",
        "y": ">", "u": "{", "i": "}", "o": "\\", "p": "!",
        "a": "@", "s": "#", "d": "$", "f": "_", "g": "&",
        "h": "-", "j": "+", "k": "(", "l": ")",
        "z": "*", "x": "\"", "c": "'", "v": ":", "b": ";",
        "n": "/", "m": "?",
    ]

    /// Follows the iPhone's 123 page: the second row (- / : ; ( ) $ & @) sits on
    /// A–L and the third row (. , ? ! ') on Z–B. Q–P keep their defaults and N, M
    /// take # and * so those symbols stay reachable.
    static let iosSymbols: [String: String] = defaultSymbols.merging([
        "a": "-", "s": "/", "d": ":", "f": ";", "g": "(", "h": ")",
        "j": "$", "k": "&", "l": "@",
        "z": ".", "x": ",", "c": "?", "v": "!", "b": "'",
        "n": "#", "m": "*",
    ]) { _, ios in ios }

    /// Symbols offered when remapping a letter.
    static let symbolChoices: [String] =
        "%=[]<>{},.@#$_&-+()*\"':;!?/\\|~^`•°€£¥¢§©®™✓…÷×√π¿¡".map { String($0) }

    private func double(_ key: String, _ fallback: Double) -> Double {
        d.object(forKey: key) as? Double ?? fallback
    }
    private func bool(_ key: String, _ fallback: Bool) -> Bool {
        d.object(forKey: key) as? Bool ?? fallback
    }
    private func int(_ key: String, _ fallback: Int) -> Int {
        d.object(forKey: key) as? Int ?? fallback
    }

    // MARK: Languages (see LanguagePack)

    /// Ids of the languages turned on besides English, which is always on.
    var enabledLanguages: [String] {
        get { d.stringArray(forKey: "enabledLanguages") ?? [] }
        set { d.set(newValue, forKey: "enabledLanguages") }
    }
    func setLanguage(_ id: String, enabled: Bool) {
        enabledLanguages = enabledLanguages.filter { $0 != id } + (enabled ? [id] : [])
    }
    /// The language last used on the keyboard.
    var currentLanguage: String {
        get { d.string(forKey: "currentLanguage") ?? "en" }
        set { d.set(newValue, forKey: "currentLanguage") }
    }

    // MARK: Pro (every user)

    /// How long a key must be held before the symbol is typed (milliseconds).
    var longPressMs: Double {
        get { min(max(double("longPressMs", 300), 150), 800) }
        set { d.set(newValue, forKey: "longPressMs") }
    }
    var suggestionsOn: Bool {
        get { bool("suggestionsOn", true) }
        set { d.set(newValue, forKey: "suggestionsOn") }
    }
    var autocorrectOn: Bool {
        get { bool("autocorrectOn", true) }
        set { d.set(newValue, forKey: "autocorrectOn") }
    }
    /// Vibration when typing: 0 off, 1 light, 2 medium, 3 strong, 4 soft, 5 crisp
    /// (see TapHaptic). Long press uses 0…3 only.
    var tapHaptic: Int {
        get { int("tapHaptic", 2) }        // Brown preset
        set { d.set(newValue, forKey: "tapHaptic") }
    }
    var longHaptic: Int {
        get { int("longHaptic", 2) }
        set { d.set(newValue, forKey: "longHaptic") }
    }
    /// 0 = follow the iPhone, 1 = light, 2 = dark, 3 = glass (frosted, follows the iPhone)
    var theme: Int {
        get { int("theme", 3) }
        set { d.set(newValue, forKey: "theme") }
    }
    /// Tac Tile sound pack (file prefix, see SoundPack.all). Default: the Brown preset.
    var soundPack: String {
        get { SoundPack.named(d.string(forKey: "soundPack") ?? "Typewriter").file }
        set { d.set(newValue, forKey: "soundPack") }
    }
    static let themeNames = ["Auto", "Light", "Dark", "Glass"]

    /// Puts every setting back to its default. My words and the Max unlock
    /// are kept: they are the user's data and purchase, not preferences.
    func resetAll() {
        for key in ["longPressMs", "suggestionsOn", "autocorrectOn", "tapHaptic", "longHaptic",
                    "theme", "soundPack", "pasteCodesOn", "leftKey", "rightKey", "rowKey",
                    "leftKeyShown", "rightKeyShown", "rowKeyShown", "symbolMap", "historyOn",
                    "heightScale", "showHints", "oneHanded", "smartPunctuationOn", "showNumberRow", "soundVolume",
                    "emojiSuggestionsOn", "calculatorOn", "emailMemoryOn", "adaptiveVariation",
                    "adaptiveFast", "adaptiveQuiet", "adaptiveNight", "nightFrom", "nightTo", "compactKeys", "iosSymbolLayout",
                    "enabledLanguages", "currentLanguage"] {
            d.removeObject(forKey: key)
        }
    }
    /// Offer a "Paste code" button when a copied number is on the clipboard.
    var pasteCodesOn: Bool {
        get { bool("pasteCodesOn", true) }
        set { d.set(newValue, forKey: "pasteCodesOn") }
    }
    /// The keys either side of the space bar: what they type, and whether they show.
    var leftKey: String {
        get { nonEmpty(d.string(forKey: "leftKey")) ?? Self.defaultLeftKey }
        set { d.set(newValue, forKey: "leftKey") }
    }
    var rightKey: String {
        get { nonEmpty(d.string(forKey: "rightKey")) ?? Self.defaultRightKey }
        set { d.set(newValue, forKey: "rightKey") }
    }
    var leftKeyShown: Bool {
        get { bool("leftKeyShown", true) }
        set { d.set(newValue, forKey: "leftKeyShown") }
    }
    var rightKeyShown: Bool {
        get { bool("rightKeyShown", true) }
        set { d.set(newValue, forKey: "rightKeyShown") }
    }
    /// Third Action Key: at the right end of the suggestion bar.
    var rowKey: String {
        get { nonEmpty(d.string(forKey: "rowKey")) ?? Self.defaultRowKey }
        set { d.set(newValue, forKey: "rowKey") }
    }
    var rowKeyShown: Bool {
        get { bool("rowKeyShown", true) }
        set { d.set(newValue, forKey: "rowKeyShown") }
    }
    static let defaultLeftKey = ","
    static let defaultRightKey = "."
    /// Special value: the key pastes the copied text instead of typing a character.
    static let pasteAction = "{paste}"
    static let defaultRowKey = KBSettings.pasteAction

    /// How a shortcut key's value is shown in settings.
    static func displayName(_ value: String) -> String {
        value == pasteAction ? "Paste" : value
    }

    /// The three shortcut keys by number: 0 left of space, 1 right of space,
    /// 2 right end of the suggestion bar.
    static let shortcutNames = ["Left of space", "Right of space", "Suggestion bar"]
    static let shortcutDefaults = [KBSettings.defaultLeftKey, KBSettings.defaultRightKey, KBSettings.defaultRowKey]

    func shortcutKey(_ index: Int) -> String {
        switch index {
        case 0:  return leftKey
        case 1:  return rightKey
        default: return rowKey
        }
    }
    func setShortcutKey(_ index: Int, _ value: String) {
        switch index {
        case 0:  leftKey = value
        case 1:  rightKey = value
        default: rowKey = value
        }
    }
    func shortcutShown(_ index: Int) -> Bool {
        switch index {
        case 0:  return leftKeyShown
        case 1:  return rightKeyShown
        default: return rowKeyShown
        }
    }
    func setShortcutShown(_ index: Int, _ value: Bool) {
        switch index {
        case 0:  leftKeyShown = value
        case 1:  rightKeyShown = value
        default: rowKeyShown = value
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value = value, !value.isEmpty else { return nil }
        return value
    }

    /// Curly quotes and apostrophes, and two hyphens become a dash.
    var smartPunctuationOn: Bool {
        get { bool("smartPunctuationOn", true) }
        set { d.set(newValue, forKey: "smartPunctuationOn") }
    }
    /// Offer an emoji in the suggestion bar for the word being typed.
    var emojiSuggestionsOn: Bool {
        get { bool("emojiSuggestionsOn", true) }
        set { d.set(newValue, forKey: "emojiSuggestionsOn") }
    }
    /// Remember typed email addresses; hold the key left of space to pick one.
    var emailMemoryOn: Bool {
        get { bool("emailMemoryOn", true) }
        set { d.set(newValue, forKey: "emailMemoryOn") }
    }
    /// The saved addresses (see EmailMemory).
    var emailData: Data? {
        get { d.data(forKey: "emailData") }
        set {
            if let newValue = newValue { d.set(newValue, forKey: "emailData") }
            else { d.removeObject(forKey: "emailData") }
        }
    }
    /// Show the answer to a typed sum ("4+5" -> "9") in the suggestion bar.
    var calculatorOn: Bool {
        get { bool("calculatorOn", true) }
        set { d.set(newValue, forKey: "calculatorOn") }
    }
    /// Endings offered when holding the full stop in web and email fields.
    static let webDomains = [".com", ".net", ".org", ".edu", ".my", ".com.my", ".co"]

    /// Small long-press symbol shown in the corner of each letter key.
    /// The 1–0 row above the letters. When hidden, hold q–p for 1–0.
    /// Tac Tile key sound volume, 0…1. The Apple preset plays at the
    /// iPhone's own volume, so only 0 (off) changes it.
    var soundVolume: Double {
        get { min(max(double("soundVolume", 1.0), 0), 1) }
        set { d.set(newValue, forKey: "soundVolume") }
    }

    // MARK: Adaptive Tac Tile

    /// Every press varies a little in volume, pitch and vibration, like a real switch.
    var adaptiveVariation: Bool {
        get { bool("adaptiveVariation", true) }
        set { d.set(newValue, forKey: "adaptiveVariation") }
    }
    /// Max: fast typing gets quieter clicks (vibration is not changed).
    var adaptiveFast: Bool {
        get { bool("adaptiveFast", true) }
        set { d.set(newValue, forKey: "adaptiveFast") }
    }
    var effectiveAdaptiveFast: Bool { maxUnlocked && adaptiveFast }
    /// No sound in password fields; lighter vibration in Low Power Mode.
    var adaptiveQuiet: Bool {
        get { bool("adaptiveQuiet", true) }
        set { d.set(newValue, forKey: "adaptiveQuiet") }
    }
    /// Quieter clicks between nightFrom and nightTo (hours, 0…23).
    var adaptiveNight: Bool {
        get { bool("adaptiveNight", false) }
        set { d.set(newValue, forKey: "adaptiveNight") }
    }
    var nightFrom: Int {
        get { min(max(int("nightFrom", 22), 0), 23) }
        set { d.set(newValue, forKey: "nightFrom") }
    }
    var nightTo: Int {
        get { min(max(int("nightTo", 7), 0), 23) }
        set { d.set(newValue, forKey: "nightTo") }
    }

    /// Keys sit close together: a thin gap between keys and rows.
    /// Long-press symbols follow the iPhone's 123 page instead of the defaults.
    var iosSymbolLayout: Bool {
        get { bool("iosSymbolLayout", false) }
        set { d.set(newValue, forKey: "iosSymbolLayout") }
    }
    var compactKeys: Bool {
        get { bool("compactKeys", false) }
        set { d.set(newValue, forKey: "compactKeys") }
    }

    var showNumberRow: Bool {
        get { bool("showNumberRow", true) }
        set { d.set(newValue, forKey: "showNumberRow") }
    }
    var showHints: Bool {
        get { bool("showHints", true) }
        set { d.set(newValue, forKey: "showHints") }
    }
    /// One-handed keyboard: 0 off, 1 pushed to the left, 2 pushed to the right.
    var oneHanded: Int {
        get { min(max(int("oneHanded", 0), 0), 2) }
        set { d.set(newValue, forKey: "oneHanded") }
    }
    /// Most recently used emoji first.
    var recentEmoji: [String] {
        get {
            // The old WeChat codes such as "[Facepalm]" were removed: drop them once.
            if !bool("wechatRemoved", false) {
                d.set(true, forKey: "wechatRemoved")
                let kept = (d.stringArray(forKey: "recentEmoji") ?? [])
                    .filter { !($0.hasPrefix("[") && $0.hasSuffix("]") && $0.count > 2) }
                d.set(kept, forKey: "recentEmoji")
            }
            return d.stringArray(forKey: "recentEmoji") ?? []
        }
        set { d.set(newValue, forKey: "recentEmoji") }
    }

    /// Emoji combos the user made, newest first.
    var myCombos: [String] {
        get { d.stringArray(forKey: "myCombos") ?? [] }
        set { d.set(newValue, forKey: "myCombos") }
    }
    func addCombo(_ combo: String) {
        let text = combo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var list = myCombos.filter { $0 != text }
        list.insert(text, at: 0)
        myCombos = Array(list.prefix(100))
    }
    func removeCombo(_ combo: String) {
        myCombos = myCombos.filter { $0 != combo }
    }
    func addRecentEmoji(_ emoji: String) {
        var list = recentEmoji.filter { $0 != emoji }
        list.insert(emoji, at: 0)
        recentEmoji = Array(list.prefix(32))
    }

    var customWords: [String] {
        get { d.stringArray(forKey: "customWords") ?? [] }
        set { d.set(newValue, forKey: "customWords") }
    }

    // MARK: Messages from the keyboard to the app (setup screen)

    /// Set by the keyboard each time it opens, so the app's setup steps can
    /// tick "Select Keyboard Pro" and "Allow Full Access". nil = not known yet.
    var keyboardFullAccess: Bool? {
        get { d.object(forKey: "keyboardFullAccess") as? Bool }
        set { d.set(newValue, forKey: "keyboardFullAccess") }
    }
    var keyboardOpened: Bool {
        get { bool("keyboardOpened", false) }
        set { d.set(newValue, forKey: "keyboardOpened") }
    }

    // MARK: Max (paid users)

    /// Test switch. A real purchase would set this instead.
    var maxUnlocked: Bool {
        get { bool("maxUnlocked", false) }
        set { d.set(newValue, forKey: "maxUnlocked") }
    }
    /// Only the letters the user changed.
    var symbolMap: [String: String] {
        get { (d.dictionary(forKey: "symbolMap") as? [String: String]) ?? [:] }
        set { d.set(newValue, forKey: "symbolMap") }
    }
    var historyOn: Bool {
        get { bool("historyOn", true) }
        set { d.set(newValue, forKey: "historyOn") }
    }
    /// 0.85 … 1.25
    var heightScale: Double {
        get { min(max(double("heightScale", 1.0), 0.85), 1.25) }
        set { d.set(newValue, forKey: "heightScale") }
    }

    // MARK: What the keyboard actually uses (Max features fall back when locked)

    var effectiveSymbols: [String: String] {
        let base = iosSymbolLayout ? Self.iosSymbols : Self.defaultSymbols
        guard maxUnlocked else { return base }
        return base.merging(symbolMap) { _, custom in custom }
    }
    var effectiveHeightScaleValue: Double { maxUnlocked ? heightScale : 1 }
    var effectiveHeightScale: CGFloat { CGFloat(effectiveHeightScaleValue) }
    /// The Tac Tile sound and vibration in use. Without Max only the four
    /// presets are available, so any other mix falls back to the Brown preset.
    var effectiveFeel: (pack: String, haptic: Int) {
        let pack = soundPack
        let haptic = tapHaptic
        if maxUnlocked || TacPreset.all.contains(where: { $0.pack == pack && $0.haptic == haptic }) {
            return (pack, haptic)
        }
        let fallback = TacPreset.all.first { $0.title == "Brown" } ?? TacPreset.all[0]
        return (fallback.pack, fallback.haptic)
    }
    var effectiveHistory: Bool {
        maxUnlocked && historyOn
    }
}

/// Vibration feedback. iOS only allows this when "Allow Full Access" is on.
enum Haptics {
    private static let generators: [UIImpactFeedbackGenerator] = [
        UIImpactFeedbackGenerator(style: .light),
        UIImpactFeedbackGenerator(style: .medium),
        UIImpactFeedbackGenerator(style: .heavy),
    ]

    static func play(_ level: Int) {
        guard level >= 1, level <= generators.count else { return }
        let generator = generators[level - 1]
        generator.impactOccurred()
        generator.prepare()
    }
}

//
//  KeyboardViewController.swift
//  Keyboard Pro for iPhone  (version 18)
//
//  - Number row always on top (a little shorter than the letter rows)
//  - Long-press a letter: slide along a row of its symbol and accents
//  - Hold or slide the space bar to move the text cursor
//  - Hold delete to remove whole words; swipe left on delete removes a word
//  - Emoji page with categories, recently used and search
//  - Action Keys: either side of the space bar (, and .) and at the right of
//    the suggestion bar (Paste)
//  - Return key shows Go / Search / Send … to match the app
//  - One-handed mode (keys pushed left or right)
//  - Your iPhone text replacements, smart punctuation, emoji suggestions
//  - Web and email fields: / or @ beside space, hold . for .com .net …
//  - Hold shift to turn on caps lock (or double-tap it)
//  - Suggestion bar: word completion, auto-correct, add words, paste copied code
//  - Settings (gear button): opens the Keyboard Pro app, where every setting
//    lives. The in-keyboard SettingsPanel is only a fallback if that fails.
//  - Glass theme: frosted Liquid Glass keys on iOS 26 (follows the iPhone's
//    Clear / Tinted setting), frosted blur keys on older iOS
//  - Key preview popup, shift / caps lock (double-tap), hold-to-delete,
//    double-space for ". ", auto-capitalise, ?123 and =\< symbol pages
//
//  Requires iOS 15 or later (every iPhone 12 and newer can run it).
//

import UIKit

// MARK: - Glass look

/// Builds the frosted glass behind each key in the Glass theme.
/// iOS 26: real Liquid Glass (UIGlassEffect). iOS automatically applies the
/// user's Settings > Display & Brightness > Liquid Glass choice (Clear / Tinted).
/// iOS 15–18: a thin blur material. Either way a light frost tint is laid on top
/// so letters stay easy to read over busy backgrounds.
enum KeyGlass {
    static let cornerRadius: CGFloat = 8.5

    /// The frost tint. Character keys are lighter than function keys, like the
    /// system keyboard. Raise the alpha values for more frost, lower for clearer glass.
    static func frost(function: Bool, dark: Bool) -> UIColor {
        switch (function, dark) {
        case (false, false): return UIColor(white: 1.0, alpha: 0.55)
        case (true, false):  return UIColor(red: 0.62, green: 0.65, blue: 0.70, alpha: 0.40)
        case (false, true):  return UIColor(white: 0.55, alpha: 0.30)
        case (true, true):   return UIColor(white: 0.18, alpha: 0.40)
        }
    }

    static func apply(to view: UIVisualEffectView, function: Bool, dark: Bool) {
        let tint = frost(function: function, dark: dark)
        #if compiler(>=6.2)     // built with Xcode 26 or later
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)   // .regular is the frosted style
            glass.tintColor = tint
            UIView.performWithoutAnimation { view.effect = glass }
            return
        }
        #endif
        view.effect = UIBlurEffect(style: dark ? .systemThinMaterialDark : .systemThinMaterialLight)
        view.contentView.backgroundColor = tint
    }
}

// MARK: - Key view

final class KeyButton: UIControl {
    enum Kind { case char, shift, delete, page, globe, space, ret, paste }

    let kind: Kind
    let base: String            // lowercase letter / symbol
    var output: String          // what gets typed on a normal tap
    let alternate: String?      // what gets typed on long-press
    private(set) var isFunctionKey: Bool

    private let titleLabel = UILabel()
    private let hintLabel = UILabel()
    private let iconView = UIImageView()

    static let normalColor = UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 0.42, alpha: 1) : .white }
    static let functionColor = UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.67, green: 0.69, blue: 0.73, alpha: 1) }

    /// Look of every key, set by the keyboard theme. Changing it restyles
    /// keys that already exist (emoji bar, current page) straight away.
    enum Style { case solid, glass }
    static var style: Style = .solid {
        didSet { if style != oldValue { NotificationCenter.default.post(name: styleChanged, object: nil) } }
    }
    static let styleChanged = Notification.Name("KeyButton.styleChanged")

    /// Whether letter keys show their long-press symbol in the corner.
    static var showHints = true

    /// Compact layout: keys sit close together, so their corners are only slightly rounded.
    static var compact = false

    /// Long-press choices that replace the letter's symbol and accents
    /// (the .com .net … endings on the full stop in web fields).
    var choices: [String] = []

    /// True for the key left of the space bar: holding it opens the saved emails.
    var holdsEmails = false

    private var emailBadge: UIImageView?

    /// A small, quiet envelope in the corner of the key: "hold for saved emails".
    /// Same spot and look as the symbol hints on the letter keys.
    func setEmailBadge(_ on: Bool) {
        guard on, Self.showHints else {
            emailBadge?.isHidden = true
            return
        }
        if emailBadge == nil {
            let badge = UIImageView(image: UIImage(
                systemName: "envelope.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .medium)))
            badge.tintColor = .tertiaryLabel
            badge.contentMode = .scaleAspectFit
            badge.isUserInteractionEnabled = false
            badge.translatesAutoresizingMaskIntoConstraints = false
            addSubview(badge)
            NSLayoutConstraint.activate([
                badge.topAnchor.constraint(equalTo: topAnchor, constant: 3),
                badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            ])
            emailBadge = badge
        }
        emailBadge?.isHidden = false
    }

    /// True for the ?123 key when more than one language is on: holding it
    /// changes the language.
    private(set) var holdsLanguages = false

    /// Shows the language being typed ("EN", "中") in the corner of the ?123 key.
    /// Always visible, even with the letter hints off: it says what is being typed.
    func setLanguageHint(_ text: String) {
        holdsLanguages = true
        hintLabel.text = text
        hintLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        hintLabel.isHidden = false
    }

    /// Blue key with white text (the return key for Go, Search, Send …).
    var isAccent = false { didSet { updateColor() } }

    override var isEnabled: Bool { didSet { alpha = isEnabled ? 1 : 0.45 } }

    private var glassView: UIVisualEffectView?
    private var glassLook: (function: Bool, dark: Bool)?

    /// Glass is skipped when Reduce Transparency is on (Accessibility setting).
    private var usesGlass: Bool {
        Self.style == .glass && !UIAccessibility.isReduceTransparencyEnabled
    }

    init(kind: Kind, title: String = "", output: String = "", alternate: String? = nil,
         icon: String? = nil, function: Bool = false) {
        self.kind = kind
        self.base = output
        self.output = output
        self.alternate = alternate
        self.isFunctionKey = function
        super.init(frame: .zero)

        layer.cornerRadius = Self.compact ? 4 : 6
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 0

        titleLabel.text = title
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.font = kind == .char ? .systemFont(ofSize: 22)
                                        : .systemFont(ofSize: 15, weight: .medium)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.5
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        iconView.tintColor = .label
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        setIcon(icon)

        hintLabel.text = alternate
        hintLabel.textColor = .secondaryLabel
        hintLabel.font = .systemFont(ofSize: 12, weight: .medium)
        hintLabel.isHidden = !Self.showHints
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hintLabel)

        // "_" is drawn at the very bottom of its line, so lift it clear of the letter.
        let hintTop: CGFloat = alternate == "_" ? -3 : 1
        NSLayoutConstraint.activate([
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            // The Paste icon is drawn 40% smaller than other key icons.
            iconView.heightAnchor.constraint(equalToConstant: kind == .paste ? 12 : 20),
            hintLabel.topAnchor.constraint(equalTo: topAnchor, constant: hintTop),
            hintLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(styleDidChange),
                                               name: Self.styleChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(styleDidChange),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        applyStyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    // VoiceOver: every key says what it is, including icon-only keys.
    override var isAccessibilityElement: Bool {
        get { true }
        set { }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { .keyboardKey }
        set { }
    }

    override var accessibilityLabel: String? {
        get {
            switch kind {
            case .char:   return output
            case .shift:  return "Shift"
            case .delete: return "Delete"
            case .globe:  return "Next keyboard"
            case .space:  return "Space"
            case .ret:    return (titleLabel.text?.isEmpty == false) ? titleLabel.text : "Return"
            case .paste:  return "Paste"
            case .page:
                switch base {
                case "symbols": return "Symbols"
                case "more":    return "More symbols"
                case "emoji":   return "Emoji"
                default:        return "Letters"
                }
            }
        }
        set { }
    }

    override var accessibilityHint: String? {
        get {
            if kind == .space { return "Hold and slide to move the cursor" }
            if holdsLanguages { return "Hold to change language. Now \(hintLabel.text ?? "")" }
            return alternate.map { "Hold for \($0) and accents" }
        }
        set { }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // An explicit shadow path lets iOS draw the shadow cheaply.
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            glassLook = nil
            updateColor()
        }
    }

    @objc private func styleDidChange() { applyStyle() }

    /// Switches between solid keys and frosted glass keys.
    private func applyStyle() {
        let glass = usesGlass
        let radius: CGFloat = glass ? KeyGlass.cornerRadius : (Self.compact ? 4 : 6)
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        layer.shadowOpacity = glass ? 0 : 0.25      // glass casts no hard shadow
        if glass, glassView == nil {
            let v = UIVisualEffectView(effect: nil)
            v.isUserInteractionEnabled = false
            v.frame = bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            v.layer.cornerRadius = radius
            v.layer.cornerCurve = .continuous
            v.clipsToBounds = true
            insertSubview(v, at: 0)                 // behind the labels
            glassView = v
        } else if !glass {
            glassView?.removeFromSuperview()
            glassView = nil
        }
        glassLook = nil
        setNeedsLayout()
        updateColor()
    }

    func setTitle(_ text: String) { titleLabel.text = text }

    func setIcon(_ name: String?) {
        iconView.image = name.flatMap { UIImage(systemName: $0) }
        iconView.isHidden = (name == nil)
    }

    func setFunction(_ value: Bool) {
        isFunctionKey = value
        updateColor()
    }

    override var isHighlighted: Bool { didSet { updateColor() } }

    private func updateColor() {
        // Character keys show a popup instead of changing colour.
        let pressed = isHighlighted && kind != .char
        if isAccent {
            glassView?.isHidden = true
            backgroundColor = pressed ? UIColor.systemBlue.withAlphaComponent(0.7) : .systemBlue
            titleLabel.textColor = .white
            iconView.tintColor = .white
            return
        }
        glassView?.isHidden = false
        titleLabel.textColor = .label
        iconView.tintColor = .label
        let functionLook = (isFunctionKey != pressed)
        if let glassView = glassView {
            backgroundColor = .clear
            let look = (function: functionLook, dark: traitCollection.userInterfaceStyle == .dark)
            if glassLook?.function != look.function || glassLook?.dark != look.dark {
                glassLook = look
                KeyGlass.apply(to: glassView, function: look.function, dark: look.dark)
            }
        } else {
            backgroundColor = functionLook ? Self.functionColor : Self.normalColor
        }
    }
}

// MARK: - Key popup

/// The balloon that grows out of a pressed key, like the iPhone keyboard's:
/// a large letter above, narrowing down into the key itself.
final class KeyPopup: UIView {
    private let label = UILabel()

    override class var layerClass: AnyClass { CAShapeLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false        // touches go to the keys underneath
        accessibilityElementsHidden = true      // VoiceOver already reads the key
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        label.textColor = .label
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.4
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    /// `key` is the pressed key's frame in the superview's coordinates.
    func show(_ text: String, key: CGRect, keyRadius: CGFloat, in bounds: CGRect) {
        let neck: CGFloat = 6                               // where the balloon narrows
        // The balloon can't leave the keyboard, so it is lower over the top row.
        let headHeight = max(min(48, key.minY - neck - 1), 20)
        let headWidth = min(key.width + 24, bounds.width - 4)
        let headX = min(max(2, key.midX - headWidth / 2), bounds.width - headWidth - 2)
        let head = CGRect(x: headX, y: key.minY - neck - headHeight,
                          width: headWidth, height: headHeight)
        frame = head.union(key)

        let h = head.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let k = key.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let path = Self.balloon(head: h, key: k, keyRadius: keyRadius).cgPath
        (layer as? CAShapeLayer)?.path = path
        (layer as? CAShapeLayer)?.fillColor =
            KeyButton.normalColor.resolvedColor(with: traitCollection).cgColor
        layer.shadowPath = path

        label.text = text
        label.font = .systemFont(ofSize: min(34, headHeight * 0.75))
        label.frame = h.insetBy(dx: 4, dy: 0)
        isHidden = false
    }

    private static func balloon(head h: CGRect, key k: CGRect, keyRadius kr: CGFloat) -> UIBezierPath {
        let r: CGFloat = 10
        let bend = h.maxY - 6               // the sides start curving in here …
        let join = k.minY + 6               // … and meet the key here
        let middle = (bend + join) / 2
        let path = UIBezierPath()
        path.move(to: CGPoint(x: h.minX + r, y: h.minY))
        path.addLine(to: CGPoint(x: h.maxX - r, y: h.minY))
        path.addArc(withCenter: CGPoint(x: h.maxX - r, y: h.minY + r), radius: r,
                    startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: h.maxX, y: bend))
        path.addCurve(to: CGPoint(x: k.maxX, y: join),
                      controlPoint1: CGPoint(x: h.maxX, y: middle),
                      controlPoint2: CGPoint(x: k.maxX, y: middle))
        path.addLine(to: CGPoint(x: k.maxX, y: k.maxY - kr))
        path.addArc(withCenter: CGPoint(x: k.maxX - kr, y: k.maxY - kr), radius: kr,
                    startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: k.minX + kr, y: k.maxY))
        path.addArc(withCenter: CGPoint(x: k.minX + kr, y: k.maxY - kr), radius: kr,
                    startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: k.minX, y: join))
        path.addCurve(to: CGPoint(x: h.minX, y: bend),
                      controlPoint1: CGPoint(x: k.minX, y: middle),
                      controlPoint2: CGPoint(x: h.minX, y: middle))
        path.addLine(to: CGPoint(x: h.minX, y: h.minY + r))
        path.addArc(withCenter: CGPoint(x: h.minX + r, y: h.minY + r), radius: r,
                    startAngle: .pi, endAngle: .pi * 1.5, clockwise: true)
        path.close()
        return path
    }
}

// MARK: - Long-press picker

/// The row of choices shown when a letter is held: its symbol first, then
/// accented letters. The finger slides along it; lifting types the choice.
final class LongPressPicker: UIView {
    private let stack = UIStackView()
    private var labels: [UILabel] = []
    private(set) var options: [String] = []
    private(set) var selected = 0
    /// Width of each choice: at least 34 pt, wider for ".com" and the like.
    private(set) var widths: [CGFloat] = []
    var totalWidth: CGFloat { widths.reduce(0, +) + 8 }
    var firstWidth: CGFloat { widths.first ?? 34 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = KeyButton.normalColor
        layer.cornerRadius = 10
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)
        stack.axis = .horizontal
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    var selectedText: String? { selected < options.count ? options[selected] : nil }

    func show(_ choices: [String]) {
        options = choices
        labels.forEach { $0.removeFromSuperview() }
        widths = []
        labels = choices.map { text -> UILabel in
            let l = UILabel()
            l.text = text
            l.font = .systemFont(ofSize: text.count > 1 ? 17 : 22)
            l.textAlignment = .center
            l.layer.cornerRadius = 7
            l.clipsToBounds = true
            let w = max(34, ceil(l.intrinsicContentSize.width) + 14)
            widths.append(w)
            stack.addArrangedSubview(l)
            l.widthAnchor.constraint(equalToConstant: w).isActive = true
            return l
        }
        select(0)
    }

    /// Picks the choice under a point given in this view's coordinates.
    func select(atX x: CGFloat) {
        guard !options.isEmpty else { return }
        var edge: CGFloat = 4
        for (i, w) in widths.enumerated() {
            if x < edge + w {
                select(i)
                return
            }
            edge += w
        }
        select(options.count - 1)
    }

    private func select(_ index: Int) {
        selected = index
        for (i, l) in labels.enumerated() {
            l.backgroundColor = i == index ? .systemBlue : .clear
            l.textColor = i == index ? .white : .label
        }
    }
}

// MARK: - Emoji cell

final class EmojiCell: UICollectionViewCell {
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 28)
        label.textAlignment = .center
        label.frame = contentView.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    static let comboFontSize: CGFloat = 20

    func show(_ text: String, isCombo: Bool) {
        label.text = text
        label.font = .systemFont(ofSize: isCombo ? Self.comboFontSize : 28)
        label.adjustsFontSizeToFitWidth = isCombo
        label.minimumScaleFactor = 0.5
        label.textColor = .label
        contentView.backgroundColor = .clear
    }

    /// The "+ New" cell at the start of My combos.
    func showAddButton(_ text: String) {
        label.text = text
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.textColor = tintColor
        contentView.backgroundColor = KeyButton.functionColor
        contentView.layer.cornerRadius = 8
    }
}

final class EmojiHeader: UICollectionReusableView {
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabel
        label.frame = bounds.insetBy(dx: 6, dy: 0)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }
}

// MARK: - Touch surface

/// Sends every touch to the nearest key, so taps that land in the small gaps
/// between keys (or just beside an edge key) still type something.
final class KeyboardSurface: UIView {
    var keys: [KeyButton] = []
    /// Views (suggestion bar, emoji list, settings) that handle their own touches.
    var passthroughs: [UIView] = []

    /// Height of the strip along the top edge that resizes the keyboard when
    /// dragged. 0 = resizing is off.
    var dragZone: CGFloat = 0
    var onDragBegan: (() -> Void)?
    /// Points the finger has moved up since the drag began (negative = down).
    var onDrag: ((CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?
    private var dragStart: CGFloat?

    /// Measured from the bottom edge, which stays put while the top edge moves.
    private func distanceFromBottom(_ touch: UITouch) -> CGFloat {
        bounds.height - touch.location(in: self).y
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard dragZone > 0, let t = touches.first, t.location(in: self).y < dragZone else {
            return super.touchesBegan(touches, with: event)
        }
        dragStart = distanceFromBottom(t)
        onDragBegan?()
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let start = dragStart, let t = touches.first else {
            return super.touchesMoved(touches, with: event)
        }
        onDrag?(distanceFromBottom(t) - start)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard dragStart != nil else { return super.touchesEnded(touches, with: event) }
        dragStart = nil
        onDragEnded?()
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard dragStart != nil else { return super.touchesCancelled(touches, with: event) }
        dragStart = nil
        onDragEnded?()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point), !isHidden, isUserInteractionEnabled else { return nil }
        if dragZone > 0, point.y < dragZone { return self }
        for p in passthroughs where !p.isHidden && p.convert(p.bounds, to: self).contains(point) {
            return super.hitTest(point, with: event)
        }
        var best: KeyButton?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for key in keys {
            let f = key.convert(key.bounds, to: self)
            let dx = max(f.minX - point.x, 0, point.x - f.maxX)
            let dy = max(f.minY - point.y, 0, point.y - f.maxY)
            let d = dx * dx + dy * dy
            if d < bestDistance {
                bestDistance = d
                best = key
            }
        }
        // Further than 20pt from any key (the empty strip on top): ignore.
        return bestDistance <= 400 ? best : self
    }
}

// MARK: - Keyboard

final class KeyboardViewController: UIInputViewController {

    private let settings = KBSettings.shared
    /// The language being typed. Change it with switchLanguage(to:).
    private var pack = LanguagePack.current(KBSettings.shared)
    private lazy var engine = SuggestionEngine(pack: pack)
    /// Converts Pinyin; nil for languages that type letters directly.
    private var pinyin: PinyinEngine?
    /// When this keyboard last changed the unfinished (underlined) text.
    private var lastCompositionEdit = Date.distantPast
    private let candidateBar = UIStackView()
    private let candidateLine = CandidateList(horizontal: true)
    private let candidateGrid = CandidateList(horizontal: false)
    private let candidateExpand = UIButton(type: .system)
    /// Views on the letter and symbol pages that handle their own touches.
    private var keyPageViews: [UIView] { [suggestionBar, candidateBar, searchBar, sidePanel] }
    private let feedback = SwitchFeedback.shared

    private let numberRow = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

    private let symbolRows = [
        ["@", "#", "$", "_", "&", "-", "+", "(", ")", "/"],
        ["*", "\"", "'", ":", ";", "!", "?", ",", "."],
        ["%", "=", "<", ">", "[", "]", "^"],
    ]
    private let moreRows = [
        ["~", "`", "|", "•", "√", "π", "÷", "×", "¶", "∆"],
        ["£", "¢", "€", "¥", "°", "{", "}", "\\", "©"],
        ["®", "™", "✓", "§", "…", "¿", "¡"],
    ]

    // Emoji shown on the emoji page: recently used, then EmojiData.swift.
    private var emojiGroups: [EmojiGroup] = []

    private enum Page { case letters, symbols, more, emoji, settings }
    private enum Shift { case off, on, locked }

    private var page = Page.letters
    private var shift = Shift.off
    private var manualShift = false           // user tapped shift; don't auto-change it
    private var lastShiftTap = Date.distantPast
    private var lastSpaceTap = Date.distantPast

    private let surface = KeyboardSurface()
    private let rowsStack = UIStackView()
    private var heightConstraint: NSLayoutConstraint?
    private var topConstraint: NSLayoutConstraint?
    private var isLandscape: Bool?
    private var topInset: CGFloat = 36
    /// Gap between the suggestion bar and the first key row. Same as the gap
    /// between key rows, so the space above and below the number row matches.
    private var barGap: CGFloat = 8
    /// Space above the suggestion and search bars, so the gear and paste icons
    /// don't touch the top edge of the keyboard.
    private var barPad: CGFloat = 7
    private var barTops: [NSLayoutConstraint] = []
    /// The suggestion and emoji-search bars' bottom edges, which sit `barGap` above the keys.
    private var barBottoms: [NSLayoutConstraint] = []

    private var allKeys: [KeyButton] = []
    private var letterKeys: [KeyButton] = []
    private weak var shiftKey: KeyButton?
    private var builtPage: Page?
    private var builtWithGlobe: Bool?

    private var emojiPanel: UIView?
    private var emojiList: UICollectionView?
    private var emojiBarKeys: [KeyButton] = []
    private var emojiBar: UIView?
    private var emojiTabs: UIView?
    private var emojiTabButtons: [UIButton] = []
    private var pickBanner: UIView?
    private let pickLabel = UILabel()
    /// Set while choosing an emoji for a space-bar key (0 = left, 1 = right).
    private var pickingKeySide: Int?
    /// Set while making a new combo: tapped emoji are added to it.
    private var comboDraft: String?
    /// Set while asking whether to delete one of the user's combos.
    private var comboToDelete: String?
    private let bannerUndo = UIButton(type: .system)
    private let bannerSave = UIButton(type: .system)
    private let bannerCancel = UIButton(type: .system)
    private var settingsStart = SettingsPanel.Start.main

    private var settingsPanel: SettingsPanel?
    private var emailPanel: EmailPanel?
    /// An address just typed from the list or the bar; already counted, so
    /// the space or return after it must not count it again.
    private var lastPickedEmail: String?
    private let suggestionBar = UIStackView()
    private var suggestionButtons: [UIButton] = []
    private var suggestions: [Suggestion] = []
    private var lastCorrection: (original: String, corrected: String)?
    private var rejectedCorrections = Set<String>()
    private var clipboardHasCode = false
    private var lastClipboardChange = -1

    private weak var pendingKey: KeyButton?   // key held down but not typed yet
    private var longPressFired = false
    private var languageHoldFired = false       // ?123 was held, so lifting must not open symbols
    private var longPressTimer: Timer?
    private var deleteTimer: Timer?
    private var shiftHoldTimer: Timer?
    private var shiftLockedByHold = false
    private let popup = KeyPopup()
    private let picker = LongPressPicker()

    // Space bar cursor control
    private var touchStartX: CGFloat = 0
    private var spaceHoldTimer: Timer?
    private var cursorMode = false
    private var cursorAnchorX: CGFloat = 0
    private let cursorTick = UISelectionFeedbackGenerator()

    // Swipe left on delete removes a word (once per press)
    private var deleteSwiped = false

    // Return key that matches the app (Go, Search, Send …)
    private weak var returnKey: KeyButton?

    // Text replacements from iPhone Settings, and contact names (known words).
    private var shortcuts: [String: String] = [:]
    private var lexiconNames: [String] = []
    /// 0 normal field, 1 web address / web search, 2 email: the keys differ.
    private var builtFieldKind = -1

    // After typing a symbol, the next space goes back to letters.
    private var typedSymbol = false

    // Third Action Key at the right of the suggestion bar.
    private let actionSlot = UIButton(type: .system)
    private var suggestionDividers: [UIView] = []
    /// Suggestion slot -> position in the suggestion list. The best
    /// suggestion goes in the middle, like Apple's keyboard.
    private let slotOrder = [1, 0, 2]

    // Emoji search: letters typed go into the query instead of the app.
    private var emojiQuery: String?
    private let searchBar = UIStackView()
    private let searchLabel = UILabel()
    private let searchResults = UIStackView()
    private let searchScroll = UIScrollView()

    // One-handed mode
    private var rowsLeading: NSLayoutConstraint?
    private var rowsTrailing: NSLayoutConstraint?
    private var rowsNarrow: NSLayoutConstraint?
    private let sidePanel = UIStackView()
    private var sideLeft: [NSLayoutConstraint] = []
    private var sideRight: [NSLayoutConstraint] = []
    private let sideMove = UIButton(type: .system)

    private var proxy: UITextDocumentProxy { textDocumentProxy }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        surface.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surface)

        rowsStack.axis = .vertical
        rowsStack.spacing = 8
        rowsStack.distribution = .fill          // number row is shorter, see buildKeyboard
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(rowsStack)

        let height = view.heightAnchor.constraint(equalToConstant: 292)
        height.priority = UILayoutPriority(999)
        let top = rowsStack.topAnchor.constraint(equalTo: surface.topAnchor, constant: topInset)
        heightConstraint = height
        topConstraint = top

        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            surface.topAnchor.constraint(equalTo: view.topAnchor),
            surface.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            rowsStack.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -4),
            top,
            height,
        ])
        let leading = rowsStack.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 3)
        let trailing = rowsStack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3)
        rowsNarrow = rowsStack.widthAnchor.constraint(equalTo: surface.widthAnchor, multiplier: 0.82)
        rowsLeading = leading
        rowsTrailing = trailing
        NSLayoutConstraint.activate([leading, trailing])
        setUpSidePanel()
        setUpHeightDrag()

        loadLanguage()
        setUpSuggestionBar()
        setUpCandidates()
        applyTheme()
        feedback.reload(settings)

        popup.isHidden = true
        view.addSubview(popup)
        picker.isHidden = true
        view.addSubview(picker)
        setUpSearchBar()
        loadLexicon()

        buildKeyboard()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        feedback.secureField = proxy.isSecureTextEntry ?? false
        feedback.warmUp()
        // Decimal / punctuation number fields open on the symbol page.
        let type = proxy.keyboardType ?? .default
        let numeric = (type == .decimalPad || type == .numbersAndPunctuation)
        page = numeric ? .symbols : .letters
        pickingKeySide = nil
        comboDraft = nil
        comboToDelete = nil
        let wasSearching = (emojiQuery != nil)
        emojiQuery = nil
        typedSymbol = false
        manualShift = false
        loadLexicon()                           // picks up new text replacements
        let changedInApp = applyChangesFromApp()
        let changedLanguage = reloadLanguage()      // turned on or off in the app
        settings.keyboardOpened = true              // ticks the app's setup steps
        settings.keyboardFullAccess = hasFullAccess
        if changedInApp || changedLanguage || wasSearching || builtPage != page || builtWithGlobe != needsInputModeSwitchKey
            || builtFieldKind != fieldKind {
            buildKeyboard()
        }
        updateAutoShift()
        refreshSuggestions()
        refreshReturnKey()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // iOS delays touches near the screen edges (q, a, p, 1 …) while it checks
        // for system swipes. Turning the delay off keeps edge keys responsive.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        guard view.bounds.width > 0 else { return }
        let landscape = view.bounds.width > 500
        if landscape != isLandscape { applyMetrics(landscape: landscape) }
        if builtWithGlobe != needsInputModeSwitchKey { buildKeyboard() }
        placeDraggedContent()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cancelTouches()
        dropComposition()
        engine.save()
    }

    override func textWillChange(_ textInput: UITextInput?) {
        super.textWillChange(textInput)
        feedback.secureField = proxy.isSecureTextEntry ?? false
    }

    override func textDidChange(_ textInput: UITextInput?) {
        // The cursor or text changed without a key press (a tap in the text, a
        // sent message): the unfinished Pinyin no longer belongs here.
        if composing, Date().timeIntervalSince(lastCompositionEdit) > 0.8 { dropComposition() }
        feedback.secureField = proxy.isSecureTextEntry ?? false
        // Moving to a web or email field changes the keys beside the space bar.
        if fieldKind != builtFieldKind, page == .letters || page == .symbols || page == .more {
            buildKeyboard()
        }
        updateAutoShift()
        refreshSuggestions()
        refreshReturnKey()
    }

    /// Height at 100 % size (set in applyMetrics) and the live drag state.
    private var heightBase: CGFloat = 292
    private var dragStartHeight: CGFloat = 0
    private var dragScale: Double?
    /// The height the keys should fill, once a drag has begun. nil = the whole keyboard.
    private var dragTarget: CGFloat?
    /// Empty space above the bar while dragging (see placeDraggedContent).
    private var contentOffset: CGFloat = 0
    /// The small grey pill on the top edge that shows it can be dragged.
    private let dragHandle = UIView()
    private var dragHandleCenter: NSLayoutConstraint?

    /// Max only, and only while the keys are showing.
    private func refreshDragHandle(showsKeys: Bool) {
        let on = settings.maxUnlocked && showsKeys
        surface.dragZone = on ? barPad + 3 : 0
        dragHandle.isHidden = !on
        dragHandleCenter?.constant = contentOffset + barPad / 2
    }

    /// Changing the keyboard's real height is slow: iOS and the app behind it
    /// both have to lay out again. So a drag makes the keyboard its tallest once,
    /// moves only the bar and keys inside it, and sets the real height on release.
    /// Also runs when iOS applies a new height, so the keys stay put meanwhile.
    private func placeDraggedContent() {
        let offset = dragTarget.map { max(0, view.bounds.height - $0) } ?? 0
        guard offset != contentOffset else { return }
        contentOffset = offset
        barTops.forEach { $0.constant = offset + barPad }
        topConstraint?.constant = offset + topInset
        dragHandleCenter?.constant = offset + barPad / 2
    }

    private func keyboardHeight(scale: CGFloat) -> CGFloat {
        let scaled = topInset + (heightBase - topInset) * scale
        return isLandscape == true ? min(scaled, 260 + barGap + barPad) : scaled
    }

    /// Drag the top edge: up = taller, down = shorter, within the 85–125 % range.
    private func setUpHeightDrag() {
        dragHandle.backgroundColor = .tertiaryLabel
        dragHandle.layer.cornerRadius = 1.5
        dragHandle.isUserInteractionEnabled = false
        dragHandle.isHidden = true
        dragHandle.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(dragHandle)
        let center = dragHandle.centerYAnchor.constraint(equalTo: surface.topAnchor, constant: barPad / 2)
        dragHandleCenter = center
        NSLayoutConstraint.activate([
            dragHandle.centerXAnchor.constraint(equalTo: surface.centerXAnchor),
            dragHandle.widthAnchor.constraint(equalToConstant: 36),
            dragHandle.heightAnchor.constraint(equalToConstant: 3),
            center,
        ])

        surface.onDragBegan = { [weak self] in
            guard let self = self else { return }
            self.dragHandle.backgroundColor = .label
            self.dragStartHeight = self.heightConstraint?.constant ?? 0
            self.dragScale = nil
        }
        surface.onDrag = { [weak self] up in
            guard let self = self, self.heightBase > self.topInset,
                  self.dragScale != nil || abs(up) > 3 else { return }    // a tap isn't a drag
            let raw = (self.dragStartHeight + up - self.topInset) / (self.heightBase - self.topInset)
            var scale = min(max(Double(raw), 0.85), 1.25)
            // Clicks into place at the normal size, with a light tap.
            if abs(scale - 1) < 0.012 { scale = 1 }
            let before = self.dragScale ?? self.settings.effectiveHeightScaleValue
            if scale == 1, before != 1 { Haptics.play(1) }
            self.dragScale = scale
            self.dragTarget = self.keyboardHeight(scale: CGFloat(scale))
            let tallest = self.keyboardHeight(scale: 1.25)
            if self.heightConstraint?.constant != tallest { self.heightConstraint?.constant = tallest }
            self.placeDraggedContent()
        }
        surface.onDragEnded = { [weak self] in
            guard let self = self else { return }
            self.dragHandle.backgroundColor = .tertiaryLabel
            guard let scale = self.dragScale else { return }
            self.settings.heightScale = scale       // the app's slider shows the same value
            self.dragScale = nil
            self.heightConstraint?.constant = self.keyboardHeight(scale: CGFloat(scale))
        }
    }

    private func applyMetrics(landscape: Bool) {
        isLandscape = landscape
        let rowGapV: CGFloat = settings.compactKeys ? 3 : (landscape ? 5 : 8)   // compact stays smaller
        // The bar is 28 pt (24 landscape); below it the same gap as between rows.
        barGap = rowGapV
        barPad = landscape ? 4 : 7
        topInset = (landscape ? 24 : 28) + barGap + barPad
        dragTarget = nil
        contentOffset = 0
        barBottoms.forEach { $0.constant = -barGap }
        barTops.forEach { $0.constant = barPad }
        // Max: the key area can be made shorter or taller.
        // Without the number row the keyboard is one (short) row lower.
        // The base heights grow with the bar gap, so the keys keep their size.
        let numbers = settings.showNumberRow
        let base: CGFloat = (landscape ? (numbers ? 226 : 190) : (numbers ? 290 : 244)) + barGap + barPad
        heightBase = base
        heightConstraint?.constant = keyboardHeight(scale: settings.effectiveHeightScale)
        topConstraint?.constant = topInset
        rowsStack.spacing = rowGapV
        emojiList?.collectionViewLayout.invalidateLayout()
        applyOneHanded(showsKeys: page != .emoji && page != .settings)
    }

    // MARK: Building the layout

    private func buildKeyboard() {
        cancelTouches()
        hideEmailPanel(refresh: false)
        expandCandidates(false)
        builtPage = page
        builtWithGlobe = needsInputModeSwitchKey

        let showsKeys = (page != .emoji && page != .settings)
        let searching = (emojiQuery != nil)
        rowsStack.isHidden = !showsKeys
        suggestionBar.isHidden = !showsKeys || searching || composing
        searchBar.isHidden = !showsKeys || !searching
        emojiPanel?.isHidden = (page != .emoji)
        settingsPanel?.isHidden = (page != .settings)
        KeyButton.showHints = settings.showHints
        KeyButton.compact = settings.compactKeys
        let hGap = rowGap                                    // space between keys in a row
        applyOneHanded(showsKeys: showsKeys)

        if page == .emoji {
            emojiGroups = currentEmojiGroups()
            let panel = emojiPanel ?? makeEmojiPanel()
            emojiList?.reloadData()
            panel.isHidden = false
            let picking = refreshEmojiBanner()
            surface.keys = picking ? [] : emojiBarKeys
            surface.passthroughs = [emojiList as UIView?, emojiTabs, pickBanner].compactMap { $0 }
            return
        }
        if page == .settings {
            let panel = settingsPanel ?? makeSettingsPanel()
            panel.isHidden = false
            panel.reload(hasFullAccess: hasFullAccess, start: settingsStart)
            settingsStart = .main
            surface.keys = []
            surface.passthroughs = [panel]
            return
        }
        surface.passthroughs = keyPageViews
        refreshActionSlot()

        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        allKeys.removeAll()
        letterKeys.removeAll()

        var widths: [NSLayoutConstraint] = []
        func width(_ v: UIView, _ m: CGFloat) {
            widths.append(v.widthAnchor.constraint(equalTo: rowsStack.widthAnchor,
                                                   multiplier: m, constant: -hGap * (1 - m)))
        }

        let rows: [[String]]
        switch page {
        case .symbols: rows = symbolRows
        case .more:    rows = moreRows
        default:       rows = pack.rows
        }
        // 10 keys fill the width; languages with more letters get narrower keys.
        let unit = 1 / CGFloat(max(10, rows[0].count, rows[1].count))

        // Bottom row gets tighter when iOS asks for a globe key (Home button iPhones).
        let globe = needsInputModeSwitchKey
        let small: CGFloat = globe ? 0.09 : 0.1

        // Action Keys beside the space bar. Typed as-is, never shifted.
        func shortcutKey(_ text: String, choices: [String] = []) -> KeyButton {
            let key: KeyButton
            if text == KBSettings.pasteAction {
                key = KeyButton(kind: .paste, icon: "doc.on.clipboard", function: true)
            } else {
                key = KeyButton(kind: .char, title: shown(text), output: text,
                                alternate: choices.first, function: true)
                key.choices = choices
            }
            register(key)
            width(key, small)
            return key
        }

        // Web and email fields: / or @ on the left, and a full stop on the
        // right that offers .com .net … when held. Like Apple's keyboard.
        let kind = fieldKind
        builtFieldKind = kind
        var leftText = settings.leftKey
        var rightText = settings.rightKey
        var leftShown = settings.leftKeyShown
        var rightShown = settings.rightKeyShown
        var rightChoices: [String] = []
        if kind != 0 {
            leftText = kind == 1 ? "/" : "@"
            rightText = "."
            leftShown = true
            rightShown = true
            rightChoices = KBSettings.webDomains
        }

        // Number row (unless turned off; the ?123 pages always have it), then
        // rows 1 and 2. The A–L row has 9 keys, so it sits half a key in from
        // the edges like a normal keyboard.
        let showNumbers = settings.showNumberRow || page != .letters
        for chars in showNumbers ? [numberRow, rows[0], rows[1]] : [rows[0], rows[1]] {
            let keys = chars.map { makeCharKey($0) }
            keys.forEach { width($0, chars == numberRow ? 0.1 : unit) }
            addRow(keys, fill: false)
        }

        // Row 3: shift / page key, letters, delete
        let left: KeyButton
        switch page {
        case .symbols:
            left = KeyButton(kind: .page, title: "=\\<", output: "more", function: true)
        case .more:
            left = KeyButton(kind: .page, title: "?123", output: "symbols", function: true)
        default:
            left = KeyButton(kind: .shift, icon: "shift", function: true)
            shiftKey = left
        }
        let del = KeyButton(kind: .delete, icon: "delete.left", function: true)
        let middle = rows[2].map { makeCharKey($0) }
        middle.forEach { width($0, unit) }
        let side = (0.96 - unit * CGFloat(middle.count)) / 2    // 0.13 with seven letters
        // Like Apple's keyboard: shift and delete are about 1.3 letter keys wide and
        // sit at the edges, with a slightly wider gap before the letters. The two
        // gaps make the row exactly as wide as the rows above.
        width(left, side)
        width(del, side)
        func gap() -> UIView {
            let spacer = UIView()
            spacer.isUserInteractionEnabled = false
            widths.append(spacer.widthAnchor.constraint(equalTo: rowsStack.widthAnchor,
                                                        multiplier: 0.02, constant: -0.48 * hGap))
            return spacer
        }
        register(left)
        register(del)
        var thirdRow: [UIView] = [left, gap()]
        thirdRow.append(contentsOf: middle.map { $0 as UIView })
        thirdRow.append(gap())
        thirdRow.append(del)
        addRow(thirdRow, fill: false)

        // Bottom row: ?123 / ABC, emoji, (globe), left key, space, right key, return
        var bottom: [KeyButton] = []
        let mode = KeyButton(kind: .page,
                             title: page == .letters ? "?123" : "ABC",
                             output: page == .letters ? "symbols" : "letters",
                             function: true)
        let languages = LanguagePack.enabled(settings)
        if page == .letters, languages.count > 1 { mode.setLanguageHint(pack.shortName) }
        register(mode)
        width(mode, globe ? 0.13 : 0.15)
        bottom.append(mode)

        let emoji = KeyButton(kind: .page, output: "emoji", icon: "face.smiling", function: true)
        register(emoji)
        width(emoji, globe ? 0.1 : 0.12)
        bottom.append(emoji)

        if globe {
            let globeKey = makeGlobeKey()
            width(globeKey, 0.1)
            allKeys.append(globeKey)
            bottom.append(globeKey)
        }

        if leftShown {
            let leftKey = shortcutKey(leftText)
            leftKey.holdsEmails = true
            leftKey.setEmailBadge(settings.emailMemoryOn)
            bottom.append(leftKey)
        }

        let space = KeyButton(kind: .space, title: languages.count > 1 ? pack.name : "space")
        register(space)
        bottom.append(space)

        if rightShown { bottom.append(shortcutKey(rightText, choices: rightChoices)) }

        let ret = KeyButton(kind: .ret, icon: "return", function: true)
        register(ret)
        width(ret, globe ? 0.16 : 0.18)
        bottom.append(ret)
        returnKey = ret
        addRow(bottom, fill: true)

        // The number row is 80% as tall as the letter rows.
        let rowViews = rowsStack.arrangedSubviews
        if !showNumbers, let first = rowViews.first {
            for other in rowViews.dropFirst() {
                widths.append(other.heightAnchor.constraint(equalTo: first.heightAnchor))
            }
        } else if rowViews.count > 2 {
            let letterRow = rowViews[1]
            widths.append(rowViews[0].heightAnchor.constraint(equalTo: letterRow.heightAnchor,
                                                              multiplier: 0.8))
            for other in rowViews[2...] {
                widths.append(other.heightAnchor.constraint(equalTo: letterRow.heightAnchor))
            }
        }

        NSLayoutConstraint.activate(widths)
        surface.keys = allKeys
        refreshCase()
        refreshReturnKey()
    }

    /// Space between keys in a row: 6 pt normally, a tight 2 pt in compact mode.
    private var rowGap: CGFloat { settings.compactKeys ? 2 : 6 }

    private func makeCharKey(_ s: String) -> KeyButton {
        let isLetter = (page == .letters) && (s.first?.isLetter == true)
        // Without the number row, the top letters give their number first.
        let digit = isLetter ? topRowDigit(s) : nil
        let key = KeyButton(kind: .char, title: shown(s), output: s,
                            alternate: digit ?? (isLetter ? settings.effectiveSymbols[s].map(shown) : nil))
        register(key)
        if isLetter { letterKeys.append(key) }
        return key
    }

    private func makeGlobeKey() -> KeyButton {
        let globe = KeyButton(kind: .globe, icon: "globe", function: true)
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)),
                        for: .allTouchEvents)
        return globe
    }

    private func addRow(_ keys: [UIView], fill: Bool) {
        let row = UIView()
        let stack = UIStackView(arrangedSubviews: keys)
        stack.axis = .horizontal
        stack.spacing = rowGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(stack)

        var c = [stack.topAnchor.constraint(equalTo: row.topAnchor),
                 stack.bottomAnchor.constraint(equalTo: row.bottomAnchor)]
        if fill {
            c += [stack.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                  stack.trailingAnchor.constraint(equalTo: row.trailingAnchor)]
        } else {
            c += [stack.centerXAnchor.constraint(equalTo: row.centerXAnchor)]
        }
        NSLayoutConstraint.activate(c)
        rowsStack.addArrangedSubview(row)
    }

    private func register(_ key: KeyButton) {
        allKeys.append(key)
        wire(key)
    }

    private func wire(_ key: KeyButton) {
        key.addTarget(self, action: #selector(touchStarted(_:event:)), for: .touchDown)
        key.addTarget(self, action: #selector(touchMoved(_:event:)),
                      for: [.touchDragInside, .touchDragOutside])
        key.addTarget(self, action: #selector(touchDown(_:)), for: .touchDown)
        key.addTarget(self, action: #selector(touchUp(_:)), for: [.touchUpInside, .touchUpOutside])
        key.addTarget(self, action: #selector(touchCancelled(_:)), for: .touchCancel)
    }

    // MARK: Emoji page (built once, the first time it is opened)

    private func makeEmojiPanel() -> UIView {
        let panel = UIView()
        panel.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(panel)

        // Shown only while choosing an emoji for a space-bar key.
        pickLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        pickLabel.textColor = .label
        pickLabel.adjustsFontSizeToFitWidth = true
        pickLabel.minimumScaleFactor = 0.7
        // Also used while making a combo (Undo / Save) and to confirm a delete.
        bannerUndo.setImage(UIImage(systemName: "delete.left"), for: .normal)
        bannerUndo.accessibilityLabel = "Remove last"
        bannerUndo.addAction(UIAction { [weak self] _ in self?.undoComboDraft() }, for: .touchUpInside)
        bannerSave.addAction(UIAction { [weak self] _ in self?.confirmBanner() }, for: .touchUpInside)
        bannerCancel.setTitle("Cancel", for: .normal)
        bannerCancel.addAction(UIAction { [weak self] _ in self?.cancelBanner() }, for: .touchUpInside)
        for b in [bannerUndo, bannerSave, bannerCancel] {
            b.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
            b.setContentHuggingPriority(.required, for: .horizontal)
            b.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        pickLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let banner = UIStackView(arrangedSubviews: [pickLabel, bannerUndo, bannerSave, bannerCancel])
        banner.axis = .horizontal
        banner.spacing = 8
        banner.isLayoutMarginsRelativeArrangement = true
        banner.layoutMargins = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        banner.isHidden = true

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 2
        let list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        list.backgroundColor = .clear
        list.dataSource = self
        list.delegate = self
        list.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        list.register(EmojiHeader.self,
                      forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                      withReuseIdentifier: "header")
        // Hold one of your own combos to delete it.
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(emojiHeld(_:)))
        hold.minimumPressDuration = 0.5
        list.addGestureRecognizer(hold)

        // Category tabs: search, then tap a tab to jump to a group.
        let tabs = UIStackView()
        tabs.axis = .horizontal
        tabs.distribution = .fillEqually
        let search = UIButton(type: .system)
        search.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
        search.tintColor = .secondaryLabel
        search.accessibilityLabel = "Search emoji"
        search.addAction(UIAction { [weak self] _ in self?.startEmojiSearch() }, for: .touchUpInside)
        tabs.addArrangedSubview(search)
        emojiTabButtons = emojiGroups.enumerated().map { (index, group) -> UIButton in
            let tab = UIButton(type: .system)
            tab.setTitle(group.tab, for: .normal)
            tab.accessibilityLabel = group.title
            tab.titleLabel?.font = .systemFont(ofSize: 18)
            tab.layer.cornerRadius = 6
            tab.addAction(UIAction { [weak self] _ in self?.jumpToEmojiGroup(index) },
                          for: .touchUpInside)
            tabs.addArrangedSubview(tab)
            return tab
        }

        let abc = KeyButton(kind: .page, title: "ABC", output: "letters", function: true)
        let space = KeyButton(kind: .space, title: "space")
        let del = KeyButton(kind: .delete, icon: "delete.left", function: true)
        let ret = KeyButton(kind: .ret, icon: "return", function: true)
        emojiBarKeys = [abc, space, del, ret]
        emojiBarKeys.forEach { wire($0) }

        let bar = UIStackView(arrangedSubviews: emojiBarKeys)
        bar.axis = .horizontal
        bar.spacing = 6

        let column = UIStackView(arrangedSubviews: [banner, list, tabs, bar])
        column.axis = .vertical
        column.spacing = 4
        column.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(column)

        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 3),
            panel.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3),
            panel.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6),
            panel.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -4),

            column.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            column.topAnchor.constraint(equalTo: panel.topAnchor),
            column.bottomAnchor.constraint(equalTo: panel.bottomAnchor),

            softHeight(banner, 30),
            softHeight(tabs, 30),
            softHeight(bar, 42),

            abc.widthAnchor.constraint(equalTo: panel.widthAnchor, multiplier: 0.15),
            del.widthAnchor.constraint(equalTo: panel.widthAnchor, multiplier: 0.15),
            ret.widthAnchor.constraint(equalTo: panel.widthAnchor, multiplier: 0.2),
        ])

        emojiPanel = panel
        emojiList = list
        emojiBar = bar
        emojiTabs = tabs
        pickBanner = banner
        highlightEmojiTab(0)
        return panel
    }

    private func softHeight(_ view: UIView, _ value: CGFloat) -> NSLayoutConstraint {
        let c = view.heightAnchor.constraint(equalToConstant: value)
        c.priority = UILayoutPriority(999)
        return c
    }

    private func jumpToEmojiGroup(_ section: Int) {
        guard let list = emojiList, section < emojiGroups.count,
              !emojiGroups[section].items.isEmpty else { return }
        list.layoutIfNeeded()
        let first = IndexPath(item: 0, section: section)
        if let header = list.layoutAttributesForSupplementaryElement(
            ofKind: UICollectionView.elementKindSectionHeader, at: first) {
            let maxY = max(0, list.contentSize.height - list.bounds.height)
            list.setContentOffset(CGPoint(x: 0, y: min(header.frame.minY, maxY)), animated: false)
        } else {
            list.scrollToItem(at: first, at: .top, animated: false)
        }
        highlightEmojiTab(section)
    }

    private func highlightEmojiTab(_ section: Int) {
        for (index, tab) in emojiTabButtons.enumerated() {
            tab.backgroundColor = index == section ? KeyButton.functionColor : .clear
        }
    }

    /// Picking an emoji for a space-bar key: called with the emoji, or nil to cancel.
    private func finishPicking(_ value: String?) {
        guard let side = pickingKeySide else { return }
        if let value = value {
            settings.setShortcutKey(side, value)
        }
        pickingKeySide = nil
        settingsStart = .spaceKeys
        page = .settings
        buildKeyboard()
    }

    // MARK: My combos

    /// Shows the banner above the emoji list when picking, making a combo or
    /// deleting one. Returns true when it is shown (the bottom keys hide then).
    @discardableResult
    private func refreshEmojiBanner() -> Bool {
        let shown = pickingKeySide != nil || comboDraft != nil || comboToDelete != nil
        pickBanner?.isHidden = !shown
        emojiBar?.isHidden = shown
        bannerUndo.isHidden = (comboDraft == nil)
        bannerSave.isHidden = (comboDraft == nil && comboToDelete == nil)
        bannerSave.setTitleColor(comboToDelete != nil ? .systemRed : nil, for: .normal)
        if let side = pickingKeySide {
            pickLabel.text = "Emoji for: \(KBSettings.shortcutNames[side])"
        } else if let draft = comboDraft {
            pickLabel.text = draft.isEmpty ? "Tap emoji to build a combo" : draft
            bannerSave.setTitle("Save", for: .normal)
            bannerSave.isEnabled = !draft.trimmingCharacters(in: .whitespaces).isEmpty
            bannerUndo.isEnabled = !draft.isEmpty
        } else if let combo = comboToDelete {
            pickLabel.text = "Delete \(combo)?"
            bannerSave.setTitle("Delete", for: .normal)
            bannerSave.isEnabled = true
        }
        return shown
    }

    /// "+ New" was tapped. Text selected in the app (for example a text face
    /// typed with the letter keys) starts the combo; tapped emoji are added.
    private func startCombo() {
        comboToDelete = nil
        comboDraft = proxy.selectedText ?? ""
        buildKeyboard()
    }

    private func undoComboDraft() {
        guard comboDraft?.isEmpty == false else { return }
        comboDraft?.removeLast()
        refreshEmojiBanner()
    }

    /// Save (new combo) or Delete (a combo that was held).
    private func confirmBanner() {
        if let draft = comboDraft {
            settings.addCombo(draft)
            comboDraft = nil
        } else if let combo = comboToDelete {
            settings.removeCombo(combo)
            comboToDelete = nil
        }
        buildKeyboard()
    }

    private func cancelBanner() {
        if pickingKeySide != nil {
            finishPicking(nil)
            return
        }
        comboDraft = nil
        comboToDelete = nil
        buildKeyboard()
    }

    /// Holding one of your own combos offers to delete it.
    @objc private func emojiHeld(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, pickingKeySide == nil, comboDraft == nil,
              let list = emojiList,
              let path = list.indexPathForItem(at: gesture.location(in: list)),
              emojiGroups[path.section].kind == .mine, path.item > 0 else { return }
        feedback.keyDown()
        comboToDelete = emojiGroups[path.section].items[path.item]
        buildKeyboard()
    }

    // MARK: Touch handling
    //
    // Letters and space are typed when the finger lifts OR when the next key
    // goes down, whichever comes first. That keeps letters in the right order
    // when typing fast with two thumbs.

    /// Remembers where a finger first touched a key (for slides).
    @objc private func touchStarted(_ key: KeyButton, event: UIEvent) {
        if let touch = event.touches(for: key)?.first {
            touchStartX = touch.location(in: view).x
        }
    }

    /// A finger slides on a key: long-press picker, space cursor, delete swipe.
    @objc private func touchMoved(_ key: KeyButton, event: UIEvent) {
        guard let touch = event.touches(for: key)?.first else { return }
        let x = touch.location(in: view).x

        switch key.kind {
        case .char where key === pendingKey && longPressFired && !picker.isHidden,
             .page where key === pendingKey && longPressFired && !picker.isHidden:
            picker.select(atX: x - picker.frame.minX)
        case .space where emojiQuery == nil:
            if !cursorMode, abs(x - touchStartX) > 14 { enterCursorMode(at: x) }
            if cursorMode { moveCursor(to: x) }
        case .delete where emojiQuery == nil:
            if !deleteSwiped, x - touchStartX < -30 {
                deleteSwiped = true
                stopDeleting()
                deleteWord()
            }
        default:
            break
        }
    }

    // MARK: Space bar cursor control

    private func enterCursorMode(at x: CGFloat) {
        guard !cursorMode else { return }
        commitLetters()
        cursorMode = true
        cursorAnchorX = x
        pendingKey = nil                        // the space is not typed
        spaceHoldTimer?.invalidate()
        spaceHoldTimer = nil
        rowsStack.alpha = 0.55
        cursorTick.prepare()
        Haptics.play(settings.longHaptic)
    }

    /// Every 9 pt of sliding moves the cursor one character.
    private func moveCursor(to x: CGFloat) {
        let step: CGFloat = 9
        let steps = Int((x - cursorAnchorX) / step)
        guard steps != 0 else { return }
        proxy.adjustTextPosition(byCharacterOffset: steps)
        cursorAnchorX += CGFloat(steps) * step
        cursorTick.selectionChanged()
    }

    private func exitCursorMode() {
        spaceHoldTimer?.invalidate()
        spaceHoldTimer = nil
        guard cursorMode else { return }
        cursorMode = false
        rowsStack.alpha = 1
        lastCorrection = nil
        updateAutoShift()
        refreshSuggestions()
    }

    // MARK: Delete

    private func deleteOne() {
        guard composing, let pinyin = pinyin else {
            proxy.deleteBackward()
            return
        }
        pinyin.deleteLast()
        if pinyin.letters.isEmpty {
            finishComposition(with: pinyin.marked)      // any words already picked stay
        } else {
            updateComposition()
        }
    }

    /// Deletes back to the start of the previous word (and the spaces after it).
    private func deleteWord() {
        if composing {
            finishComposition(with: "")
            return
        }
        let before = proxy.documentContextBeforeInput ?? ""
        var chars = Array(before)
        var count = 0
        while let c = chars.last, c.isWhitespace { chars.removeLast(); count += 1 }
        while let c = chars.last, !c.isWhitespace { chars.removeLast(); count += 1 }
        for _ in 0..<max(count, 1) { proxy.deleteBackward() }
    }

    @objc private func touchDown(_ key: KeyButton) {
        commitPending()
        if key.kind != .shift {
            // Another key while shift is held: it's shift+letter, not a hold for caps lock.
            shiftHoldTimer?.invalidate()
            shiftHoldTimer = nil
        }
        switch key.kind {
        case .space:  feedback.keyDown(.space)
        case .ret:    feedback.keyDown(.enter)
        case .delete: feedback.keyDown(.delete)
        default:      feedback.keyDown()
        }

        switch key.kind {
        case .char, .space:
            pendingKey = key
            longPressFired = false
            if key.kind == .char { showPopup(shown(key.output), over: key) }
            let choices = longPressChoices(for: key)
            if key.holdsEmails, key.kind == .char, settings.emailMemoryOn {
                // Holding the key left of space opens the saved emails (nothing is typed).
                let timer = Timer(timeInterval: settings.longPressMs / 1000, repeats: false) { [weak self, weak key] _ in
                    guard let self = self, let key = key, key === self.pendingKey else { return }
                    Haptics.play(self.settings.longHaptic)
                    self.showEmailPanel()
                }
                RunLoop.main.add(timer, forMode: .common)
                longPressTimer = timer
            } else if !choices.isEmpty {
                let delay = settings.longPressMs / 1000
                let timer = Timer(timeInterval: delay, repeats: false) { [weak self, weak key] _ in
                    guard let self = self, let key = key, key === self.pendingKey else { return }
                    self.longPressFired = true
                    Haptics.play(self.settings.longHaptic)
                    self.showPicker(choices, over: key)
                }
                RunLoop.main.add(timer, forMode: .common)
                longPressTimer = timer
            }
            if key.kind == .space, emojiQuery == nil {
                // Holding the space bar still also starts cursor control.
                spaceHoldTimer?.invalidate()
                let timer = Timer(timeInterval: 0.45, repeats: false) { [weak self] _ in
                    guard let self = self, key === self.pendingKey else { return }
                    self.enterCursorMode(at: self.touchStartX)
                }
                RunLoop.main.add(timer, forMode: .common)
                spaceHoldTimer = timer
            }
        case .page where key.holdsLanguages:
            // Tap = symbols; hold = change language (the next one is picked first).
            pendingKey = key
            longPressFired = false
            languageHoldFired = false
            let names = nextLanguages.map(pickerName)
            let timer = Timer(timeInterval: settings.longPressMs / 1000, repeats: false) { [weak self, weak key] _ in
                guard let self = self, let key = key, key === self.pendingKey else { return }
                self.longPressFired = true
                self.languageHoldFired = true
                Haptics.play(self.settings.longHaptic)
                self.showPicker(names, over: key)
            }
            RunLoop.main.add(timer, forMode: .common)
            longPressTimer = timer
        case .shift:
            // Holding shift for the long-press time turns on caps lock.
            shiftHoldTimer?.invalidate()
            shiftLockedByHold = false
            let timer = Timer(timeInterval: settings.longPressMs / 1000, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                self.shiftHoldTimer = nil
                self.shiftLockedByHold = true
                self.shift = .locked
                self.manualShift = true
                self.refreshCase()
                Haptics.play(self.settings.longHaptic)
            }
            RunLoop.main.add(timer, forMode: .common)
            shiftHoldTimer = timer
        case .delete:
            deleteSwiped = false
            if emojiQuery != nil {              // searching emoji: edit the query
                if emojiQuery?.isEmpty == false { emojiQuery?.removeLast() }
                updateSearchResults()
                return
            }
            if !composing, undoCorrection() { return }  // delete right after auto-correct = undo it
            deleteOne()
            deleteTimer?.invalidate()
            // Letters at first; after about a second, whole words.
            var ticks = 0
            let timer = Timer(fire: Date().addingTimeInterval(0.4), interval: 0.07,
                              repeats: true) { [weak self] _ in
                guard let self = self else { return }
                ticks += 1
                if ticks < 12 {
                    self.deleteOne()
                } else if ticks % 3 == 0 {
                    self.deleteWord()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            deleteTimer = timer
        default:
            break
        }
    }

    @objc private func touchUp(_ key: KeyButton) {
        // The key-up sound of the chosen Tac Tile pack (same key types as the key-down sound).
        switch key.kind {
        case .space:  feedback.keyUp(.space)
        case .ret:    feedback.keyUp(.enter)
        case .delete: feedback.keyUp(.delete)
        default:      feedback.keyUp()
        }
        switch key.kind {
        case .char, .space:
            if key === pendingKey { commitPending() }   // otherwise already typed
            if key.kind == .space { exitCursorMode() }
        case .delete:
            stopDeleting()
            updateAutoShift()
            refreshSuggestions()
        case .ret:
            if emojiQuery != nil {              // return closes emoji search
                endEmojiSearch()
                return
            }
            if composing {                      // return types the letters as they are
                commitLetters()
                return
            }
            rememberEmail()
            proxy.insertText("\n")
            lastCorrection = nil
            manualShift = false
            updateAutoShift()
            refreshSuggestions()
        case .shift:
            shiftHoldTimer?.invalidate()
            shiftHoldTimer = nil
            if shiftLockedByHold {
                shiftLockedByHold = false      // already locked by holding: leave it on
            } else {
                tapShift()
            }
        case .page where key.holdsLanguages:
            let picked = key === pendingKey && longPressFired
                ? nextLanguages.first { pickerName($0) == picker.selectedText } : nil
            // Lifting an older touch must not end a hold on another key.
            if key === pendingKey { commitPending() }
            if let language = picked {
                switchLanguage(to: language)
            } else if !languageHoldFired {
                switchPage(key.output)
            }
            languageHoldFired = false
        case .page:
            switchPage(key.output)
        case .paste:
            pasteClipboard()
        case .globe:
            break
        }
    }

    /// The Paste shortcut key: types whatever text was copied.
    private func pasteClipboard() {
        guard hasFullAccess else {
            flashMessage("Turn on Full Access to paste")
            return
        }
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            flashMessage("Nothing copied")
            return
        }
        commitBest()
        proxy.insertText(text)
        lastCorrection = nil
        manualShift = false
        updateAutoShift()
        refreshSuggestions()
    }

    /// Shows a short message in the suggestion bar for a moment.
    private func flashMessage(_ text: String) {
        guard suggestionButtons.count > 1 else { return }
        let slot = suggestionButtons[1]         // the middle slot
        UIView.performWithoutAnimation {
            slot.setTitle(text, for: .normal)
            slot.layoutIfNeeded()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.refreshSuggestions()
        }
    }

    @objc private func touchCancelled(_ key: KeyButton) {
        if key === pendingKey {
            pendingKey = nil
            longPressFired = false
            longPressTimer?.invalidate()
            longPressTimer = nil
            hidePopup()
            hidePicker()
        }
        if key.kind == .space { exitCursorMode() }
        if key.kind == .delete { stopDeleting() }
        if key.kind == .shift {
            shiftHoldTimer?.invalidate()
            shiftHoldTimer = nil
            shiftLockedByHold = false
        }
    }

    private func commitPending() {
        guard let key = pendingKey else { return }
        let wasLong = longPressFired
        pendingKey = nil
        longPressFired = false
        longPressTimer?.invalidate()
        longPressTimer = nil
        hidePopup()

        if key.kind == .page {                  // ?123 does its work in touchUp
            hidePicker()
            return
        }
        if key.kind == .space {
            typeSpace()
        } else {
            type(wasLong ? (picker.selectedText ?? key.alternate ?? key.output) : key.output)
        }
        hidePicker()
    }

    private func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    /// Drops anything in progress without typing it.
    private func cancelTouches() {
        pendingKey = nil
        longPressFired = false
        longPressTimer?.invalidate()
        longPressTimer = nil
        shiftHoldTimer?.invalidate()
        shiftHoldTimer = nil
        shiftLockedByHold = false
        stopDeleting()
        hidePopup()
        hidePicker()
        if cursorMode { exitCursorMode() }
        spaceHoldTimer?.invalidate()
        spaceHoldTimer = nil
    }

    // MARK: Actions

    private func type(_ text: String) {
        if emojiQuery != nil {                  // searching emoji: add to the query
            emojiQuery?.append(text.lowercased())
            if shift == .on {
                shift = .off
                refreshCase()
            }
            updateSearchResults()
            return
        }
        if page == .symbols || page == .more { typedSymbol = true }
        if composePinyin(text) { return }
        commitBest()
        proxy.insertText(smartPunctuation(localized(text)))
        lastCorrection = nil
        manualShift = false
        if shift == .on {
            shift = .off
            refreshCase()
        }
        updateAutoShift()
        refreshSuggestions()
    }

    private func typeSpace() {
        if emojiQuery != nil {
            emojiQuery?.append(" ")
            updateSearchResults()
            return
        }
        if composing {                          // space picks the first candidate
            commitBest()
            lastSpaceTap = .distantPast
            return
        }
        rememberEmail()
        let now = Date()
        let before = proxy.documentContextBeforeInput ?? ""
        let fieldType = proxy.keyboardType ?? .default
        let plainText = !(fieldType == .URL || fieldType == .emailAddress || fieldType == .webSearch)

        // Text replacement: "omw" + space becomes "On my way! ".
        let token = currentToken()
        if plainText, !token.isEmpty, let phrase = shortcuts[token.lowercased()] {
            for _ in 0..<token.count { proxy.deleteBackward() }
            proxy.insertText(phrase + " ")
            lastSpaceTap = .distantPast
            lastCorrection = nil
            manualShift = false
            updateAutoShift()
            refreshSuggestions()
            return
        }

        // Auto-correct the word that was just finished, then learn it.
        let context = wordContext()
        var finished = context.word
        lastCorrection = nil
        if pack.engine == .direct, settings.autocorrectOn, plainText,
           (proxy.autocorrectionType ?? .default) != .no,
           !rejectedCorrections.contains(context.word.lowercased()),
           let fix = engine.correction(for: context.word, custom: knownWords) {
            for _ in 0..<context.word.count { proxy.deleteBackward() }
            proxy.insertText(fix)
            lastCorrection = (context.word, fix)
            finished = fix
        }
        if pack.engine == .direct, settings.effectiveHistory, plainText, !finished.isEmpty {
            engine.learn(finished, previous: context.previous)
        }

        if plainText,
           now.timeIntervalSince(lastSpaceTap) < 0.45,
           before.hasSuffix(" "),
           let prev = before.dropLast().last, prev.isLetter || prev.isNumber {
            proxy.deleteBackward()
            proxy.insertText(pack.punctuation?["."] ?? ". ")
            lastSpaceTap = .distantPast
        } else {
            proxy.insertText(" ")
            lastSpaceTap = now
        }
        manualShift = false

        // A symbol then a space goes back to letters, like Apple's keyboard.
        let numericTypes: [UIKeyboardType] = [.numberPad, .decimalPad, .numbersAndPunctuation, .phonePad]
        let fieldIsNumeric = numericTypes.contains(fieldType)
        if typedSymbol, page == .symbols || page == .more, !fieldIsNumeric {
            switchPage("letters")
            return
        }
        updateAutoShift()
        refreshSuggestions()
    }

    private func tapShift() {
        let now = Date()
        if shift == .locked {
            shift = .off
        } else if shift == .on && now.timeIntervalSince(lastShiftTap) < 0.35 {
            shift = .locked                       // double-tap = caps lock
        } else {
            shift = (shift == .on) ? .off : .on
        }
        lastShiftTap = now
        manualShift = true
        refreshCase()
    }

    private func switchPage(_ target: String) {
        if pickingKeySide != nil {
            finishPicking(nil)
            return
        }
        typedSymbol = false
        commitBest()
        if target == "emoji", emojiQuery != nil {
            emojiQuery = nil                    // the emoji key ends a search
        }
        switch target {
        case "symbols": page = .symbols
        case "more":    page = .more
        case "emoji":   page = .emoji
        default:        page = .letters
        }
        buildKeyboard()
        updateAutoShift()
        refreshSuggestions()
    }

    private func refreshCase() {
        guard page == .letters else { return }
        for key in letterKeys {
            let s = (shift == .off) ? key.base : key.base.uppercased()
            key.output = s
            key.setTitle(s)
        }
        shiftKey?.setIcon(shift == .locked ? "capslock.fill" : shift == .on ? "shift.fill" : "shift")
        shiftKey?.setFunction(shift == .off)
    }

    private func updateAutoShift() {
        guard page == .letters, shift != .locked, !manualShift else { return }
        let mode: UITextAutocapitalizationType = pack.autocapitalize == false
            ? .none : (proxy.autocapitalizationType ?? .sentences)
        let before = proxy.documentContextBeforeInput ?? ""
        let want: Bool
        switch mode {
        case .allCharacters:
            want = true
        case .words:
            want = before.isEmpty || before.last?.isWhitespace == true
        case .sentences:
            want = isSentenceStart(before)
        default:
            want = false
        }
        let newShift: Shift = want ? .on : .off
        if newShift != shift {
            shift = newShift
            refreshCase()
        }
    }

    private func isSentenceStart(_ before: String) -> Bool {
        guard let last = before.last else { return true }       // empty field
        if last.isNewline { return true }
        guard last == " " else { return false }
        var text = Substring(before)
        while text.last == " " { text.removeLast() }
        guard let end = text.last else { return true }
        return end == "." || end == "!" || end == "?" || end.isNewline
    }

    // MARK: Suggestion bar

    private func setUpSuggestionBar() {
        suggestionBar.axis = .horizontal
        suggestionBar.spacing = 4
        suggestionBar.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(suggestionBar)

        let gear = UIButton(type: .system)
        // 14 pt is 20% smaller than the 17 pt default; the 40 pt tap area stays.
        gear.setImage(UIImage(systemName: "gearshape",
                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 14)),
                      for: .normal)
        gear.tintColor = .secondaryLabel
        gear.accessibilityLabel = "Keyboard settings"
        gear.addAction(UIAction { [weak self] _ in self?.openHostApp() }, for: .touchUpInside)
        suggestionBar.addArrangedSubview(gear)

        // Three slots with thin dividers; the middle one (best guess) is bold.
        let slots = UIStackView()
        slots.axis = .horizontal
        slots.alignment = .center
        var slotConstraints: [NSLayoutConstraint] = []
        for index in 0..<3 {
            if index > 0 {
                let divider = UIView()
                divider.backgroundColor = .separator
                slots.addArrangedSubview(divider)
                suggestionDividers.append(divider)
                slotConstraints += [divider.widthAnchor.constraint(equalToConstant: 1),
                                    divider.heightAnchor.constraint(equalToConstant: 18)]
            }
            let button = UIButton(type: .system)
            button.setTitleColor(.label, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 16, weight: index == 1 ? .semibold : .regular)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.addAction(UIAction { [weak self] _ in self?.applySuggestion(index) },
                             for: .touchUpInside)
            slots.addArrangedSubview(button)
            slotConstraints.append(button.heightAnchor.constraint(equalTo: slots.heightAnchor))
            if let first = suggestionButtons.first {
                slotConstraints.append(button.widthAnchor.constraint(equalTo: first.widthAnchor))
            }
            suggestionButtons.append(button)
        }
        suggestionBar.addArrangedSubview(slots)

        // Third Action Key (Paste by default) at the right end.
        actionSlot.tintColor = .label
        actionSlot.setTitleColor(.label, for: .normal)
        actionSlot.titleLabel?.font = .systemFont(ofSize: 20)
        actionSlot.addAction(UIAction { [weak self] _ in self?.tapActionSlot() }, for: .touchUpInside)
        suggestionBar.addArrangedSubview(actionSlot)

        let barBottom = suggestionBar.bottomAnchor.constraint(equalTo: rowsStack.topAnchor, constant: -barGap)
        barBottoms.append(barBottom)
        let barTop = suggestionBar.topAnchor.constraint(equalTo: surface.topAnchor, constant: barPad)
        barTops.append(barTop)
        NSLayoutConstraint.activate(slotConstraints + [
            actionSlot.widthAnchor.constraint(equalToConstant: 40),
            gear.widthAnchor.constraint(equalToConstant: 40),
            suggestionBar.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 3),
            suggestionBar.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3),
            barTop,
            barBottom,
        ])
    }

    /// The word being typed and the word before it.
    private func wordContext() -> (word: String, previous: String?) {
        var chars = Array(proxy.documentContextBeforeInput ?? "")

        func takeWord() -> String {
            var taken: [Character] = []
            while let c = chars.last, c.isLetter || c == "'" || c == "’" {
                taken.append(c)
                chars.removeLast()
            }
            return String(taken.reversed())
        }

        let word = takeWord()
        guard chars.last == " " else { return (word, nil) }
        while chars.last == " " { chars.removeLast() }
        let previous = takeWord()
        return (word, previous.isEmpty ? nil : previous)
    }

    /// Words to begin a sentence with, so the bar isn't blank before typing.
    /// Not in search, address, password or number fields, where they don't help.
    private func sentenceStarters() -> [String] {
        guard fieldKind == 0, !(proxy.isSecureTextEntry ?? false),
              (proxy.autocapitalizationType ?? .sentences) != .none else { return [] }
        switch proxy.keyboardType ?? .default {
        case .default, .asciiCapable, .twitter: break
        default: return []
        }
        switch proxy.returnKeyType ?? .default {
        case .go, .google, .yahoo, .search, .route: return []
        default: break
        }
        let before = proxy.documentContextBeforeInput ?? ""
        if let last = before.last {
            guard last.isWhitespace else { return [] }
            let end = before.last { $0 != " " }
            guard end == nil || end?.isNewline == true || ".!?".contains(end!) else { return [] }
        }
        return pack.starters ?? []
    }

    private func refreshSuggestions() {
        guard page != .emoji, page != .settings, emojiQuery == nil else { return }
        refreshCandidates()
        if composing { return }
        checkClipboard()
        var list: [Suggestion] = []
        if clipboardHasCode {
            list.append(Suggestion(title: "Paste code", text: "", isAdd: false, isPaste: true))
        }

        // The answer to a typed sum goes first, so it lands in the middle slot.
        if settings.calculatorOn,
           let answer = Calculator.answer(forTextBefore: proxy.documentContextBeforeInput ?? "") {
            list.append(Suggestion(title: answer.result, text: answer.result, isAdd: false,
                                   isCalc: true, calcDelete: answer.deleteCount))
        }

        // Saved email addresses: always in email fields; elsewhere after typing "@".
        var emailToken = ""
        if settings.emailMemoryOn {
            emailToken = currentToken()
            if fieldKind == 2 || emailToken.contains("@") {
                let prefix = emailToken == "@" ? "" : emailToken
                for email in EmailMemory.matching(prefix: prefix, limit: 3) {
                    list.append(Suggestion(title: email, text: email, isAdd: false, isEmail: true))
                }
            }
        }

        if settings.suggestionsOn {
            let context = wordContext()
            let custom = knownWords
            // The user's text replacement for what was just typed goes first.
            let token = currentToken()
            if !token.isEmpty, let phrase = shortcuts[token.lowercased()] {
                list.append(Suggestion(title: phrase, text: phrase, isAdd: false, isShortcut: true))
            }
            // Unknown word: offer to add it to the dictionary.
            if pack.engine == .direct, context.word.count >= 2, context.word.allSatisfy({ $0.isLetter }),
               fieldKind != 2, !token.contains("@"),
               !engine.isKnown(context.word, custom: custom) {
                list.append(Suggestion(title: "+ " + context.word, text: context.word, isAdd: true))
            }
            let words = pack.engine != .direct ? []
                : engine.suggestions(prefix: context.word, previous: context.previous,
                                     custom: custom, useHistory: settings.effectiveHistory)
            for word in words where list.count < 3 {
                list.append(Suggestion(title: word, text: word, isAdd: false))
            }
            // An emoji for the word, e.g. "pizza" -> 🍕, in the last place.
            if settings.emojiSuggestionsOn, let emoji = EmojiNames.emoji(forWord: context.word) {
                if list.count >= 3 { list.removeLast() }
                list.append(Suggestion(title: emoji, text: emoji, isAdd: false, isEmoji: true))
            }
            if list.isEmpty {
                list = sentenceStarters().map { Suggestion(title: $0, text: $0, isAdd: false) }
            }
        }

        suggestions = list
        UIView.performWithoutAnimation {
            for (slot, button) in suggestionButtons.enumerated() {
                let index = slotOrder[slot]
                let isCalc = index < list.count && list[index].isCalc
                button.setTitle(index < list.count ? list[index].title : "", for: .normal)
                button.isEnabled = index < list.count
                // A calculator answer is blue and bold on a soft blue pill, so it stands out.
                button.setTitleColor(isCalc ? .systemBlue : .label, for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: 16,
                                                      weight: (isCalc || slot == 1) ? .semibold : .regular)
                button.backgroundColor = isCalc ? UIColor.systemBlue.withAlphaComponent(0.15) : .clear
                button.layer.cornerRadius = 8
                button.layoutIfNeeded()
            }
        }
        suggestionDividers.forEach { $0.isHidden = list.isEmpty }
    }

    private func applySuggestion(_ slot: Int) {
        let index = slotOrder[slot]
        guard index < suggestions.count else { return }
        let choice = suggestions[index]
        cancelTouches()
        feedback.keyDown()

        if choice.isPaste {
            pasteCode()
            return
        }
        if choice.isCalc {
            // Replaces the sum with its answer: "4+5" -> "9".
            for _ in 0..<choice.calcDelete { proxy.deleteBackward() }
            proxy.insertText(choice.text)
            afterSuggestion()
            return
        }
        if choice.isEmail {
            insertEmail(choice.text)
            afterSuggestion()
            return
        }
        if choice.isShortcut {
            let token = currentToken()
            for _ in 0..<token.count { proxy.deleteBackward() }
            proxy.insertText(choice.text + " ")
            afterSuggestion()
            return
        }
        if choice.isEmoji {
            // Keeps the word and adds the emoji after it: "pizza 🍕 ".
            let before = proxy.documentContextBeforeInput ?? ""
            let gap = (before.last.map { !$0.isWhitespace } ?? false) ? " " : ""
            proxy.insertText(gap + choice.text + " ")
            settings.addRecentEmoji(choice.text)
            afterSuggestion()
            return
        }
        if choice.isAdd {
            var words = settings.customWords
            if !words.contains(where: { $0.lowercased() == choice.text.lowercased() }) {
                words.append(choice.text)
                settings.customWords = words
            }
            refreshSuggestions()
            return
        }

        let context = wordContext()
        for _ in 0..<context.word.count { proxy.deleteBackward() }
        proxy.insertText(choice.text + " ")
        if settings.effectiveHistory { engine.learn(choice.text, previous: context.previous) }
        afterSuggestion()
    }

    /// Shared tidy-up after a suggestion is used.
    private func afterSuggestion() {
        lastCorrection = nil
        manualShift = false
        if shift == .on {
            shift = .off
            refreshCase()
        }
        updateAutoShift()
        refreshSuggestions()
    }

    // MARK: Text replacements, smart punctuation, field type

    /// Loads the user's text replacements and contact names from iOS.
    private func loadLexicon() {
        requestSupplementaryLexicon { [weak self] lexicon in
            var map: [String: String] = [:]
            var names: [String] = []
            for entry in lexicon.entries {
                if entry.userInput.caseInsensitiveCompare(entry.documentText) == .orderedSame {
                    names.append(entry.documentText)     // a contact name: just a known word
                } else {
                    map[entry.userInput.lowercased()] = entry.documentText
                }
            }
            DispatchQueue.main.async {
                self?.shortcuts = map
                self?.lexiconNames = names
            }
        }
    }

    /// Words never auto-corrected: My words plus contact names.
    private var knownWords: [String] { settings.customWords + lexiconNames }

    /// Everything typed since the last space or new line ("omw", "@@" …).
    private func currentToken() -> String {
        let before = proxy.documentContextBeforeInput ?? ""
        return String(before.reversed().prefix { !$0.isWhitespace }.reversed())
    }

    /// 0 normal, 1 web address or web search, 2 email address.
    private var fieldKind: Int {
        switch proxy.keyboardType ?? .default {
        case .URL, .webSearch: return 1
        case .emailAddress:    return 2
        default:               return 0
        }
    }

    /// Curly quotes and apostrophes; a second hyphen becomes a dash.
    /// Follows the app: fields that turn smart quotes or dashes off are left alone.
    private func smartPunctuation(_ text: String) -> String {
        guard settings.smartPunctuationOn, fieldKind == 0 else { return text }
        let before = proxy.documentContextBeforeInput ?? ""
        let previous = before.last
        let opening = previous.map { $0.isWhitespace || "([{“‘<".contains($0) } ?? true
        let quotesAllowed = (proxy.smartQuotesType ?? .default) != .no
        let dashesAllowed = (proxy.smartDashesType ?? .default) != .no

        if text == "'", quotesAllowed { return opening ? "‘" : "’" }
        if text == "\"", quotesAllowed { return opening ? "“" : "”" }
        if text == "-", dashesAllowed, previous == "-" {
            proxy.deleteBackward()
            return "—"
        }
        return text
    }

    // MARK: Action Key in the suggestion bar

    private func refreshActionSlot() {
        let value = settings.rowKey
        actionSlot.isHidden = !settings.rowKeyShown
        UIView.performWithoutAnimation {
            if value == KBSettings.pasteAction {
                // 11 pt: about 35% smaller than the default 17 pt symbol.
                actionSlot.setImage(UIImage(systemName: "doc.on.clipboard",
                                            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11)),
                                    for: .normal)
                actionSlot.setTitle(nil, for: .normal)
                actionSlot.accessibilityLabel = "Paste"
            } else {
                actionSlot.setImage(nil, for: .normal)
                actionSlot.setTitle(value, for: .normal)
                actionSlot.accessibilityLabel = value
            }
            actionSlot.layoutIfNeeded()
        }
    }

    private func tapActionSlot() {
        cancelTouches()
        feedback.keyDown()
        if settings.rowKey == KBSettings.pasteAction {
            pasteClipboard()
        } else {
            type(settings.rowKey)
        }
    }

    // MARK: Return key

    /// Matches the app: Go, Search, Send … in blue, or the return arrow.
    private func refreshReturnKey() {
        guard let key = returnKey else { return }
        let type = proxy.returnKeyType ?? .default
        let title: String?
        switch type {
        case .go:                      title = "Go"
        case .google, .yahoo, .search: title = "Search"
        case .join:                    title = "Join"
        case .next:                    title = "Next"
        case .route:                   title = "Route"
        case .send:                    title = "Send"
        case .done:                    title = "Done"
        case .emergencyCall:           title = "SOS"
        case .continue:                title = "Continue"
        default:                       title = nil
        }
        if emojiQuery != nil {
            key.setIcon("xmark")
            key.setTitle("")
            key.isAccent = false
            key.isEnabled = true
            return
        }
        if let title = title {
            key.setIcon(nil)
            key.setTitle(title)
        } else {
            key.setTitle("")
            key.setIcon("return")
        }
        key.isAccent = (title != nil && type != .next)
        // Never disable it. Some apps ask for return to stay off until text is typed,
        // but hasText is often stale (Chrome's address bar says "no text" while
        // "test" is on screen), which left Go dead. The app ignores an empty return.
        key.isEnabled = true
    }

    // MARK: Long-press picker

    /// 1–0 for q–p when the number row is turned off, else nil.
    private func topRowDigit(_ letter: String) -> String? {
        guard !settings.showNumberRow, let index = pack.rows[0].firstIndex(of: letter) else {
            return nil
        }
        return index < numberRow.count ? numberRow[index] : nil
    }

    /// The symbol first, then accented letters (capitals when shift is on).
    private func longPressChoices(for key: KeyButton) -> [String] {
        guard key.kind == .char else { return [] }
        if !key.choices.isEmpty { return key.choices }
        guard page == .letters else { return [] }
        var choices: [String] = []
        if let alt = key.alternate { choices.append(alt) }
        if topRowDigit(key.base) != nil, let symbol = settings.effectiveSymbols[key.base] {
            choices.append(shown(symbol))       // number first, then the usual symbol
        }
        let capital = key.output != key.base
        for letter in pack.accents?[key.base] ?? [] {
            let shown = capital ? letter.uppercased() : letter
            if shown.count == 1 { choices.append(shown) }
        }
        return choices
    }

    private func showPicker(_ choices: [String], over key: KeyButton) {
        hidePopup()
        picker.show(choices)
        let f = key.convert(key.bounds, to: view)
        let w = picker.totalWidth
        let h: CGFloat = 46
        var x = f.midX - picker.firstWidth / 2 - 4      // first choice sits over the key
        x = min(x, view.bounds.width - w - 2)
        x = max(2, x)
        let y = max(0, f.minY - h - 4)
        picker.frame = CGRect(x: x, y: y, width: w, height: h)
        picker.isHidden = false
        view.bringSubviewToFront(picker)
    }

    private func hidePicker() { picker.isHidden = true }

    // MARK: Languages

    /// Loads the word files and typing history of `pack`.
    private func loadLanguage() {
        engine.save()
        engine = SuggestionEngine(pack: pack)
        pinyin = pack.engine == .pinyin ? PinyinEngine(dictionary: pack.dictionaryURL) : nil
        primaryLanguage = pack.id               // tells iOS which language is typed
    }

    /// Picks up a language that was turned on or off in the settings.
    /// Returns true if the language being typed changed.
    @discardableResult
    private func reloadLanguage() -> Bool {
        let wanted = LanguagePack.current(settings)
        guard wanted.id != pack.id else { return false }
        pack = wanted
        loadLanguage()
        return true
    }

    /// The other languages in the order holding ?123 lists them,
    /// ending with the current one.
    private var nextLanguages: [LanguagePack] {
        let all = LanguagePack.enabled(settings)
        let index = all.firstIndex { $0.id == pack.id } ?? 0
        return Array(all[(index + 1)...] + all[...index])
    }

    /// Full names while they fit in the list above the key.
    private func pickerName(_ language: LanguagePack) -> String {
        LanguagePack.enabled(settings).count > 3 ? language.shortName : language.name
    }

    private func switchLanguage(to language: LanguagePack) {
        guard language.id != pack.id else { return }
        commitBest()
        settings.currentLanguage = language.id
        pack = language
        loadLanguage()
        lastCorrection = nil
        manualShift = false
        if shift == .on { shift = .off }
        buildKeyboard()
        updateAutoShift()
        refreshSuggestions()
    }

    /// Plain text only: addresses, passwords and codes keep ordinary characters.
    private var usesLocalPunctuation: Bool {
        fieldKind == 0 && proxy.keyboardType != .asciiCapable && !(proxy.isSecureTextEntry ?? false)
    }

    /// What a key shows for a symbol in this language ("." -> "。").
    private func shown(_ text: String) -> String {
        guard usesLocalPunctuation, let local = pack.punctuation?[text], local.count == 1 else { return text }
        return local
    }

    /// What a symbol types in this language. "3.14" and "it's" stay as they are.
    private func localized(_ text: String) -> String {
        guard usesLocalPunctuation, let local = pack.punctuation?[text],
              let open = local.first, let close = local.last else { return text }
        let before = proxy.documentContextBeforeInput ?? ""
        if let last = before.last, last.isASCII {
            if ".,:".contains(text), last.isNumber { return text }
            if text == "'", last.isLetter { return text }
        }
        guard local.count == 2 else { return local }
        let lastMark = before.last { $0 == open || $0 == close }
        return String(lastMark == open ? close : open)
    }

    // MARK: Pinyin
    //
    // While typing Pinyin the letters are "marked" (underlined) text in the app.
    // They become real text when a candidate is picked.

    private var composing: Bool { pinyin?.isEmpty == false }

    /// Search fields convert Pinyin too; addresses and passwords don't.
    private var fieldTakesPinyin: Bool {
        if proxy.isSecureTextEntry ?? false { return false }
        switch proxy.keyboardType ?? .default {
        case .URL, .emailAddress, .asciiCapable, .asciiCapableNumberPad: return false
        default: return true
        }
    }

    /// Adds a typed letter to the Pinyin. Returns false if `text` isn't Pinyin.
    private func composePinyin(_ text: String) -> Bool {
        guard let pinyin = pinyin, fieldTakesPinyin, text.utf8.count == 1,
              let letter = text.lowercased().utf8.first else { return false }
        let isLetter = (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(letter)
        // A capital on its own is typed as it is ("A", "OK"); ' splits syllables.
        let isPinyin = isLetter && (composing || text.utf8.first == letter)
        guard isPinyin || (composing && text == "'") else { return false }
        pinyin.append(letter)
        lastCorrection = nil
        manualShift = false
        if shift == .on {
            shift = .off
            refreshCase()
        }
        updateComposition()
        return true
    }

    private func updateComposition() {
        setMarked(pinyin?.marked ?? "")
        refreshSuggestions()
    }

    private func setMarked(_ text: String) {
        lastCompositionEdit = Date()
        let end = NSRange(location: (text as NSString).length, length: 0)
        proxy.setMarkedText(text, selectedRange: end)
    }

    /// Replaces the underlined letters with finished text.
    private func finishComposition(with text: String) {
        pinyin?.clear()
        setMarked(text)
        proxy.unmarkText()
        refreshSuggestions()
    }

    private func commitBest() {
        if composing, let pinyin = pinyin { finishComposition(with: pinyin.best) }
    }

    private func commitLetters() {
        if composing, let pinyin = pinyin { finishComposition(with: pinyin.marked) }
    }

    /// Forgets the unfinished Pinyin; its letters stay in the text.
    private func dropComposition() {
        guard composing else { return }
        pinyin?.clear()
        proxy.unmarkText()
        refreshCandidates()
    }

    private func pickCandidate(_ index: Int) {
        guard composing, let pinyin = pinyin else { return }
        cancelTouches()
        feedback.keyDown()
        if let done = pinyin.choose(index) {
            finishComposition(with: done)
        } else {
            updateComposition()                 // more letters left to convert
        }
    }

    // MARK: Candidates

    /// The candidate line takes the place of the suggestions; its arrow opens
    /// all candidates over the keys.
    private func setUpCandidates() {
        candidateExpand.tintColor = .secondaryLabel
        candidateExpand.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.cancelTouches()
            self.expandCandidates(self.candidateGrid.isHidden)
        }, for: .touchUpInside)
        candidateExpand.widthAnchor.constraint(equalToConstant: 40).isActive = true
        candidateBar.addArrangedSubview(candidateLine)
        candidateBar.addArrangedSubview(candidateExpand)
        candidateBar.isHidden = true
        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(candidateBar)

        candidateGrid.isHidden = true
        candidateGrid.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(candidateGrid)
        NSLayoutConstraint.activate([
            candidateBar.leadingAnchor.constraint(equalTo: suggestionBar.leadingAnchor),
            candidateBar.trailingAnchor.constraint(equalTo: suggestionBar.trailingAnchor),
            candidateBar.topAnchor.constraint(equalTo: suggestionBar.topAnchor),
            candidateBar.bottomAnchor.constraint(equalTo: suggestionBar.bottomAnchor),
            candidateGrid.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 3),
            candidateGrid.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3),
            candidateGrid.topAnchor.constraint(equalTo: rowsStack.topAnchor),
            candidateGrid.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
        ])
        for list in [candidateLine, candidateGrid] {
            list.onPick = { [weak self] index in self?.pickCandidate(index) }
        }
        updateExpandIcon()
    }

    private func refreshCandidates() {
        let on = composing
        if !on { expandCandidates(false) }
        if candidateBar.isHidden == on {
            candidateBar.isHidden = !on
            suggestionBar.isHidden = on
        }
        let items = pinyin?.candidates.map { $0.text } ?? []
        candidateLine.items = items
        if !candidateGrid.isHidden { candidateGrid.items = items }
    }

    private func expandCandidates(_ on: Bool) {
        guard candidateGrid.isHidden == on else { return }
        if on { candidateGrid.items = candidateLine.items }
        candidateGrid.isHidden = !on
        rowsStack.isHidden = on
        sidePanel.alpha = on ? 0 : 1
        refreshDragHandle(showsKeys: !on)
        surface.passthroughs = on ? [candidateBar, candidateGrid] : keyPageViews
        updateExpandIcon()
    }

    private func updateExpandIcon() {
        let expanded = !candidateGrid.isHidden
        candidateExpand.setImage(UIImage(systemName: expanded ? "chevron.up" : "chevron.down",
                                         withConfiguration: UIImage.SymbolConfiguration(pointSize: 14)),
                                 for: .normal)
        candidateExpand.accessibilityLabel = expanded ? "Show keys" : "Show all candidates"
    }

    // MARK: Emoji search

    private func setUpSearchBar() {
        let icon = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .scaleAspectFit

        searchLabel.font = .systemFont(ofSize: 15, weight: .medium)
        searchLabel.textColor = .label
        searchLabel.lineBreakMode = .byTruncatingHead
        searchLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        searchLabel.setContentHuggingPriority(.required, for: .horizontal)
        searchScroll.setContentHuggingPriority(.defaultLow, for: .horizontal)

        searchResults.axis = .horizontal
        searchResults.spacing = 2
        searchResults.translatesAutoresizingMaskIntoConstraints = false
        searchScroll.showsHorizontalScrollIndicator = false
        searchScroll.addSubview(searchResults)

        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        close.tintColor = .secondaryLabel
        close.accessibilityLabel = "Close emoji search"
        close.addAction(UIAction { [weak self] _ in self?.endEmojiSearch() }, for: .touchUpInside)

        [icon, searchLabel, searchScroll, close].forEach { searchBar.addArrangedSubview($0) }
        searchBar.axis = .horizontal
        searchBar.spacing = 6
        searchBar.alignment = .center
        searchBar.isHidden = true
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(searchBar)

        let searchBarBottom = searchBar.bottomAnchor.constraint(equalTo: rowsStack.topAnchor, constant: -barGap)
        barBottoms.append(searchBarBottom)
        let searchBarTop = searchBar.topAnchor.constraint(equalTo: surface.topAnchor, constant: barPad)
        barTops.append(searchBarTop)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 22),
            close.widthAnchor.constraint(equalToConstant: 36),
            searchLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 110),
            searchLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
            searchScroll.heightAnchor.constraint(equalTo: searchBar.heightAnchor),
            searchResults.leadingAnchor.constraint(equalTo: searchScroll.contentLayoutGuide.leadingAnchor),
            searchResults.trailingAnchor.constraint(equalTo: searchScroll.contentLayoutGuide.trailingAnchor),
            searchResults.topAnchor.constraint(equalTo: searchScroll.contentLayoutGuide.topAnchor),
            searchResults.bottomAnchor.constraint(equalTo: searchScroll.contentLayoutGuide.bottomAnchor),
            searchResults.heightAnchor.constraint(equalTo: searchScroll.frameLayoutGuide.heightAnchor),
            searchBar.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3),
            searchBarTop,
            searchBarBottom,
        ])
    }

    private func startEmojiSearch() {
        comboDraft = nil
        comboToDelete = nil
        emojiQuery = ""
        page = .letters
        shift = .off
        manualShift = true                      // keep the query lowercase
        buildKeyboard()
        updateSearchResults()
    }

    private func endEmojiSearch() {
        emojiQuery = nil
        manualShift = false
        page = .letters
        buildKeyboard()
        updateAutoShift()
        refreshSuggestions()
    }

    private func updateSearchResults() {
        guard let query = emojiQuery else { return }
        searchLabel.text = query.isEmpty ? "Search emoji" : query
        searchLabel.textColor = query.isEmpty ? .secondaryLabel : .label
        searchResults.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let found = EmojiNames.search(query, in: EmojiData.groups)
        let items = query.trimmingCharacters(in: .whitespaces).isEmpty
            ? settings.recentEmoji : found
        for item in items {
            let b = UIButton(type: .system)
            b.setTitle(item, for: .normal)
            b.setTitleColor(.label, for: .normal)
            b.titleLabel?.font = Self.isCombo(item) ? .systemFont(ofSize: 18) : .systemFont(ofSize: 24)
            b.addAction(UIAction { [weak self] _ in self?.insertEmoji(item) }, for: .touchUpInside)
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
            searchResults.addArrangedSubview(b)
        }
        if items.isEmpty, !query.isEmpty {
            let none = UILabel()
            none.text = "No emoji found"
            none.font = .systemFont(ofSize: 14)
            none.textColor = .secondaryLabel
            searchResults.addArrangedSubview(none)
        }
        searchScroll.setContentOffset(.zero, animated: false)
        refreshReturnKey()
    }

    private func insertEmoji(_ item: String) {
        feedback.keyDown()
        proxy.insertText(item)
        settings.addRecentEmoji(item)
    }

    /// Recently used first, then every group from EmojiData.swift, then combos.
    /// The number of groups never changes (the category tabs are built once).
    private func currentEmojiGroups() -> [EmojiGroup] {
        [EmojiGroup(title: "Recently used", tab: "🕘", kind: .emoji, items: settings.recentEmoji)]
            + EmojiData.groups
            + [EmojiGroup(title: "My combos (hold one to delete)", tab: "⭐️", kind: .mine,
                          items: [EmojiData.newComboItem] + settings.myCombos),
               EmojiGroup(title: "Popular combos", tab: "✨", kind: .combos,
                          items: EmojiData.popularCombos)]
    }

    // MARK: One-handed mode

    private func setUpSidePanel() {
        sideMove.tintColor = .secondaryLabel
        sideMove.accessibilityLabel = "Move keyboard to the other side"
        sideMove.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.settings.oneHanded = self.settings.oneHanded == 1 ? 2 : 1
            self.buildKeyboard()
        }, for: .touchUpInside)

        let full = UIButton(type: .system)
        full.setImage(UIImage(systemName: "arrow.left.and.right"), for: .normal)
        full.tintColor = .secondaryLabel
        full.accessibilityLabel = "Full width keyboard"
        full.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.settings.oneHanded = 0
            self.buildKeyboard()
        }, for: .touchUpInside)

        sidePanel.addArrangedSubview(sideMove)
        sidePanel.addArrangedSubview(full)
        sidePanel.axis = .vertical
        sidePanel.distribution = .fillEqually
        sidePanel.isHidden = true
        sidePanel.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(sidePanel)

        NSLayoutConstraint.activate([
            sidePanel.topAnchor.constraint(equalTo: rowsStack.topAnchor),
            sidePanel.bottomAnchor.constraint(equalTo: rowsStack.bottomAnchor),
        ])
        // Keys on the left: buttons in the space on the right, and the reverse.
        sideLeft = [sidePanel.leadingAnchor.constraint(equalTo: rowsStack.trailingAnchor, constant: 2),
                    sidePanel.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -2)]
        sideRight = [sidePanel.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 2),
                     sidePanel.trailingAnchor.constraint(equalTo: rowsStack.leadingAnchor, constant: -2)]
    }

    /// Off in landscape and on the emoji and settings pages.
    private func applyOneHanded(showsKeys: Bool) {
        refreshDragHandle(showsKeys: showsKeys)
        let mode = (isLandscape == true || !showsKeys) ? 0 : settings.oneHanded
        NSLayoutConstraint.deactivate(sideLeft + sideRight)
        rowsLeading?.isActive = (mode != 2)
        rowsTrailing?.isActive = (mode != 1)
        rowsNarrow?.isActive = (mode != 0)
        if mode == 1 { NSLayoutConstraint.activate(sideLeft) }
        if mode == 2 { NSLayoutConstraint.activate(sideRight) }
        sidePanel.isHidden = (mode == 0)
        sideMove.setImage(UIImage(systemName: mode == 1 ? "chevron.right" : "chevron.left"),
                          for: .normal)
    }

    // MARK: Paste a copied code (for example a one-time code from Messages)

    /// Looks at the clipboard only when it has changed. This asks iOS whether
    /// the copied text contains a number without reading the text itself, so
    /// iOS shows no paste prompt until the button is actually tapped.
    private func checkClipboard() {
        guard settings.pasteCodesOn, hasFullAccess else {
            clipboardHasCode = false
            return
        }
        let board = UIPasteboard.general
        let change = board.changeCount
        guard change != lastClipboardChange else { return }
        lastClipboardChange = change
        clipboardHasCode = false
        guard board.hasStrings else { return }

        board.detectPatterns(for: [.number]) { [weak self] result in
            let found = ((try? result.get())?.contains(.number)) ?? false
            DispatchQueue.main.async {
                guard let self = self, found, change == self.lastClipboardChange else { return }
                self.clipboardHasCode = true
                self.refreshSuggestions()
            }
        }
    }

    private func pasteCode() {
        clipboardHasCode = false            // the button goes away until something new is copied
        if let code = Self.extractCode(UIPasteboard.general.string ?? "") {
            proxy.insertText(code)
            lastCorrection = nil
        }
        refreshSuggestions()
    }

    /// A 4–8 digit code: the whole copied text ("123 456", "123-456"), or the
    /// first run of 4–8 digits inside a longer copied message.
    private static func extractCode(_ text: String) -> String? {
        func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

        let compact = text.filter { !($0.isWhitespace || $0 == "-") }
        if (4...8).contains(compact.count), compact.allSatisfy(isDigit) { return compact }

        var runs: [String] = []
        var current = ""
        for c in text {
            if isDigit(c) {
                current.append(c)
            } else if !current.isEmpty {
                runs.append(current)
                current = ""
            }
        }
        if !current.isEmpty { runs.append(current) }
        return runs.first { (4...8).contains($0.count) }
    }

    /// Pressing delete straight after an auto-correction puts the original word back.
    private func undoCorrection() -> Bool {
        guard let change = lastCorrection else { return false }
        lastCorrection = nil
        let before = proxy.documentContextBeforeInput ?? ""
        guard before.hasSuffix(change.corrected + " ") else { return false }

        for _ in 0..<(change.corrected.count + 1) { proxy.deleteBackward() }
        proxy.insertText(change.original + " ")
        rejectedCorrections.insert(change.original.lowercased())
        updateAutoShift()
        refreshSuggestions()
        return true
    }

    // MARK: Settings

    /// Light or dark keys regardless of the iPhone's setting, follow the iPhone,
    /// or frosted glass keys (which also follow the iPhone's light / dark mode).
    private func applyTheme() {
        KeyButton.style = (settings.theme == 3) ? .glass : .solid
        switch settings.theme {
        case 1:
            view.overrideUserInterfaceStyle = .light
            view.backgroundColor = UIColor(red: 0.82, green: 0.84, blue: 0.86, alpha: 1)
        case 2:
            view.overrideUserInterfaceStyle = .dark
            view.backgroundColor = UIColor(white: 0.13, alpha: 1)
        default:
            view.overrideUserInterfaceStyle = .unspecified
            view.backgroundColor = .clear
        }
    }

    /// Settings can be changed in the Keyboard Pro app while the keyboard is
    /// hidden. Reloads the look, sound and size if they changed, and clears the
    /// typing history if the app asked for it. Returns true if anything changed.
    private func applyChangesFromApp() -> Bool {
        let seen = UserDefaults.standard
        var changed = false
        if settings.revision != seen.integer(forKey: "seenRevision") {
            seen.set(settings.revision, forKey: "seenRevision")
            applyTheme()
            feedback.reload(settings)
            applyMetrics(landscape: isLandscape ?? false)
            changed = true
        }
        if settings.historyClearRequest != seen.integer(forKey: "seenHistoryClear") {
            seen.set(settings.historyClearRequest, forKey: "seenHistoryClear")
            engine.clearHistory()
        }
        return changed
    }

    /// The gear: opens the Keyboard Pro app on its settings.
    ///
    /// Apple gives keyboards no normal way to open an app, so this finds the
    /// UIApplication object through the responder chain and calls its
    /// open-URL method by name (calling it directly is not allowed in an
    /// extension and would not compile). If that fails, the settings open
    /// inside the keyboard instead, as before.
    private func openHostApp() {
        // Without a shared App Group the app can't change the keyboard's settings,
        // so the gear opens the settings inside the keyboard instead.
        guard settings.isShared, let url = URL(string: "keyboardpro://settings") else {
            return openSettings()
        }
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current is UIApplication, current.responds(to: selector) {
                typealias OpenURL = @convention(c) (
                    AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?
                ) -> Void
                let open = unsafeBitCast(current.method(for: selector), to: OpenURL.self)
                let done: @convention(block) (Bool) -> Void = { [weak self] opened in
                    if !opened { DispatchQueue.main.async { self?.openSettings() } }
                }
                open(current, selector, url as NSURL, NSDictionary(), done)
                return
            }
            responder = current.next
        }
        openSettings()
    }

    /// The settings panel inside the keyboard (fallback when the app can't be opened).
    private func openSettings() {
        page = .settings
        buildKeyboard()
    }

    private func closeSettings() {
        pickingKeySide = nil
        page = .letters
        reloadLanguage()
        applyMetrics(landscape: isLandscape ?? false)
        buildKeyboard()
        updateAutoShift()
        refreshSuggestions()
    }

    private func makeSettingsPanel() -> SettingsPanel {
        let panel = SettingsPanel(settings: settings)
        panel.onDone = { [weak self] in self?.closeSettings() }
        panel.onHeightChanged = { [weak self] in
            guard let self = self else { return }
            self.applyMetrics(landscape: self.isLandscape ?? false)
        }
        panel.onClearHistory = { [weak self] in self?.engine.clearHistory() }
        panel.onThemeChanged = { [weak self] in self?.applyTheme() }
        panel.onPickEmoji = { [weak self] side in
            guard let self = self else { return }
            self.pickingKeySide = side
            self.page = .emoji
            self.buildKeyboard()
        }
        panel.onPreviewKey = { [weak self] sound in self?.feedback.keyDown(sound) }
        panel.onFeedbackChanged = { [weak self] in
            guard let self = self else { return }
            self.feedback.reload(self.settings)
            self.feedback.keyDown()       // play a sample of the new feel
        }
        surface.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 3),
            panel.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3),
            panel.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6),
            panel.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -4),
        ])
        settingsPanel = panel
        return panel
    }

    // MARK: Email memory

    /// Saves the email address just typed (called on space and return).
    private func rememberEmail() {
        let picked = lastPickedEmail
        lastPickedEmail = nil
        guard settings.emailMemoryOn, !(proxy.isSecureTextEntry ?? false),
              let email = EmailMemory.extract(fromToken: currentToken()),
              email != picked else { return }
        EmailMemory.record(email)
    }

    /// Types a saved address, replacing the start of it if that was already typed.
    private func insertEmail(_ email: String) {
        let token = currentToken()
        if !token.isEmpty, token == "@" || email.hasPrefix(token.lowercased()) {
            for _ in 0..<token.count { proxy.deleteBackward() }
        } else if !token.isEmpty {
            proxy.insertText(" ")               // keep it apart from the word before
        }
        proxy.insertText(email)
        EmailMemory.record(email)
        lastPickedEmail = email
        lastCorrection = nil
        manualShift = false
        updateAutoShift()
    }

    private func showEmailPanel() {
        cancelTouches()
        commitBest()
        let panel = emailPanel ?? makeEmailPanel()
        panel.reload()
        panel.isHidden = false
        rowsStack.isHidden = true
        suggestionBar.isHidden = true
        refreshDragHandle(showsKeys: false)
        surface.passthroughs = [panel]
    }

    private func hideEmailPanel(refresh: Bool = true) {
        guard let panel = emailPanel, !panel.isHidden else { return }
        panel.isHidden = true
        rowsStack.isHidden = false
        suggestionBar.isHidden = false
        refreshDragHandle(showsKeys: true)
        surface.passthroughs = keyPageViews
        if refresh { refreshSuggestions() }
    }

    private func makeEmailPanel() -> EmailPanel {
        let panel = EmailPanel()
        panel.isHidden = true
        panel.onClose = { [weak self] in self?.hideEmailPanel() }
        panel.onPick = { [weak self] email in
            guard let self = self else { return }
            self.feedback.keyDown()
            self.insertEmail(email)
            self.hideEmailPanel()
        }
        surface.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 3),
            panel.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -3),
            panel.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6),
            panel.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -4),
        ])
        emailPanel = panel
        return panel
    }

    // MARK: Popup

    private func showPopup(_ text: String, over key: KeyButton) {
        popup.show(text, key: key.convert(key.bounds, to: view),
                   keyRadius: key.layer.cornerRadius, in: view.bounds)
        view.bringSubviewToFront(popup)
    }

    private func hidePopup() { popup.isHidden = true }
}

// MARK: - Emoji list

extension KeyboardViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        emojiGroups.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        numberOfItemsInSection section: Int) -> Int {
        emojiGroups[section].items.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath)
        let group = emojiGroups[indexPath.section]
        let item = group.items[indexPath.item]
        if group.kind == .mine, indexPath.item == 0 {
            (cell as? EmojiCell)?.showAddButton(item)
        } else {
            (cell as? EmojiCell)?.show(item, isCombo: Self.isCombo(item))
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let view = collectionView.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: "header", for: indexPath)
        (view as? EmojiHeader)?.label.text = emojiGroups[indexPath.section].title
        return view
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: 22)
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = collectionView.bounds.width
        let columns: CGFloat = width > 500 ? 14 : 8
        let side = max(floor(width / columns), 30)
        let group = emojiGroups[indexPath.section]
        let item = group.items[indexPath.item]
        let isAdd = (group.kind == .mine && indexPath.item == 0)
        guard isAdd || Self.isCombo(item) else { return CGSize(width: side, height: 40) }
        // Combos take as many emoji cells as they need to fit, so the grid stays lined up.
        let font = UIFont.systemFont(ofSize: isAdd ? 15 : EmojiCell.comboFontSize,
                                     weight: isAdd ? .semibold : .regular)
        let needed = (item as NSString).size(withAttributes: [.font: font]).width + 14
        let cells = min(max(ceil(needed / side), 2), max(floor(width / side), 1))
        return CGSize(width: cells * side, height: 40)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        feedback.keyDown()
        let group = emojiGroups[indexPath.section]
        let value = group.items[indexPath.item]
        if group.kind == .mine, indexPath.item == 0 {
            if pickingKeySide == nil, comboDraft == nil { startCombo() }
            return
        }
        if comboToDelete != nil {
            cancelBanner()                      // tapping elsewhere drops the question
        } else if comboDraft != nil {
            comboDraft = (comboDraft ?? "") + value   // building a combo: add to it
            refreshEmojiBanner()
        } else if pickingKeySide != nil {
            finishPicking(value)
        } else {
            proxy.insertText(value)
            settings.addRecentEmoji(value)      // shows under Recently used next time
        }
    }

    /// More than one character: a combo such as "🔥🔥" or "ʕ•ᴥ•ʔ" (they can
    /// also appear in Recently used). A single emoji, even 👨‍👩‍👧, is one character.
    static func isCombo(_ item: String) -> Bool {
        item.count > 1
    }

    /// Keeps the category tab in step with the group being looked at.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === emojiList, let list = emojiList else { return }
        let probe = CGPoint(x: 10, y: list.contentOffset.y + 30)
        if let path = list.indexPathForItem(at: probe) {
            highlightEmojiTab(path.section)
        }
    }
}

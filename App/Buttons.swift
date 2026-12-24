import UIKit

/// Keys by SDL's numbers, which name places on a keyboard.
enum Key {
    static let w = 26, s = 22, a = 4, d = 7, one = 30, escape = 41, tab = 43, space = 44, up = 82, control = 224, shift = 225, alt = 226, rightShift = 229
    static let c = 6, e = 8, f = 9, q = 20, t = 23, slash = 56, f5 = 62
    /// Mouse buttons are negative.
    static let attack = -1, pick = -2, use = -3
    /// Opens the panel with everything that has no button of its own.
    static let more = 0
}

/// A button over the game. x, y: its middle, as parts of the screen.
struct GameButton: Hashable, Codable {
    var code: Int, label: String
    var x = 0.0, y = 0.0, size = 0.0
    /// Stays pressed until the next tap.
    var toggle = false

    /// The same places as in the launcher for Android.
    static let defaults = [
        GameButton(code: Key.space, label: t("Skok", "Jump"), x: 0.925, y: 0.76, size: 68),
        GameButton(code: Key.attack, label: t("Atak", "Attack"), x: 0.925, y: 0.50, size: 58),
        GameButton(code: Key.use, label: t("Użyj", "Use"), x: 0.835, y: 0.62, size: 58),
        GameButton(code: Key.shift, label: t("Kucaj", "Sneak"), x: 0.835, y: 0.86, size: 50, toggle: true),
        GameButton(code: Key.control, label: t("Bieg", "Run"), x: 0.055, y: 0.36, size: 50, toggle: true),
        GameButton(code: Key.e, label: t("Plecak", "Bag"), x: 0.945, y: 0.10, size: 46),
        GameButton(code: Key.escape, label: "II", x: 0.885, y: 0.10, size: 46),
        GameButton(code: Key.t, label: t("Czat", "Chat"), x: 0.825, y: 0.10, size: 46),
        GameButton(code: Key.f5, label: t("Widok", "View"), x: 0.765, y: 0.10, size: 46),
        GameButton(code: Key.q, label: t("Wyrzuć", "Drop"), x: 0.705, y: 0.10, size: 46),
        GameButton(code: Key.rightShift, label: "SC", x: 0.645, y: 0.10, size: 46),
        GameButton(code: Key.more, label: t("Więcej", "More"), x: 0.945, y: 0.27, size: 46),
        GameButton(code: Key.f, label: t("Zamień", "Swap"), x: 0.885, y: 0.27, size: 46),
        GameButton(code: Key.pick, label: t("Weź", "Pick"), x: 0.825, y: 0.27, size: 46),
        GameButton(code: Key.c, label: "Zoom", x: 0.765, y: 0.27, size: 46),
        GameButton(code: Key.tab, label: t("Gracze", "Players"), x: 0.705, y: 0.27, size: 46),
        GameButton(code: Key.slash, label: "/", x: 0.645, y: 0.27, size: 46),
    ]

    /// Everything the game and our mod do with a key, as they are set at first: the key, a short name, what it does.
    static let actions: [(code: Int, label: String, name: String)] = [
        (Key.attack, t("Atak", "Attack"), t("Atak / kopanie", "Attack / break")), (Key.use, t("Użyj", "Use"), t("Użyj / postaw", "Use / place")),
        (Key.pick, t("Weź", "Pick"), t("Weź blok", "Pick block")), (Key.space, t("Skok", "Jump"), t("Skok", "Jump")),
        (Key.shift, t("Kucaj", "Sneak"), t("Kucanie", "Sneak")), (Key.control, t("Bieg", "Run"), t("Bieg", "Sprint")),
        (Key.e, t("Plecak", "Bag"), t("Ekwipunek", "Inventory")), (Key.escape, "II", t("Pauza", "Pause")),
        (Key.t, t("Czat", "Chat"), t("Czat", "Chat")), (Key.q, t("Wyrzuć", "Drop"), t("Wyrzuć przedmiot", "Drop item")),
        (Key.f, t("Zamień", "Swap"), t("Zamień rękę", "Swap hands")), (Key.tab, t("Gracze", "Players"), t("Lista graczy", "Player list")),
        (Key.slash, "/", t("Komenda", "Command")), (Key.f5, t("Widok", "View"), t("Zmiana widoku", "Change view")),
        (15, t("Postęp", "Goals"), t("Postępy", "Advancements")), (19, t("Lista", "Social"), t("Interakcje z graczami", "Social interactions")),
        (10, t("Szybkie", "Quick"), t("Szybkie akcje", "Quick actions")), (58, t("Ukryj", "Hide"), t("Ukryj interfejs", "Hide the interface")),
        (59, t("Zrzut", "Shot"), t("Zrzut ekranu", "Screenshot")), (60, "F3", t("Informacje F3", "F3 info")),
        (Key.rightShift, "SC", t("Menu SlashClient", "SlashClient menu")), (Key.c, "Zoom", t("Przybliżenie", "Zoom")),
        (Key.alt, t("Rozejrzyj", "Freelook"), t("Rozglądanie (freelook)", "Freelook")), (25, t("Kamera", "Camera"), t("Odległość kamery", "Camera distance")),
        (18, t("Znajomi", "Friends"), t("Znajomi i czat", "Friends and chat")), (17, t("Emotki", "Emotes"), t("Emotki", "Emotes")),
        (16, t("Mapa", "Map"), t("Duża mapa", "Big map")), (5, t("Punkty", "Points"), t("Waypointy", "Waypoints")),
        (11, t("Styl", "Style"), t("Styl mapy dungeonu", "Dungeon map style")), (46, "+", t("Mapa: przybliż", "Map: zoom in")),
        (45, "−", t("Mapa: oddal", "Map: zoom out")), (65, t("Klip", "Clip"), t("Zapisz klip", "Save a clip")),
        (63, t("Powtórka", "Replay"), t("Powtórka", "Replay")), (66, t("Światło", "Light"), t("Poziom światła", "Light level")),
        (14, t("Blokada", "Lock"), t("Zablokuj slot paska", "Lock hotbar slot")),
    ]

    /// All a new button can press: the above, then every letter and F1 to F12.
    static let keys: [(code: Int, label: String, name: String)] = {
        var all = actions
        for i in 0..<26 {
            let c = String(UnicodeScalar(UInt8(65 + i)))
            all.append((4 + i, c, t("Klawisz \(c)", "Key \(c)")))
        }
        for i in 1...12 { all.append((57 + i, "F\(i)", t("Klawisz F\(i)", "Key F\(i)"))) }
        return all
    }()

    /// Whether the game that starts has our mod (TouchControls.start).
    nonisolated(unsafe) static var hud = true
    /// Only our mod knows these two; without it the panel still offers C, which other mods take for zooming.
    static var inGame: [GameButton] { hud ? saved : saved.filter { !($0.code == Key.rightShift && $0.label == "SC" || $0.code == Key.c && $0.label == "Zoom") } }

    /// What the "More" panel offers next to these buttons. Some work only while held, so from there they stay on until tapped again.
    static func rest(_ buttons: [GameButton]) -> [GameButton] {
        actions.filter { a in !buttons.contains { $0.code == a.code } }
            .map { GameButton(code: $0.code, label: $0.name, toggle: [Key.tab, Key.c, Key.alt].contains($0.code)) }
    }

    /// The player's own layout. The labels are saved with it, so they stay in the language they were made in.
    static var saved: [GameButton] {
        get { UserDefaults.standard.data(forKey: "buttons").flatMap { try? JSONDecoder().decode([GameButton].self, from: $0) } ?? defaults }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "buttons") }
    }

    /// The sides, where the camera is, stay free.
    @MainActor func centre(in view: UIView) -> CGPoint {
        let area = view.bounds.inset(by: UIEdgeInsets(top: 0, left: view.safeAreaInsets.left, bottom: 0, right: view.safeAreaInsets.right))
        return CGPoint(x: area.minX + x * area.width, y: y * area.height)
    }
}

/// How the buttons look.
struct ButtonLook: Codable, Equatable {
    enum Shape: String, Codable, CaseIterable { case round, rounded, square }
    enum Style: String, Codable, CaseIterable { case dark, light, outline, coloured }
    /// The colour of a pressed button; the outline and coloured styles wear it all the time.
    enum Colour: String, Codable, CaseIterable { case blue, red, green, purple, orange, pink }

    var shape = Shape.round, style = Style.dark, colour = Colour.blue
    /// In percent.
    var opacity = 60

    @MainActor static var saved = UserDefaults.standard.data(forKey: "buttonLook").flatMap { try? JSONDecoder().decode(ButtonLook.self, from: $0) } ?? ButtonLook() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "buttonLook") }
    }
}

extension ButtonLook.Shape {
    var label: String {
        switch self {
        case .round: t("Okrągłe", "Round")
        case .rounded: t("Zaokrąglone", "Rounded")
        case .square: t("Kwadratowe", "Square")
        }
    }
}

extension ButtonLook.Style {
    var label: String {
        switch self {
        case .dark: t("Ciemne", "Dark")
        case .light: t("Jasne", "Light")
        case .outline: t("Sam obrys", "Outline only")
        case .coloured: t("Kolorowe", "Coloured")
        }
    }
}

extension ButtonLook.Colour {
    private var all: (rgb: Int, label: String) {
        switch self {
        case .blue: (0x3B82F6, t("Niebieski", "Blue"))
        case .red: (0xDC2626, t("Czerwony", "Red"))
        case .green: (0x16A34A, t("Zielony", "Green"))
        case .purple: (0x9333EA, t("Fioletowy", "Purple"))
        case .orange: (0xEA580C, t("Pomarańczowy", "Orange"))
        case .pink: (0xDB2777, t("Różowy", "Pink"))
        }
    }
    var label: String { all.label }
    var color: UIColor { UIColor(red: CGFloat(all.rgb >> 16) / 255, green: CGFloat(all.rgb >> 8 & 255) / 255, blue: CGFloat(all.rgb & 255) / 255, alpha: 1) }
}

/// One button; the game and the editor share it, so the editor shows exactly what the game will.
final class ButtonView: UILabel {
    static let keyboard = "⌨"
    private static let dark = UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1)
    /// In the "More" panel, where every button is a wide one.
    private let cell: Bool
    private let symbol: Bool

    init(_ text: String, size: CGFloat, cell: Bool = false) {
        self.cell = cell
        symbol = text == Self.keyboard
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        self.text = text
        font = .systemFont(ofSize: cell ? 13 : size * 0.29, weight: .medium)
        textAlignment = .center
        numberOfLines = text.contains("\n") ? 2 : 1
        adjustsFontSizeToFitWidth = true
        minimumScaleFactor = 0.5
        layer.masksToBounds = true
        paint()
    }

    required init?(coder: NSCoder) { fatalError() }

    var on = false { didSet { if on != oldValue { paint() } } }
    /// Under the finger in the editor.
    var marked = false { didSet { if marked != oldValue { paint() } } }

    func has(_ point: CGPoint) -> Bool {
        let dx = abs(point.x - center.x), dy = abs(point.y - center.y)
        // the corners of a square button work too
        return (ButtonLook.saved.shape == .round ? hypot(dx, dy) : max(dx, dy)) <= bounds.width / 2
    }

    private func paint() {
        let look = ButtonLook.saved, alpha = CGFloat(look.opacity) / 100, color = look.colour.color
        let fill = on || look.style == .coloured ? color : look.style == .light ? .white : Self.dark
        // a pressed coloured button has nothing left to change but how solid it is
        backgroundColor = fill.withAlphaComponent(on && look.style == .coloured ? min(1, alpha + 0.3) : !on && look.style == .outline ? 0 : alpha * 0.75)
        textColor = (look.style == .light && !on ? Self.dark : .white).withAlphaComponent(min(1, alpha + 0.23))
        layer.borderWidth = marked ? 3 : look.style == .outline ? 2 : 1.2
        layer.borderColor = (marked ? .systemYellow : look.style == .outline ? color.withAlphaComponent(alpha) : UIColor(white: 1, alpha: alpha / 2)).cgColor
        layer.cornerRadius = cell ? 10 : look.shape == .round ? bounds.width / 2 : look.shape == .rounded ? bounds.width / 5 : 0
        // the letter is much too small in iOS's font
        if symbol, let image = UIImage(systemName: "keyboard", withConfiguration: UIImage.SymbolConfiguration(pointSize: bounds.width * 0.4)) {
            attributedText = NSAttributedString(attachment: NSTextAttachment(image: image.withTintColor(textColor, renderingMode: .alwaysOriginal)))
        }
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: bounds.height * 0.09, dy: 0)) }
}

/// The buttons as in the game: drag to move, tap one to change it, tap elsewhere for the menu.
final class ButtonEditor: UIViewController {
    private(set) var buttons = GameButton.saved
    private var views: [ButtonView] = []
    private let help = UILabel()
    private var dragged: Int?
    private var from = CGPoint.zero, moved = false

    static func open() {
        var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        let editor = ButtonEditor()
        editor.modalPresentationStyle = .fullScreen
        top?.present(editor, animated: true)
    }

    // the game is always played with the phone on its side
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.14, green: 0.27, blue: 0.18, alpha: 1)
        help.text = t("Przeciągnij przycisk, żeby go przesunąć. Dotknij go, żeby zmienić.\nDotknij pustego miejsca, żeby dodać przycisk albo skończyć.", "Drag a button to move it. Tap it to change it.\nTap an empty place to add a button or to finish.")
        help.numberOfLines = 2
        help.textAlignment = .center
        help.textColor = UIColor(white: 1, alpha: 0.8)
        help.font = .systemFont(ofSize: 15)
        view.addSubview(help)
        draw()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        help.frame = CGRect(x: 0, y: view.bounds.height * 0.40, width: view.bounds.width * 0.8, height: 44)
        for (b, v) in zip(buttons, views) { v.center = b.centre(in: view) }
    }

    private func draw() {
        for v in views { v.removeFromSuperview() }
        views = buttons.map { b in
            let v = ButtonView(b.label, size: b.size)
            // one of them drawn as pressed, so its colour can be seen here too
            v.on = b.code == Key.space
            v.center = b.centre(in: view)
            view.addSubview(v)
            return v
        }
    }

    private func changed() {
        GameButton.saved = buttons
        draw()
    }

    // ---- fingers

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { if let touch = touches.first { down(touch.location(in: view)) } }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { if let touch = touches.first { move(touch.location(in: view)) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { if let touch = touches.first { up(touch.location(in: view)) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        dragged = nil
        changed()
    }

    func down(_ point: CGPoint) {
        dragged = views.lastIndex { $0.has(point) }
        from = point
        moved = false
    }

    func move(_ point: CGPoint) {
        if hypot(point.x - from.x, point.y - from.y) > 10 { moved = true }
        guard moved, let i = dragged else { return }
        (buttons[i].x, buttons[i].y) = place(point)
        views[i].marked = true
        views[i].center = buttons[i].centre(in: view)
    }

    func up(_ point: CGPoint) {
        defer { dragged = nil }
        if moved { if dragged != nil { changed() } } else if let i = dragged { change(i) } else { menu(point) }
    }

    private func place(_ point: CGPoint) -> (Double, Double) {
        let left = view.safeAreaInsets.left, width = view.bounds.width - left - view.safeAreaInsets.right
        return (min(0.98, max(0.02, (point.x - left) / width)), min(0.96, max(0.04, point.y / view.bounds.height)))
    }

    // ---- questions

    private func ask(_ title: String?, _ items: [(String, UIAlertAction.Style, () -> Void)], cancel: String = t("Anuluj", "Cancel")) {
        let question = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        for (label, style, work) in items { question.addAction(UIAlertAction(title: label, style: style) { _ in work() }) }
        question.addAction(UIAlertAction(title: cancel, style: .cancel))
        present(question, animated: true)
    }

    private func pick<T: Equatable>(_ title: String, _ all: [T], _ field: WritableKeyPath<ButtonLook, T>, _ label: (T) -> String) {
        ask(title, all.map { one in
            ((ButtonLook.saved[keyPath: field] == one ? "✓ " : "") + label(one), .default, { [weak self] in
                ButtonLook.saved[keyPath: field] = one
                self?.draw()
            })
        })
    }

    private func menu(_ point: CGPoint) {
        ask(nil, [
            (t("Dodaj przycisk tutaj", "Add a button here"), .default, { [weak self] in
                self?.ask(t("Co ma robić?", "What should it do?"), GameButton.keys.map { key in (key.name, .default, { self?.add(key.code, key.label, point) }) })
            }),
            (t("Kształt przycisków", "Button shape"), .default, { [weak self] in self?.pick(t("Kształt przycisków", "Button shape"), ButtonLook.Shape.allCases, \.shape) { $0.label } }),
            (t("Styl przycisków", "Button style"), .default, { [weak self] in self?.pick(t("Styl przycisków", "Button style"), ButtonLook.Style.allCases, \.style) { $0.label } }),
            (t("Kolor przycisków", "Button colour"), .default, { [weak self] in self?.pick(t("Kolor przycisków", "Button colour"), ButtonLook.Colour.allCases, \.colour) { $0.label } }),
            (t("Przezroczystość", "Opacity"), .default, { [weak self] in self?.pick(t("Przezroczystość", "Opacity"), [20, 40, 60, 80, 100], \.opacity) { "\($0)%" } }),
            (t("Przywróć układ domyślny", "Back to the default layout"), .destructive, { [weak self] in
                self?.ask(t("Przywrócić układ domyślny? Twój zniknie.", "Go back to the default layout? Yours will be gone."), [(t("Przywróć", "Restore"), .destructive, {
                    self?.buttons = GameButton.defaults
                    self?.changed()
                })])
            }),
            (t("Gotowe", "Done"), .default, { [weak self] in self?.dismiss(animated: true) }),
        ])
    }

    func add(_ code: Int, _ label: String, _ point: CGPoint) {
        let (x, y) = place(point)
        buttons.append(GameButton(code: code, label: label, x: x, y: y, size: 50, toggle: code == Key.shift || code == Key.control))
        changed()
    }

    private func change(_ i: Int) {
        let b = buttons[i]
        var items: [(String, UIAlertAction.Style, () -> Void)] = [
            (t("Większy", "Bigger"), .default, { [weak self] in self?.set(i) { $0.size = min(120, $0.size + 10) } }),
            (t("Mniejszy", "Smaller"), .default, { [weak self] in self?.set(i) { $0.size = max(30, $0.size - 10) } }),
        ]
        // without "More" what has no button could not be reached at all
        if b.code != Key.more {
            items += [
                (b.toggle ? t("Działa tylko, gdy trzymasz", "Works only while held") : t("Włącza się i wyłącza dotknięciem", "A tap turns it on and off"), .default, { [weak self] in self?.set(i) { $0.toggle.toggle() } }),
                (t("Usuń", "Remove"), .destructive, { [weak self] in self?.remove(i) }),
            ]
        }
        ask(b.label, items)
    }

    func set(_ i: Int, _ what: (inout GameButton) -> Void) {
        what(&buttons[i])
        changed()
    }

    func remove(_ i: Int) {
        buttons.remove(at: i)
        changed()
    }
}

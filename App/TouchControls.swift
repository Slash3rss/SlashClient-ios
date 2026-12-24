import UIKit

/// What the buttons need from the game; the tests put their own in its place.
@MainActor protocol GameInput {
    /// The game holds the mouse: a world is on the screen and no menu.
    var world: Bool { get }
    /// Top and height of the text field that waits for typing.
    var field: (top: CGFloat, height: CGFloat)? { get }
    func key(_ code: Int, _ down: Bool)
    func button(_ number: Int, _ down: Bool)
    func at(_ point: CGPoint)
    func turn(_ dx: CGFloat, _ dy: CGFloat)
    func wheel(_ steps: Int)
    func keyboard(_ show: Bool)
}

struct SDLInput: GameInput {
    var world: Bool { input_world() }
    var field: (top: CGFloat, height: CGFloat)? {
        var top: Int32 = 0, height: Int32 = 0
        return input_field(&top, &height) ? (CGFloat(top), CGFloat(height)) : nil
    }
    func key(_ code: Int, _ down: Bool) { input_key(Int32(code), down) }
    func button(_ number: Int, _ down: Bool) { input_button(Int32(number), down) }
    func at(_ point: CGPoint) { input_move(Float(point.x), Float(point.y), false) }
    func turn(_ dx: CGFloat, _ dy: CGFloat) { input_move(Float(dx), Float(dy), true) }
    func wheel(_ steps: Int) { input_wheel(Float(steps)) }
    func keyboard(_ show: Bool) { input_keyboard(show) }
}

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
struct GameButton: Hashable {
    let code: Int, label: String
    var x = 0.0, y = 0.0, size = 0.0
    /// Stays pressed until the next tap.
    var toggle = false

    /// The same places as in the launcher for Android.
    static let shown = [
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

    /// What the "More" panel offers: the rest of what the game and our mod do with a key.
    static let rest = [
        GameButton(code: 15, label: t("Postępy", "Advancements")), GameButton(code: 19, label: t("Interakcje z graczami", "Social interactions")),
        GameButton(code: 10, label: t("Szybkie akcje", "Quick actions")), GameButton(code: 58, label: t("Ukryj interfejs", "Hide the interface")),
        GameButton(code: 59, label: t("Zrzut ekranu", "Screenshot")), GameButton(code: 60, label: t("Informacje F3", "F3 info")),
        // works only while held, so it stays on until tapped again
        GameButton(code: Key.alt, label: t("Rozglądanie (freelook)", "Freelook"), toggle: true), GameButton(code: 25, label: t("Odległość kamery", "Camera distance")),
        GameButton(code: 18, label: t("Znajomi i czat", "Friends and chat")), GameButton(code: 17, label: t("Emotki", "Emotes")),
        GameButton(code: 16, label: t("Duża mapa", "Big map")), GameButton(code: 5, label: t("Waypointy", "Waypoints")),
        GameButton(code: 11, label: t("Styl mapy dungeonu", "Dungeon map style")), GameButton(code: 46, label: t("Mapa: przybliż", "Map: zoom in")),
        GameButton(code: 45, label: t("Mapa: oddal", "Map: zoom out")), GameButton(code: 65, label: t("Zapisz klip", "Save a clip")),
        GameButton(code: 63, label: t("Powtórka", "Replay")), GameButton(code: 66, label: t("Poziom światła", "Light level")),
        GameButton(code: 14, label: t("Zablokuj slot paska", "Lock hotbar slot")),
    ]
}

/// How hot the phone is. iOS tells apps no degrees, only how much it holds the phone back.
extension ProcessInfo.ThermalState {
    var label: (text: String, color: UIColor) {
        switch self {
        case .nominal: (t("Telefon: chłodny", "Phone: cool"), .systemGreen)
        case .fair: (t("Telefon: ciepły", "Phone: warm"), .systemYellow)
        case .serious: (t("Telefon: gorący, zwalnia", "Phone: hot, slowed down"), .systemOrange)
        case .critical: (t("Telefon: bardzo gorący, zrób przerwę", "Phone: very hot, take a break"), .systemRed)
        @unknown default: ("", .white)
        }
    }
}

/// One round button, or a square one in the "More" panel.
private final class ButtonView: UILabel {
    static let keyboard = "⌨"

    init(_ text: String, size: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        self.text = text
        font = .systemFont(ofSize: size * 0.29, weight: .medium)
        textAlignment = .center
        numberOfLines = text.contains("\n") ? 2 : 1
        adjustsFontSizeToFitWidth = true
        minimumScaleFactor = 0.5
        textColor = UIColor(white: 1, alpha: 0.83)
        // the letter is much too small in iOS's font
        if text == Self.keyboard, let image = UIImage(systemName: "keyboard", withConfiguration: UIImage.SymbolConfiguration(pointSize: size * 0.4)) {
            attributedText = NSAttributedString(attachment: NSTextAttachment(image: image.withTintColor(textColor, renderingMode: .alwaysOriginal)))
        }
        layer.cornerRadius = size / 2
        layer.masksToBounds = true
        layer.borderWidth = 1.2
        layer.borderColor = UIColor(white: 1, alpha: 0.3).cgColor
        paint()
    }

    required init?(coder: NSCoder) { fatalError() }

    var on = false { didSet { paint() } }

    private func paint() {
        backgroundColor = (on ? UIColor(red: 0.23, green: 0.51, blue: 0.96, alpha: 1) : UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1)).withAlphaComponent(0.45)
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: bounds.height * 0.09, dy: 0)) }
}

/// Turns fingers into the game's mouse and keys, like the launcher for Android.
/// In a world: the left side walks, the right side looks around, a short tap there uses or places, holding breaks.
/// In menus: a tap clicks, a swipe scrolls, holding for a moment and then moving drags, a second finger is the right button.
/// In menus with the cursor on: a swipe moves the arrow and a tap anywhere clicks where the arrow is, holding drags,
/// two fingers scroll, and a tap with a second finger is the right button.
/// shortcut: the buttons cannot be moved or restyled yet; in the launcher for Android they can.
final class TouchControls: UIView {
    private enum Role { case walk, look, button, menu, second, none }

    private final class Finger {
        var role = Role.none
        var at: CGPoint
        var from: CGPoint
        var moved = false, holding = false, scrolling = false
        /// With the cursor: another finger is down next to this one.
        var two = false
        var button: GameButton?
        var hold: Timer?
        init(_ point: CGPoint) { at = point; from = point }
    }

    private static let hold = 0.3, press = 0.06, slop: CGFloat = 10
    private static let walkKeys = [Key.w, Key.s, Key.a, Key.d]
    private let game: GameInput
    /// The game's own rule needs the player's choice of interface size, 0 for the largest that fits.
    private let guiScale: () -> Int

    private var fingers: [Int: Finger] = [:]
    private var world = false, more = false, shiftClick = false, rightClick = false, typing = false
    private var chatMayOpen = Date.distantPast
    private var walking = [false, false, false, false]
    private var held = Set<GameButton>(), toggled = Set<GameButton>(), mouse = Set<Int>()
    private var hotbar = CGRect.zero, laidOut = CGSize.zero
    private var scrolled: CGFloat = 0
    private var touchpad = UserDefaults.standard.bool(forKey: "touchpad")
    private var arrow = CGPoint.zero, lastMove = 0.0
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    private let buttons = GameButton.shown.map { ($0, ButtonView($0.label, size: $0.size)) }
    private let menuKeys = ["Esc", ButtonView.keyboard, t("Prawy\nklik", "Right\nclick"), "Shift", "Tab", "↑", t("Kursor", "Cursor")].map { ButtonView($0, size: 38) }
    private let panel = UIView(), arrowView = UIView()
    private let cells = GameButton.rest.map { ($0, ButtonView($0.label, size: 44)) }
    private let heat = UILabel()
    private let stick = ButtonView("", size: 110), knob = ButtonView("", size: 44)

    init(game: GameInput, guiScale: @escaping () -> Int) {
        self.game = game
        self.guiScale = guiScale
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        knob.on = true
        panel.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 0.7)
        for (_, view) in cells {
            view.font = .systemFont(ofSize: 13, weight: .medium)
            view.layer.cornerRadius = 10
            panel.addSubview(view)
        }
        heat.font = .systemFont(ofSize: 11, weight: .semibold)
        heat.textAlignment = .right
        heat.shadowColor = UIColor(white: 0, alpha: 0.8)
        heat.shadowOffset = CGSize(width: 1, height: 1)
        addSubview(heat)
        let shape = CAShapeLayer(), path = UIBezierPath()
        // the tip is at 0, 0: exactly where the click lands
        path.move(to: .zero)
        for (x, y) in [(0, 17), (4, 13.2), (6.6, 19), (9.2, 17.9), (6.7, 12.2), (12, 12)] { path.addLine(to: CGPoint(x: x, y: y)) }
        path.close()
        shape.path = path.cgPath
        shape.fillColor = UIColor.white.cgColor
        shape.strokeColor = UIColor.black.cgColor
        shape.setAffineTransform(CGAffineTransform(scaleX: 1.2, y: 1.2))
        arrowView.layer.addSublayer(shape)
        for view in buttons.map(\.1) + menuKeys + [stick, knob, panel, arrowView] { addSubview(view) }
        show()
    }

    required init?(coder: NSCoder) { fatalError() }

    // ---- over the game's window

    /// Puts the buttons over the game as soon as it has a window, and follows it from there: it asks the game a few times a second whether a menu is open.
    static func start(_ install: Install) {
        let controls = TouchControls(game: SDLInput()) {
            let line = (try? String(contentsOf: install.options, encoding: .utf8))?.split(whereSeparator: \.isNewline).first { $0.hasPrefix("guiScale:") }
            return line.flatMap { Int($0.dropFirst(9)) } ?? 0
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { controls.leave() } }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in input_away(true) }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            print("back in the app")
            input_away(false)
        }
        every(0.05) {
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            guard let window = windows.first(where: { $0.rootViewController.map { NSStringFromClass(type(of: $0)) } == "SDL_uikitviewcontroller" }) else { return }
            if window.subviews.last !== controls { window.addSubview(controls) }
            if controls.frame != window.bounds { controls.frame = window.bounds }
            controls.watch()
        }
    }

    /// The game opens its pause menu, which also saves the world, and has a moment to draw it before it must stand still.
    private func leave() {
        print("the player leaves the app")
        letGo()
        if world { tap(Key.escape) }
        after(0.25) { if UIApplication.shared.applicationState != .active { input_away(true) } }
    }

    /// Timers run also while a finger is down, and inside the game's own loop.
    private static func every(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        RunLoop.main.add(Timer(timeInterval: seconds, repeats: true) { _ in MainActor.assumeIsolated(work) }, forMode: .common)
    }

    @discardableResult
    private func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated(work) }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    func watch(_ thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState) {
        let now = thermal.label
        if heat.text != now.text { (heat.text, heat.textColor) = now }
        watchGame()
    }

    private func watchGame() {
        let now = game.world
        if now != world {
            letGo()
            world = now
            if now { measureHotbar() } else {
                chatMayOpen = Date(timeIntervalSinceNow: 1.5)
                centreArrow()
            }
            show()
        }
        guard !now, let field = game.field else {
            if typing { keyboard(false) }
            return
        }
        // the chat's field, at the bottom; other screens that open from a world have theirs higher and wait for a tap
        if !typing, chatMayOpen > Date(), field.top > bounds.height * 0.8 {
            chatMayOpen = .distantPast
            keyboard(true)
        }
    }

    private func keyboard(_ show: Bool) {
        typing = show
        game.keyboard(show)
    }

    /// After a tap: the keyboard comes when the tap landed in the text field that is waiting.
    private func keyboardAfterTap(_ y: CGFloat) {
        after(0.15) { [weak self] in
            guard let self, !world, let field = game.field, y > field.top - 14, y < field.top + field.height + 14 else { return }
            keyboard(true)
        }
    }

    /// SDL moves the game's picture up when the keyboard would cover the text field.
    private func inGame(_ point: CGPoint) -> CGPoint { convert(point, to: window?.rootViewController?.view ?? self) }

    // ---- where everything is

    /// Where the game itself puts the mouse when a menu opens.
    private func centreArrow() { arrow = CGPoint(x: bounds.midX, y: bounds.midY) }

    override func layoutSubviews() {
        super.layoutSubviews()
        if laidOut != bounds.size {
            laidOut = bounds.size
            centreArrow()
            arrowView.center = arrow
        }
        // the sides, where the camera is, stay free
        let area = bounds.inset(by: UIEdgeInsets(top: 0, left: safeAreaInsets.left, bottom: 0, right: safeAreaInsets.right))
        for (b, view) in buttons { view.center = CGPoint(x: area.minX + b.x * area.width, y: b.y * bounds.height) }
        // three above and three below the camera, so the game's menus keep the rest of the screen
        for (i, view) in menuKeys.enumerated() { view.center = CGPoint(x: 26, y: bounds.midY + CGFloat(i < 3 ? i * 40 - 166 : i * 40 - 34)) }
        // the edge has room for six: the cursor's is across from "Right click"
        menuKeys[6].center = CGPoint(x: bounds.width - 26, y: menuKeys[2].center.y)
        panel.frame = bounds
        // the free corner under "Jump"
        heat.frame = CGRect(x: area.maxX - 230, y: bounds.height - 24, width: 220, height: 16)
        let columns = 5, width = min(150, (area.width - 20) / CGFloat(columns)), rows = (cells.count + columns - 1) / columns
        for (i, cell) in cells.enumerated() {
            let left = area.midX - width * CGFloat(columns) / 2 + CGFloat(i % columns) * width, top = bounds.midY - CGFloat(rows * 44) / 2 + CGFloat(i / columns * 44)
            cell.1.frame = CGRect(x: left, y: top, width: width, height: 44).insetBy(dx: 3, dy: 3)
        }
        measureHotbar()
    }

    /// How many of the screen's dots one dot of the game's interface takes, by the game's own rule.
    static func guiScale(_ width: CGFloat, _ height: CGFloat, wanted: Int) -> CGFloat {
        var gui = 1
        while gui != wanted, width / CGFloat(gui + 1) >= 320, height / CGFloat(gui + 1) >= 240 { gui += 1 }
        return CGFloat(gui)
    }

    private func measureHotbar() {
        let dots = window?.screen.scale ?? 3
        let one = Self.guiScale((bounds.width * dots).rounded(), (bounds.height * dots).rounded(), wanted: guiScale()) / dots
        hotbar = CGRect(x: bounds.midX - 91 * one, y: bounds.height - 23 * one, width: 182 * one, height: 23 * one)
    }

    private func show() {
        for (b, view) in buttons {
            view.isHidden = !world || more
            // "More" is lit while something from its panel stays on
            view.on = held.contains(b) || toggled.contains(b) || b.code == Key.more && toggled.contains { GameButton.rest.contains($0) }
        }
        for (i, view) in menuKeys.enumerated() {
            view.isHidden = world
            view.on = i == 2 && rightClick || i == 3 && shiftClick || i == 6 && touchpad
        }
        panel.isHidden = !world || !more
        heat.isHidden = !world || more
        arrowView.isHidden = world || !touchpad
        arrowView.center = arrow
        for (b, view) in cells { view.on = toggled.contains(b) }
        let walk = fingers.values.first { $0.role == .walk }
        stick.isHidden = walk == nil
        knob.isHidden = walk == nil
        if let walk {
            let dx = walk.at.x - walk.from.x, dy = walk.at.y - walk.from.y, near = min(1, 40 / max(1, hypot(dx, dy)))
            stick.center = walk.from
            knob.center = CGPoint(x: walk.from.x + dx * near, y: walk.from.y + dy * near)
        }
    }

    // ---- fingers

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { for touch in touches { down(ObjectIdentifier(touch).hashValue, touch.location(in: self)) } }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { for touch in touches { move(ObjectIdentifier(touch).hashValue, touch.location(in: self)) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { for touch in touches { up(ObjectIdentifier(touch).hashValue, click: true) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { for touch in touches { up(ObjectIdentifier(touch).hashValue, click: false) } }

    func down(_ id: Int, _ point: CGPoint) {
        let f = Finger(point)
        fingers[id] = f
        defer { show() }
        if !world { return menuDown(f) }
        if more { return moreDown(point) }
        if let (b, _) = buttons.last(where: { hypot($0.1.center.x - point.x, $0.1.center.y - point.y) <= $0.0.size / 2 }) {
            f.role = .button
            f.button = b
            press(b)
        } else if hotbar.contains(point) {
            tap(Key.one + min(8, Int((point.x - hotbar.minX) / hotbar.width * 9)))
            haptic.impactOccurred()
        } else if point.x < bounds.width * 0.45, !fingers.values.contains(where: { $0.role == .walk }) {
            f.role = .walk
        } else if !fingers.values.contains(where: { $0.role == .look }) {
            f.role = .look
            f.hold = after(Self.hold) { [weak self, weak f] in if let f { self?.startHold(f) } }
        }
    }

    func move(_ id: Int, _ point: CGPoint) {
        guard let f = fingers[id] else { return }
        let dx = point.x - f.at.x, dy = point.y - f.at.y
        if !f.moved, hypot(point.x - f.from.x, point.y - f.from.y) > Self.slop {
            f.moved = true
            if f.role != .menu { f.hold?.invalidate() }
        }
        f.at = point
        switch f.role {
        case .walk:
            let dead: CGFloat = 14
            walk([point.y < f.from.y - dead, point.y > f.from.y + dead, point.x < f.from.x - dead, point.x > f.from.x + dead])
            show()
        case .look: turn(dx, dy)
        // the finger on "attack" or "use" can aim at the same time
        case .button: if f.button!.code < 0, f.moved { turn(dx, dy) }
        case .menu: if touchpad { padMove(f, dx, dy) } else { menuMove(f, dy) }
        case .second, .none: break
        }
    }

    func up(_ id: Int, click: Bool) {
        guard let f = fingers.removeValue(forKey: id) else { return }
        f.hold?.invalidate()
        switch f.role {
        case .walk: walk([false, false, false, false])
        case .button: release(f.button!)
        case .look:
            if f.holding { press(mouse: 1, false) } else if click, !f.moved {
                press(mouse: 3, true)
                // long enough for the game to see it as a press
                after(Self.press) { [weak self] in self?.press(mouse: 3, false) }
            }
        case .menu: if touchpad { padUp(f, click) } else { menuUp(f, click) }
        case .second: if let first = fingers.values.first(where: { $0.two }) { padSecondUp(first, click) }
        case .none: break
        }
        show()
    }

    private func startHold(_ f: Finger) {
        if f.role == .look {
            f.holding = true
            haptic.impactOccurred()
            press(mouse: 1, true)
        } else if f.role == .menu, !f.scrolling {
            f.holding = true
            haptic.impactOccurred()
            if touchpad {
                game.at(inGame(arrow))
                return press(mouse: menuButton, true)
            }
            game.at(inGame(f.from))
            press(mouse: menuButton, true)
            game.at(inGame(f.at))
        }
    }

    /// Releases everything held, so nothing stays pressed when a menu opens or the player leaves.
    func letGo() {
        for f in fingers.values {
            f.hold?.invalidate()
            f.role = .none
        }
        walk([false, false, false, false])
        for b in held.union(toggled) where b.code > 0 { game.key(b.code, false) }
        if shiftClick { game.key(Key.shift, false) }
        for number in mouse { game.button(number, false) }
        held = []
        toggled = []
        mouse = []
        more = false
        shiftClick = false
        rightClick = false
        show()
    }

    // ---- in a world

    private func press(_ b: GameButton) {
        haptic.impactOccurred()
        if b.code == Key.more { more = true } else if toggled.remove(b) != nil { set(b, false) } else {
            if b.toggle { toggled.insert(b) } else { held.insert(b) }
            set(b, true)
        }
    }

    private func release(_ b: GameButton) { if held.remove(b) != nil { set(b, false) } }

    private func set(_ b: GameButton, _ down: Bool) { if b.code < 0 { press(mouse: -b.code, down) } else { game.key(b.code, down) } }

    private func moreDown(_ point: CGPoint) {
        more = false
        guard let (b, _) = cells.first(where: { $0.1.frame.contains(point) }) else { return }
        press(b)
        if !b.toggle {
            after(Self.press) { [weak self] in
                self?.release(b)
                self?.show()
            }
        }
    }

    /// The same speed as on Android, where the game counts the screen's dots and not points.
    private func turn(_ dx: CGFloat, _ dy: CGFloat) { game.turn(dx * 3, dy * 3) }

    private func walk(_ now: [Bool]) {
        for i in 0..<4 where now[i] != walking[i] {
            walking[i] = now[i]
            game.key(Self.walkKeys[i], now[i])
        }
    }

    // ---- in menus

    private var menuButton: Int { rightClick ? 3 : 1 }

    private func menuDown(_ f: Finger) {
        if let key = menuKeys.firstIndex(where: { hypot($0.center.x - f.at.x, $0.center.y - f.at.y) < 20 }) {
            haptic.impactOccurred()
            switch key {
            case 0: tap(Key.escape)
            case 1: keyboard(!typing)
            case 2: rightClick.toggle()
            case 3:
                shiftClick.toggle()
                game.key(Key.shift, shiftClick)
            // finishes a command, and brings back what was written before
            case 4: tap(Key.tab)
            case 5: tap(Key.up)
            default:
                // a finger that is already down goes on as it started, not half in the other way
                for other in fingers.values where other !== f {
                    other.hold?.invalidate()
                    other.role = .none
                }
                for number in mouse { press(mouse: number, false) }
                touchpad.toggle()
                UserDefaults.standard.set(touchpad, forKey: "touchpad")
                if touchpad { game.at(inGame(arrow)) }
            }
            return
        }
        if let first = fingers.values.first(where: { $0 !== f && $0.role == .menu }) {
            if touchpad { return padSecondDown(first, f) }
            // a second finger is the right mouse button, where it touches
            if first.holding { press(mouse: menuButton, false) }
            first.hold?.invalidate()
            first.role = .none
            game.at(inGame(f.at))
            click(3)
            return
        }
        f.role = .menu
        if !touchpad { game.at(inGame(f.at)) }
        f.hold = after(Self.hold) { [weak self, weak f] in if let f { self?.startHold(f) } }
    }

    private func menuMove(_ f: Finger, _ dy: CGFloat) {
        if f.holding { return game.at(inGame(f.at)) }
        guard f.moved else { return }
        if !f.scrolling {
            f.scrolling = true
            scrolled = 0
            f.hold?.invalidate()
        }
        // the wheel stays over the list the finger started on
        wheel(dy)
    }

    private func wheel(_ dy: CGFloat) {
        scrolled += dy / 22
        let steps = Int(scrolled)
        if steps != 0 {
            scrolled -= CGFloat(steps)
            game.wheel(steps)
        }
    }

    private func menuUp(_ f: Finger, _ isClick: Bool) {
        if f.holding {
            game.at(inGame(f.at))
            press(mouse: menuButton, false)
        } else if isClick, !f.scrolling {
            game.at(inGame(f.at))
            click(menuButton)
            keyboardAfterTap(inGame(f.at).y)
        }
    }

    // ---- in menus with the cursor

    private func padMove(_ f: Finger, _ dx: CGFloat, _ dy: CGFloat) {
        let now = CACurrentMediaTime(), milliseconds = min(50, max(4, (now - lastMove) * 1000))
        lastMove = now
        // a finger never lies quite still: until it really moves, the arrow must not slip off a small button
        guard f.moved || f.holding else { return }
        f.hold?.invalidate()
        if f.two { return wheel(dy) }
        // a slow finger aims, a quick one crosses the screen
        let gain = min(2.4, 0.6 + hypot(dx, dy) / milliseconds * 1.2)
        arrow = CGPoint(x: min(bounds.width - 1, max(0, arrow.x + dx * gain)), y: min(bounds.height - 1, max(0, arrow.y + dy * gain)))
        game.at(inGame(arrow))
        show()
    }

    private func padUp(_ f: Finger, _ isClick: Bool) {
        if f.holding { press(mouse: menuButton, false) } else if isClick, !f.moved {
            clickAtArrow(f.two ? 3 : menuButton)
            keyboardAfterTap(inGame(arrow).y)
        }
    }

    private func padSecondDown(_ first: Finger, _ second: Finger) {
        // while something is dragged, a second finger changes nothing
        guard !first.holding, !first.two else { return }
        first.hold?.invalidate()
        second.role = .second
        first.two = true
        first.moved = false
        first.from = first.at
        scrolled = 0
    }

    private func padSecondUp(_ first: Finger, _ isClick: Bool) {
        if isClick, !first.moved { clickAtArrow(3) }
        // the finger that stays moves the arrow again, and does not click when it goes
        first.two = false
        first.moved = true
    }

    private func clickAtArrow(_ number: Int) {
        game.at(inGame(arrow))
        click(number)
    }

    // ---- what the game gets

    private func press(mouse number: Int, _ down: Bool) {
        // a menu that opened in between has already let go of it
        guard down ? mouse.insert(number).inserted : mouse.remove(number) != nil else { return }
        game.button(number, down)
    }

    private func click(_ number: Int) {
        press(mouse: number, true)
        press(mouse: number, false)
    }

    private func tap(_ code: Int) {
        game.key(code, true)
        game.key(code, false)
    }
}

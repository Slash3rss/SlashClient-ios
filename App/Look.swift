import SwiftUI

// The look of the launcher on a PC and on Android: the same colours, glass panels, glows and sky.
extension Color {
    init(hex: UInt32, _ alpha: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: alpha)
    }

    static var back: Color { Dress.shared.paper.back }
    static var panel: Color { Dress.shared.paper.panel }
    static var ink: Color { Dress.shared.paper.ink }
    static var muted: Color { Dress.shared.paper.muted }
    static var faint: Color { Dress.shared.paper.faint }
    static var bad: Color { Dress.shared.paper.bad }
    static var good: Color { Dress.shared.paper.good }
    static var gold: Color { Dress.shared.paper.gold }
    static var glass: Color { Dress.shared.paper.glass }
    static var glassEdge: Color { Dress.shared.paper.edge }
    static var well: Color { Dress.shared.paper.well }
    static var shine: Color { Dress.shared.paper.shine }
}

extension Font {
    /// Grows with the text size chosen in iOS.
    static func outfit(_ size: Double, bold: Bool = false) -> Font { .custom(bold ? "Outfit-Bold" : "Outfit-Medium", size: size) }
}

/// Font Awesome's signs, the same as on a PC.
enum Sign {
    static let controls = "\u{f11b}", settings = "\u{f013}", user = "\u{f007}", back = "\u{f053}", down = "\u{f078}", take = "\u{f56f}"
    static let share = "\u{f1e0}", fps = "\u{f0e4}", memory = "\u{f538}", look = "\u{f245}", shader = "\u{f185}", palette = "\u{f53f}", profiles = "\u{f5fd}"
    static let mods = "\u{f12e}", delete = "\u{f1f8}", add = "\u{f067}", search = "\u{f002}", undo = "\u{f2ea}", edit = "\u{f304}", done = "\u{f00c}"
    static let update = "\u{f0aa}", refresh = "\u{f2f1}", stats = "\u{e473}", console = "\u{f120}", key = "\u{f084}", phone = "\u{f3cf}"
    static let worlds = "\u{f7a2}", gallery = "\u{f302}", backup = "\u{f187}", export = "\u{f56e}", play = "\u{f04b}", datapack = "\u{f1b3}", modpack = "\u{f466}", list = "\u{f03a}"
    static let servers = "\u{f233}", skin = "\u{f553}", cape = "\u{f024}", copy = "\u{f0c5}", web = "\u{f0ac}", chat = "\u{f086}", vote = "\u{f164}", star = "\u{f005}", link = "\u{f0c1}", licences = "\u{f24e}", picture = "\u{f03e}", more = "\u{f142}"
    static let storage = "\u{f0a0}", bug = "\u{f188}"
    static let store = "\u{f54e}", benchmark = "\u{f625}", faster = "\u{f0e7}", version = "\u{f362}", builds = "\u{f126}", channel = "#", kick = "\u{f503}", configs = "\u{f31c}"
    static let language = "\u{f1ab}", offline = "\u{f21b}", cloud = "\u{f0c2}", guide = "\u{e2ca}", streams = "\u{f519}", resolution = "\u{e163}", heat = "\u{f2c9}"
    /// These two are in a font of their own.
    static let microsoft = "\u{f3ca}", discord = "\u{f392}"
    static let friends = "\u{f500}", group = "\u{f0c0}", invite = "\u{f234}", block = "\u{f05e}", send = "\u{f1d8}", close = "\u{f00d}", signOut = "\u{f2f5}"
    static let eraser = "\u{f12d}", fill = "\u{f575}", dropper = "\u{f1fb}", redo = "\u{f2f9}", receipt = "\u{f543}", download = "\u{f019}"
}

struct Icon: View {
    let sign: String
    var color = Color.faint
    var size = 15.0
    var body: some View { Text(sign).font(.custom([Sign.microsoft, Sign.discord].contains(sign) ? "FontAwesome7Brands-Regular" : "FontAwesome7Free-Solid", size: size)).foregroundStyle(color).accessibilityHidden(true) }
}

/// The colours in use: of a theme (Themes) or of the time of year; those days are the same as on a PC and on Android.
struct Season {
    let logo: String, accent: Color, light: Color, dark: Color, button: [Color], brand: [Color], orbs: [Color], stars: Color
    var snow = false
    var paper = Paper.dark

    static let usual = Season(
        logo: "logo", accent: Color(hex: 0x3B82F6), light: Color(hex: 0x60A5FA), dark: Color(hex: 0x1D4ED8), button: [Color(hex: 0x1E6FF5), Color(hex: 0x1D4ED8)],
        brand: [Color(hex: 0x60A5FA), Color(hex: 0x3B82F6), Color(hex: 0x1D4ED8)], orbs: [Color(hex: 0x2563EB, 0.15), Color(hex: 0x7C3AED, 0.15), Color(hex: 0x60A5FA, 0.15)], stars: .white)
    static let halloween = Season(
        logo: "logo_halloween", accent: Color(hex: 0xF97316), light: Color(hex: 0xFB923C), dark: Color(hex: 0xC2410C), button: [Color(hex: 0xF97316), Color(hex: 0x9333EA)],
        brand: [Color(hex: 0xFB923C), Color(hex: 0xF97316), Color(hex: 0x9333EA)], orbs: [Color(hex: 0xEA580C, 0.15), Color(hex: 0x7E22CE, 0.22), Color(hex: 0xF59E0B, 0.15)], stars: Color(hex: 0xFDBA74))
    static let independence = Season(
        logo: "logo_independence", accent: Color(hex: 0xDC2626), light: Color(hex: 0xF87171), dark: Color(hex: 0xB91C1C), button: [Color(hex: 0xEF4444), Color(hex: 0xB91C1C)],
        brand: [Color(hex: 0xF8FAFC), Color(hex: 0xF8FAFC), Color(hex: 0xDC2626)], orbs: [Color(hex: 0xDC2626, 0.15), Color(hex: 0xF8FAFC, 0.12), Color(hex: 0xEF4444, 0.15)], stars: Color(hex: 0xFECACA))
    static let christmas = Season(
        logo: "logo_christmas", accent: Color(hex: 0xDC2626), light: Color(hex: 0xF87171), dark: Color(hex: 0x991B1B), button: [Color(hex: 0xC81E1E), Color(hex: 0x166534)],
        brand: [Color(hex: 0xF87171), Color(hex: 0xDC2626), Color(hex: 0x22C55E)], orbs: [Color(hex: 0xDC2626, 0.15), Color(hex: 0x15803D, 0.26), Color(hex: 0xEAB308, 0.18)], stars: Color(hex: 0xF1F5F9), snow: true)
    static let newYear = Season(
        logo: "logo_newyear", accent: Color(hex: 0xEAB308), light: Color(hex: 0xFDE047), dark: Color(hex: 0xA16207), button: [Color(hex: 0xA16207), Color(hex: 0x854D0E)],
        brand: [Color(hex: 0xFEF9C3), Color(hex: 0xFACC15), Color(hex: 0xCA8A04)], orbs: [Color(hex: 0x1E3A8A, 0.5), Color(hex: 0xEAB308, 0.16), Color(hex: 0x6D28D9, 0.22)], stars: Color(hex: 0xFEF08A))

    static func of(_ date: Date) -> Season? {
        let day = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        switch day.month! * 100 + day.day! {
        case 1025...1102: return halloween
        case 1108...1112: return independence
        case 1206...1226: return christmas
        case 1230...1231, 101...102: return newYear
        default: return nil
        }
    }
}

extension View {
    func glass(_ radius: Double = 16, fill: Color = .glass, edge: Color = .glassEdge) -> some View {
        background(fill, in: .rect(cornerRadius: radius)).overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(edge)).contentShape(.rect(cornerRadius: radius))
    }
}

/// The page's background: three soft glows and stars, or at Christmas falling snow.
struct Sky: View {
    @Environment(Launcher.self) private var app
    @Environment(\.accessibilityReduceMotion) private var calm

    private struct Star { let x, y, size, phase, speed: Double }
    private static let stars: [Star] = {
        var seed: UInt64 = 7
        func next() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 33) / Double(UInt64(1) << 31)
        }
        return (0..<70).map { _ in Star(x: next(), y: next(), size: 0.5 + next() * 1.3, phase: next(), speed: 0.3 + next() * 0.7) }
    }()

    var body: some View {
        let look = app.look
        ZStack {
            Color.back
            Canvas { canvas, size in
                let glows: [(Color, CGPoint, Double)] = [
                    (look.orbs[0], CGPoint(x: size.width * 0.05, y: 0), 380), (look.orbs[1], CGPoint(x: size.width, y: size.height), 460),
                    (look.orbs[2], CGPoint(x: size.width * 0.7, y: size.height * 0.45), 270),
                ]
                for (color, at, radius) in glows {
                    let shape = Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2))
                    canvas.fill(shape, with: .radialGradient(Gradient(colors: [color, color.opacity(0.55), color.opacity(0)]), center: at, startRadius: 0, endRadius: radius))
                }
            }
            // the game covers the launcher but does not end it
            TimelineView(.animation(minimumInterval: 1 / 30, paused: calm || app.calm || app.playing)) { time in
                let now = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                Canvas { canvas, size in
                    for s in Self.stars {
                        var at = CGPoint(x: s.x * size.width, y: s.y * size.height), radius = s.size, shine = 0.75
                        if look.snow {
                            at.y = (s.y + now * 0.03 * (0.5 + s.speed)).truncatingRemainder(dividingBy: 1) * size.height
                            at.x += sin(now * s.speed + s.phase * 6) * 0.012 * size.width
                            radius *= 1.5
                        } else {
                            shine = 0.25 + 0.55 * (0.5 + 0.5 * sin(now * s.speed * 2 + s.phase * 2 * .pi))
                        }
                        canvas.fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)), with: .color(look.stars.opacity(shine)))
                    }
                }
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }
}

/// Coloured lights on a cord across the top.
struct Lights: View {
    @Environment(Launcher.self) private var app
    @Environment(\.accessibilityReduceMotion) private var calm
    private static let bulbs = [0xEF4444, 0xFACC15, 0x22C55E, 0x3B82F6, 0xF97316, 0xE879F9].map { Color(hex: $0) }

    var body: some View {
        let still = calm || app.calm || app.playing
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
            let now = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            Canvas { canvas, size in
                let swags = max(2, Int(size.width / 190)), wide = size.width / Double(swags), deep = 15.0
                var cord = Path()
                cord.move(to: .zero)
                for i in 0..<swags { cord.addQuadCurve(to: CGPoint(x: wide * Double(i + 1), y: 0), control: CGPoint(x: wide * (Double(i) + 0.5), y: deep * 2)) }
                canvas.stroke(cord, with: .color(Color(hex: 0x334155)), lineWidth: 1.2)
                for i in 0..<(swags * 9) {
                    let x = wide / 9 * (Double(i) + 0.5), s = x.truncatingRemainder(dividingBy: wide) / wide
                    let shine = still ? 1 : 0.35 + 0.65 * (0.5 + 0.5 * sin((now + Double(i) * 0.37) * 2.6))
                    canvas.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: 4 * deep * s * (1 - s) + 2, width: 5, height: 8)), with: .color(Self.bulbs[i % 6].opacity(shine)))
                }
            }
        }
        .frame(height: 28).allowsHitTesting(false).accessibilityHidden(true)
    }
}

// ---- parts of the pages

struct Brand: View {
    @Environment(Launcher.self) private var app
    let text: Double
    var body: some View {
        (Text("Slash").foregroundStyle(Color.ink) + Text("Client").foregroundStyle(LinearGradient(colors: app.look.brand, startPoint: .leading, endPoint: .trailing))).font(.outfit(text, bold: true))
    }
}

struct Title: View {
    let text: String
    var size = 28.0
    var body: some View {
        Text(text).font(.outfit(size, bold: true))
            .foregroundStyle(LinearGradient(stops: [.init(color: Dress.shared.paper.light ? .ink : .white, location: 0.3), .init(color: .muted, location: 1)], startPoint: .leading, endPoint: .trailing))
            .accessibilityAddTraits(.isHeader)
    }
}

struct Note: View {
    let text: String
    var color = Color.muted
    init(_ text: String, _ color: Color = .muted) { self.text = text; self.color = color }
    var body: some View { Text(text).font(.outfit(13)).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading) }
}

struct Card<Content: View>: View {
    var edge = Color.glassEdge
    @ViewBuilder let content: Content
    var body: some View { VStack(alignment: .leading, spacing: 12) { content }.frame(maxWidth: .infinity, alignment: .leading).padding(18).glass(edge: edge) }
}

struct Heading: View {
    @Environment(Launcher.self) private var app
    let sign: String, title: String
    var body: some View {
        HStack(spacing: 12) {
            Icon(sign: sign, color: app.look.light, size: 17)
            Text(title).font(.outfit(17, bold: true)).accessibilityAddTraits(.isHeader)
        }
    }
}

/// A row that leads somewhere or does something.
struct Item: View {
    @Environment(Launcher.self) private var app
    let sign: String, title: String, note: String
    /// In place of the sign, when there is one.
    var picture: UIImage? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                if let picture { Image(uiImage: picture).resizable().interpolation(.none).frame(width: 36, height: 36).clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true) } else {
                    Icon(sign: sign, color: app.look.light, size: 18).frame(width: 22)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.outfit(16, bold: true))
                    if !note.isEmpty { Text(note).font(.outfit(13)).foregroundStyle(Color.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 14).glass()
        }
        .buttonStyle(Pressed())
    }
}

struct Pressed: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(!on ? 0.4 : configuration.isPressed ? 0.6 : 1) }
}

/// A tile of the menu.
struct Tile: View {
    @Environment(Launcher.self) private var app
    let sign: String, title: String, on: Bool
    let action: () -> Void
    var body: some View {
        let look = app.look
        let fill = on ? [look.accent.opacity(0.18), look.dark.opacity(0.06)] : [Color.shine.opacity(0.02)]
        Button(action: action) {
            HStack(spacing: 12) {
                Icon(sign: sign, color: on ? look.light : .faint, size: 16).frame(width: 22)
                Text(title).font(.outfit(16, bold: true)).foregroundStyle(on ? Color.ink : Color.muted).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? look.accent.opacity(0.35) : Color.glassEdge)).contentShape(.rect)
        }
        .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The main button of a panel.
struct Primary: View {
    @Environment(Launcher.self) private var app
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.outfit(17, bold: true)).tracking(1).foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal, 24).frame(maxWidth: .infinity, minHeight: 54)
                .background(LinearGradient(colors: app.look.button, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(Pressed())
    }
}

/// A small button with only words.
struct Small: View {
    let title: String, color: Color
    let action: () -> Void
    init(_ title: String, _ color: Color = .ink, action: @escaping () -> Void) { self.title = title; self.color = color; self.action = action }
    var body: some View {
        Button(action: action) { Text(title).font(.outfit(14, bold: true)).foregroundStyle(color).padding(.horizontal, 16).frame(minHeight: 44).glass(10, fill: .well) }.buttonStyle(Pressed())
    }
}

/// A small button with only a sign; `name` is for VoiceOver.
struct Tool: View {
    let sign: String, name: String
    var color = Color.muted
    let action: () -> Void
    var body: some View { Button(action: action) { Icon(sign: sign, color: color).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(Pressed()).accessibilityLabel(name) }
}

/// Puts parts next to each other, and in the next row those that do not fit.
struct Flow: Layout {
    private func places(_ width: Double, _ parts: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x = 0.0, y = 0.0, high = 0.0, wide = 0.0, points: [CGPoint] = []
        for part in parts {
            let size = part.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += high + 8
                high = 0
            }
            points.append(CGPoint(x: x, y: y))
            wide = max(wide, x + size.width)
            x += size.width + 8
            high = max(high, size.height)
        }
        return (points, CGSize(width: wide, height: y + high))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in space: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (part, at) in zip(subviews, places(space.width, subviews).points) {
            part.place(at: CGPoint(x: space.minX + at.x, y: space.minY + at.y), proposal: ProposedViewSize(width: space.width, height: nil))
        }
    }
}

/// Round labels, one of them lit.
struct Chips<Value: Hashable>: View {
    @Environment(Launcher.self) private var app
    let options: [(Value, String)], chosen: Value
    var signs: [Value: String] = [:]
    let pick: (Value) -> Void
    var body: some View {
        Flow {
            ForEach(options, id: \.0) { value, label in
                let on = value == chosen
                Button { pick(value) } label: {
                    HStack(spacing: 8) {
                        if let sign = signs[value] { Icon(sign: sign, color: on ? .ink : .muted, size: 14) }
                        Text(label).font(.outfit(14, bold: true)).foregroundStyle(on ? Color.ink : Color.muted)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .glass(24, fill: on ? app.look.accent.opacity(0.25) : .glass, edge: on ? app.look.accent.opacity(0.6) : .glassEdge)
                }
                .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct Switch: View {
    @Environment(Launcher.self) private var app
    let title: String
    @Binding var on: Bool
    var body: some View { Toggle(isOn: $on) { Text(title) }.tint(app.look.accent) }
}

struct Field: View {
    let name: String
    @Binding var text: String
    var body: some View {
        TextField("", text: $text, prompt: Text(name).foregroundStyle(Color.faint)).accessibilityLabel(name)
            .autocorrectionDisabled().padding(.horizontal, 14).frame(minHeight: 48).glass(10, fill: .well)
    }
}

/// A field that opens a short list, like the ones for the profile and the account on a PC.
struct Pick<Picture: View, Options: View>: View {
    let label: String, value: String
    /// Our logo after the value: this version has our mod.
    var mod = false
    @ViewBuilder let picture: Picture
    @ViewBuilder let options: Options
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.outfit(12, bold: true)).foregroundStyle(Color.muted).accessibilityHidden(true)
            Menu { options } label: {
                HStack(spacing: 8) {
                    picture
                    Text(value).font(.outfit(14, bold: true)).foregroundStyle(Color.ink).lineLimit(1)
                    if mod { SlashMark().fill(Color.ink).frame(width: 13, height: 15) }
                    Spacer(minLength: 0)
                    Icon(sign: Sign.down, size: 11)
                }
                .padding(.horizontal, 12).frame(minHeight: 48).glass(10, fill: .well)
            }
            .accessibilityLabel("\(label): \(value)" + (mod ? t(", z modem SlashClient", ", with the SlashClient mod") : ""))
        }
    }
}

/// A page's title, which leads back, and the pages next to it.
struct PageHead: View {
    @Environment(Launcher.self) private var app
    let title: String
    var back: (() -> Void)?
    private var together: [(Launcher.Screen, String)]? {
        switch app.screen {
        case .profiles, .worlds, .gallery, .stats: [(.profiles, t("Profile", "Profiles")), (.worlds, t("Światy", "Worlds")), (.gallery, t("Galeria", "Gallery")), (.stats, t("Statystyki", "Statistics"))]
        case .accounts, .skin, .cosmetics: [(.accounts, t("Konta", "Accounts")), (.skin, "Skin"), (.cosmetics, t("Kosmetyki", "Cosmetics"))]
        case .news, .console: [(.news, t("Nowości", "News")), (.console, t("Konsola", "Console"))]
        default: nil
        }
    }
    var body: some View {
        Button { if let back { back() } else { app.back() } } label: {
            HStack(spacing: 14) {
                Icon(sign: Sign.back, color: .muted, size: 18)
                Title(text: title)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(Pressed()).accessibilityLabel(title).accessibilityHint(t("Wróć", "Back"))
        // what a PC shows inside one tab stays together here too
        if let together { Chips(options: together, chosen: app.screen) { app.screen = $0 } }
    }
}

struct Page<Content: View>: View {
    let title: String
    /// Where back leads when it is not the menu.
    var back: (() -> Void)?
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageHead(title: title, back: back)
                content
            }
            .frame(maxWidth: 720).padding(16).padding(.top, 8).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
    }
}

/// The player's head from their skin; a plain sign of a player until it is here.
struct Head: View {
    @Environment(Launcher.self) private var app
    let account: Account?
    let size: Double
    @State private var picture: UIImage?

    var body: some View {
        Group {
            if let picture { Image(uiImage: picture).interpolation(.none).resizable().clipShape(.rect(cornerRadius: 4)) } else { Icon(sign: Sign.user, size: size * 0.6) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
        .task(id: "\(account?.uuid ?? "")\(app.skinChanges)") {
            picture = account.flatMap { Skins.savedHead($0.uuid) }
            // without a connection the last one stays
            if let account, let new = try? await Skins.head(account) { picture = new }
        }
    }
}

/// The profile's own picture, or grass.
struct ProfilePicture: View {
    let profile: Profile
    let size: Double
    var body: some View {
        Group { if let own = UIImage(contentsOfFile: profile.icon.path) { Image(uiImage: own).resizable().scaledToFill() } else { Image(profile.block.isEmpty ? "grass" : "block_" + profile.block.replacingOccurrences(of: "-", with: "_")).resizable() } }
            .frame(width: size, height: size).clipShape(.rect(cornerRadius: size / 8)).accessibilityHidden(true)
    }
}

extension Binding where Value == Bool {
    /// For alerts about something that can be there: closed, they forget it.
    init<T: Sendable>(_ thing: Binding<T?>) { self.init(get: { thing.wrappedValue != nil }, set: { if !$0 { thing.wrappedValue = nil } }) }
}

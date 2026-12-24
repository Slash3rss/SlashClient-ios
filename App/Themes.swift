import SwiftUI

/// What everything is drawn on and written with: dark, or light with dark text.
struct Paper {
    let back: Color, panel: Color
    var light = false
    var ink = Color(hex: 0xF3F4F6), muted = Color(hex: 0x9CA3AF), faint = Color(hex: 0x808896)
    var bad = Color(hex: 0xFCA5A5), good = Color(hex: 0x4ADE80), gold = Color(hex: 0xFACC15)
    var glass = Color.white.opacity(0.03), edge = Color.white.opacity(0.07), well = Color.black.opacity(0.2)
    /// A touch of light on the dark page, or of shadow on the light one.
    var shine = Color.white

    static let dark = Paper(back: Color(hex: 0x0A0D14), panel: Color(hex: 0x111622))
    static func light(_ back: Color, _ panel: Color) -> Paper {
        let ink = Color(hex: 0x0F172A)
        return Paper(
            back: back, panel: panel, light: true, ink: ink, muted: Color(hex: 0x475569), faint: Color(hex: 0x64748B), bad: Color(hex: 0xB91C1C), good: Color(hex: 0x15803D), gold: Color(hex: 0x92400E),
            glass: Color.white.opacity(0.7), edge: ink.opacity(0.12), well: ink.opacity(0.05), shine: ink)
    }
}

/// The paper in use. Every colour of the pages is read from here, so a change draws them anew.
@Observable final class Dress: @unchecked Sendable {
    static let shared = Dress()
    private(set) var paper = Paper.dark
    var scheme: ColorScheme { paper.light ? .light : .dark }
    func wear(_ new: Paper) { paper = new }
}

/// A colour that can be counted with.
struct Shade: Equatable {
    let r, g, b: Double
    init(_ hex: UInt32) { (r, g, b) = (Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255) }

    /// "#3b82f6"; nil when it is not one.
    init?(_ text: String) {
        guard text.range(of: #"^#[0-9a-fA-F]{6}\z"#, options: .regularExpression) != nil, let n = UInt32(text.dropFirst(), radix: 16) else { return nil }
        self.init(n)
    }

    /// The hue in degrees, the other two from 0 to 1.
    init(h: Double, s: Double, l: Double) {
        let h = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360), s = min(1, max(0, s)), l = min(1, max(0, l))
        func part(_ n: Double) -> Double {
            let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
            return l - s * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1))
        }
        (r, g, b) = (part(0), part(8), part(4))
    }

    /// As on the sliders: hue, saturation and brightness, all from 0 to 1.
    init(hue: Double, saturation: Double, brightness: Double) {
        func part(_ n: Double) -> Double {
            let k = (n + hue * 6).truncatingRemainder(dividingBy: 6)
            return brightness - brightness * saturation * max(0, min(k, 4 - k, 1))
        }
        (r, g, b) = (part(5), part(3), part(1))
    }

    var hsl: (h: Double, s: Double, l: Double) {
        let most = max(r, g, b), least = min(r, g, b), l = (most + least) / 2, d = most - least
        guard d > 0 else { return (0, 0, l) }
        let h = most == r ? (g - b) / d + (g < b ? 6 : 0) : most == g ? (b - r) / d + 2 : (r - g) / d + 4
        return (h * 60, l > 0.5 ? d / (2 - most - least) : d / (most + least), l)
    }

    var hsb: [Double] {
        let most = max(r, g, b), d = most - min(r, g, b)
        return [hsl.h / 360, most == 0 ? 0 : d / most, most]
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    var hex: String { "#" + [r, g, b].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined() }

    /// How well white is read on it, as WCAG counts it: 1 to 21.
    var contrast: Double {
        let part = [r, g, b].map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 1.05 / (0.2126 * part[0] + 0.7152 * part[1] + 0.0722 * part[2] + 0.05)
    }

    /// Darkened until the white text of a button is easy to read on it.
    var readable: Shade {
        let (h, s, start) = hsl
        var l = start, now = self
        while now.contrast < 4.5, l > 0 {
            l -= 0.02
            now = Shade(h: h, s: s, l: l)
        }
        return now
    }
}

/// The launcher's themes, with the same names and colours as on a PC (its themes.ts) and on Android.
struct Theme: Identifiable {
    let id: String, polish: String, english: String, look: Season
    var name: String { t(polish, english) }
}

enum Themes {
    static let usual = "blue", custom = "custom", accent = "#3b82f6"

    static let all = [
        Theme(id: usual, polish: "Niebieski", english: "Blue", look: .usual),
        ready("violet", "Fiolet", "Violet", 0x8B5CF6, [0x7C3AED, 0xDB2777, 0xA78BFA], 0x0C0A14, 0x16111F, 0xDDD6FE),
        ready("emerald", "Szmaragd", "Emerald", 0x10B981, [0x059669, 0x0D9488, 0x34D399], 0x08110E, 0x0F1A16, 0xD1FAE5),
        ready("ocean", "Morski", "Ocean", 0x06B6D4, [0x0891B2, 0x2563EB, 0x22D3EE], 0x071014, 0x0E1A20, 0xCFFAFE),
        ready("red", "Czerwień", "Red", 0xEF4444, [0xDC2626, 0x9F1239, 0xF87171], 0x120A0B, 0x1C1113, 0xFECACA),
        ready("gold", "Złoto", "Gold", 0xF59E0B, [0xD97706, 0xB45309, 0xFBBF24], 0x110E08, 0x1B160E, 0xFDE68A),
        ready("pink", "Róż", "Pink", 0xEC4899, [0xDB2777, 0x7C3AED, 0xF472B6], 0x120A10, 0x1C111A, 0xFBCFE8),
        ready("black", "Czarny", "Black", 0x3B82F6, [0x1E3A8A, 0x3B0764, 0x1E40AF], 0x000000, 0x0A0A0C, 0xCBD5E1),
        ready("light", "Jasny", "Light", 0x2563EB, [0x93C5FD, 0xC4B5FD, 0xBAE6FD], 0xF4F6FB, 0xFFFFFF, 0x94A3B8, light: true),
    ]

    private static func ready(_ id: String, _ polish: String, _ english: String, _ accent: UInt32, _ orbs: [UInt32], _ back: UInt32, _ panel: UInt32, _ stars: UInt32, light: Bool = false) -> Theme {
        let paper = light ? Paper.light(Color(hex: back), Color(hex: panel)) : Paper(back: Color(hex: back), panel: Color(hex: panel))
        return Theme(id: id, polish: polish, english: english, look: look(Shade(accent), orbs.map { Color(hex: $0) }, Color(hex: stars), paper))
    }

    private static func look(_ accent: Shade, _ orbs: [Color], _ stars: Color, _ paper: Paper) -> Season {
        let (h, s, l) = accent.hsl, dark = Shade(h: h, s: s, l: l - 0.15).color, pale = Shade(h: h, s: s, l: l + 0.1).color
        // on the light page the pale accent of signs and texts has to be the deep one, or it fades into the white
        return Season(
            logo: "logo", accent: accent.color, light: paper.light ? dark : pale, dark: dark, button: [accent.readable.color, dark], brand: [pale, accent.color, dark],
            orbs: orbs.map { $0.opacity(paper.light ? 0.35 : 0.15) }, stars: stars, paper: paper)
    }

    /// The player's own colour, with a background made for it.
    static func own(_ accent: String) -> Season {
        let color = Shade(accent) ?? Shade(Self.accent)!, (h, s, l) = color.hsl
        let orbs = [Shade(h: h, s: s, l: l - 0.1), Shade(h: h + 40, s: s, l: l - 0.1), Shade(h: h - 20, s: s, l: l + 0.1)].map(\.color)
        return look(color, orbs, Shade(h: h, s: s, l: l + 0.22).color, Paper(back: Shade(h: h, s: min(s, 0.35), l: 0.05).color, panel: Shade(h: h, s: min(s, 0.3), l: 0.09).color))
    }

    /// A theme from a newer launcher that this one does not know is the usual one.
    static func of(_ id: String, _ accent: String) -> Season { id == custom ? own(accent) : (all.first { $0.id == id } ?? all[0]).look }

    /// The looks of holidays, by the names they have on a PC.
    static let seasons: [(id: String, look: Season)] = [("halloween", .halloween), ("independence", .independence), ("christmas", .christmas), ("newyear", .newYear)]
    static func holiday(_ id: String) -> String {
        switch id {
        case "halloween": "Halloween"
        case "independence": t("Święto Niepodległości", "Independence Day")
        case "christmas": t("Święta", "Christmas")
        default: t("Nowy Rok", "New Year")
        }
    }

    /// What the launcher wears: a holiday's look put on by hand, that of the day, or the player's theme. `on` and `picks` are what the admin allows.
    static func worn(_ day: Date, _ id: String, _ accent: String, seasonal: Bool, picked: String, on: Bool = true, picks: Bool = true) -> Season {
        if on, picks, let look = seasons.first(where: { $0.id == picked })?.look { return look }
        if on, seasonal, let look = Season.of(day) { return look }
        return of(id, accent)
    }
}

/// A colour from three sliders or typed as #rrggbb.
struct ColourPick: View {
    @Binding var hex: String
    @State private var typed = ""
    /// Kept apart from the colour, for black and grey have no hue to read back.
    @State private var parts: [Double] = [0, 0, 0]

    var body: some View {
        let lit = max(parts[2], 0.3)
        VStack(alignment: .leading, spacing: 10) {
            part(t("Barwa", "Hue"), 0, (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) })
            part(t("Nasycenie", "Saturation"), 1, [Color(hue: parts[0], saturation: 0, brightness: lit), Color(hue: parts[0], saturation: 1, brightness: lit)])
            part(t("Jasność", "Brightness"), 2, [.black, Color(hue: parts[0], saturation: parts[1], brightness: 1)])
            HStack(spacing: 10) {
                Color.clear.frame(width: 40, height: 40).glass(10, fill: (Shade(hex) ?? Shade(0xFFFFFF)).color).accessibilityHidden(true)
                Field(name: t("Kolor, np. #3b82f6", "Colour, like #3b82f6"), text: $typed).textInputAutocapitalization(.never)
            }
        }
        .onAppear { read(hex) }
        .onChange(of: typed) {
            let text = typed.trimmingCharacters(in: .whitespaces).lowercased()
            if text != hex, Shade(text) != nil { read(text) }
        }
        // changed from outside, like by picking a colour from the skin
        .onChange(of: hex) { if hex != typed.trimmingCharacters(in: .whitespaces).lowercased() { read(hex) } }
    }

    private func read(_ text: String) {
        guard let color = Shade(text) else { return }
        parts = color.hsb
        typed = text
        if hex != text { hex = text }
    }

    private func part(_ name: String, _ i: Int, _ colours: [Color]) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.outfit(13)).foregroundStyle(Color.muted).frame(width: 84, alignment: .leading)
            Slider(value: Binding(get: { parts[i] }, set: { new in
                parts[i] = new
                hex = Shade(hue: min(parts[0], 0.9999), saturation: parts[1], brightness: parts[2]).hex
                typed = hex
            }), in: 0...1) { Text(name) }
                .tint(.clear).background(LinearGradient(colors: colours, startPoint: .leading, endPoint: .trailing).frame(height: 10).clipShape(.capsule))
        }
    }
}

/// Themes, the looks of holidays and everything else about how the launcher itself looks.
struct LookCard: View {
    @Environment(Launcher.self) private var app

    var body: some View {
        @Bindable var app = app
        let today = app.seasonal && app.seasons.on ? Season.of(.now) : nil
        Card {
            Heading(sign: Sign.palette, title: t("Motyw", "Theme"))
            Flow {
                ForEach(Themes.all) { one in tile(one.name, one.look, app.theme == one.id) { app.wear(theme: one.id) } }
                tile(t("Własny", "Your own"), Themes.own(app.themeAccent), app.theme == Themes.custom) { app.wear(theme: Themes.custom) }
            }
            if app.theme == Themes.custom { ColourPick(hex: $app.themeAccent) }
            if app.season.isEmpty, today != nil { Note(t("Teraz launcher ma wygląd świąteczny, który zasłania motyw.", "The launcher now has its holiday look, which covers the theme."), .gold) }
            if app.seasons.on { Switch(title: t("Wygląd sezonowy, np. na święta", "Seasonal look, like at Christmas"), on: $app.seasonal) }
            if app.seasons.on, app.seasons.picks {
                Text(t("Motywy eventowe", "Event themes")).font(.outfit(15, bold: true))
                Note(t("Wygląd świąt w dowolny dzień. „Według daty” wraca do zwykłego.", "The look of a holiday on any day. “By the date” goes back to the usual one."))
                Flow {
                    tile(t("Według daty", "By the date"), today ?? Themes.of(app.theme, app.themeAccent), app.season.isEmpty) { app.season = "" }
                    ForEach(Themes.seasons, id: \.id) { one in tile(Themes.holiday(one.id), one.look, app.season == one.id) { app.season = one.id } }
                }
            }
            Switch(title: t("Ogranicz animacje (dla słabszych telefonów)", "Fewer animations (for slower phones)"), on: $app.calm)
        }
    }

    /// The page's colour with the theme's own in the middle, and the name.
    private func tile(_ name: String, _ one: Season, _ on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                LinearGradient(colors: one.brand, startPoint: .topLeading, endPoint: .bottomTrailing).frame(width: 12, height: 12).clipShape(.circle)
                    .frame(width: 22, height: 22).background(one.paper.back, in: .circle).overlay(Circle().strokeBorder(one.accent.opacity(0.5)))
                Text(name).font(.outfit(14, bold: true)).foregroundStyle(on ? Color.ink : Color.muted)
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .glass(24, fill: on ? app.look.accent.opacity(0.25) : .glass, edge: on ? app.look.accent.opacity(0.6) : .glassEdge)
        }
        .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

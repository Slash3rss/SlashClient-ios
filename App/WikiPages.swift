import SwiftUI

/// The wikis. Their articles come from core/wiki.js as simple blocks, the same ones the game draws.
enum Wiki: String, CaseIterable {
    case ours, minecraft, english, skyup
    /// The English one apart from the Polish only for those who have both.
    static var all: [Wiki] { allCases.filter { $0 != .english || polish } }
    /// Minecraft's are too big for a list and are only searched.
    var big: Bool { self == .minecraft || self == .english }
    var title: String {
        switch self {
        case .ours: "SlashClient"
        case .minecraft: "Minecraft"
        case .english: t("Minecraft (po angielsku)", "Minecraft")
        case .skyup: "SkyUp.pl"
        }
    }

    @MainActor private var core: Core { .shared }
    private var lang: String { self == .english ? "en" : t("pl", "en") }

    /// The list of articles; Minecraft's wiki is too big for one.
    @MainActor func index() async throws -> [Json] {
        switch self {
        case .minecraft, .english: []
        case .ours: try await core.list("slashIndex", Social.address, lang).map { ["name": $0.text("title"), "articles": $0.list("pages")] }
        case .skyup: try await core.list("skyupIndex")
        }
    }

    @MainActor func search(_ words: String) async throws -> [Json] {
        switch self {
        case .minecraft, .english: try await core.list("mcSearch", lang, words)
        case .ours: try await core.list("slashSearch", Social.address, lang, words)
        case .skyup: try await core.list("skyupSearch", words)
        }
    }

    @MainActor func article(_ id: String) async throws -> Json {
        switch self {
        case .minecraft, .english: Json.of(Data(try await core.text("mcArticle", [lang, id]).utf8))
        case .ours: Json.of(Data(try await core.text("slashArticle", [Social.address, id, lang]).utf8))
        case .skyup: Json.of(Data(try await core.text("skyupArticle", [id]).utf8))
        }
    }

    /// An article is found by its slug, or by its title on Minecraft's wiki.
    func id(_ j: Json) -> String { j.text(big ? "title" : "slug") }
}

private extension Core {
    func list(_ name: String, _ args: String...) async throws -> [Json] {
        (try JSONSerialization.jsonObject(with: Data(try await text(name, args).utf8))) as? [Json] ?? []
    }
}

struct WikiStop: Hashable { let wiki: Wiki, id: String, anchor: String }

/// Choosing a wiki, its list and the search.
struct WikiHome: View {
    let open: (WikiStop) -> Void
    @Binding var wiki: Wiki
    @State private var index: [Json] = []
    @State private var found: [Json]?
    @State private var typed = ""
    @State private var asked = ""
    @State private var trouble: String?
    @State private var round = 0

    var body: some View {
        Chips(options: Wiki.all.map { ($0, "Wiki: " + $0.title) }, chosen: wiki) { wiki = $0 }
        Card {
            Field(name: wiki.big ? t("Szukaj, np. Creeper", "Search, like Creeper") : t("Szukaj (co najmniej 3 litery)", "Search (at least 3 letters)"), text: $typed).submitLabel(.search).onSubmit(search)
            Primary(t("Szukaj", "Search"), action: search).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        if wiki.big {
            let from = wiki == .english ? "minecraft.wiki" : t("minecraft.fandom.com/pl", "minecraft.wiki")
            Note(t("Treści z \(from), licencja CC BY-NC-SA 3.0.", "Content from \(from), licence CC BY-NC-SA 3.0."))
        }
        if let trouble {
            Note(trouble, .bad)
            Small(t("Spróbuj ponownie", "Try again")) { round += 1 }
        }
        if let found {
            if found.isEmpty { Note(t("Nic nie znaleziono.", "Nothing found.")) }
            ForEach(Array(found.enumerated()), id: \.offset) { _, f in
                let id = wiki.id(f)
                Item(sign: Sign.list, title: f.text("title"), note: f.text("snippet") + f.text("description")) { open(WikiStop(wiki: wiki, id: id, anchor: f.text("anchor"))) }.disabled(id.isEmpty)
            }
        } else if !asked.isEmpty || (index.isEmpty && !wiki.big), trouble == nil { Note(t("Wczytuję…", "Loading…")) } else {
            ForEach(Array(index.enumerated()), id: \.offset) { _, group in
                Card {
                    Heading(sign: Sign.list, title: group.text("name"))
                    ForEach(Array(group.list("articles").enumerated()), id: \.offset) { _, a in
                        Button { open(WikiStop(wiki: wiki, id: wiki.id(a), anchor: "")) } label: {
                            Text(a.text("title")).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(Pressed())
                    }
                }
            }
        }
        // asked when the wiki changes, for new words and once more after trouble
        Color.clear.frame(height: 0).task(id: "\(wiki) \(asked) \(round)") { await load() }
            .onChange(of: wiki) { typed = ""; asked = ""; index = []; found = nil }
            .onChange(of: typed) { if typed.isEmpty { asked = "" } }
    }

    private func search() { asked = typed.trimmingCharacters(in: .whitespaces) }

    private func load() async {
        trouble = nil
        found = nil
        do {
            if asked.isEmpty { index = try await wiki.index() } else {
                let hits = try await wiki.search(asked)
                if !Task.isCancelled { found = hits }
            }
        } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
    }
}

struct WikiArticle: View {
    let stop: WikiStop, open: (WikiStop) -> Void, web: (URL) -> Void
    @State private var article: Json?
    @State private var trouble: String?
    @State private var round = 0

    var body: some View {
        ScrollViewReader { place in
            VStack(alignment: .leading, spacing: 12) {
                if let article {
                    Title(text: article.text("title"), size: 22)
                    let heads = article.list("blocks").filter { $0.text("k") == "h" && $0.int("level") <= 3 && !$0.text("anchor").isEmpty }
                    HStack(spacing: 4) {
                        if heads.count > 2 {
                            Menu {
                                ForEach(Array(heads.enumerated()), id: \.offset) { _, h in Button((h.int("level") > 2 ? "   " : "") + h.text("text")) { withAnimation { place.scrollTo("#" + h.text("anchor"), anchor: .top) } } }
                            } label: { Icon(sign: Sign.list, color: Launcher.shared.look.light).frame(width: 44, height: 44).contentShape(.rect) }
                            .accessibilityLabel(t("Spis treści", "Contents"))
                        }
                        if let url = URL(string: article.text("url")), url.scheme == "https" { Tool(sign: Sign.web, name: t("Otwórz w przeglądarce", "Open in the browser"), color: Launcher.shared.look.light) { web(url) } }
                    }
                    ForEach(Array(article.list("blocks").enumerated()), id: \.offset) { i, b in block(b).id(b.text("anchor").isEmpty ? "\(i)" : "#" + b.text("anchor")) }
                } else {
                    Note(trouble ?? t("Wczytuję…", "Loading…"))
                    if trouble != nil { Small(t("Spróbuj ponownie", "Try again")) { round += 1 } }
                }
            }
            .environment(\.openURL, OpenURLAction { url in
                if let to = WikiText.stop(url, stop.wiki) {
                    if to.id == stop.id || to.id == article?.text("title") { withAnimation { place.scrollTo("#" + to.anchor, anchor: .top) } } else { open(to) }
                } else { web(url) }
                return .handled
            })
            .task(id: round) {
                trouble = nil
                do {
                    article = try await stop.wiki.article(stop.id)
                    if !stop.anchor.isEmpty {
                        // once the page is laid out
                        try await Task.sleep(for: .milliseconds(100))
                        place.scrollTo("#" + stop.anchor, anchor: .top)
                    }
                } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
            }
        }
        .id(stop)
    }

    @ViewBuilder private func block(_ b: Json) -> some View {
        switch b.text("k") {
        case "h": Text(b.text("text")).font(.outfit([20, 17, 15][min(2, max(0, b.int("level") - 1))], bold: true)).padding(.top, 6).accessibilityAddTraits(.isHeader)
        case "p": Spans(spans: b.list("spans"), center: b.yes("center")).padding(.leading, Double(min(4, b.int("indent"))) * 14)
        case "li":
            HStack(alignment: .top, spacing: 8) {
                Text(b.text("mark")).foregroundStyle(Color.muted).frame(minWidth: 14)
                Spans(spans: b.list("spans"))
            }
            .padding(.leading, Double(min(4, b.int("depth"))) * 16)
        case "table": table(b["rows"] as? [[Json]] ?? [])
        case "img": if let img = b.object("img") { WikiPicture(img: img, most: 320).frame(maxWidth: .infinity, alignment: b.yes("center") ? .center : .leading) }
        case "hr": Divider()
        default: EmptyView()
        }
    }

    private func table(_ rows: [[Json]]) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 1, verticalSpacing: 1) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Spans(spans: cell.list("spans"), size: 13, bold: cell.yes("head")).frame(maxWidth: 200, alignment: .leading).padding(8)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(cell.yes("head") ? Color.well : .clear)
                                .gridCellColumns(max(1, cell.int("cols")))
                        }
                    }
                }
            }
            .glass(8)
        }
    }
}

/// A piece of text with its links; pictures of a line stand above it.
/// shortcut: Text cannot hold pictures from the internet, so they leave their place in the sentence; draw the lines ourselves when it confuses players
private struct Spans: View {
    let spans: [Json]
    var center = false, size = 15.0, bold = false
    var body: some View {
        let pictures = spans.compactMap { $0.object("img") }, text = WikiText.of(spans, size, bold)
        VStack(alignment: center ? .center : .leading, spacing: 6) {
            if !pictures.isEmpty { Flow { ForEach(Array(pictures.enumerated()), id: \.offset) { _, p in WikiPicture(img: p, most: size < 15 ? 96 : 240) } } }
            if !text.characters.isEmpty { Text(text).multilineTextAlignment(center ? .center : .leading).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
    }
}

enum WikiText {
    @MainActor static func of(_ spans: [Json], _ size: Double, _ bold: Bool) -> AttributedString {
        var out = AttributedString()
        for s in spans where !s.has("img") {
            var part = AttributedString(s.yes("br") ? "\n" : s.text("t"))
            let words = Font.outfit(size, bold: bold || s.yes("b")), font: Font = s.yes("code") ? Font.system(size: size - 1, design: .monospaced) : s.yes("i") ? words.italic() : words
            part.font = font
            if s.yes("u") { part.underlineStyle = Text.LineStyle.single }
            if s.yes("s") { part.strikethroughStyle = Text.LineStyle.single }
            if let link = link(s) {
                part.link = link
                part.foregroundColor = Launcher.shared.look.light
            }
            out += part
        }
        return out
    }

    /// Links between articles stay in the launcher under an address of our own.
    static func link(_ s: Json) -> URL? {
        if s.has("wiki") || s.has("anchor") {
            var u = URLComponents()
            u.scheme = "slashwiki"
            u.host = "a"
            u.queryItems = [URLQueryItem(name: "id", value: s.text("wiki")), URLQueryItem(name: "at", value: s.text("anchor"))]
            return u.url
        }
        return URL(string: s.text("url")).flatMap { ["https", "http"].contains($0.scheme) ? $0 : nil }
    }

    static func stop(_ url: URL, _ wiki: Wiki) -> WikiStop? {
        guard url.scheme == "slashwiki", let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func of(_ name: String) -> String { q.first { $0.name == name }?.value ?? "" }
        return WikiStop(wiki: wiki, id: of("id"), anchor: of("at"))
    }
}

private struct WikiPicture: View {
    let img: Json, most: Double
    @State private var url: URL?
    var body: some View {
        let w = Double(img.int("w")), h = Double(img.int("h")), scale = w > 0 && h > 0 ? min(1, most / max(w, h)) : 0
        AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { Color.well }
            .frame(width: scale > 0 ? w * scale : nil, height: scale > 0 ? h * scale : nil).frame(maxWidth: most, maxHeight: scale > 0 ? nil : most)
            .accessibilityHidden(true)
            .task {
                let known: String? = try? await Core.shared.call("wikiPicture", img.text("id"))
                url = known.flatMap(URL.init(string:))
            }
    }
}

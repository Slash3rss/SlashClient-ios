import SafariServices
import SwiftUI
import WebKit

/// Minecraft's patch notes from Mojang, SlashClient's own, and the wikis; from the same places as on a PC.
struct NewsPage: View {
    @Environment(Launcher.self) private var app
    /// The wikis instead of the news.
    let reading: Bool
    @State private var part = UserDefaults.standard.string(forKey: "part") ?? "minecraft"
    @State private var minecraft: [Json] = []
    @State private var ours: [Json] = []
    @State private var trouble = false
    @State private var round = 0
    @State private var most = 20
    @State private var wiki = Wiki.minecraft
    /// The way through the articles, the open one last.
    @State private var stops: [WikiStop] = []
    @State private var story: Story?
    @State private var web: Web?

    private struct Story { let title, path: String }
    private struct Web: Identifiable { let id: URL }
    private static let mojang = "https://launchercontent.mojang.com"

    var body: some View {
        let plain = reading ? "Wiki" : t("Nowości", "News")
        Page(title: story?.title ?? stops.last.map { t("Wiki: \($0.wiki.title)", "\($0.wiki.title) wiki") } ?? plain, back: { if !stops.isEmpty { stops.removeLast() } else if story == nil { app.screen = .home } else { story = nil } }) {
            if let stop = stops.last { WikiArticle(stop: stop) { stops.append($0) } web: { web = Web(id: $0) } } else if let story { PatchNotes(path: story.path) { web = Web(id: $0) } } else {
                if !reading { Chips(options: [("minecraft", "Minecraft"), ("ours", "SlashClient")], chosen: part) { part = $0 } }
                if trouble {
                    Note(t("Nie udało się wczytać. Sprawdź internet.", "This could not be loaded. Check your connection."))
                    Small(t("Spróbuj ponownie", "Try again")) { round += 1 }
                }
                if reading { WikiHome(open: { stops.append($0) }, wiki: $wiki) } else if part == "minecraft" { stories } else { releases }
            }
        }
        .task(id: "\(part) \(round)") { await load() }
        .sheet(item: $web) { Safari(url: $0.id).ignoresSafeArea() }
    }

    private func load() async {
        guard !reading else { return }
        trouble = false
        do {
            if part == "minecraft" {
                if minecraft.isEmpty { minecraft = try await read(Self.mojang + "/v2/javaPatchNotes.json").list("entries").sorted { $0.text("date") > $1.text("date") } }
            } else if ours.isEmpty { ours = try await read(Social.address + "/v1/changelog?limit=30&lang=" + t("pl", "en")).list("releases") }
        } catch { if !Task.isCancelled { trouble = true } }
    }

    private func read(_ url: String) async throws -> Json {
        let (data, answer) = try await URLSession.shared.data(from: URL(string: url)!)
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return Json.of(data)
    }

    private func day(_ iso: String) -> String {
        guard let date = try? Date(String(iso.prefix(10)), strategy: .iso8601.year().month().day()) else { return "" }
        return date.formatted(date: .long, time: .omitted)
    }

    @ViewBuilder private var stories: some View {
        if minecraft.isEmpty, !trouble { Note(t("Wczytuję…", "Loading…")) }
        ForEach(Array(minecraft.prefix(most).enumerated()), id: \.offset) { _, e in
            let path = e.text("contentPath"), name = e.text("title")
            Button { story = Story(title: name, path: path) } label: {
                HStack(spacing: 12) {
                    AsyncImage(url: URL(string: Self.mojang + (e.object("image")?.text("url") ?? ""))) { $0.resizable().scaledToFill() } placeholder: { Color.well }
                        .frame(width: 60, height: 60).clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.outfit(15, bold: true)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                        Text(day(e.text("date"))).font(.outfit(13)).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12).glass()
            }
            .buttonStyle(Pressed()).disabled(path.range(of: #"^[\w\-/]+\.json\z"#, options: .regularExpression) == nil)
        }
        if minecraft.count > most { Small(t("Pokaż starsze", "Show older"), .muted) { most += 20 } }
    }

    @ViewBuilder private var releases: some View {
        Note(t("Zmiany w launcherze na komputer i w modzie SlashClient.", "Changes in the launcher for computers and in the SlashClient mod."))
        if ours.isEmpty, !trouble { Note(t("Wczytuję…", "Loading…")) }
        ForEach(Array(ours.enumerated()), id: \.offset) { _, r in
            Card {
                Text("SlashClient \(r.text("version"))").font(.outfit(17, bold: true))
                Text(day(r.text("date"))).font(.outfit(13)).foregroundStyle(Color.muted)
                ForEach(Array(r.text("notes").components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated()), id: \.offset) { _, l in line(l) }
            }
        }
    }

    /// One line of the notes: a heading, a point of a list or plain words.
    private func line(_ l: String) -> some View {
        let head = l.hasPrefix("#"), point = l.hasPrefix("- ") || l.hasPrefix("* ")
        let words = head ? l.drop { $0 == "#" || $0 == " " } : point ? l.dropFirst(2) : l[...]
        let text = (try? AttributedString(markdown: String(words), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(String(words))
        return HStack(alignment: .top, spacing: 8) {
            if point { Text("•").foregroundStyle(app.look.light).accessibilityHidden(true) }
            Text(text).font(.outfit(head ? 16 : 15, bold: head)).padding(.top, head ? 6 : 0)
        }
    }
}

/// One of Mojang's articles. It is their HTML, shown without scripts; a link in it opens in Safari's window.
private struct PatchNotes: View {
    let path: String, open: (URL) -> Void
    @State private var html: String?
    @State private var trouble = false
    var body: some View {
        Group {
            if let html { Html(html: html, open: open).frame(height: UIScreen.main.bounds.height * 0.75).clipShape(.rect(cornerRadius: 10)) } else {
                Note(trouble ? t("Nie udało się wczytać. Sprawdź internet.", "This could not be loaded. Check your connection.") : t("Wczytuję…", "Loading…"))
            }
        }
        .task {
            guard let url = URL(string: "https://launchercontent.mojang.com/v2/" + path), let (data, _) = try? await URLSession.shared.data(from: url), case let body = Json.of(data).text("body"), !body.isEmpty else { return trouble = true }
            html = body
        }
    }
}

private struct Html: UIViewRepresentable {
    let html: String, open: (URL) -> Void

    final class Links: NSObject, WKNavigationDelegate {
        let open: (URL) -> Void
        init(_ open: @escaping (URL) -> Void) { self.open = open }
        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated else { return decisionHandler(.allow) }
            if let url = action.request.url, url.scheme == "https" { open(url) }
            decisionHandler(.cancel)
        }
    }

    func makeCoordinator() -> Links { Links(open) }
    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.defaultWebpagePreferences.allowsContentJavaScript = false
        setup.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: setup)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        let style = "<meta name=viewport content='width=device-width'><style>body{background:#111622;color:#F3F4F6;font:16px -apple-system;padding:12px;line-height:1.45;overflow-wrap:anywhere}a{color:#93C5FD}img,video{max-width:100%;height:auto}pre{white-space:pre-wrap}</style>"
        view.loadHTMLString(style + html, baseURL: URL(string: "https://launchercontent.mojang.com"))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct Safari: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

import SwiftUI

/// A GIF or a sticker found, and the message that carries it; the same text as in the launchers for a PC and Android.
struct Gif: Identifiable {
    let id, title, still, message: String

    static func fine(_ url: String) -> Bool { url.count <= 500 && url.range(of: #"^https://((media\d?|i)\.giphy\.com|(media\d?|c)\.tenor\.com)/[^\s"<>\\]+\z"#, options: .regularExpression) != nil }

    /// The still frame and the shape of the GIF in a message's text; only from the two providers the launcher for a PC trusts.
    static func shown(_ text: String) -> (url: String, shape: Double)? {
        guard text.hasPrefix("[GIF]"), let at = text.range(of: "\nslashgif:") else { return nil }
        let j = Json.of(Data(text[at.upperBound...].utf8)), url = j.text("s").isEmpty ? j.text("a") : j.text("s")
        guard fine(url), j.int("w") > 0, j.int("h") > 0 else { return nil }
        return (url, min(4, max(0.3, Double(j.int("w")) / Double(j.int("h")))))
    }

    /// What a quote shows of a text: of a GIF only its first line.
    static func less(_ text: String) -> String { text.components(separatedBy: "\nslashgif:")[0] }

    /// Nil for a result with an address no launcher would show.
    init?(_ provider: String, _ j: Json) {
        let preview = j.text("preview"), full = j.text("full"), still = Self.fine(j.text("still")) ? j.text("still") : nil, mp4 = Self.fine(j.text("mp4")) ? j.text("mp4") : nil
        let title = String(j.text("title").components(separatedBy: .whitespacesAndNewlines.union(.controlCharacters)).filter { !$0.isEmpty }.joined(separator: " ").prefix(100))
        id = j.text("id")
        guard ["giphy", "tenor"].contains(provider), id.range(of: #"^[\w-]{1,64}\z"#, options: .regularExpression) != nil, Self.fine(preview), Self.fine(full) else { return nil }
        var parts: Json = ["v": 1, "p": provider, "k": j.text("kind") == "sticker" ? "sticker" : "gif", "id": id, "t": title, "w": min(4096, max(1, j.int("w"))), "h": min(4096, max(1, j.int("h"))), "a": preview, "f": full]
        func text() -> String {
            let data = (try? JSONSerialization.data(withJSONObject: parts, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
            return "[GIF]" + (title.isEmpty ? "" : " " + title) + "\nslashgif:" + String(decoding: data, as: UTF8.self)
        }
        // the longest text a message takes; the chat needs neither the film nor the still one
        parts["s"] = still
        parts["m"] = mp4
        var message = text()
        for extra in ["m", "s"] where message.utf16.count > 2000 {
            parts[extra] = nil
            message = text()
        }
        guard message.utf16.count <= 2000 else { return nil }
        self.title = title
        self.still = still ?? preview
        self.message = message
    }
}

struct GifPicture: View {
    let gif: (url: String, shape: Double)
    var body: some View {
        AsyncImage(url: Social.shared.gif(gif.url)) { $0.resizable() } placeholder: { Color.well }.aspectRatio(gif.shape, contentMode: .fit).frame(width: 220).clipShape(.rect(cornerRadius: 8)).accessibilityLabel("GIF")
    }
}

/// By the field for a message; not there when the server has no GIFs.
struct GifButton: View {
    let send: (String) -> Void
    @State private var open = false
    var body: some View {
        if let provider = Social.shared.gifs {
            Button { open = true } label: { Text("GIF").font(.outfit(13, bold: true)).foregroundStyle(Color.muted).frame(width: 40, height: 46).contentShape(.rect) }
                .buttonStyle(Pressed()).accessibilityLabel(t("Wyślij GIF-a albo naklejkę", "Send a GIF or a sticker"))
                .sheet(isPresented: $open) {
                    GifSearch(provider: provider) { text in
                        open = false
                        send(text)
                    }
                    .environment(Launcher.shared).font(.outfit(15)).foregroundStyle(Color.ink).presentationBackground(Color(hex: 0x111622))
                }
        }
    }
}

private struct GifSearch: View {
    @Environment(\.dismiss) private var dismiss
    let provider: String, pick: (String) -> Void
    @State private var query = ""
    @State private var kind = "gif"
    @State private var found: [Gif]?
    @State private var next = ""
    @State private var trouble: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Field(name: t("Szukaj", "Search"), text: $query)
                Tool(sign: Sign.close, name: t("Zamknij", "Close")) { dismiss() }
            }
            Chips(options: [("gif", "GIF"), ("sticker", t("Naklejki", "Stickers"))], chosen: kind) { kind = $0 }
            if let trouble { Note(trouble, .bad) }
            if found?.isEmpty == true { Note(t("Nic nie pasuje.", "Nothing fits.")) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 8)], spacing: 8) {
                    ForEach(found ?? []) { g in
                        Button { pick(g.message) } label: {
                            Color.well.aspectRatio(1, contentMode: .fit).overlay { AsyncImage(url: Social.shared.gif(g.still)) { $0.resizable().scaledToFit() } placeholder: { Color.clear } }.clipShape(.rect(cornerRadius: 10))
                        }
                        .buttonStyle(Pressed()).accessibilityLabel(g.title.isEmpty ? "GIF" : g.title)
                    }
                }
                if found != nil, !next.isEmpty { Small(t("Pokaż więcej", "Show more"), .muted) { Task { await load(more: true) } }.padding(.top, 8) }
            }
            // the provider asks for its name to be here
            Note(provider == "tenor" ? "Powered by Tenor" : "Powered by GIPHY")
        }
        .padding(16)
        .task(id: kind + query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            found = nil
            await load(more: false)
        }
    }

    private func load(more: Bool) async {
        let asked = kind + query
        do {
            let (list, after) = try await Social.shared.findGifs(kind, query, more ? next : "")
            guard asked == kind + query else { return }
            let had = more ? found ?? [] : [], known = Set(had.map(\.id))
            found = had + list.filter { !known.contains($0.id) }
            next = after
            trouble = nil
        } catch {
            guard !Task.isCancelled, asked == kind + query else { return }
            trouble = error.localizedDescription
            next = ""
        }
    }
}

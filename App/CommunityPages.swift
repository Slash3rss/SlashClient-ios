import PhotosUI
import SwiftUI

private func roleName(_ r: String) -> String { r == "owner" ? t("Założyciel", "Founder") : r == "admin" ? t("Administrator", "Admin") : r == "moderator" ? "Moderator" : t("Członek", "Member") }
private func moment(_ ms: Int) -> String { Date(timeIntervalSince1970: Double(ms) / 1000).formatted(date: .abbreviated, time: .shortened) }
private func future(_ ms: Int) -> Bool { Double(ms) / 1000 > Date.now.timeIntervalSince1970 }
private func wait(_ s: Int) -> String { s < 60 ? "\(s) s" : s < 3600 ? "\((s + 59) / 60) min" : "\(s / 3600) h" }
private func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
private let crowd = "\u{f0c0}"

/// A question before something that cannot be taken back; with `reason` it also asks why.
private struct Sure { let title, text, yes: String; var reason = false; let act: (String) -> Void }

private struct Asking: ViewModifier {
    @Binding var sure: Sure?
    @State private var why = ""
    func body(content: Content) -> some View {
        content.alert(sure?.title ?? "", isPresented: Binding($sure), presenting: sure) { s in
            if s.reason { TextField(t("Powód (opcjonalnie)", "Reason (optional)"), text: $why) }
            Button(s.yes, role: .destructive) {
                s.act(why.trimmingCharacters(in: .whitespaces))
                why = ""
            }
            Button(t("Anuluj", "Cancel"), role: .cancel) { why = "" }
        } message: { Text($0.text) }
    }
}

struct CommunityLine<Tools: View>: View {
    @Environment(Launcher.self) private var app
    let c: Community
    var line: String?
    @ViewBuilder let tools: Tools
    var body: some View {
        HStack(spacing: 10) {
            emblem
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.outfit(15, bold: true)).foregroundStyle(Color.ink).lineLimit(1)
                Text(line ?? c.line).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            tools
        }
        .contentShape(.rect)
    }

    private var logo: URL? { c.j.has("logo") ? URL(string: "\(Social.address)/v1/communities/\(c.id)/logo.png?v=\(c.j.int("logo"))") : nil }
    private var emblem: some View {
        AsyncImage(url: logo) { $0.resizable().scaledToFill() } placeholder: { Icon(sign: crowd, color: app.look.light) }
            .frame(width: 40, height: 40).glass(10, fill: .well).clipShape(.rect(cornerRadius: 10)).accessibilityHidden(true)
    }
}

// ---- the list

struct CommunitiesPage: View {
    @Environment(Launcher.self) private var app
    @State private var part = ""
    @State private var link = ""

    var body: some View {
        let all = Social.shared.communities
        Page(title: part == "find" ? t("Odkrywaj społeczności", "Discover communities") : part == "new" ? t("Nowa społeczność", "New community") : t("Społeczności", "Communities"),
             back: { if part.isEmpty { app.screen = .friends } else { part = "" } }) {
            if !Social.shared.signedIn { SignInCard() } else if !all.there {
                Note(Social.shared.connected ? t("Społeczności są teraz niedostępne.", "Communities are not available now.") : t("Łączenie…", "Connecting…"))
            } else if part == "find" { Discover() } else if part == "new" { fresh(all) } else { list(all) }
        }
    }

    private func fresh(_ all: Communities) -> some View {
        Card {
            Note(t("Społeczność to duża grupa z czatem. Możesz być w kilku naraz, niezależnie od klanu.", "A community is a big group with a chat. You can be in several at once, whatever your clan."))
            About(community: nil, yes: t("Załóż społeczność", "Start the community")) { body in
                app.talk {
                    let id = try await all.act("POST", "", body).object("community")?.text("id") ?? ""
                    part = ""
                    app.openCommunity(id)
                }
            }
        }
    }

    @ViewBuilder private func list(_ all: Communities) -> some View {
        if !all.invites.isEmpty {
            Card {
                Heading(sign: Sign.invite, title: t("Zaproszenia", "Invitations"))
                ForEach(all.invites.map { ($0, Community($0.object("community") ?? [:])) }, id: \.1.id) { i, c in
                    CommunityLine(c: c, line: t("Zaprasza: ", "Invited by: ") + (i.object("by")?.text("name") ?? "")) {
                        Tool(sign: Sign.done, name: t("Przyjmij: \(c.name)", "Accept: \(c.name)"), color: app.look.light) { app.talk { try await all.act("POST", "/\(c.id)/invites/accept") } }
                        Tool(sign: Sign.close, name: t("Odrzuć: \(c.name)", "Decline: \(c.name)")) { app.talk { try await all.act("POST", "/\(c.id)/invites/decline") } }
                    }
                }
            }
        }
        if all.list.isEmpty { Note(t("Nie jesteś jeszcze w żadnej społeczności.", "You are not in any community yet.")) } else {
            Card {
                ForEach(all.list) { c in
                    Button { app.openCommunity(c.id) } label: { CommunityLine(c: c) { Unread(count: c.news) } }.buttonStyle(Pressed())
                }
            }
        }
        Item(sign: Sign.search, title: t("Odkrywaj", "Discover"), note: t("Publiczne społeczności", "Public communities")) { part = "find" }
        Item(sign: Sign.add, title: t("Załóż własną", "Start your own"), note: t("Z czatem, ogłoszeniami i ankietami", "With a chat, announcements and polls")) { part = "new" }
        Card {
            Heading(sign: Sign.link, title: t("Masz link z zaproszeniem?", "Do you have an invite link?"))
            Field(name: t("Wklej link albo kod", "Paste the link or the code"), text: $link).textInputAutocapitalization(.never)
            if let code { Primary(t("Dołącz", "Join")) { join(all, code) } }
        }
        if !all.requests.isEmpty {
            Card {
                Heading(sign: Sign.list, title: t("Wysłane prośby", "Requests sent"))
                ForEach(all.requests.map { Community($0.object("community") ?? [:]) }) { c in
                    CommunityLine(c: c, line: t("Czeka na moderatorów", "Waits for the moderators")) {
                        Tool(sign: Sign.close, name: t("Cofnij: \(c.name)", "Take back: \(c.name)")) { app.talk { try await all.act("DELETE", "/\(c.id)/requests/mine") } }
                    }
                }
            }
        }
    }

    private var code: String? {
        let end = String(link.trimmingCharacters(in: .whitespaces).split(separator: "?").first?.split(separator: "/").last ?? "")
        return end.range(of: #"^[A-Za-z0-9]{4,32}\z"#, options: .regularExpression) != nil ? end : nil
    }

    private func join(_ all: Communities, _ code: String) {
        app.talk {
            let id = try await all.act("POST", "/links/\(code)/join").text("id")
            link = ""
            app.openCommunity(id)
        }
    }
}

private struct Discover: View {
    @Environment(Launcher.self) private var app
    @State private var typed = ""
    @State private var query = ""
    @State private var round = 0

    var body: some View {
        Field(name: t("Szukaj po nazwie lub tagu", "Search by name or tag"), text: $typed)
            .task(id: typed) {
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { query = String(typed.trimmingCharacters(in: .whitespaces).prefix(40)) }
            }
        Asked(path: "/v1/communities/discover?q=\(encoded(query))&offset=0&limit=50", key: round) { j in
            let found = j.list("communities").map(Community.init)
            if found.isEmpty { Note(t("Nic nie pasuje.", "Nothing fits.")) }
            ForEach(found) { one($0) }
            if j.int("total") > found.count { Note(t("Jest ich więcej: wpisz nazwę, żeby znaleźć.", "There are more: type a name to find them.")) }
        }
    }

    private func one(_ c: Community) -> some View {
        Card {
            CommunityLine(c: c) {}
            if !c.j.text("description").isEmpty { Text(c.j.text("description")).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(4) }
            switch c.j.text("state") {
            case "member": Small(t("Otwórz", "Open")) { app.openCommunity(c.id) }
            case "open": Small(t("Dołącz", "Join")) { join(c) }
            case "request": Small(t("Poproś o dołączenie", "Ask to join")) { join(c) }
            case "invited": Small(t("Przyjmij zaproszenie", "Accept the invitation")) { join(c) }
            case "requested": Note(t("Prośba wysłana", "Request sent"))
            case "banned": Note(t("Masz tu bana", "You are banned here"))
            case "full": Note(t("Pełna", "Full"))
            default: Note(t("Tylko na zaproszenie", "By invitation only"))
            }
        }
    }

    private func join(_ c: Community) {
        app.talk {
            let answer = try await Social.shared.communities.act("POST", "/\(c.id)/join")
            round += 1
            if answer.text("status") == "requested" { app.message = t("Wysłano prośbę do moderatorów: \(c.name).", "Your request went to the moderators: \(c.name).") } else { app.openCommunity(c.id) }
        }
    }
}

/// Name, tag, description, who sees it and how one joins.
private struct About: View {
    let community: Community?, yes: String, save: (Json) -> Void
    @State private var name = ""
    @State private var tag = ""
    @State private var text = ""
    @State private var open = true
    @State private var free = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Field(name: t("Nazwa społeczności", "Community name"), text: $name)
            Field(name: t("Tag: 2–6 liter lub cyfr (nie jest wymagany)", "Tag: 2–6 letters or digits (not required)"), text: $tag)
            TextField("", text: $text, prompt: Text(t("Opis: o czym jest, zasady…", "Description: what it is about, rules…")).foregroundStyle(Color.faint), axis: .vertical).lineLimit(2...6).padding(14).glass(10, fill: .well).accessibilityLabel(t("Opis", "Description"))
            Switch(title: t("Publiczna: widać ją w „Odkrywaj”", "Public: shown under “Discover”"), on: $open)
            if open { Switch(title: t("Każdy dołącza od razu (inaczej na prośbę)", "Everyone joins at once (else by request)"), on: $free) }
            Primary(yes) { save(["name": name.trimmingCharacters(in: .whitespaces), "tag": tag.trimmingCharacters(in: .whitespaces), "description": text, "visibility": open ? "public" : "private", "joinMode": free ? "open" : "request"]) }.disabled(name.isEmpty)
        }
        .onAppear {
            guard let c = community else { return }
            name = c.name
            tag = c.tag
            text = c.j.text("description")
            open = c.open
            free = c.j.text("joinMode") != "request"
        }
    }
}

// ---- one community

struct CommunityPage: View {
    @Environment(Launcher.self) private var app
    /// The build's pictures open a part at once: `-part roles`.
    @State private var part = UserDefaults.standard.string(forKey: "part") ?? ""
    var body: some View {
        let id = app.room?.community ?? ""
        if let c = Social.shared.communities.community(id) {
            if part.isEmpty { ChannelView(c: c, channel: app.room?.channel ?? "") { part = $0 }.id(app.room?.channel) } else {
                Page(title: title, back: { part = "" }) { Part(c: c, channel: app.room?.channel ?? "", part: part) { part = "" } }
            }
        } else {
            Page(title: t("Społeczność", "Community")) { Note(Social.shared.connected ? t("Nie jesteś już w tej społeczności.", "You are not in this community any more.") : t("Łączenie…", "Connecting…")) }
        }
    }

    private var title: String {
        switch part {
        case "members": t("Członkowie", "Members")
        case "pins": t("Przypięte wiadomości", "Pinned messages")
        case "poll": t("Nowa ankieta", "New poll")
        case "requests": t("Prośby o dołączenie", "Requests to join")
        case "reports": t("Zgłoszenia wiadomości", "Reported messages")
        case "links": t("Linki zaproszeń", "Invite links")
        case "slow": t("Tryb powolny", "Slow mode")
        case "bans": t("Bany", "Bans")
        case "settings": t("Ustawienia społeczności", "Community settings")
        case "channels": t("Kanały", "Channels")
        case "roles": t("Role", "Roles")
        case "log": t("Dziennik moderacji", "Moderation log")
        default: t("O społeczności", "About the community")
        }
    }
}

private struct ChannelView: View {
    @Environment(Launcher.self) private var app
    let c: Community, channel: String, go: (String) -> Void
    @State private var trouble: String?
    @State private var reply: Post?
    @State private var editing: Post?
    @State private var edited = ""
    @State private var sure: Sure?
    @State private var photo: PhotosPickerItem?
    @State private var busy = false

    private var all: Communities { Social.shared.communities }

    var body: some View {
        let ch = c.channels.first { $0.id == channel }, now = all.room?.channel == channel ? all.room : nil
        VStack(alignment: .leading, spacing: 8) {
            head(ch, now)
            Chips(options: c.channels.map { ($0.id, tab($0)) }, chosen: channel) { app.openCommunity(c.id, $0) }
            Note(hint(ch))
            if let trouble { Note(trouble, .bad) }
            messages(now, ch)
            if let ch, let now { foot(ch, now) }
        }
        .frame(maxWidth: 720).padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity)
        .task(id: "\(channel) \(Social.shared.connected)") {
            guard Social.shared.me != nil, ch != nil else { return }
            do {
                try await all.open(c.id, channel)
                trouble = nil
            } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
        }
        .onDisappear { if all.room?.channel == channel { all.close() } }
        .modifier(Asking(sure: $sure))
    }

    private func tab(_ ch: Channel) -> String {
        (ch.kind == "announcements" ? "" : "# ") + ch.name + (ch.id == channel ? "" : ch.mentions > 0 ? " @\(ch.mentions)" : ch.unread > 0 ? " •" : "")
    }

    private func hint(_ ch: Channel?) -> String {
        guard let ch else { return t("Tego kanału już nie ma.", "This channel is gone.") }
        if !Social.shared.connected { return t("Łączenie…", "Connecting…") }
        return t("Ten czat nie jest szyfrowany: czytają go wszyscy członkowie.", "This chat is not encrypted: all members read it.") + (ch.slowMode > 0 ? t(" Tryb powolny: \(wait(ch.slowMode)).", " Slow mode: \(wait(ch.slowMode)).") : "")
    }

    private func head(_ ch: Channel?, _ now: Room?) -> some View {
        HStack(spacing: 4) {
            Button { app.back() } label: {
                HStack(spacing: 14) {
                    Icon(sign: Sign.back, color: .muted, size: 17)
                    Title(text: c.name)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(Pressed()).accessibilityHint(t("Wróć", "Back"))
            let pins = now?.pins ?? 0, asks = c.can("requests") ? c.j.int("pending") : 0, told = c.can("reports") ? c.j.int("reports") : 0
            if pins > 0 { Tool(sign: "\u{f08d}", name: t("Przypięte wiadomości: \(pins)", "Pinned messages: \(pins)")) { go("pins") } }
            if asks > 0 { Tool(sign: Sign.invite, name: t("Prośby o dołączenie: \(asks)", "Requests to join: \(asks)"), color: .gold) { go("requests") } }
            if told > 0 { Tool(sign: Signs.of("flag"), name: t("Zgłoszenia wiadomości: \(told)", "Reported messages: \(told)"), color: .gold) { go("reports") } }
            Tool(sign: Sign.group, name: t("Członkowie", "Members")) { go("members") }
            Menu {
                Button(t("O społeczności i powiadomienia", "About and notifications")) { go("about") }
                if (now?.pins ?? 0) > 0 { Button(t("Przypięte wiadomości", "Pinned messages") + " (\(now?.pins ?? 0))") { go("pins") } }
                if all.limits.int("pollOptions") > 0, ch?.canPost == true, !future(max(c.j.int("mutedUntil"), now?.mutedUntil ?? 0)) { Button(t("Nowa ankieta", "New poll")) { go("poll") } }
                if c.can("requests") { Button(t("Prośby o dołączenie", "Requests to join") + " (\(c.j.int("pending")))") { go("requests") } }
                if c.can("reports") { Button(t("Zgłoszenia wiadomości", "Reported messages") + " (\(c.j.int("reports")))") { go("reports") } }
                if c.links { Button(t("Linki zaproszeń", "Invite links")) { go("links") } }
                if c.can("slowMode"), ch != nil { Button(t("Tryb powolny", "Slow mode")) { go("slow") } }
                if c.can("ban") { Button(t("Bany", "Bans")) { go("bans") } }
                if c.can("log") { Button(t("Dziennik moderacji", "Moderation log")) { go("log") } }
                if c.can("manageChannels") { Button(t("Kanały", "Channels")) { go("channels") } }
                if c.can("manageRoles") { Button(t("Role", "Roles")) { go("roles") } }
                if c.runs { Button(t("Nazwa, opis, logo i serwer", "Name, description, logo and server")) { go("settings") } }
            } label: { Icon(sign: Sign.more, color: c.j.int("pending") + c.j.int("reports") > 0 ? .gold : .muted).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel(t("Więcej: \(c.name)", "More: \(c.name)"))
        }
    }

    private func messages(_ now: Room?, _ ch: Channel?) -> some View {
        let posts = now?.posts ?? []
        return ScrollViewReader { place in
            ScrollView {
                LazyVStack(spacing: 6) {
                    if now?.more == true { Small(t("Wczytaj wcześniejsze", "Load earlier ones"), .muted) { app.talk { try await all.older() } } }
                    if now?.loaded == true, posts.isEmpty { Note(ch?.kind == "announcements" ? t("Tu administratorzy piszą ogłoszenia dla wszystkich.", "Here admins write announcements for everyone.") : t("Napisz pierwszą wiadomość.", "Write the first message.")) }
                    ForEach(Array(posts.enumerated()), id: \.element.id) { i, p in
                        let before = i > 0 ? posts[i - 1] : nil
                        if before.map({ !Calendar.current.isDate($0.at, inSameDayAs: p.at) }) ?? true { Text(p.at.formatted(date: .long, time: .omitted)).font(.outfit(12)).foregroundStyle(Color.faint) }
                        PostView(p: p, author: before?.from != p.from, change: { change(p, $0, $1, $2) }) { options(p, now, ch) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively)
            .onChange(of: posts.last?.id) { _, last in if let last { withAnimation(app.calm ? nil : .easeOut(duration: 0.2)) { place.scrollTo(last, anchor: .bottom) } } }
        }
    }

    private func change(_ p: Post, _ method: String, _ what: String, _ body: Json?) { app.talk { try await all.change(p, method, what, body) } }

    @ViewBuilder private func options(_ p: Post, _ now: Room?, _ ch: Channel?) -> some View {
        let mine = p.from == Social.shared.me?.id, removes = c.can("deleteMessage", p.author)
        if !p.deleted {
            if ch?.canPost == true { Button(t("Odpowiedz", "Reply")) { reply = p; editing = nil } }
            Menu(t("Dodaj reakcję", "Add a reaction")) {
                ForEach(["👍", "❤️", "😂", "😮", "😢", "🔥", "👎", "🎉", "👏", "🤔", "💀", "✅"], id: \.self) { e in Button(e) { change(p, "POST", "/reactions", ["emoji": e, "on": true]) } }
            }
            if p.canEdit(Social.shared.me?.id, now?.editMs ?? 0) { Button(t("Edytuj", "Edit")) { edited = p.text; editing = p; reply = nil } }
            if p.image == nil, p.poll == nil, p.gif == nil { Button(t("Kopiuj", "Copy")) { UIPasteboard.general.string = p.text } }
            if c.can("pin") { Button(p.pinned ? t("Odepnij", "Unpin") : t("Przypnij", "Pin")) { change(p, "POST", "/pin", ["pinned": !p.pinned]) } }
            if p.pollOpen, mine || c.can("pin") { Button(t("Zakończ ankietę", "End the poll")) { change(p, "POST", "/poll/close", nil) } }
            if mine || removes {
                if p.picture != nil {
                    Button(t("Usuń samo zdjęcie", "Delete only the picture"), role: .destructive) {
                        sure = Sure(title: t("Usunąć zdjęcie?", "Delete the picture?"), text: t("Zniknie u wszystkich, a wiadomość zostanie z napisem „Zdjęcia już nie ma”. Tego nie da się cofnąć.", "It disappears for everyone; the message stays and says “The picture is gone”. This cannot be undone."), yes: t("Usuń", "Delete")) { _ in change(p, "DELETE", "/image", nil) }
                    }
                }
                Button(t("Usuń", "Delete"), role: .destructive) {
                    sure = Sure(title: t("Usunąć wiadomość?", "Delete the message?"), text: t("Zniknie u wszystkich w społeczności. Tego nie da się cofnąć.", "It disappears for everyone in the community. This cannot be undone."), yes: t("Usuń", "Delete")) { _ in change(p, "DELETE", "", nil) }
                }
            }
            if !mine {
                Button(t("Zgłoś", "Report"), role: .destructive) {
                    sure = Sure(title: t("Zgłosić wiadomość?", "Report the message?"), text: t("Zobaczą ją moderatorzy tej społeczności i administracja SlashClient.", "This community's moderators and SlashClient's team will see it."), yes: t("Zgłoś", "Report"), reason: true) { why in
                        app.talk(t("Zgłoszono. Dziękujemy!", "Reported. Thank you!")) { try await all.change(p, "POST", "/report", ["reason": why]) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func foot(_ ch: Channel, _ now: Room) -> some View {
        let muted = max(c.j.int("mutedUntil"), now.mutedUntil)
        if !ch.canPost { Note(ch.kind == "custom" ? t("W tym kanale możesz tylko czytać.", "You can only read in this channel.") : t("Tu piszą tylko administratorzy społeczności.", "Only the community's admins write here.")) } else if future(muted) {
            Note(t("Wyciszono Cię do \(moment(muted)): możesz tylko czytać.", "You are muted until \(moment(muted)): you can only read."))
        } else { composer(now) }
    }

    private func composer(_ now: Room) -> some View {
        let key = c.id + "/" + channel, text = Binding(get: { editing == nil ? app.drafts[key] ?? "" : edited }, set: { if editing == nil { app.drafts[key] = $0 } else { edited = $0 } })
        let empty = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            if let about = editing.map({ t("Zmieniasz: ", "Changing: ") + $0.text }) ?? reply.map({ t("Odpowiadasz: ", "Replying to: ") + $0.name + ": " + $0.short }) {
                HStack {
                    Note(about).lineLimit(1)
                    Small(t("Anuluj", "Cancel"), .muted) { editing = nil; reply = nil }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                if editing == nil { GifButton { say(now, key, $0) } }
                if all.limits.int("imageBytes") > 0, editing == nil {
                    PhotosPicker(selection: $photo, matching: .images) { Icon(sign: Sign.picture, color: .muted, size: 17).frame(width: 44, height: 46).contentShape(.rect) }.accessibilityLabel(t("Wyślij zdjęcie", "Send a picture"))
                }
                TextField("", text: text, prompt: Text(t("Napisz wiadomość", "Write a message")).foregroundStyle(Color.faint), axis: .vertical).lineLimit(1...5)
                    .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 46).glass(10, fill: .well).accessibilityLabel(t("Wiadomość", "Message"))
                Button { say(now, key, text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)) } label: { Icon(sign: Sign.send, color: .white, size: 17).frame(width: 46, height: 46).background(app.look.accent, in: .rect(cornerRadius: 10)) }
                    .buttonStyle(Pressed()).accessibilityLabel(t("Wyślij", "Send")).disabled(empty)
            }
        }
        .disabled(busy)
        .onChange(of: photo) {
            guard let photo else { return }
            self.photo = nil
            hurry {
                guard let data = try await photo.loadTransferable(type: Data.self) else { throw SocialError("bad_image") }
                try await all.sendPicture(now, data)
            }
        }
    }

    private func say(_ now: Room, _ key: String, _ text: String) {
        hurry {
            if let old = editing {
                try await all.change(old, "POST", "/edit", ["text": text])
                editing = nil
            } else {
                var body: Json = ["text": text]
                if let reply { body["replyTo"] = reply.id }
                try await all.send(now, body)
                if !text.hasPrefix("[GIF]") { app.drafts[key] = nil }
                reply = nil
            }
        }
    }

    private func hurry(_ work: @escaping () async throws -> Void) {
        busy = true
        app.talk {
            defer { busy = false }
            try await work()
        }
    }
}

private struct PostView<Options: View>: View {
    @Environment(Launcher.self) private var app
    let p: Post, author: Bool, change: (String, String, Json?) -> Void
    @ViewBuilder let options: Options

    var body: some View {
        let me = Social.shared.me?.id ?? "", mine = p.from == me, side: HorizontalAlignment = mine ? .trailing : .leading
        VStack(alignment: side, spacing: 4) {
            bubble(mine).padding(.horizontal, 12).padding(.vertical, 8)
                .glass(14, fill: p.mentions.contains(me) ? Color.gold.opacity(0.16) : mine ? app.look.accent.opacity(0.22) : Color.shine.opacity(0.05))
                .frame(maxWidth: 300, alignment: mine ? .trailing : .leading)
                .contextMenu { options }
            if !p.deleted, !p.j.list("reactions").isEmpty { reactions }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    private func bubble(_ mine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if author, !mine {
                let role = p.author.text("role"), own = p.author.object("customRole")?.text("name") ?? ""
                Text([p.name, role.isEmpty || role == "member" ? "" : roleName(role), own].filter { !$0.isEmpty }.joined(separator: " · ")).font(.outfit(12, bold: true)).foregroundStyle(app.look.light)
            }
            if let r = p.j.object("replyTo") {
                Text(r.yes("deleted") || !r.has("author") ? t("Wiadomość niedostępna", "Message not available") : (r.object("author")?.text("name") ?? "") + ": " + Gif.less(r.text("text")))
                    .font(.outfit(12)).foregroundStyle(Color.muted).lineLimit(2).padding(8).glass(8, fill: .well)
            }
            content
            Text([p.at.formatted(date: .omitted, time: .shortened), p.j.int("editedAt") > 0 && !p.deleted ? t("edytowano", "edited") : "", p.pinned ? t("przypięta", "pinned") : ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.outfit(11)).foregroundStyle(Color.faint)
        }
    }

    @ViewBuilder private var content: some View {
        if p.deleted { Text(t("Wiadomość usunięta", "Message deleted")).foregroundStyle(Color.faint) } else if let poll = p.poll { votes(poll) } else if let id = p.picture {
            let w = p.image?.int("w") ?? 0, h = p.image?.int("h") ?? 0
            ChatPicture(id: id, shape: w > 0 && h > 0 ? Double(w) / Double(h) : 1) { try await Social.shared.picture(id, "/v1/communities/\(p.community)/images/") }
        } else if p.image != nil { Text(t("Zdjęcia już nie ma", "The picture is gone")).foregroundStyle(Color.faint) } else if let gif = p.gif { GifPicture(gif: gif) } else {
            Text(linked(p.text))
            CommunityLink(text: p.text)
        }
    }

    private var reactions: some View {
        HStack(spacing: 4) {
            ForEach(Array(p.j.list("reactions").prefix(6).enumerated()), id: \.offset) { _, r in
                let me = r.yes("me"), e = r.text("emoji")
                Button { change("POST", "/reactions", ["emoji": e, "on": !me]) } label: {
                    Text("\(e) \(r.int("count"))").font(.outfit(13)).foregroundStyle(Color.ink).padding(.horizontal, 10).frame(minHeight: 34).glass(14, fill: me ? app.look.accent.opacity(0.3) : .glass)
                }
                .buttonStyle(Pressed())
                .contextMenu {
                    Button(t("Kto zareagował?", "Who reacted?")) {
                        app.talk { app.message = e + " " + reactors(try await Social.shared.call("GET", "/v1/communities/\(p.community)/channels/\(p.channel)/messages/\(p.id)/reactions"), e) }
                    }
                }
            }
        }
    }

    private func votes(_ poll: Json) -> some View {
        let options = poll.list("options"), several = poll.yes("multiple"), mine = p.votes, whole = several ? poll.int("voters") : options.reduce(0) { $0 + $1.int("votes") }
        return VStack(alignment: .leading, spacing: 6) {
            Text(poll.text("question")).font(.outfit(15, bold: true))
            ForEach(Array(options.enumerated()), id: \.offset) { i, o in
                let on = mine.contains(i), n = o.int("votes")
                // tapped again, the vote is taken back
                Button { change("POST", "/vote", ["options": on ? mine.filter { $0 != i } : several ? mine + [i] : [i]]) } label: {
                    HStack {
                        Text(o.text("text")).foregroundStyle(Color.ink)
                        Spacer(minLength: 8)
                        Text("\(whole == 0 ? 0 : Int((Double(n) * 100 / Double(whole)).rounded()))% · \(n)").font(.outfit(13)).foregroundStyle(Color.muted)
                    }
                    .padding(10).glass(8, fill: on ? app.look.accent.opacity(0.3) : .well)
                }
                .buttonStyle(Pressed()).disabled(!p.pollOpen).accessibilityAddTraits(on ? .isSelected : [])
            }
            Note([t("głosujących: \(poll.int("voters"))", "voters: \(poll.int("voters"))"), !p.pollOpen ? t("zakończona", "ended") : poll.int("endsAt") > 0 ? t("do ", "until ") + moment(poll.int("endsAt")) : "", several ? t("można wybrać kilka", "several can be picked") : ""].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }
}

// ---- people, and what the moderators and the founder look after

private struct Part: View {
    @Environment(Launcher.self) private var app
    let c: Community, channel: String, part: String, close: () -> Void
    @State private var round = 0
    @State private var typed = ""
    @State private var query = ""
    @State private var nick = ""
    @State private var question = ""
    @State private var answers = ["", ""]
    @State private var several = false
    @State private var hours = 0
    @State private var minutes = 10080
    @State private var address = ""
    @State private var version = ""
    @State private var sure: Sure?

    private var all: Communities { Social.shared.communities }
    private func act(_ method: String, _ path: String, _ body: Json? = nil, _ done: String? = nil, then: @escaping () -> Void = {}) {
        app.talk(done) {
            try await all.act(method, "/" + c.id + path, body)
            round += 1
            then()
        }
    }
    private func asked<V: View>(_ path: String, @ViewBuilder _ content: @escaping (Json) -> V) -> some View { Asked(path: "/v1/communities/" + c.id + path, key: round, content: content) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch part {
            case "members": members
            case "pins": pins
            case "poll": poll
            case "requests": requests
            case "reports": reports
            case "links": links
            case "slow": slow
            case "bans": bans
            case "settings": settings
            case "channels": ChannelList(c: c)
            case "roles": RoleList(c: c)
            case "log": ModerationLog(c: c)
            default: about
            }
        }
        .modifier(Asking(sure: $sure))
    }

    @ViewBuilder private var about: some View {
        Card {
            CommunityLine(c: c, line: roleName(c.role) + " · " + c.line) {}
            if !c.j.text("description").isEmpty { Text(linked(c.j.text("description"))) }
        }
        if Social.isAddress(c.server) { Item(sign: Sign.servers, title: t("Zagraj na serwerze społeczności", "Play on the community's server"), note: c.server) { app.join(c.server) } }
        Card {
            Heading(sign: Sign.chat, title: t("Powiadomienia", "Notifications"))
            Chips(options: [("all", t("Wszystkie", "All")), ("mentions", t("Tylko wzmianki (@nick)", "Only mentions (@nick)")), ("none", t("Bez powiadomień", "None"))], chosen: c.notify) { act("POST", "/notify", ["notify": $0]) }
            // only a public one can be on a profile
            if c.open { Switch(title: t("Pokazuj na moim profilu", "Show on my profile"), on: Binding(get: { c.j.yes("onProfile") }, set: { act("POST", "/profile", ["show": $0]) })) }
        }
        if c.role != "owner" {
            Item(sign: Sign.signOut, title: t("Opuść społeczność", "Leave the community"), note: c.name) {
                sure = Sure(title: t("Opuścić społeczność „\(c.name)”?", "Leave the community “\(c.name)”?"), text: c.open ? t("Możesz wrócić później.", "You can come back later.") : t("Wrócisz tylko na zaproszenie.", "You can come back only by invitation."), yes: t("Opuść", "Leave")) { _ in act("POST", "/leave") { app.screen = .communities } }
            }
        }
    }

    @ViewBuilder private var members: some View {
        if c.can("invite") {
            Card {
                Heading(sign: Sign.invite, title: t("Zaproś do społeczności", "Invite to the community"))
                HStack(spacing: 4) {
                    Field(name: t("Nick w SlashClient", "A SlashClient nick"), text: $nick).textInputAutocapitalization(.never)
                    Tool(sign: Sign.send, name: t("Zaproś", "Invite"), color: app.look.light) {
                        let who = nick.trimmingCharacters(in: .whitespaces)
                        act("POST", "/invites", ["handle": who.hasPrefix("@") ? String(who.dropFirst()) : who], t("Wysłano zaproszenie.", "Invitation sent."))
                        nick = ""
                    }
                    .disabled(nick.isEmpty)
                }
            }
        }
        Field(name: t("Szukaj członka", "Search members"), text: $typed)
            .task(id: typed) {
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { query = String(typed.trimmingCharacters(in: .whitespaces).prefix(40)) }
            }
        // shortcut: the first 50 and a search, add pages when a community is too big for that
        asked("/members?q=\(encoded(query))&offset=0&limit=50") { j in
            let found = j.list("members")
            Card {
                if found.isEmpty { Note(t("Nic nie pasuje.", "Nothing fits.")) }
                ForEach(found.map { ($0, Person($0)) }, id: \.1.id) { m, p in
                    Row(person: p, line: describe(m)) { if p.id != Social.shared.me?.id { options(m, p) } }
                }
                if j.int("total") > found.count { Note(t("Pokazano \(found.count) z \(j.int("total")). Resztę znajdziesz, wpisując nick.", "Showing \(found.count) of \(j.int("total")). Type a nick to find the others.")) }
            }
        }
    }

    private func describe(_ m: Json) -> String {
        let until = m.int("mutedUntil")
        return [m.object("customRole")?.text("name") ?? "", roleName(m.text("role")), m.yes("online") ? "online" : "", future(until) ? t("wyciszony do ", "muted until ") + moment(until) : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private func options(_ m: Json, _ p: Person) -> some View {
        let gives = c.gives(m.text("role")), mutes = c.can("mute", m), kicks = c.can("kick", m), bans = c.can("ban", m), at = "/members/" + p.id
        let own = m.object("customRole")?.text("id") ?? "", roles = c.can("manageRoles", m) ? c.givable.filter { $0.text("id") != own } : []
        if !gives.isEmpty || mutes || kicks || bans || !roles.isEmpty {
            Menu {
                ForEach(gives, id: \.self) { r in Button(t("Rola: ", "Role: ") + roleName(r)) { act("POST", at + "/role", ["role": r]) } }
                ForEach(roles.map { ($0.text("id"), $0.text("name")) }, id: \.0) { id, name in Button(t("Własna rola: ", "Own role: ") + name) { act("POST", at + "/custom-role", ["role": id]) } }
                if !own.isEmpty, c.can("manageRoles", m) { Button(t("Zdejmij własną rolę", "Take the own role away")) { act("POST", at + "/custom-role", ["role": NSNull()]) } }
                if mutes {
                    if future(m.int("mutedUntil")) { Button(t("Zdejmij wyciszenie", "Unmute")) { act("POST", at + "/mute", ["minutes": 0]) } } else {
                        ForEach([5, 60, 1440, 10080], id: \.self) { n in Button(t("Wycisz: ", "Mute: ") + life(n)) { act("POST", at + "/mute", ["minutes": n]) } }
                    }
                }
                if c.role == "owner" {
                    Button(t("Przekaż społeczność", "Hand the community over")) {
                        sure = Sure(title: t("Przekazać społeczność: \(p.name)?", "Hand the community over to \(p.name)?"), text: t("\(p.name) zostanie założycielem, a Ty administratorem.", "\(p.name) becomes the founder and you an admin."), yes: t("Przekaż", "Hand over")) { _ in act("POST", "/owner", ["user": p.id]) }
                    }
                }
                if kicks {
                    Button(t("Wyrzuć", "Remove"), role: .destructive) {
                        sure = Sure(title: t("Wyrzucić \(p.name)?", "Remove \(p.name)?"), text: t("Może wrócić później. Żeby nie mógł, zbanuj.", "They can come back later. To prevent that, ban."), yes: t("Wyrzuć", "Remove")) { _ in act("DELETE", at) }
                    }
                }
                if bans {
                    Button(t("Zbanuj", "Ban"), role: .destructive) {
                        sure = Sure(title: t("Zbanować \(p.name)?", "Ban \(p.name)?"), text: t("Wypadnie ze społeczności i nie wróci, dopóki nie zdejmiesz bana. Powód widzą moderatorzy.", "They leave and cannot come back until you lift the ban. Moderators see the reason."), yes: t("Zbanuj", "Ban"), reason: true) { act("POST", "/bans", ["user": p.id, "reason": $0]) }
                    }
                }
            } label: { Icon(sign: Sign.more, color: .muted).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel(t("Więcej: \(p.name)", "More: \(p.name)"))
        }
    }

    private var pins: some View {
        asked("/channels/\(channel)/pins") { j in
            let list = j.list("pins")
            if list.isEmpty { Note(t("Nic tu nie przypięto.", "Nothing is pinned here.")) }
            ForEach(list.map { Post($0.object("message") ?? [:]) }) { p in
                Card {
                    Text("\(p.name) · \(moment(p.j.int("at")))").font(.outfit(14, bold: true))
                    Text(linked(p.short))
                    if c.can("pin") {
                        Small(t("Odepnij", "Unpin"), .muted) {
                            app.talk {
                                try await all.change(p, "POST", "/pin", ["pinned": false])
                                round += 1
                            }
                        }
                    }
                }
            }
        }
    }

    private var poll: some View {
        Card {
            Field(name: t("Pytanie", "Question"), text: $question)
            ForEach(answers.indices, id: \.self) { i in Field(name: t("Odpowiedź \(i + 1)", "Answer \(i + 1)"), text: $answers[i]) }
            if answers.count < all.limits.int("pollOptions") { Small(t("Dodaj odpowiedź", "Add an answer"), .muted) { answers.append("") } }
            Switch(title: t("Można wybrać kilka", "Several can be picked"), on: $several)
            Chips(options: [(0, t("bez terminu", "no end")), (1, "1 h"), (24, t("1 dzień", "1 day")), (72, t("3 dni", "3 days")), (168, t("7 dni", "7 days"))], chosen: hours) { hours = $0 }
            Primary(t("Wyślij ankietę", "Send the poll")) {
                let list = answers.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                var new: Json = ["question": question.trimmingCharacters(in: .whitespaces), "options": list, "multiple": several]
                if hours > 0 { new["endsAt"] = Int(Date.now.timeIntervalSince1970 * 1000) + hours * 3_600_000 }
                let body: Json = ["poll": new, "lang": t("pl", "en")]
                app.talk {
                    try await all.send(Room(community: c.id, channel: channel), body)
                    close()
                }
            }
            .disabled(question.isEmpty || answers.filter { !$0.isEmpty }.count < 2)
        }
    }

    private var requests: some View {
        asked("/requests") { j in
            let list = j.list("requests").map(Person.init)
            if list.isEmpty { Note(t("Nikt nie czeka.", "Nobody waits.")) }
            ForEach(list) { p in
                Row(person: p, line: "@" + p.handle) {
                    Tool(sign: Sign.done, name: t("Przyjmij: \(p.name)", "Accept: \(p.name)"), color: app.look.light) { act("POST", "/requests/\(p.id)/accept") }
                    Tool(sign: Sign.close, name: t("Odrzuć: \(p.name)", "Decline: \(p.name)")) { act("POST", "/requests/\(p.id)/decline") }
                }
            }
        }
    }

    private var reports: some View {
        asked("/reports") { j in
            let list = j.list("reports")
            if list.isEmpty { Note(t("Brak zgłoszeń.", "No reports.")) }
            ForEach(Array(list.enumerated()), id: \.offset) { _, r in report(r) }
        }
    }

    private func report(_ r: Json) -> some View {
        let m = r.object("message") ?? [:], id = (r["id"] as? NSNumber)?.stringValue ?? r.text("id")
        return Card {
            Text((m.object("author")?.text("name") ?? "?") + ": " + m.text("text"))
            let others = r.int("count") - 1
            Note(t("Zgłasza: ", "Reported by: ") + (r.object("reporter")?.text("name") ?? "") + (others > 0 ? t(" (i \(others) innych)", " (and \(others) more)") : "") + " · " + (r.text("reason").isEmpty ? t("bez powodu", "no reason") : r.text("reason")))
            HStack(spacing: 8) {
                Small(t("Odrzuć zgłoszenie", "Dismiss")) { act("POST", "/reports/\(id)/resolve", ["action": "dismiss"]) }
                if m.object("current")?.yes("deleted") == false { Small(t("Usuń wiadomość", "Delete the message"), .bad) { act("POST", "/reports/\(id)/resolve", ["action": "delete"]) } }
            }
        }
    }

    private func life(_ n: Int) -> String { n == 0 ? t("bez terminu", "for good") : n < 1440 ? wait(n * 60) : t("\(n / 1440) dni", "\(n / 1440) days") }

    private var links: some View {
        asked("/links") { j in
            Card {
                Heading(sign: Sign.link, title: t("Nowy link", "New link"))
                Note(t("Kto go dostanie, dołącza od razu, także do prywatnej społeczności.", "Whoever gets it joins at once, also a private community."))
                Chips(options: ((j["expiries"] as? [NSNumber])?.map(\.intValue) ?? [minutes]).map { ($0, life($0)) }, chosen: minutes) { minutes = $0 }
                Primary(t("Utwórz link", "Make the link")) { act("POST", "/links", ["minutes": minutes, "uses": 0]) }
            }
            ForEach(Array(j.list("links").enumerated()), id: \.offset) { _, l in
                Card {
                    Text(l.text("url")).foregroundStyle(app.look.light).textSelection(.enabled)
                    Note(t("Użyto: \(l.int("uses"))", "Used: \(l.int("uses"))") + (l.int("expiresAt") > 0 ? t(" · do ", " · until ") + moment(l.int("expiresAt")) : ""))
                    HStack(spacing: 8) {
                        Small(t("Kopiuj", "Copy")) { UIPasteboard.general.string = l.text("url") }
                        Small(t("Wyłącz link", "Turn the link off"), .bad) { act("DELETE", "/links/" + l.text("code")) }
                    }
                }
            }
        }
    }

    private var slow: some View {
        let now = c.channels.first { $0.id == channel }
        return Card {
            Heading(sign: Sign.chat, title: now?.name ?? "")
            Note(t("Co ile każdy członek może napisać na tym kanale. Moderatorów to nie dotyczy.", "How often each member can write in this channel. Moderators are not held."))
            Chips(options: [0, 5, 10, 30, 60, 300, 900, 3600].map { ($0, $0 == 0 ? t("wyłączony", "off") : wait($0)) }, chosen: now?.slowMode ?? 0) { act("POST", "/channels/\(channel)/slowmode", ["seconds": $0], then: close) }
        }
    }

    private var bans: some View {
        asked("/bans") { j in
            let list = j.list("bans")
            if list.isEmpty { Note(t("Nikt nie ma bana.", "Nobody is banned.")) }
            ForEach(list.map { ($0, Person($0)) }, id: \.1.id) { b, p in
                Row(person: p, line: b.text("reason").isEmpty ? moment(b.int("at")) : b.text("reason")) { Small(t("Zdejmij", "Lift")) { act("DELETE", "/bans/" + p.id) } }
            }
        }
    }

    @ViewBuilder private var settings: some View {
        Card { About(community: c, yes: t("Zapisz", "Save")) { act("POST", "/settings", $0, t("Zapisano.", "Saved.")) } }
        Card {
            Heading(sign: Sign.picture, title: "Logo")
            LogoButtons(has: c.j.has("logo"), path: "/v1/communities/\(c.id)/logo") { try await all.load() }
        }
        Card {
            Heading(sign: Sign.servers, title: t("Serwer społeczności", "The community's server"))
            Field(name: t("Adres (puste: bez serwera)", "Address (empty: no server)"), text: $address).textInputAutocapitalization(.never).onAppear {
                address = c.server
                version = c.j.object("server")?.text("version") ?? ""
            }
            Field(name: t("Wersja gry (opcjonalnie)", "Game version (optional)"), text: $version).textInputAutocapitalization(.never)
            Small(t("Zapisz serwer", "Save the server")) { act("POST", "/server", ["address": address.trimmingCharacters(in: .whitespaces), "version": version.trimmingCharacters(in: .whitespaces)], t("Zapisano.", "Saved.")) }
        }
        if c.role == "owner" {
            Item(sign: Sign.delete, title: t("Usuń społeczność", "Delete the community"), note: t("Razem z całym czatem, dla wszystkich", "With all its chat, for everyone")) {
                sure = Sure(title: t("Usunąć „\(c.name)”?", "Delete “\(c.name)”?"), text: t("Społeczność i cały jej czat znikną dla wszystkich (osób: \(c.j.int("members"))). Tego nie da się cofnąć.", "The community and all its chat disappear for everyone (people: \(c.j.int("members"))). This cannot be undone."), yes: t("Usuń", "Delete")) { _ in act("DELETE", "") { app.screen = .communities } }
            }
        }
    }
}

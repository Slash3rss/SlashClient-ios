import PhotosUI
import SwiftUI

/// Chosen from Photos, cut to a square and sent; or taken away.
struct LogoButtons: View {
    @Environment(Launcher.self) private var app
    let has: Bool, path: String, done: () async throws -> Void
    @State private var photo: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $photo, matching: .images) {
                Text(has ? t("Zmień logo", "Change the logo") : t("Dodaj logo", "Add a logo")).font(.outfit(14, bold: true)).foregroundStyle(Color.ink).padding(.horizontal, 16).frame(minHeight: 44).glass(10, fill: .well)
            }
            if has {
                Small(t("Usuń logo", "Remove the logo"), .bad) {
                    app.talk {
                        _ = try await Social.shared.call("DELETE", path)
                        try await done()
                    }
                }
            }
        }
        .onChange(of: photo) {
            guard let photo else { return }
            self.photo = nil
            app.talk {
                guard let data = try await photo.loadTransferable(type: Data.self) else { throw SocialError("bad_image") }
                _ = try await Social.shared.upload(path, Social.logo(data), "image/png")
                try await done()
            }
        }
    }
}

/// Things to tick; what they are called by the ids.
private struct Ticks: View {
    let list: [(id: String, name: String)]
    @Binding var on: Set<String>
    var body: some View {
        ForEach(list, id: \.id) { x in Switch(title: x.name, on: Binding(get: { on.contains(x.id) }, set: { if $0 { on.insert(x.id) } else { on.remove(x.id) } })) }
    }
}

/// The ids with the one at `i` a place higher.
private func up(_ list: [Json], _ i: Int) -> Json {
    var ids = list.map { $0.text("id") }
    ids.swapAt(i, i - 1)
    return ["order": ids]
}

private struct Doomed { let title, text, path: String }

/// A question before something is deleted for everyone.
private struct Deleting: ViewModifier {
    @Binding var doomed: Doomed?
    let act: (String) -> Void
    func body(content: Content) -> some View {
        content.alert(doomed?.title ?? "", isPresented: Binding($doomed), presenting: doomed) { d in
            Button(t("Usuń", "Delete"), role: .destructive) { act(d.path) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text($0.text) }
    }
}

// ---- channels

struct ChannelList: View {
    @Environment(Launcher.self) private var app
    let c: Community
    @State private var round = 0
    /// An empty one: a new channel.
    @State private var open: Json?
    @State private var doomed: Doomed?

    private func act(_ method: String, _ path: String, _ body: Json? = nil) {
        app.talk {
            try await Social.shared.communities.act(method, "/\(c.id)/channels" + path, body)
            open = nil
            round += 1
        }
    }

    var body: some View {
        Asked(path: "/v1/communities/\(c.id)/channels", key: round) { now in
            let list = now.list("channels")
            Card {
                ForEach(Array(list.enumerated()), id: \.offset) { i, j in row(list, i, j) }
                if list.count < now.int("limit") { Small(t("Nowy kanał", "New channel")) { open = [:] } }
            }
            if let open {
                ChannelForm(channel: open, roles: now.list("roles").map { (id: $0.text("id"), name: $0.text("name")) }, close: { self.open = nil }) { act("POST", open.has("id") ? "/" + open.text("id") : "", $0) }.id(open.text("id"))
            }
        }
        .modifier(Deleting(doomed: $doomed) { act("DELETE", $0) })
    }

    private func row(_ list: [Json], _ i: Int, _ j: Json) -> some View {
        let ch = Channel(j: j), closed = !["", "member"].contains(j.text("readRole"))
        return HStack(spacing: 4) {
            Icon(sign: ch.kind == "announcements" ? "\u{f0a1}" : closed ? "\u{f023}" : Sign.channel, color: app.look.light).frame(width: 26)
            Text(ch.name).font(.outfit(15, bold: true)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if i > 0 { Tool(sign: "\u{f062}", name: t("Wyżej: \(ch.name)", "Move up: \(ch.name)")) { act("POST", "/order", up(list, i)) } }
            Tool(sign: Sign.edit, name: t("Zmień: \(ch.name)", "Change: \(ch.name)")) { open = j }
            if ch.kind == "custom" {
                Tool(sign: Sign.delete, name: t("Usuń: \(ch.name)", "Delete: \(ch.name)")) {
                    doomed = Doomed(title: t("Usunąć kanał „\(ch.name)”?", "Delete the channel “\(ch.name)”?"), text: t("Znikną wszystkie jego wiadomości. Tego nie da się cofnąć.", "All its messages disappear. This cannot be undone."), path: "/" + ch.id)
                }
            }
        }
    }
}

private struct ChannelForm: View {
    let channel: Json, roles: [(id: String, name: String)], close: () -> Void, save: (Json) -> Void
    @State private var name = ""
    @State private var read = "member"
    @State private var write = "member"
    @State private var readers: Set<String> = []
    @State private var writers: Set<String> = []

    private var new: Bool { !channel.has("id") }
    private var custom: Bool { new || channel.text("kind") == "custom" }

    var body: some View {
        let from = [("member", t("Wszyscy", "Everyone")), ("moderator", t("Moderatorzy i wyżej", "Moderators and up")), ("admin", t("Tylko administratorzy", "Only admins"))]
        Card {
            Heading(sign: Sign.edit, title: new ? t("Nowy kanał", "New channel") : Channel(j: channel).name)
            if custom {
                Field(name: t("Nazwa: 2–24 litery, cyfry, - i _", "Name: 2–24 letters, digits, - and _"), text: $name).textInputAutocapitalization(.never)
                Note(t("Kto czyta", "Who reads"))
                Chips(options: from, chosen: read) { read = $0 }
                if read != "member" { Ticks(list: roles, on: $readers) }
            }
            Note(t("Kto pisze", "Who writes"))
            Chips(options: from, chosen: write) { write = $0 }
            if write != "member" { Ticks(list: roles, on: $writers) }
            Primary(t("Zapisz", "Save")) {
                var body: Json = ["postRole": write, "writeRoles": Array(writers)]
                // the two every community has keep their names and stay open to everyone
                if custom { body.merge(["name": name.trimmingCharacters(in: .whitespaces), "readRole": read, "readRoles": Array(readers)]) { $1 } }
                save(body)
            }
            .disabled(custom && name.isEmpty)
            Small(t("Anuluj", "Cancel"), .muted, action: close)
        }
        .onAppear {
            name = channel.text("name")
            if channel.has("readRole") { read = channel.text("readRole") }
            if channel.has("postRole") { write = channel.text("postRole") }
            readers = Set(channel["readRoles"] as? [String] ?? [])
            writers = Set(channel["writeRoles"] as? [String] ?? [])
        }
    }
}

// ---- roles

private func permission(_ p: String) -> String {
    switch p {
    case "postReadOnly": t("Pisanie w kanałach tylko do odczytu", "Writing in read-only channels")
    case "pin": t("Przypinanie wiadomości", "Pinning messages")
    case "deleteMessage": t("Usuwanie wiadomości", "Deleting messages")
    case "mute": t("Wyciszanie", "Muting")
    case "kick": t("Wyrzucanie", "Removing members")
    case "ban": t("Banowanie", "Banning")
    case "invite": t("Zapraszanie", "Inviting")
    case "requests": t("Przyjmowanie próśb", "Accepting requests")
    case "reports": t("Zgłoszenia", "Reports")
    case "log": t("Dziennik moderacji", "Moderation log")
    case "slowMode": t("Tryb powolny", "Slow mode")
    case "manageChannels": t("Zarządzanie kanałami", "Managing channels")
    case "manageRoles": t("Zarządzanie rolami", "Managing roles")
    default: p
    }
}

/// A role's own colour, like "#60a5fa".
func roleColor(_ hex: String) -> Color { hex.count == 7 && hex.hasPrefix("#") ? UInt32(hex.dropFirst(), radix: 16).map { Color(hex: $0) } ?? .muted : .muted }

struct RoleList: View {
    @Environment(Launcher.self) private var app
    let c: Community
    @State private var round = 0
    @State private var open: Json?
    @State private var doomed: Doomed?

    private func act(_ method: String, _ path: String, _ body: Json? = nil) {
        app.talk {
            try await Social.shared.communities.act(method, "/\(c.id)/roles" + path, body)
            open = nil
            round += 1
        }
    }

    var body: some View {
        Note(t("Rola daje nazwę i kolor przy nicku oraz dodatkowe uprawnienia. Nadasz ją na liście członków; wyższa stoi nad niższą.", "A role gives a name and a colour by the nick, and more permissions. Give it in the member list; a higher one stands above a lower one."))
        Asked(path: "/v1/communities/\(c.id)/roles", key: round) { now in
            let list = now.list("roles")
            Card {
                if list.isEmpty { Note(t("Nie ma jeszcze własnych ról.", "There are no roles of its own yet.")) }
                ForEach(Array(list.enumerated()), id: \.offset) { i, r in row(list, i, r) }
                if now.yes("manage"), list.count < now.int("limit") { Small(t("Nowa rola", "New role")) { open = [:] } }
            }
            if let open {
                // nobody gives what they do not have
                RoleForm(role: open, mine: now.list("permissions").filter { $0.yes("mine") }.map { $0.text("id") }, close: { self.open = nil }) { act("POST", open.has("id") ? "/" + open.text("id") : "", $0) }.id(open.text("id"))
            }
        }
        .modifier(Deleting(doomed: $doomed) { act("DELETE", $0) })
    }

    private func row(_ list: [Json], _ i: Int, _ r: Json) -> some View {
        let name = r.text("name")
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.outfit(15, bold: true)).foregroundStyle(roleColor(r.text("color"))).lineLimit(1)
                Text(t("osób: \(r.int("members"))", "people: \(r.int("members"))")).font(.outfit(13)).foregroundStyle(Color.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if r.yes("manage") {
                if i > 0, c.runs { Tool(sign: "\u{f062}", name: t("Wyżej: \(name)", "Move up: \(name)")) { act("POST", "/order", up(list, i)) } }
                Tool(sign: Sign.edit, name: t("Zmień: \(name)", "Change: \(name)")) { open = r }
                Tool(sign: Sign.delete, name: t("Usuń: \(name)", "Delete: \(name)")) {
                    doomed = Doomed(title: t("Usunąć rolę „\(name)”?", "Delete the role “\(name)”?"), text: t("Straci ją każdy, kto ją ma.", "Everyone who has it loses it."), path: "/" + r.text("id"))
                }
            }
        }
    }
}

private struct RoleForm: View {
    let role: Json, mine: [String], close: () -> Void, save: (Json) -> Void
    @State private var name = ""
    @State private var color = "#60a5fa"
    @State private var can: Set<String> = []
    private static let colors = [
        ("#f87171", t("czerwony", "red")), ("#fb923c", t("pomarańczowy", "orange")), ("#facc15", t("żółty", "yellow")), ("#4ade80", t("zielony", "green")), ("#22d3ee", t("błękitny", "cyan")),
        ("#60a5fa", t("niebieski", "blue")), ("#a78bfa", t("fioletowy", "purple")), ("#f472b6", t("różowy", "pink")), ("#94a3b8", t("szary", "grey")),
    ]

    var body: some View {
        let own = Self.colors.contains { $0.0 == color } ? [] : [(color, color)]
        Card {
            Heading(sign: Sign.edit, title: role.has("id") ? role.text("name") : t("Nowa rola", "New role"))
            Field(name: t("Nazwa roli", "Role name"), text: $name)
            HStack(spacing: 0) {
                ForEach(Self.colors + own, id: \.0) { hex, word in
                    Button { color = hex } label: {
                        Circle().fill(roleColor(hex)).frame(width: 24, height: 24).padding(4).overlay { if hex == color { Circle().stroke(Color.ink, lineWidth: 2) } }.frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(Pressed()).accessibilityLabel(word).accessibilityAddTraits(hex == color ? .isSelected : [])
                }
            }
            Ticks(list: mine.map { (id: $0, name: permission($0)) }, on: $can)
            Primary(t("Zapisz", "Save")) { save(["name": name.trimmingCharacters(in: .whitespaces), "color": color, "permissions": Array(can)]) }.disabled(name.isEmpty)
            Small(t("Anuluj", "Cancel"), .muted, action: close)
        }
        .onAppear {
            name = role.text("name")
            if !role.text("color").isEmpty { color = role.text("color") }
            can = Set(role["permissions"] as? [String] ?? [])
        }
    }
}

// ---- the log

/// What someone did, as the log says it: "Ala wyrzuca Bartka".
private func deed(_ action: String) -> String {
    switch action {
    case "create": t("zakłada społeczność", "starts the community")
    case "join", "link_join": t("dołącza", "joins")
    case "accept": t("przyjmuje prośbę", "accepts the request")
    case "decline": t("odrzuca prośbę", "declines the request")
    case "leave": t("odchodzi", "leaves")
    case "kick": t("wyrzuca", "removes")
    case "ban": t("banuje", "bans")
    case "unban": t("zdejmuje bana", "lifts the ban")
    case "mute": t("wycisza", "mutes")
    case "unmute": t("zdejmuje wyciszenie", "unmutes")
    case "role", "member_role": t("zmienia rolę", "changes the role")
    case "transfer": t("przekazuje społeczność", "hands the community over")
    case "heir": t("przejmuje społeczność", "takes the community over")
    case "invite": t("zaprasza", "invites")
    case "edit": t("zmienia ustawienia", "changes the settings")
    case "logo", "logo_remove": t("zmienia logo", "changes the logo")
    case "message_delete": t("usuwa wiadomość", "deletes a message")
    case "report_delete": t("usuwa zgłoszoną wiadomość", "deletes a reported message")
    case "report_dismiss": t("odrzuca zgłoszenie", "dismisses a report")
    case "image_delete": t("usuwa zdjęcie", "deletes a picture")
    case "pin": t("przypina wiadomość", "pins a message")
    case "unpin": t("odpina wiadomość", "unpins a message")
    case "poll_close": t("zamyka ankietę", "ends a poll")
    case "slowmode": t("zmienia tryb powolny", "changes slow mode")
    case "channel_create": t("tworzy kanał", "makes a channel")
    case "channel_edit", "channel_order": t("zmienia kanały", "changes channels")
    case "channel_delete": t("usuwa kanał", "deletes a channel")
    case "role_create": t("tworzy rolę", "makes a role")
    case "role_edit", "role_order": t("zmienia role", "changes roles")
    case "role_delete": t("usuwa rolę", "deletes a role")
    case "link_create": t("tworzy link z zaproszeniem", "makes an invite link")
    case "link_revoke": t("wyłącza link z zaproszeniem", "turns off an invite link")
    case "server": t("zmienia serwer społeczności", "changes the community's server")
    case "media_limits": t("zmienia limity multimediów", "changes media limits")
    default: t("(administracja) ", "(administration) ") + action
    }
}

struct ModerationLog: View {
    let c: Community
    @State private var group = ""
    @State private var log: [Json] = []
    @State private var more = false
    @State private var loaded = false
    @State private var trouble: String?

    var body: some View {
        Chips(options: [("", t("Wszystko", "All")), ("moderation", t("Moderacja", "Moderation")), ("roles", t("Role", "Roles")), ("settings", t("Ustawienia i kanały", "Settings and channels")), ("members", t("Członkowie", "Members"))], chosen: group) { group = $0 }
            .task(id: group) { await load(more: false) }
        if let trouble { Note(trouble, .bad) } else if !loaded { Note(t("Wczytuję…", "Loading…")) } else if log.isEmpty { Note(t("Nic tu jeszcze nie ma.", "There is nothing here yet.")) }
        if !log.isEmpty {
            Card {
                ForEach(Array(log.enumerated()), id: \.offset) { _, e in
                    let who = e.text("byName").isEmpty ? t("Administracja", "Administration") : e.text("byName"), detail = e.text("detail")
                    VStack(alignment: .leading, spacing: 2) {
                        Text([who, deed(e.text("action")), e.text("targetName"), detail.isEmpty ? "" : "(\(detail))"].filter { !$0.isEmpty }.joined(separator: " "))
                        Note(Date(timeIntervalSince1970: Double(e.int("at")) / 1000).formatted(date: .abbreviated, time: .shortened))
                    }
                }
            }
        }
        if more { Small(t("Pokaż wcześniejsze", "Show earlier ones"), .muted) { Task { await load(more: true) } } }
    }

    private func load(more older: Bool) async {
        let asked = group, before = older ? log.last.map { "&before=\($0.int("id"))" } ?? "" : ""
        do {
            let j = try await Social.shared.call("GET", "/v1/communities/\(c.id)/log?limit=50" + before + (asked.isEmpty ? "" : "&group=" + asked))
            guard asked == group else { return }
            log = (older ? log : []) + j.list("log")
            more = j.yes("more")
            loaded = true
            trouble = nil
        } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
    }
}

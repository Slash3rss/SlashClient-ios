import SwiftUI

private func role(_ r: String) -> String { r == "owner" ? t("Założyciel", "Founder") : r == "officer" ? t("Oficer", "Officer") : t("Członek", "Member") }

/// The account's clan. Clans are joined by invitation only, so there is nothing to browse.
struct ClanPage: View {
    @State private var round = 0
    var body: some View {
        Page(title: t("Klan", "Clan"), back: { Launcher.shared.screen = .friends }) {
            if Social.shared.signedIn { Asked(path: "/v1/clans/mine", key: round + Social.shared.clanNews) { Clan(all: $0) { round += 1 } } } else { SignInCard() }
        }
    }
}

/// A question before something that cannot be taken back.
private struct Sure { let title, text, yes: String; let act: () -> Void }

private struct Clan: View {
    @Environment(Launcher.self) private var app
    let all: Json, changed: () -> Void
    @State private var tag = ""
    @State private var name = ""
    @State private var nick = ""
    @State private var sure: Sure?

    private func act(_ method: String, _ path: String, _ body: Json? = nil, done: String? = nil) {
        app.talk(done) {
            _ = try await Social.shared.call(method, "/v1/clans" + path, body)
            changed()
            try await Social.shared.loadGroups()
        }
    }

    private func emblem(_ c: Json) -> some View {
        AsyncImage(url: c.has("logo") ? URL(string: "\(Social.address)/v1/clans/\(c.text("id"))/logo.png?v=\(c.int("logo"))") : nil) { $0.resizable().scaledToFill() } placeholder: { Icon(sign: Signs.of("shield-halved"), color: app.look.light) }
            .frame(width: 40, height: 40).glass(10, fill: .well).clipShape(.rect(cornerRadius: 10)).accessibilityHidden(true)
    }

    private func names(_ title: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.outfit(15, bold: true)).lineLimit(1)
            Text(line).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let clan = all.object("clan"), invites = all.list("invites")
        VStack(alignment: .leading, spacing: 12) {
            if !invites.isEmpty { invitations(invites, free: clan == nil) }
            if let clan { mine(clan) } else { start }
        }
        .alert(sure?.title ?? "", isPresented: Binding($sure), presenting: sure) { s in
            Button(s.yes, role: .destructive, action: s.act)
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text($0.text) }
    }

    private func invitations(_ invites: [Json], free: Bool) -> some View {
        Card {
            Heading(sign: Sign.invite, title: t("Zaproszenia do klanu", "Clan invitations"))
            ForEach(Array(invites.enumerated()), id: \.offset) { _, i in
                let c = i.object("clan") ?? [:], title = c.text("name")
                HStack(spacing: 10) {
                    emblem(c)
                    names("[\(c.text("tag"))] \(title)", t("Zaprasza: ", "Invited by: ") + (i.object("by")?.text("name") ?? ""))
                    if free { Tool(sign: Sign.done, name: t("Przyjmij: \(title)", "Accept: \(title)"), color: app.look.light) { act("POST", "/\(c.text("id"))/accept") } }
                    Tool(sign: Sign.close, name: t("Odrzuć: \(title)", "Decline: \(title)")) { act("POST", "/\(c.text("id"))/decline") }
                }
            }
            if !free { Note(t("Żeby przyjąć zaproszenie, najpierw opuść obecny klan.", "To accept an invitation, leave your present clan first.")) }
        }
    }

    private var start: some View {
        Card {
            Heading(sign: Signs.of("shield-halved"), title: t("Załóż klan", "Start a clan"))
            Note(t("Klan ma tag przy nicku, własny czat i role. Wchodzi się do niego na zaproszenie: założyciel albo oficer wpisuje Twój nick.", "A clan has a tag by the nick, a chat of its own and roles. One joins by invitation: the founder or an officer types your nick."))
            Field(name: t("Tag (2–5 liter lub cyfr)", "Tag (2–5 letters or digits)"), text: $tag)
            Field(name: t("Nazwa klanu", "Clan name"), text: $name)
            Primary(t("Załóż klan", "Start the clan")) { act("POST", "", ["tag": tag.trimmingCharacters(in: .whitespaces), "name": name.trimmingCharacters(in: .whitespaces)]) }.disabled(tag.isEmpty || name.isEmpty)
        }
    }

    @ViewBuilder private func mine(_ clan: Json) -> some View {
        let my = clan.text("role"), title = clan.text("name"), members = clan.list("members"), chat = clan.text("chat")
        Card {
            HStack(spacing: 12) {
                emblem(clan)
                names("[\(clan.text("tag"))] \(title)", "\(role(my)) · " + t("osób: \(members.count)", "people: \(members.count)"))
                Tool(sign: Sign.copy, name: t("Kopiuj tag", "Copy the tag")) { UIPasteboard.general.string = clan.text("tag") }
            }
            if Social.shared.groups.contains(where: { $0.id == chat }) { Primary(t("Czat klanu", "Clan chat")) { app.openChat(chat, true) } }
            Switch(title: t("Pokazuj tag przy moim nicku", "Show the tag by my nick"), on: Binding(get: { !clan.yes("tagHidden") }, set: { act("POST", "/mine/hide-tag", ["hidden": !$0]) }))
        }
        if my != "member" {
            Card {
                Heading(sign: Sign.invite, title: t("Zaproś do klanu", "Invite to the clan"))
                HStack(spacing: 4) {
                    Field(name: t("Nick w SlashClient", "A SlashClient nick"), text: $nick).textInputAutocapitalization(.never)
                    Tool(sign: Sign.send, name: t("Zaproś", "Invite"), color: app.look.light) {
                        let who = nick.trimmingCharacters(in: .whitespaces)
                        act("POST", "/invites", ["handle": who.hasPrefix("@") ? String(who.dropFirst()) : who], done: t("Wysłano zaproszenie.", "Invitation sent."))
                        nick = ""
                    }
                    .disabled(nick.isEmpty)
                }
                ForEach(clan.list("invites").map(Person.init)) { p in
                    HStack(spacing: 4) {
                        names(p.name, t("czeka na odpowiedź", "waits for an answer"))
                        Tool(sign: Sign.close, name: t("Cofnij: \(p.name)", "Take back: \(p.name)")) { act("DELETE", "/invites/\(p.id)") }
                    }
                }
            }
        }
        Card {
            Heading(sign: Sign.group, title: t("Członkowie", "Members"))
            ForEach(Array(members.enumerated()), id: \.offset) { _, j in
                let p = Person(j), theirs = j.text("role")
                HStack(spacing: 4) {
                    names(p.name, role(theirs) + (j.yes("online") ? " · online" : ""))
                    if p.id != Social.shared.me?.id, my == "owner" || my == "officer" && theirs == "member" { options(p, theirs, my, title) }
                }
            }
        }
        if my == "owner" {
            Card {
                Heading(sign: Sign.edit, title: t("Nazwa i logo", "Name and logo"))
                Field(name: t("Tag (2–5 liter lub cyfr)", "Tag (2–5 letters or digits)"), text: $tag)
                Field(name: t("Nazwa klanu", "Clan name"), text: $name)
                if tag != clan.text("tag") || name != title { Primary(t("Zapisz", "Save")) { act("POST", "/rename", ["tag": tag.trimmingCharacters(in: .whitespaces), "name": name.trimmingCharacters(in: .whitespaces)]) }.disabled(tag.isEmpty || name.isEmpty) }
                LogoButtons(has: clan.has("logo"), path: "/v1/clans/mine/logo") { changed() }
            }
            .onAppear {
                tag = clan.text("tag")
                name = title
            }
            Item(sign: Sign.delete, title: t("Usuń klan", "Delete the clan"), note: t("Razem z czatem, dla wszystkich", "With its chat, for everyone")) {
                sure = Sure(title: t("Usunąć klan „\(title)”?", "Delete the clan “\(title)”?"), text: t("Klan i jego czat znikną dla wszystkich (osób: \(members.count)). Tego nie da się cofnąć.", "The clan and its chat disappear for everyone (people: \(members.count)). This cannot be undone."), yes: t("Usuń", "Delete")) { act("DELETE", "/mine") }
            }
        } else {
            Item(sign: Sign.signOut, title: t("Opuść klan", "Leave the clan"), note: t("Wrócisz tylko na zaproszenie", "You can come back only by invitation")) {
                sure = Sure(title: t("Opuścić klan „\(title)”?", "Leave the clan “\(title)”?"), text: t("Wrócisz tylko, gdy ktoś Cię znowu zaprosi.", "You come back only when someone invites you again."), yes: t("Opuść", "Leave")) { act("POST", "/leave") }
            }
        }
    }

    private func options(_ p: Person, _ theirs: String, _ my: String, _ title: String) -> some View {
        Menu {
            if my == "owner" {
                Button(theirs == "member" ? t("Awansuj na oficera", "Make an officer") : t("Zdejmij z oficera", "Take the officer role away")) { act("POST", "/members/\(p.id)/role", ["role": theirs == "member" ? "officer" : "member"]) }
                Button(t("Przekaż klan", "Hand the clan over")) {
                    sure = Sure(title: t("Przekazać klan: \(p.name)?", "Hand the clan over to \(p.name)?"), text: t("\(p.name) zostanie założycielem, a Ty oficerem.", "\(p.name) becomes the founder and you an officer."), yes: t("Przekaż", "Hand over")) { act("POST", "/owner", ["user": p.id]) }
                }
            }
            Button(t("Wyrzuć z klanu", "Remove from the clan"), role: .destructive) {
                sure = Sure(title: t("Wyrzucić \(p.name)?", "Remove \(p.name)?"), text: title, yes: t("Wyrzuć", "Remove")) { act("DELETE", "/members/\(p.id)") }
            }
        } label: { Icon(sign: Sign.more, color: .muted).frame(width: 44, height: 44).contentShape(.rect) }
        .accessibilityLabel(t("Więcej: \(p.name)", "More: \(p.name)"))
    }
}

/// Parties one is in, and inviting a few friends to one server at once. The server keeps them for a few hours.
struct PartyCard: View {
    @Environment(Launcher.self) private var app
    @State private var parties: [Json] = []
    @State private var picking = false
    @State private var picked: Set<String> = []
    @State private var server = ""
    @State private var round = 0
    private static let most = 7

    var body: some View {
        let social = Social.shared, now = parties.filter { !$0.yes("disbanded") && Double($0.int("expiresAt")) / 1000 > Date.now.timeIntervalSince1970 }
        Card {
            Heading(sign: Signs.of("people-group"), title: t("Drużyna", "Party"))
            ForEach(Array(now.enumerated()), id: \.offset) { _, p in one(p, social.me?.id ?? "") }
            if picking {
                Note(t("Zaproś kilku znajomych naraz na jeden serwer (najwyżej \(Self.most)).", "Invite a few friends at once to one server (\(Self.most) at most)."))
                Picks(people: social.friends.sorted { $0.order < $1.order }.map(\.person), picked: $picked)
                Field(name: t("Adres serwera", "Server address"), text: $server).textInputAutocapitalization(.never).keyboardType(.URL)
                Primary(t("Zaproś drużynę", "Invite the party")) {
                    let to = server.trimmingCharacters(in: .whitespaces).lowercased()
                    app.talk(t("Wysłano zaproszenia do drużyny.", "Party invitations sent.")) {
                        guard Social.isAddress(to) else { throw SocialError("bad_server") }
                        _ = try await social.call("POST", "/v1/parties", ["members": Array(picked), "server": to])
                        picking = false
                        picked = []
                        round += 1
                    }
                }
                .disabled(picked.isEmpty || picked.count > Self.most || server.isEmpty)
                Small(t("Anuluj", "Cancel"), .muted) { picking = false }
            } else { Small(t("Zaproś kilku znajomych na serwer", "Invite a few friends to a server")) { picking = true } }
        }
        .task(id: "\(round) \(social.partyNews) \(social.me != nil)") { if let new = try? await social.call("GET", "/v1/parties") { parties = new.list("parties") } }
    }

    @ViewBuilder private func one(_ p: Json, _ me: String) -> some View {
        let leader = Person(p.object("leader") ?? [:]), mine = leader.id == me, server = p.text("server"), id = p.text("id"), all = p.list("members")
        let answer = all.first { $0.text("id") == me }?.text("status")
        VStack(alignment: .leading, spacing: 6) {
            Text(mine ? t("Twoja drużyna · \(server)", "Your party · \(server)") : "\(leader.name) · \(server)").font(.outfit(15, bold: true))
            Note(all.filter { $0.text("id") != leader.id }.map { "\($0.text("name")) (\(state($0.text("status"))))" }.joined(separator: ", "))
            HStack(spacing: 8) {
                if mine || answer == "accepted", Social.isAddress(server) { Small(t("Wejdź na serwer", "Join the server")) { app.join(server) } }
                if mine { Small(t("Rozwiąż", "Disband"), .bad) { reply("DELETE", id) } } else if answer == "accepted" { Small(t("Odejdź", "Leave"), .muted) { reply("POST", id + "/leave") } } else if answer == "invited" {
                    Small(t("Dołącz", "Join")) { reply("POST", id + "/accept") { if Social.isAddress(server) { app.join(server) } } }
                    Small(t("Odmów", "Decline"), .muted) { reply("POST", id + "/decline") }
                }
            }
        }
    }

    private func state(_ s: String) -> String {
        s == "accepted" ? t("jest w drużynie", "in the party") : s == "declined" ? t("odmawia", "declined") : s == "left" ? t("poza drużyną", "left") : t("zaproszenie czeka", "invited")
    }

    private func reply(_ method: String, _ path: String, _ then: @escaping () -> Void = {}) {
        app.talk {
            _ = try await Social.shared.call(method, "/v1/parties/" + path)
            round += 1
            then()
        }
    }
}

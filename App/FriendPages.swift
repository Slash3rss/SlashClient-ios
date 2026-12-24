import PhotosUI
import SwiftUI

private let site = Social.address
private func privacy() -> String { site + t("/polityka-prywatnosci", "/privacy") }

/// A face with a dot saying whether they are there.
struct Face: View {
    let person: Person
    var dot: Color?
    var body: some View {
        AsyncImage(url: Social.shared.face(person)) { $0.resizable().scaledToFill() } placeholder: {
            Text(person.name.prefix(1).uppercased()).font(.outfit(16, bold: true)).foregroundStyle(Color.muted).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.well)
        }
        .frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 10))
        .overlay(alignment: .bottomTrailing) { if let dot { Circle().fill(dot).frame(width: 10, height: 10).padding(2).background(Color.panel, in: .circle).offset(x: 4, y: 4) } }
        .accessibilityHidden(true)
    }
}

struct Unread: View {
    let count: Int
    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)").font(.outfit(12, bold: true)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 2).background(Launcher.shared.look.accent, in: .capsule)
                .accessibilityLabel(t("Nieprzeczytane: \(count)", "Unread: \(count)"))
        }
    }
}

/// A person, what they do, and buttons.
struct Row<Tools: View>: View {
    let person: Person, line: String
    var dot: Color?
    var unread = 0
    var rank: Rank?
    var clan = ""
    var open: (() -> Void)?
    @ViewBuilder let tools: Tools
    var body: some View {
        HStack(spacing: 4) {
            Button { open?() } label: {
                HStack(spacing: 12) {
                    Face(person: person, dot: dot)
                    VStack(alignment: .leading, spacing: 2) {
                        Nick(name: person.name, rank: rank, clan: clan)
                        Text(line).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Unread(count: unread)
                }
                .contentShape(.rect)
            }
            .buttonStyle(Pressed()).allowsHitTesting(open != nil)
            tools
        }
        .frame(minHeight: 48)
    }
}

/// Names to tick.
struct Picks: View {
    let people: [Person]
    @Binding var picked: Set<String>
    var body: some View {
        ForEach(people) { p in
            let on = picked.contains(p.id)
            Button { if on { picked.remove(p.id) } else { picked.insert(p.id) } } label: {
                HStack(spacing: 12) {
                    Icon(sign: on ? Sign.done : "", color: Launcher.shared.look.light).frame(width: 24, height: 24).glass(6, fill: .well)
                    Text(p.name)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// What can be done with a friend, in the list and in the chat.
private struct FriendMenu: View {
    @Environment(Launcher.self) private var app
    let friend: Friend
    @State private var inviting = false
    @State private var address = ""
    @State private var leaving = false
    @State private var blocking = false
    /// Waits for a yes: the friend plays another version of the game.
    @State private var going: Going?
    private struct Going { let run: () -> Void }

    /// Asks first when the chosen profile has another version of the game.
    private func join(_ run: @escaping () -> Void) { if friend.version.isEmpty || friend.version == app.profile.version { run() } else { going = Going(run: run) } }

    var body: some View {
        let social = Social.shared, p = friend.person
        Menu {
            if let server = friend.server { Button(t("Dołącz: \(server)", "Join: \(server)")) { join { app.join(server) } } }
            if friend.lan {
                Button(t("Dołącz do świata", "Join the world")) { join { app.talk { app.join("127.0.0.1:\(try await social.lan.join(p.id))") } } }
            }
            if let watch = friend.watch { Button(t("Oglądaj", "Watch")) { UIApplication.shared.open(watch) } }
            Button(t("Zaproś do gry", "Invite to play")) {
                if address.isEmpty { address = LastPlace.server(app.profile.dir)?.0 ?? "" }
                inviting = true
            }
            if social.profiles {
                Button(t("Profil i osiągnięcia", "Profile and achievements")) {
                    app.screen = .rewards
                    app.friend = p
                }
            }
            Button(t("Kopiuj nick", "Copy the nick")) { UIPasteboard.general.string = p.handle }
            if friend.unread > 0 { Button(t("Oznacz jako przeczytane", "Mark as read")) { app.talk { try await social.markRead(p.id, false) } } }
            Button(friend.muted ? t("Wyłącz wyciszenie", "Unmute") : t("Wycisz", "Mute")) { app.talk { try await social.mute(p, !friend.muted) } }
            Button(t("Usuń ze znajomych", "Remove from friends"), role: .destructive) { leaving = true }
            if social.blocked != nil { Button(t("Zablokuj", "Block"), role: .destructive) { blocking = true } }
        } label: { Icon(sign: Sign.more, color: .muted).frame(width: 44, height: 44).contentShape(.rect) }
        .accessibilityLabel(t("Więcej: \(p.name)", "More: \(p.name)"))
        .alert(t("Zaproś \(p.name) na serwer", "Invite \(p.name) to a server"), isPresented: $inviting) {
            TextField(t("Adres, np. skyup.pl", "Address, e.g. skyup.pl"), text: $address).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(t("Zaproś", "Invite")) {
                let server = address.trimmingCharacters(in: .whitespaces).lowercased()
                app.talk(t("Zaproszenie wysłane do \(p.name).", "Invitation sent to \(p.name).")) {
                    guard Social.isAddress(server) else { throw SocialError("bad_server") }
                    try await social.inviteToPlay(p.id, server)
                }
            }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        }
        .alert(t("Inna wersja gry", "Another version of the game"), isPresented: Binding($going), presenting: going) { g in
            Button(t("Dołącz mimo to", "Join anyway")) { g.run() }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(t("\(p.name) gra w wersji \(friend.version), a Twój wybrany profil ma \(app.profile.version). Serwer może Cię nie wpuścić. Profil zmienisz na stronie głównej.", "\(p.name) plays version \(friend.version) and your chosen profile has \(app.profile.version). The server may not let you in. You can change the profile on the home page."))
        }
        .alert(t("Usunąć \(p.name) ze znajomych?", "Remove \(p.name) from friends?"), isPresented: $leaving) {
            Button(t("Usuń", "Remove"), role: .destructive) { app.talk { try await social.remove(p) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(t("Znikniecie sobie nawzajem z list znajomych. Zaproszenie możesz wysłać ponownie w każdej chwili.", "You both disappear from each other's lists. You can invite again at any time.")) }
        .alert(t("Zablokować \(p.name)?", "Block \(p.name)?"), isPresented: $blocking) {
            Button(t("Zablokuj", "Block"), role: .destructive) { app.talk { try await social.block(p) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(t("Znikniecie sobie nawzajem z list znajomych i ta osoba nie zaprosi Cię ponownie. Odblokować możesz na dole strony Znajomi.", "You both disappear from each other's lists and they cannot invite you again. You can unblock them at the bottom of the Friends page.")) }
    }
}

/// Another device of the account wants the history: only the player knows whether it is theirs.
private struct NewDevice: ViewModifier {
    @Environment(Launcher.self) private var app
    /// Put off until the launcher starts again.
    @State private var later: Set<String> = []
    func body(content: Content) -> some View {
        let d = Social.shared.keys.pending.first { !later.contains($0.id) }
        content.alert(t("Nowe urządzenie", "New device"), isPresented: Binding(get: { d != nil }, set: { if !$0, let d { later.insert(d.id) } }), presenting: d) { d in
            Button(t("Udostępnij", "Share")) { app.talk { try await Social.shared.keys.decide(d, true) } }
            Button(t("Nie", "No"), role: .destructive) { app.talk { try await Social.shared.keys.decide(d, false) } }
            Button(t("Później", "Later"), role: .cancel) {}
        } message: { d in
            Text(t("\(deviceName(d)), \(ago(d.createdAt)). Udostępnić mu historię czatu?\n\n\(d.code)\n\nSprawdź, czy na nowym urządzeniu widać ten sam kod. Jeśli to nie Twoje urządzenie, wybierz „Nie” i usuń je w „Konto i czat”.",
                   "\(deviceName(d)), \(ago(d.createdAt)). Share the chat history with it?\n\n\(d.code)\n\nCheck that the new device shows the same code. If it is not your device, choose “No” and remove it in “Account and chat”."))
        }
    }
}
private func deviceName(_ d: Device) -> String { d.name.isEmpty ? t("Urządzenie bez nazwy", "Unnamed device") : d.name }

struct SignInCard: View {
    @Environment(Launcher.self) private var app
    @State private var busy = false
    var body: some View {
        Card {
            Heading(sign: Sign.friends, title: t("Znajomi w SlashClient", "Friends in SlashClient"))
            Text(t("Zaloguj się, żeby dodawać znajomych, widzieć, w co grają, i pisać do nich prosto z launchera. To osobne konto SlashClient: nie zmienia kont Minecraft, którymi grasz.", "Sign in to add friends, see what they are playing and message them right from the launcher. This is a separate SlashClient account: it does not change the Minecraft accounts you play with."))
            if let account = app.account, !account.offline {
                Primary(busy ? t("Logowanie…", "Signing in…") : t("Zaloguj kontem Minecraft", "Sign in with Minecraft")) {
                    busy = true
                    Task {
                        do { try await Social.shared.signIn(app.signed(account)) } catch { app.message = error.localizedDescription }
                        busy = false
                    }
                }
                .disabled(busy)
                Note(t("Jeśli nie masz jeszcze konta SlashClient, założymy je z nickiem \(account.name). Zmienisz go później.", "If you have no SlashClient account yet, we will make one with the nick \(account.name). You can change it later."))
            } else {
                Note(t("Najpierw zaloguj się kontem Microsoft.", "Sign in with a Microsoft account first."))
                Primary(t("Zaloguj się", "Sign in")) {
                    app.screen = .accounts
                    app.signIn()
                }
            }
            LoginButtons()
            Text(.init(t("Logując się, akceptujesz [Regulamin](\(site)/regulamin) i [Politykę prywatności](\(privacy())).", "By signing in you accept the [Terms](\(site)/terms) and the [Privacy policy](\(privacy()))."))).font(.outfit(13)).foregroundStyle(Color.muted)
        }
    }
}

struct FriendsPage: View {
    @Environment(Launcher.self) private var app
    @State private var query = ""
    @State private var grouping = false
    @State private var groupName = ""
    @State private var picked: Set<String> = []
    @State private var barred: Person?
    @State private var clan: Json?
    @State private var invites: Json?

    var body: some View {
        let social = Social.shared
        Page(title: t("Znajomi", "Friends")) { if social.signedIn { list(social) } else { SignInCard() } }
            .modifier(NewDevice())
            .task(id: "\(social.me?.id ?? "") \(social.clanNews)") {
                guard social.me != nil else { return }
                clan = try? await social.call("GET", "/v1/clans/mine")
                invites = try? await social.call("GET", "/v1/referrals")
            }
            .alert(t("Zablokować: \(barred?.name ?? "")?", "Block \(barred?.name ?? "")?"), isPresented: Binding($barred), presenting: barred) { p in
                Button(t("Zablokuj", "Block"), role: .destructive) { app.talk { try await social.blockInvite(p) } }
                Button(t("Anuluj", "Cancel"), role: .cancel) {}
            } message: { _ in Text(t("Ta osoba nie wyśle Ci już zaproszenia ani wiadomości. Odblokujesz ją na dole tej strony.", "This person will not be able to invite or message you. You can unblock them at the bottom of this page.")) }
    }

    @ViewBuilder private func list(_ social: Social) -> some View {
        VStack(spacing: 0) {
            Card {
                HStack(spacing: 4) {
                    if let me = social.me { Face(person: me.person, dot: social.connected ? statusColor(social.status) : .faint).padding(.trailing, 8) }
                    Menu { ForEach(["online", "away", "busy", "invisible"], id: \.self) { s in Button(statusName(s)) { social.setStatus(s) } } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(social.me?.person.name ?? "SlashClient").font(.outfit(16, bold: true)).foregroundStyle(Color.ink)
                            Text(social.connected ? "@\(social.me?.person.handle ?? "") · \(statusName(social.status))" : t("Łączenie…", "Connecting…")).font(.outfit(13)).foregroundStyle(Color.muted)
                        }
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .accessibilityHint(t("Zmień status", "Change the status"))
                    Tool(sign: Sign.settings, name: t("Konto i czat", "Account and chat")) { app.screen = .social }
                }
            }
            LegalNotices()
        }
        if social.keys.revoked { Revoked() }
        if !social.incoming.isEmpty {
            Card {
                Heading(sign: Sign.invite, title: t("Zaproszenia", "Invitations"))
                ForEach(social.incoming) { p in
                    Row(person: p, line: "@\(p.handle)") {
                        Tool(sign: Sign.done, name: t("Przyjmij: \(p.name)", "Accept: \(p.name)"), color: app.look.light) { app.talk { try await social.accept(p) } }
                        Tool(sign: Sign.close, name: t("Odrzuć: \(p.name)", "Decline: \(p.name)")) { app.talk { try await social.decline(p) } }
                        if social.blocked != nil { Tool(sign: Sign.block, name: t("Zablokuj: \(p.name)", "Block: \(p.name)")) { barred = p } }
                    }
                }
            }
        }
        if query.isEmpty { Suggestions() }
        let typed = query.trimmingCharacters(in: .whitespaces), nick = String((typed.hasPrefix("@") ? String(typed.dropFirst()) : typed).prefix(32))
        Field(name: t("Szukaj albo wpisz nick, żeby zaprosić", "Search, or type a nick to invite"), text: $query).textInputAutocapitalization(.never)
        if !nick.isEmpty, !social.friends.contains(where: { $0.person.handle.caseInsensitiveCompare(nick) == .orderedSame }) {
            Item(sign: Sign.invite, title: t("Zaproś @\(nick)", "Invite @\(nick)"), note: t("Nick w SlashClient", "A SlashClient nick")) {
                app.talk {
                    let friends = try await social.invite(nick)
                    query = ""
                    app.message = friends ? t("Jesteście teraz znajomymi.", "You are friends now.") : t("Wysłano zaproszenie do \(nick).", "Invited \(nick).")
                }
            }
        }
        Card {
            let online = social.friends.filter { !$0.offline }.count
            Heading(sign: Sign.friends, title: t("Znajomi · \(online) online", "Friends · \(online) online"))
            if social.friends.isEmpty { Note(t("Nie masz jeszcze znajomych. Wpisz nick powyżej, żeby kogoś zaprosić.", "You have no friends yet. Type a nick above to invite someone.")) }
            ForEach(social.friends.filter { found($0.name, nick) || found($0.person.handle, nick) }.sorted { ($0.order, -$0.lastAt, $0.name.lowercased()) < ($1.order, -$1.lastAt, $1.name.lowercased()) }) { f in
                Row(person: f.person, line: social.typing.contains(f.id) ? t("pisze…", "typing…") : f.line, dot: f.dot, unread: f.unread, rank: f.rank, clan: f.clan, open: { app.openChat(f.id, false) }) { FriendMenu(friend: f) }
            }
        }
        if nick.isEmpty, !social.friends.isEmpty { PartyCard() }
        groups(social, nick)
        if nick.isEmpty {
            let names = social.communities.list.map(\.name).joined(separator: ", ")
            Item(sign: "\u{e594}", title: t("Społeczności", "Communities") + (social.communities.news > 0 ? " (\(social.communities.news))" : ""), note: names.isEmpty ? t("Duże czaty na wspólny temat", "Big chats about one thing") : names) { app.screen = .communities }
            let asked = clan?.list("invites").count ?? 0
            Item(sign: Signs.of("shield-halved"), title: t("Klan", "Clan") + (asked > 0 ? " (\(asked))" : ""), note: clan?.object("clan").map { "[\($0.text("tag"))] \($0.text("name"))" } ?? t("Załóż klan albo przyjmij zaproszenie", "Start a clan or accept an invitation")) { app.screen = .clan }
            if invites?.yes("enabled") == true {
                Item(sign: Signs.of("gift"), title: t("Poleć SlashClient", "Recommend SlashClient"), note: t("Twój kod i link; gdy znajomy pogra, oboje dostaniecie Iskry", "Your code and link; when a friend plays, you both get Sparks")) {
                    app.shelf = "invites"
                    app.screen = .rewards
                }
            }
        }
        if !social.outgoing.isEmpty {
            Card {
                Heading(sign: Sign.invite, title: t("Wysłane zaproszenia", "Invitations sent"))
                ForEach(social.outgoing) { p in Row(person: p, line: "@\(p.handle)") { Small(t("Cofnij", "Take back"), .muted) { app.talk { try await social.decline(p) } } } }
            }
        }
        if let blocked = social.blocked, !blocked.isEmpty {
            Card {
                Heading(sign: Sign.block, title: t("Zablokowani", "Blocked"))
                ForEach(blocked) { p in Row(person: p, line: "@\(p.handle)") { Small(t("Odblokuj", "Unblock"), .muted) { app.talk { try await social.unblock(p) } } } }
            }
        }
    }

    private func found(_ text: String, _ query: String) -> Bool { query.isEmpty || text.localizedCaseInsensitiveContains(query) }

    @ViewBuilder private func groups(_ social: Social, _ nick: String) -> some View {
        let shown = social.groups.filter { found($0.name, nick) }.sorted { $0.lastAt > $1.lastAt }, can = social.newGroups && !social.friends.isEmpty
        if !shown.isEmpty || can {
            Card {
                Heading(sign: Sign.group, title: t("Grupy", "Groups"))
                ForEach(shown) { g in
                    HStack(spacing: 4) {
                    Button { app.openChat(g.id, true) } label: {
                        HStack(spacing: 12) {
                            Icon(sign: g.clan ? Signs.of("shield-halved") : Sign.group, color: app.look.light).frame(width: 40, height: 40).glass(10, fill: .well)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.name).font(.outfit(15, bold: true))
                                Text(g.members.map(\.name).joined(separator: ", ")).font(.outfit(13)).foregroundStyle(Color.muted)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                            Unread(count: g.unread)
                        }
                        .frame(minHeight: 48).contentShape(.rect)
                    }
                    .buttonStyle(Pressed())
                    if g.unread > 0 { Tool(sign: Sign.done, name: t("Oznacz jako przeczytane: \(g.name)", "Mark as read: \(g.name)")) { app.talk { try await social.markRead(g.id, true) } } }
                    }
                }
                if grouping {
                    Field(name: t("Nazwa grupy", "Group name"), text: $groupName)
                    Picks(people: social.friends.map(\.person), picked: $picked)
                    Primary(t("Utwórz grupę", "Create the group")) {
                        let name = groupName.trimmingCharacters(in: .whitespaces)
                        app.talk {
                            let id = try await social.newGroup(name, picked)
                            grouping = false
                            groupName = ""
                            picked = []
                            app.openChat(id, true)
                        }
                    }
                    .disabled(groupName.trimmingCharacters(in: .whitespaces).isEmpty || picked.isEmpty)
                } else if can { Small(t("Nowa grupa", "New group")) { grouping = true } }
            }
        }
    }
}

// ---- one conversation

struct ChatPage: View {
    @Environment(Launcher.self) private var app
    @State private var trouble: String?
    @State private var members = false
    @State private var editing: Message?
    @State private var edited = ""
    @State private var plain: String?
    @State private var removed: Message?
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var typedAt = Date.distantPast
    @FocusState private var writing: Bool

    var body: some View {
        let social = Social.shared, id = app.chat?.id ?? "", group = app.chat?.group ?? false
        let friend = group ? nil : social.friends.first { $0.id == id }, g = group ? social.groups.first { $0.id == id } : nil
        let open = social.chat?.id == id ? social.chat : nil
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Button { app.back() } label: {
                    HStack(spacing: 14) {
                        Icon(sign: Sign.back, color: .muted, size: 17)
                        Title(text: friend?.name ?? g?.name ?? t("Czat", "Chat"))
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(Pressed()).accessibilityHint(t("Wróć", "Back"))
                if friend != nil { Tool(sign: Sign.picture, name: t("Zdjęcia z rozmowy", "Pictures of this chat"), color: members ? app.look.light : .muted) { members.toggle() } }
                if let friend { FriendMenu(friend: friend) }
                if g != nil { Tool(sign: Sign.group, name: t("Kto jest w grupie", "Who is in the group"), color: members ? app.look.light : .muted) { members.toggle() } }
            }
            Note(state(social, friend, g))
            if members, friend != nil || g != nil {
                ScrollView {
                    VStack(spacing: 12) {
                        if let g { GroupCard(group: g) }
                        MediaCard(id: id, group: group)
                    }
                }
            } else {
                if open?.messages.contains(where: \.unreadable) == true { KeyNotice() }
                if let cannot = open?.cannotRead, !cannot.isEmpty { Note(t("Nie odczytają nowych wiadomości, bo mają launcher bez szyfrowania: ", "They cannot read new messages, because their launcher has no encryption: ") + cannot.joined(separator: ", ")) }
                if let trouble { Note(trouble, .bad) }
                messages(open, g)
                if friend != nil || g != nil { composer(social, id, group, open) }
            }
        }
        .frame(maxWidth: 720).padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity)
        // asked again when the connection is back: the account is known only then
        .task(id: "\(id) \(social.me != nil)") {
            guard social.me != nil, !id.isEmpty else { return }
            do {
                try await social.openChat(id, group)
                trouble = nil
            } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
        }
        .onDisappear { social.closeChat() }
        .modifier(NewDevice())
        .alert(t("Wysłać bez szyfrowania?", "Send without encryption?"), isPresented: Binding($plain), presenting: plain) { text in
            Button(t("Wyślij niezaszyfrowaną", "Send unencrypted"), role: .destructive) { say(id, group, text, open: true) }
            Button(t("Nie wysyłaj", "Do not send"), role: .cancel) {}
        } message: { _ in Text(t("Ta osoba ma starszy launcher, który nie zna szyfrowania. Tę wiadomość dałoby się odczytać na serwerze.", "This person has an older launcher without encryption. This message could be read on the server.")) }
        .alert(t("Usunąć wiadomość?", "Delete the message?"), isPresented: Binding($removed), presenting: removed) { m in
            Button(t("Usuń", "Delete"), role: .destructive) { if let open { app.talk { try await social.delete(open, m) } } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(group ? t("Zniknie u wszystkich w grupie. Tego nie da się cofnąć.", "It disappears for everyone in the group. This cannot be undone.") : t("Zniknie u Was obojga. Tego nie da się cofnąć.", "It disappears for both of you. This cannot be undone.")) }
    }

    private func state(_ social: Social, _ friend: Friend?, _ g: ChatGroup?) -> String {
        if !social.connected { return t("Łączenie…", "Connecting…") }
        if let friend { return social.typing.contains(friend.id) ? t("\(friend.name) pisze…", "\(friend.name) is typing…") : friend.line }
        if let g { return t("Osób: \(g.members.count) · szyfrowane", "People: \(g.members.count) · encrypted") }
        return t("Tej rozmowy już nie ma.", "This conversation is gone.")
    }

    private func messages(_ open: Chat?, _ g: ChatGroup?) -> some View {
        let all = open?.messages ?? [], social = Social.shared
        return ScrollViewReader { place in
            ScrollView {
                LazyVStack(spacing: 6) {
                    if open?.more == true { Small(t("Wczytaj wcześniejsze", "Load earlier ones"), .muted) { app.talk { try await social.older() } } }
                    if open?.loaded == true, all.isEmpty { Note(t("Napisz pierwszą wiadomość.", "Write the first message.")) }
                    ForEach(Array(all.enumerated()), id: \.element.id) { i, m in
                        let before = i > 0 ? all[i - 1] : nil
                        if before.map({ !Calendar.current.isDate($0.at, inSameDayAs: m.at) }) ?? true { Text(m.at.formatted(date: .long, time: .omitted)).font(.outfit(12)).foregroundStyle(Color.faint) }
                        if let e = m.event { Text(eventText(e)).font(.outfit(13)).foregroundStyle(Color.faint).multilineTextAlignment(.center) } else {
                            Bubble(message: m, mine: m.from == social.me?.id, group: g != nil, author: g != nil && before?.from != m.from ? g?.members.first { $0.id == m.from }?.name ?? "?" : nil)
                                .contextMenu {
                                    if !m.deleted, !m.unreadable, m.picture == nil, m.gif == nil { Button(t("Kopiuj", "Copy")) { UIPasteboard.general.string = m.text } }
                                    if let open, open.canEdit(m, social.me?.id) { Button(t("Edytuj", "Edit")) { edited = m.text; editing = m; writing = true } }
                                    if let open, open.editTime != nil, m.picture != nil, m.from == social.me?.id { Button(t("Usuń zdjęcie", "Delete the picture"), role: .destructive) { app.talk { try await social.deletePicture(open, m) } } }
                                    if let open, open.canDelete(m, social.me?.id) { Button(t("Usuń", "Delete"), role: .destructive) { removed = m } }
                                }
                                .frame(maxWidth: .infinity, alignment: m.from == social.me?.id ? .trailing : .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively)
            .onChange(of: all.last?.id) { _, last in if let last { withAnimation(app.calm ? nil : .easeOut(duration: 0.2)) { place.scrollTo(last, anchor: .bottom) } } }
        }
    }

    private func composer(_ social: Social, _ id: String, _ group: Bool, _ open: Chat?) -> some View {
        let text = Binding(get: { editing == nil ? app.drafts[id] ?? "" : edited }, set: { new in
            if editing != nil { edited = new } else {
                app.drafts[id] = new
                if !group, !new.isEmpty, -typedAt.timeIntervalSinceNow > 3 {
                    typedAt = .now
                    social.type(to: id)
                }
            }
        })
        return VStack(alignment: .leading, spacing: 6) {
            if let editing {
                HStack {
                    Note(t("Zmieniasz: ", "Changing: ") + editing.text).lineLimit(1)
                    Small(t("Anuluj", "Cancel"), .muted) { self.editing = nil }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                if editing == nil { GifButton { say(id, group, $0) }.disabled(busy) }
                if social.pictures, editing == nil {
                    PhotosPicker(selection: $photo, matching: .images) { Icon(sign: Sign.picture, color: .muted, size: 17).frame(width: 44, height: 46).contentShape(.rect) }.disabled(busy).accessibilityLabel(t("Wyślij zdjęcie", "Send a picture"))
                }
                TextField("", text: text, prompt: Text(t("Napisz wiadomość", "Write a message")).foregroundStyle(Color.faint), axis: .vertical).lineLimit(1...5).focused($writing)
                    .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 46).glass(10, fill: .well).accessibilityLabel(t("Wiadomość", "Message"))
                Button {
                    if let editing, let open {
                        let new = edited.trimmingCharacters(in: .whitespacesAndNewlines)
                        app.talk {
                            try await social.edit(open, editing, new)
                            self.editing = nil
                        }
                    } else { say(id, group, text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
                } label: { Icon(sign: busy ? "\u{f110}" : Sign.send, color: .white, size: 17).frame(width: 46, height: 46).background(app.look.accent, in: .rect(cornerRadius: 10)) }
                .buttonStyle(Pressed()).accessibilityLabel(t("Wyślij", "Send")).disabled(busy || text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onChange(of: photo) {
            guard let photo else { return }
            self.photo = nil
            busy = true
            Task {
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self) else { throw SocialError("bad_image") }
                    try await social.sendPicture(id, group, data)
                } catch is NoKeys { app.message = t("Ta osoba ma starszy launcher bez szyfrowania: zdjęcie nie zostało wysłane.", "This person has an older launcher without encryption: the picture was not sent.") } catch { app.message = error.localizedDescription }
                busy = false
            }
        }
    }

    private func say(_ id: String, _ group: Bool, _ text: String, open: Bool = false) {
        busy = true
        Task {
            do {
                try await Social.shared.send(id, group, text, open: open)
                // a GIF goes by itself: what was being typed stays
                if !text.hasPrefix("[GIF]") { app.drafts[id] = nil }
            } catch is NoKeys { plain = text } catch { app.message = error.localizedDescription }
            busy = false
        }
    }
}

private struct Bubble: View {
    @Environment(Launcher.self) private var app
    let message: Message, mine: Bool, group: Bool, author: String?

    var body: some View {
        let m = message
        VStack(alignment: .leading, spacing: 4) {
            if let author, !mine { Text(author).font(.outfit(12, bold: true)).foregroundStyle(app.look.light) }
            if m.deleted { Text(t("Wiadomość usunięta", "Message deleted")).foregroundStyle(Color.faint) } else if let point = m.raw.object("waypoint") { WaypointCard(w: Waypoint(point), mine: mine) } else if let invite = m.invite { invitation(invite) } else if let id = m.picture {
                ChatPicture(id: id, shape: m.w > 0 && m.h > 0 ? Double(m.w) / Double(m.h) : 1) { try await Social.shared.picture(id) }
            } else if let gif = m.gif {
                GifPicture(gif: gif)
            } else {
                Text(linked(m.text)).foregroundStyle(m.unreadable ? Color.muted : Color.ink)
                if !m.unreadable { CommunityLink(text: m.text) }
            }
            Text([m.at.formatted(date: .omitted, time: .shortened), m.edited && !m.deleted ? t("edytowano", "edited") : "", !m.sealed && !m.deleted && m.invite == nil && !m.raw.has("waypoint") ? t("bez szyfrowania", "not encrypted") : "", mine && !group && m.read ? t("przeczytano", "read") : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.outfit(11)).foregroundStyle(Color.faint)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glass(14, fill: mine ? app.look.accent.opacity(0.22) : Color.shine.opacity(0.05))
        .frame(maxWidth: 300, alignment: mine ? .trailing : .leading)
    }

    @ViewBuilder private func invitation(_ j: Json) -> some View {
        let server = j.text("server"), until = j.int("expiresAt")
        Text(j.has("party") ? t("Zaproszenie do drużyny", "Invitation to a party") : t("Zaproszenie do gry", "Invitation to play")).font(.outfit(15, bold: true))
        Text([server, j.text("version")].filter { !$0.isEmpty }.joined(separator: " · "))
        if until > 0, Double(until) / 1000 < Date.now.timeIntervalSince1970 { Note(t("Wygasło.", "Expired.")) } else if !mine, Social.isAddress(server) { Primary(t("Dołącz", "Join")) { app.join(server) } }
    }
}

struct ChatPicture: View {
    @Environment(Launcher.self) private var app
    let id: String, shape: Double
    let load: () async throws -> Data
    @State private var image: UIImage?
    @State private var trouble = false
    @State private var open = false

    var body: some View {
        Button { open = image != nil } label: {
            ZStack {
                Color.well
                if let image { Image(uiImage: image).resizable().scaledToFit() } else if trouble { Note(t("Nie udało się wczytać zdjęcia.", "The picture could not be loaded.")).padding(8) } else { ProgressView() }
            }
            .frame(width: 240, height: min(320, max(80, 240 / shape))).clipShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(Pressed()).accessibilityLabel(t("Zdjęcie", "Picture"))
        // at most 2560 pixels, however big a picture the other side sent
        .task { do { image = Gallery.small(try await load(), 2560) } catch { trouble = true } }
        .fullScreenCover(isPresented: $open) {
            if let image {
                ZStack(alignment: .topTrailing) {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                    HStack(spacing: 4) {
                        ShareLink(item: Image(uiImage: image), preview: SharePreview(t("Zdjęcie", "Picture"), image: Image(uiImage: image))) { Icon(sign: Sign.share, color: .white, size: 18).frame(width: 48, height: 48).contentShape(.rect) }.accessibilityLabel(t("Udostępnij", "Share"))
                        Tool(sign: Sign.close, name: t("Zamknij", "Close"), color: .white) { open = false }
                    }
                    .padding(8)
                }
            }
        }
    }
}

/// "Ala adds Ola": a group's own line.
private func eventText(_ e: Json) -> String {
    let by = e.text("by"), name = e.text("name"), users = (e["users"] as? [String] ?? []).joined(separator: ", ")
    return switch e.text("kind") {
    case "created": t("\(by) tworzy grupę „\(name)”", "\(by) creates the group “\(name)”")
    case "added": t("\(by) dodaje: \(users)", "\(by) adds: \(users)")
    case "removed": t("\(by) usuwa: \(users)", "\(by) removes: \(users)")
    case "left": t("\(by) opuszcza grupę", "\(by) leaves the group")
    case "joined": t("\(by) dołącza do klanu", "\(by) joins the clan")
    case "renamed": t("\(by) zmienia nazwę na „\(name)”", "\(by) renames it to “\(name)”")
    case "promoted": t("\(by) awansuje \(users) na oficera", "\(by) promotes \(users) to officer")
    case "demoted": t("\(by) degraduje \(users) do członka", "\(by) demotes \(users) to member")
    case "owner": t("\(by) przekazuje klan: \(users) jest teraz założycielem", "\(by) hands the clan over: \(users) is now the founder")
    case "heir": t("\(by) zostaje założycielem klanu", "\(by) becomes the clan's founder")
    case "logo": t("\(by) zmienia logo klanu", "\(by) changes the clan's logo")
    default: ""
    }
}

private struct GroupCard: View {
    @Environment(Launcher.self) private var app
    let group: ChatGroup
    @State private var picked: Set<String> = []
    @State private var name = ""
    @State private var leaving = false
    @State private var gone: Person?

    var body: some View {
        let social = Social.shared, me = social.me?.id
        Card {
            Heading(sign: Sign.group, title: t("W tej grupie", "In this group"))
            ForEach(group.members) { p in
                Row(person: p, line: p.id == group.owner ? t("Założyciel", "Founder") : "@\(p.handle)") {
                    if !group.clan, group.owner == me, p.id != me { Tool(sign: Sign.kick, name: t("Usuń z grupy: \(p.name)", "Remove from the group: \(p.name)")) { gone = p } }
                }
            }
            if group.clan { Note(t("To czat klanu. Osoby zmienia się w klanie.", "This is a clan's chat. Its people change in the clan.")) }
        }
        .alert(t("Usunąć z grupy?", "Remove from the group?"), isPresented: Binding($gone), presenting: gone) { p in
            Button(t("Usuń: \(p.name)", "Remove \(p.name)"), role: .destructive) { app.talk { try await social.removeMember(group, p) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        }
        if !group.clan {
            let others = social.friends.map(\.person).filter { f in !group.members.contains { $0.id == f.id } }
            if !others.isEmpty {
                Card {
                    Heading(sign: Sign.invite, title: t("Dodaj znajomych", "Add friends"))
                    Picks(people: others, picked: $picked)
                    if !picked.isEmpty { Primary(t("Dodaj", "Add")) { app.talk { try await social.addMembers(group, picked); picked = [] } } }
                }
            }
            Card {
                Field(name: t("Nazwa grupy", "Group name"), text: $name)
                if !name.trimmingCharacters(in: .whitespaces).isEmpty, name != group.name { Primary(t("Zapisz", "Save")) { app.talk { try await social.renameGroup(group, name.trimmingCharacters(in: .whitespaces)) } } }
            }
            .onAppear { name = group.name }
            Item(sign: Sign.signOut, title: t("Opuść grupę", "Leave the group"), note: t("Nie zobaczysz dalszych wiadomości", "You will not see further messages")) { leaving = true }
                .alert(t("Opuścić grupę „\(group.name)”?", "Leave the group “\(group.name)”?"), isPresented: $leaving) {
                    Button(t("Opuść", "Leave"), role: .destructive) { app.talk { try await social.leave(group); app.screen = .friends } }
                    Button(t("Anuluj", "Cancel"), role: .cancel) {}
                } message: { Text(t("Wrócisz tylko, gdy ktoś Cię znowu doda.", "You come back only when someone adds you again.")) }
        }
    }
}

// ---- the account and the chat's keys

private struct Revoked: View {
    @Environment(Launcher.self) private var app
    var body: some View {
        Card {
            Note(t("Ten telefon został usunięty z czatu na innym Twoim urządzeniu – nowe wiadomości nie są dla niego szyfrowane.", "This phone was removed from the chat on another of your devices – new messages are not encrypted for it."), .gold)
            Small(t("Utwórz nowy klucz", "Make a new key")) { app.talk { try await Social.shared.newKey() } }
        }
    }
}

/// Above a chat this phone cannot read whole: the history comes after a yes on another device, or with the chat password.
private struct KeyNotice: View {
    @Environment(Launcher.self) private var app
    var body: some View {
        let k = Social.shared.keys!
        if k.supported {
            let password = k.backupSince != nil && !k.unlocked && !k.reading
            VStack(alignment: .leading, spacing: 8) {
                Note(k.reading ? t("Odczytuję historię czatu…", "Reading the chat history…")
                    : password ? t("Masz kopię klucza – wpisz hasło czatu, żeby odczytać historię. Albo potwierdź to na innym swoim urządzeniu.", "You have a key backup – type your chat password to read the history. Or confirm it on another of your devices.")
                    : t("Historia czatu pojawi się, gdy potwierdzisz to na innym swoim urządzeniu.", "Your chat history will appear once you confirm it on another of your devices."))
                Note(t("Kod tego telefonu: \(k.code)", "This phone's code: \(k.code)"))
                if password { Small(t("Wpisz hasło czatu", "Type the chat password")) { app.screen = .social } }
            }
            .padding(12).glass()
        }
    }
}

struct SocialPage: View {
    @Environment(Launcher.self) private var app
    @State private var nick = ""

    var body: some View {
        let social = Social.shared
        Page(title: t("Konto i czat", "Account and chat"), back: { app.screen = .friends }) {
            if social.signedIn {
                if let me = social.me {
                    account(social, me)
                    LoginCard(me: me)
                    BadgeChoice(me: me)
                    Privacy()
                    StreamsCard()
                }
                if social.keys.revoked { Revoked() }
                if social.keys.supported { Encryption() }
                Item(sign: Sign.signOut, title: t("Wyloguj się ze znajomych", "Sign out of friends"), note: t("Klucz czatu zostaje na telefonie", "The chat key stays on the phone")) {
                    Task {
                        await social.signOut()
                        app.screen = .friends
                    }
                }
            } else { SignInCard() }
        }
    }

    @ViewBuilder private func account(_ social: Social, _ me: Me) -> some View {
        Card { Switch(title: t("Pokazuj znajomym, na jakim serwerze gram", "Show friends which server I play on"), on: Binding(get: { me.showServer }, set: { on in app.talk { try await social.setShowServer(on) } })) }
        if let at = me.nickAt {
            Card {
                Heading(sign: Sign.edit, title: "@\(me.person.handle)")
                if at > .now { Note(t("Kolejna zmiana nicku od ", "The nick can change again from ") + at.formatted(date: .long, time: .omitted)) } else {
                    Field(name: "Nick", text: $nick).textInputAutocapitalization(.never)
                    if !nick.isEmpty, nick != me.person.handle {
                        Note(t("Następną zmianę zrobisz dopiero za jakiś czas.", "The next change will have to wait a while."))
                        Primary(t("Zmień nick", "Change the nick")) { app.talk { try await social.setNick(nick.trimmingCharacters(in: .whitespaces)) } }
                    }
                }
            }
            .onAppear { nick = me.person.handle }
        }
        Card {
            Heading(sign: Sign.user, title: t("Konta Minecraft", "Minecraft accounts"))
            Note(me.minecraft.isEmpty ? t("Żadne nie jest podpięte.", "None is linked.") : me.minecraft.map(\.name).joined(separator: ", "))
            if let a = app.account, !a.offline, !me.minecraft.contains(where: { $0.uuid == a.uuid.replacingOccurrences(of: "-", with: "") }) { Small(t("Podepnij \(a.name)", "Link \(a.name)")) { app.talk { try await social.signIn(app.fresh(a)) } } }
        }
    }
}

private struct Encryption: View {
    @Environment(Launcher.self) private var app
    @State private var form: String?
    @State private var gone: Device?
    @State private var dropping = false
    @State private var now = ""
    @State private var next = ""
    @State private var again = ""
    @State private var busy = false

    var body: some View {
        let k = Social.shared.keys!
        Card {
            Heading(sign: Sign.key, title: t("Szyfrowanie czatu", "Chat encryption"))
            Note(t("Wiadomości do znajomych są szyfrowane na Twoich urządzeniach. Kod tego telefonu: \(k.code)", "Messages to friends are encrypted on your devices. This phone's code: \(k.code)"))
            ForEach(k.devices) { d in
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(deviceName(d)).font(.outfit(15, bold: true))
                        Note("\(k.progress[d.id].map { t("udostępniam historię (\($0))", "sharing history (\($0))") } ?? (d.own ? t("ten telefon", "this phone") : d.handover == "declined" ? t("bez historii", "no history") : t("ostatnio: ", "last seen: ") + ago(d.seenAt))) · \(d.code)")
                    }
                    if k.pending.contains(d) { Small(t("Udostępnij", "Share")) { app.talk { try await k.decide(d, true) } } }
                    if !d.own { Tool(sign: Sign.delete, name: t("Usuń urządzenie: \(deviceName(d))", "Remove the device: \(deviceName(d))")) { gone = d } }
                }
            }
        }
        .alert(t("Usunąć urządzenie?", "Remove the device?"), isPresented: Binding($gone), presenting: gone) { d in
            Button(t("Usuń", "Remove"), role: .destructive) { app.talk { try await k.revoke(d) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { d in Text(t("\(deviceName(d)): nowe wiadomości nie będą już dla niego szyfrowane, a ono samo nie wróci z tym samym kluczem. To, co już na nim przeczytano, zostaje na nim.", "\(deviceName(d)): new messages will not be encrypted for it, and it cannot come back with the same key. What was read on it stays on it.")) }
        Card {
            Heading(sign: Sign.key, title: t("Kopia klucza czatu", "Chat key backup"))
            if let since = k.backupSince {
                Note(t("Kopia klucza włączona od ", "The key backup is on since ") + since.formatted(date: .long, time: .shortened))
                if !k.unlocked { Small(t("Odczytaj historię hasłem", "Read the history with the password")) { ask("unlock") } }
                HStack {
                    Small(t("Zmień hasło", "Change the password")) { ask("change") }
                    Small(t("Usuń kopię", "Remove the backup"), .bad) { dropping = true }
                }
            } else {
                Note(t("Hasło czatu pozwala odczytać całą historię na nowym urządzeniu, nawet gdy nie masz pod ręką innego.", "A chat password lets you read the whole history on a new device, even without another one at hand."))
                Small(t("Ustaw hasło czatu", "Set a chat password")) { ask("set") }
            }
            if let form { password(form, k) }
        }
        .alert(t("Usunąć kopię klucza czatu?", "Remove the chat key backup?"), isPresented: $dropping) {
            Button(t("Usuń kopię", "Remove"), role: .destructive) { app.talk { try await k.removeBackup() } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(t("Kopia zniknie z serwera, a hasło czatu przestanie cokolwiek otwierać.", "The backup is removed from the server, and the chat password will open nothing.")) }
    }

    private func ask(_ what: String) {
        now = ""
        next = ""
        again = ""
        form = what
    }

    private func secret(_ title: String, _ text: Binding<String>) -> some View {
        SecureField("", text: text, prompt: Text(title).foregroundStyle(Color.faint)).padding(.horizontal, 14).frame(minHeight: 46).glass(10, fill: .well).accessibilityLabel(title)
    }

    @ViewBuilder private func password(_ kind: String, _ k: ChatKeys) -> some View {
        if kind != "set" { secret(kind == "change" ? t("Obecne hasło czatu", "Present chat password") : t("Hasło czatu", "Chat password"), $now) }
        if kind != "unlock" {
            secret(t("Nowe hasło czatu", "New chat password"), $next)
            secret(t("Powtórz hasło", "Repeat the password"), $again)
            Note(t("Bez hasła czatu kopii nie da się odzyskać: nie zna go nikt poza Tobą – ani serwer, ani SlashClient. Zapisz je w bezpiecznym miejscu.", "Without the chat password the backup cannot be recovered: nobody but you knows it – not the server, not SlashClient. Keep it somewhere safe."), .gold)
            Note(t("Co najmniej 10 znaków; krótsze niż 14 – z cyfrą albo innym znakiem.", "At least 10 characters; under 14, with a digit or another character."))
        }
        Primary(busy ? t("Chwila, liczę klucz…", "A moment, working out the key…") : t("Zatwierdź", "Confirm")) {
            if kind != "unlock", next != again { return app.message = t("Hasła się różnią.", "The passwords differ.") }
            busy = true
            Task {
                do {
                    switch kind {
                    case "set": try await k.setBackup(next)
                    case "change": try await k.changeBackup(now, next)
                    default: try await k.unlock(now)
                    }
                    form = nil
                } catch { app.message = error.localizedDescription }
                busy = false
            }
        }
        .disabled(busy)
        Small(t("Anuluj", "Cancel"), .muted) { form = nil }
    }
}

/// The text with its links tappable.
func linked(_ text: String) -> AttributedString {
    var out = AttributedString(text)
    let find = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    for l in find?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
        guard let url = l.url, ["http", "https"].contains(url.scheme), let range = Range(l.range, in: out) else { continue }
        out[range].link = url
        out[range].underlineStyle = .single
    }
    return out
}

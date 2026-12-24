import SwiftUI

/// A login another account has: what that account is, and whether it goes away with its only login.
struct LoginMove {
    let ticket, handle: String, friends: Int, minecraft: [String], removes: Bool
    /// Why it cannot be moved, empty when it can.
    let blocked: String
    init(_ j: Json) {
        ticket = j.text("ticket")
        handle = j.text("handle")
        friends = j.int("friends")
        minecraft = j["minecraft"] as? [String] ?? []
        removes = j.yes("removes")
        blocked = j.text("blocked")
    }
}

/// A sign-in the player finishes in the browser, or a login being added to the account (`link`). `code` is typed on the
/// provider's page, `confirm` only compared with it. At the end there is a new account's nick to pick (`signup`, its ticket),
/// a login to `move`, or `said`: how it went.
struct Login {
    let provider: String, link: Bool
    var url: URL?
    var code = "", confirm = "", nick = ""
    var signup, said: String?
    var move: LoginMove?
    var done = false
    var name: String { Logins.names.first { $0.id == provider }?.name ?? provider }
}

/// Signing in with Discord, Microsoft, Google and GitHub, as on Android and a PC. The server says how it went when asked; its page
/// "Is it you?" with the same code guards against a link someone else started, so the browser need not come back here.
/// iOS stops the app while the player is in the browser, and it asks on when they are back.
@MainActor @Observable final class Logins {
    static let names: [(id: String, name: String)] = [("discord", "Discord"), ("google", "Google"), ("github", "GitHub"), ("microsoft", "Microsoft")]
    /// The ones the server has and this launcher knows; none on a server that does not say.
    static func offered(_ health: Json?) -> [String] { (health?["providers"] as? [String] ?? []).filter { p in names.contains { $0.id == p } } }

    @ObservationIgnored private unowned let social: Social
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var attempt = 0
    private(set) var state: Login?

    init(_ social: Social, pause: Duration = .seconds(2)) {
        self.social = social
        self.pause = pause
    }

    func start(_ provider: String, link: Bool) {
        attempt += 1
        let n = attempt, l = Login(provider: provider, link: link)
        state = l
        Task {
            do { try await follow(n, l) } catch {
                var l = l
                l.said = error.localizedDescription
                show(n, l)
            }
        }
    }

    /// Also when the player has read how it went.
    func close() {
        attempt += 1
        state = nil
    }

    /// False once this attempt was cancelled or another one began.
    @discardableResult private func show(_ n: Int, _ l: Login) -> Bool {
        if n == attempt { state = l }
        return n == attempt
    }

    private func follow(_ n: Int, _ first: Login) async throws {
        var l = first
        let s = try await social.call("POST", "/v1/auth/\(l.provider)/start", [l.link ? "askMove" : "askHandle": true], auth: l.link)
        // the server says where to go, and only a web page is opened
        guard let url = URL(string: s.text("url")), url.scheme == "https", let id = s.text("state").addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { throw SocialError("provider_failed") }
        l.url = url
        l.code = s.text("code")
        l.confirm = s.text("confirm")
        let until = Date.now.addingTimeInterval(600)
        guard show(n, l) else { return }
        while Date.now < until {
            try await Task.sleep(for: pause)
            guard n == attempt else { return }
            let res: Json
            // the connection blinks while the browser is in front
            do { res = try await social.call("GET", "/v1/auth/poll?state=" + id, auth: false) } catch let e as SocialError where e.status == 0 || e.status >= 500 { continue }
            // cancelled at the last moment: nobody is signed in behind the player's back
            guard n == attempt else { return }
            if res.yes("linked") {
                social.became(res)
                l.said = t("Połączono konto \(l.name).", "Linked \(l.name).")
                l.done = true
            } else if let signup = res.object("signup") {
                l.signup = signup.text("ticket")
                l.nick = signup.text("suggestion")
            } else if let move = res.object("move").map(LoginMove.init) {
                if move.blocked.isEmpty { l.move = move } else { l.said = socialText(move.blocked, 0) }
            } else if res.has("token") { return enter(l, res) } else { continue }
            show(n, l)
            return
        }
        throw SocialError("login_expired")
    }

    private func enter(_ l: Login, _ res: Json) {
        social.begin(res)
        var l = l
        l.signup = nil
        l.said = t("Zalogowano jako \(social.me?.person.name ?? "").", "Signed in as \(social.me?.person.name ?? "").")
        l.done = true
        state = l
    }

    /// The new account, with the nick the player picked. A nick that is taken throws, and another can be tried.
    func signUp(_ nick: String) async throws {
        guard let l = state, let ticket = l.signup else { return }
        let n = attempt, nick = nick.trimmingCharacters(in: .whitespaces)
        let res = try await social.call("POST", "/v1/auth/signup", ["ticket": ticket, "handle": nick.hasPrefix("@") ? String(nick.dropFirst()) : nick], auth: false)
        if n == attempt { enter(l, res) }
    }

    /// The login comes to this account; the other one is gone when it was its only login.
    func move() async throws {
        guard var l = state, let m = l.move else { return }
        let n = attempt
        social.became(["user": try await social.call("POST", "/v1/me/move-login", ["ticket": m.ticket])])
        l.move = nil
        l.said = m.removes ? t("Przeniesiono \(l.name), konto @\(m.handle) usunięte.", "Moved \(l.name), the account @\(m.handle) is deleted.") : t("Przeniesiono \(l.name) z konta @\(m.handle).", "Moved \(l.name) from the account @\(m.handle).")
        l.done = true
        show(n, l)
    }

    func unlink(_ provider: String) async throws { social.became(["user": try await social.call("DELETE", "/v1/me/providers/\(provider)")]) }
}

/// On the sign-in card: the ways that need no Minecraft account.
struct LoginButtons: View {
    @State private var health: Json?

    var body: some View {
        let offered = Logins.offered(health), new = !(health?["signup"] as? [String] ?? []).isEmpty
        VStack(alignment: .leading, spacing: 10) {
            if !offered.isEmpty {
                Note(new ? t("Albo zaloguj się innym sposobem. Bez konta SlashClient założysz nowe i wybierzesz nick, a konto Minecraft nie jest potrzebne:", "Or sign in another way. Without a SlashClient account you will make one and pick a nick, and no Minecraft account is needed:")
                    : t("Masz już konto SlashClient? Zaloguj się sposobem, który wcześniej do niego podpiąłeś:", "Have a SlashClient account already? Sign in with what you linked to it before:"))
                Flow { ForEach(Logins.names.filter { offered.contains($0.id) }, id: \.id) { p in Small(p.name) { Social.shared.logins.start(p.id, link: false) } } }
            }
        }
        .task { health = try? await Social.shared.health() }
    }
}

/// On the account's page: what signs in to it, to add and take off.
struct LoginCard: View {
    @Environment(Launcher.self) private var app
    let me: Me
    @State private var offered: [String] = []
    @State private var leaving: String?

    var body: some View {
        VStack {
            if !offered.isEmpty {
                Card {
                    Heading(sign: Sign.key, title: t("Logowanie", "Signing in"))
                    Note(t("Połącz inne konta, żeby zalogować się do SlashClient każdym z nich.", "Link other accounts to sign in to SlashClient with any of them."))
                    ForEach(Logins.names.filter { offered.contains($0.id) || me.providers.contains($0.id) }, id: \.id) { p in
                        let has = me.providers.contains(p.id)
                        HStack {
                            Text(p.name).font(.outfit(15, bold: true)).foregroundStyle(has ? Color.ink : .muted)
                            Spacer(minLength: 0)
                            if has { Small(t("Odłącz", "Unlink"), .bad) { leaving = p.id } } else { Small(t("Połącz", "Link")) { Social.shared.logins.start(p.id, link: true) } }
                        }
                    }
                }
            }
        }
        .task { offered = Logins.offered(try? await Social.shared.health()) }
        .alert(t("Odłączyć to logowanie?", "Unlink this login?"), isPresented: Binding($leaving), presenting: leaving) { p in
            Button(t("Odłącz", "Unlink"), role: .destructive) { app.talk { try await Social.shared.logins.unlink(p) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { p in Text(t("Nie zalogujesz się już przez \(p.capitalized) do tego konta SlashClient.", "You will no longer sign in to this SlashClient account with \(p.capitalized).")) }
    }
}

/// The way through the browser and what comes after it, over whatever page is open.
struct LoginSheet: ViewModifier {
    func body(content: Content) -> some View {
        let logins = Social.shared.logins
        content.sheet(isPresented: Binding(get: { logins.state != nil }, set: { if !$0 { logins.close() } })) { LoginSteps() }
    }
}

private struct LoginSteps: View {
    @Environment(\.openURL) private var open
    @State private var nick = ""
    @State private var trouble: String?
    @State private var busy = false

    var body: some View {
        let logins = Social.shared.logins
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { if let l = logins.state { step(logins, l) } }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .presentationDetents([.medium, .large])
        .onChange(of: logins.state?.signup) { nick = logins.state?.nick ?? "" }
    }

    @ViewBuilder private func step(_ logins: Logins, _ l: Login) -> some View {
        if let said = l.said {
            Text(said)
            Primary("OK") { logins.close() }
        } else if l.signup != nil {
            title(t("Wybierz nick", "Pick a nick"))
            Note(t("Tak zobaczą Cię znajomi. Litery bez polskich znaków, cyfry, _ i kropka, do 24 znaków. Później możesz go zmienić w ustawieniach konta.", "This is how friends will see you. Plain letters, digits, _ and a dot, up to 24 characters. You can change it later in the account's settings."))
            Field(name: "Nick", text: $nick).textInputAutocapitalization(.never).autocorrectionDisabled()
            wrong
            Primary(busy ? t("Chwila…", "One moment…") : t("Załóż konto", "Make the account")) { work { try await logins.signUp(nick) } }.disabled(busy || nick.isEmpty)
            cancel(logins)
        } else if let m = l.move {
            title(t("\(l.name) ma już inne konto SlashClient. Przenieść logowanie tutaj?", "Another SlashClient account uses this \(l.name) login. Move it here?"))
            Text(t("Konto @\(m.handle), znajomych: \(m.friends)", "Account @\(m.handle), friends: \(m.friends)") + (m.minecraft.isEmpty ? "" : t(", konta Minecraft: ", ", Minecraft accounts: ") + m.minecraft.joined(separator: ", ")))
            Note(m.removes ? t("To jedyny sposób logowania tamtego konta, więc zostanie ono usunięte razem ze znajomymi, Iskrami i kosmetykami. Nic z niego nie przejdzie na to konto. Admin może je przywrócić przez jakiś czas.", "This is that account's only way to sign in, so the account is deleted with its friends, Sparks and cosmetics. Nothing of it comes to this account. An admin can bring it back for some time.")
                : t("Tamto konto zostaje i dalej loguje się innymi sposobami. Przenosi się tylko \(l.name).", "That account stays and still signs in other ways. Only \(l.name) moves."))
            wrong
            Primary(m.removes ? t("Przenieś i usuń tamto konto", "Move and delete that account") : t("Przenieś", "Move")) { work { try await logins.move() } }.disabled(busy)
            cancel(logins)
        } else {
            title(l.link ? t("Połącz \(l.name)", "Link \(l.name)") : t("Zaloguj przez \(l.name)", "Sign in with \(l.name)"))
            if let url = l.url {
                let typed = !l.code.isEmpty
                Text(typed ? t("Skopiujemy kod i otworzymy stronę \(l.name). Wklej kod, zaloguj się i wróć tutaj.", "We will copy the code and open the page of \(l.name). Paste the code, sign in and come back here.")
                    : t("Zaloguj się w przeglądarce i wróć tutaj. Na końcu strona zapyta „Czy to Ty?”: potwierdź tylko, jeśli pokazuje ten sam kod.", "Sign in in the browser and come back here. At the end the page asks “Was it you?”: confirm only if it shows the same code."))
                Text(typed ? l.code : l.confirm).font(.outfit(28, bold: true)).textSelection(.enabled)
                Primary(typed ? t("Skopiuj i otwórz", "Copy and open") : t("Otwórz stronę", "Open the page")) {
                    if typed { UIPasteboard.general.string = l.code }
                    open(url)
                }
            } else { Note(t("Chwila…", "One moment…")) }
            cancel(logins)
        }
    }

    private func title(_ s: String) -> some View { Text(s).font(.outfit(18, bold: true)) }
    private func cancel(_ logins: Logins) -> some View { Small(t("Anuluj", "Cancel"), .muted) { logins.close() } }
    @ViewBuilder private var wrong: some View { if let trouble { Note(trouble, .bad) } }

    private func work(_ what: @escaping () async throws -> Void) {
        busy = true
        trouble = nil
        Task {
            do { try await what() } catch { trouble = error.localizedDescription }
            busy = false
        }
    }
}

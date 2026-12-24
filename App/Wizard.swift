import SwiftUI

/// The first start, over everything as on Android: the language, the account, the first profile, the file that JIT needs, and comfort. Every step can be skipped.
struct Wizard: View {
    @Environment(Launcher.self) private var app
    @AppStorage("wizardDone") private var done = false
    @State private var step = UserDefaults.standard.integer(forKey: "step")
    @State private var d = Draft()

    private func close(_ to: Launcher.Screen = .home) {
        done = true
        app.screen = to
    }

    var body: some View {
        let names = [t("Witaj w SlashClient!", "Welcome to SlashClient!"), t("Konto Minecraft", "Minecraft account"), t("Pierwszy profil", "First profile"), t("Szybka gra (JIT)", "A fast game (JIT)"), t("Wygoda", "Comfort"), t("Gotowe!", "All set!")]
        VStack(spacing: 12) {
            Steps(names: names, now: step) { step = $0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if step == 0 {
                        HStack(spacing: 14) {
                            Image(app.look.logo).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
                            Brand(text: 28)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    Title(text: names[step], size: 28)
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
            // every step from its top
            .id(step)
            HStack(spacing: 12) {
                switch step {
                case 0: Small(t("Pomiń kreator", "Skip all"), .muted) { close() }
                case 2: Small(t("Wstecz", "Back"), .muted) { step -= 1 }; Small(t("Pomiń", "Skip"), .muted) { step += 1 }
                default: Small(t("Wstecz", "Back"), .muted) { step -= 1 }
                }
                Primary(step == 0 ? t("Zaczynamy", "Start") : step == names.count - 1 ? t("Do gry", "To the game") : t("Dalej", "Next")) { next(names.count - 1) }
            }
        }
        .frame(maxWidth: 640).padding(16).frame(maxWidth: .infinity)
    }

    private func next(_ last: Int) {
        if step == last { return close() }
        if step == 2 {
            // the empty profile every new player gets becomes this one
            let files = FileManager.default, p = app.profile
            let played = ["options.txt", "saves"].contains { files.fileExists(atPath: p.dir.appending(path: $0).path) }
            app.make(d, into: played ? nil : p)
        }
        step += 1
    }

    @ViewBuilder private var content: some View {
        @Bindable var app = app
        switch step {
        case 0:
            Note(t("Przygotujmy wszystko do gry. Każdy krok możesz pominąć i zmienić później w Ustawieniach.", "Let's get everything ready. You can skip any step and change it later in the settings."))
            Card {
                Heading(sign: Sign.language, title: t("Język", "Language"))
                Chips(options: [("", t("Jak w telefonie", "As on the phone")), ("pl", "Polski"), ("en", "English")], chosen: app.language) { app.language = $0 }
            }
        case 1:
            Note(t("Zaloguj się kontem Microsoft, na którym masz Minecrafta, albo zagraj offline samym nickiem.", "Sign in with the Microsoft account that owns Minecraft, or play offline with just a nick."))
            ForEach(app.accounts.all, id: \.uuid) { a in
                let on = a.uuid == app.account?.uuid
                Button { app.choose(a) } label: {
                    HStack(spacing: 12) {
                        Head(account: a, size: 32)
                        Text(a.label).font(.outfit(16, bold: true))
                        Spacer(minLength: 0)
                        if on { Icon(sign: Sign.done, color: app.look.light) }
                    }
                    .padding(14).glass()
                }
                .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
            }
            SignIn()
            OfflineAccount()
        case 2:
            Note(t("Profil to wersja gry z własnymi modami, światami i ustawieniami. Wybraliśmy to, co polecamy – wystarczy dotknąć „Dalej”.", "A profile is a version of the game with its own mods, worlds and settings. We picked what we recommend – just tap “Next”."))
            Card { GameStep(d: $d) }
            Card { RunStep(d: $d) }
        case 3:
            Note(t("iPhone pozwala na szybką Javę tylko z pomocą pliku parowania i aplikacji VPN. Bez tego gra się nie włączy.", "An iPhone allows fast Java only with a pairing file and a VPN app. Without them the game does not start."))
            PairingCard()
            Card {
                Heading(sign: Sign.phone, title: t("VPN na telefonie", "The VPN on the phone"))
                Note(t("Zainstaluj LocalDevVPN z App Store, a jeśli go tam nie ma, Clash Mi. Włącz VPN przed dotknięciem GRAJ.", "Install LocalDevVPN from the App Store or, if it is not there, Clash Mi. Turn the VPN on before you tap PLAY."))
            }
        case 4:
            Item(sign: Sign.controls, title: t("Sterowanie", "Controls"), note: t("Położenie, wygląd i działanie przycisków w grze", "Where the buttons in the game are, how they look and what they do")) { ButtonEditor.open() }
            Card {
                Heading(sign: Sign.palette, title: t("Wygląd", "Look"))
                Note(t("Wielkość napisów w launcherze", "Size of the launcher's text"))
                TextSizeChoice()
                Switch(title: t("Ogranicz animacje (dla słabszych telefonów)", "Fewer animations (for slower phones)"), on: $app.calm)
            }
        default:
            Note(t("Dotknij „Do gry”, a potem GRAJ. Przy pierwszym uruchomieniu pobierze się Minecraft.", "Tap “To the game”, then PLAY. Minecraft downloads on the first start."))
            Item(sign: Sign.friends, title: t("Znajomi", "Friends"), note: t("Czaty, grupy i wspólna gra", "Chats, groups and playing together")) { close(.friends) }
            Item(sign: Sign.take, title: t("Mam już profil", "I already have a profile"), note: t("Pobierz go z konta SlashClient albo kodem od znajomego", "Get it from your SlashClient account or with a friend's code")) { close(.codes) }
        }
    }
}

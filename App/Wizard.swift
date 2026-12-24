import SwiftUI

/// The first start: the account, the file that JIT needs, and what is worth knowing. Every step can be skipped.
struct Wizard: View {
    @Environment(Launcher.self) private var app
    @AppStorage("wizardDone") private var done = false
    @State private var step = UserDefaults.standard.integer(forKey: "step")

    private func close(_ to: Launcher.Screen = .home) {
        done = true
        app.screen = to
    }

    var body: some View {
        @Bindable var app = app
        let names = [t("Witaj w SlashClient!", "Welcome to SlashClient!"), t("Konto Minecraft", "Minecraft account"), t("Szybka gra (JIT)", "A fast game (JIT)"), t("Wygoda", "Comfort"), t("Gotowe!", "All set!")]
        Page(title: names[step], back: { if step == 0 { close() } else { step -= 1 } }) {
            Text(t("Krok \(step + 1) z \(names.count)", "Step \(step + 1) of \(names.count)")).font(.outfit(13, bold: true)).foregroundStyle(app.look.light)
            switch step {
            case 0:
                Image(app.look.logo).resizable().frame(width: 96, height: 96).frame(maxWidth: .infinity).accessibilityHidden(true)
                Note(t("Przygotujmy wszystko do gry. Każdy krok możesz pominąć i zmienić później.", "Let's get everything ready. You can skip any step and change it later."))
            case 1:
                if let account = app.account {
                    Card {
                        HStack(spacing: 12) {
                            Head(account: account, size: 40)
                            Text(account.name).font(.outfit(16, bold: true))
                            Spacer(minLength: 0)
                            Icon(sign: Sign.done, color: .good)
                        }
                    }
                }
                SignIn()
            case 2:
                Note(t("iPhone pozwala na szybką Javę tylko z pomocą pliku parowania i aplikacji VPN. Bez tego gra się nie włączy.", "An iPhone allows fast Java only with a pairing file and a VPN app. Without them the game does not start."))
                PairingCard()
                Card {
                    Heading(sign: Sign.phone, title: t("VPN na telefonie", "The VPN on the phone"))
                    Note(t("Zainstaluj LocalDevVPN z App Store i włącz go przed dotknięciem GRAJ. Łączy telefon sam ze sobą i nie wysyła niczego do internetu.", "Install LocalDevVPN from the App Store and turn it on before you tap PLAY. It connects the phone to itself and sends nothing to the internet."))
                }
            case 3:
                Item(sign: Sign.controls, title: t("Sterowanie", "Controls"), note: t("Położenie, wygląd i działanie przycisków w grze", "Where the buttons in the game are, how they look and what they do")) { ButtonEditor.open() }
                Card {
                    Heading(sign: Sign.palette, title: t("Wygląd", "Look"))
                    Switch(title: t("Wygląd sezonowy, np. na święta", "Seasonal look, like at Christmas"), on: $app.seasonal)
                    Switch(title: t("Ogranicz animacje", "Fewer animations"), on: $app.calm)
                }
            default:
                Note(t("Dotknij „Do gry”, a potem GRAJ. Przy pierwszym uruchomieniu pobierze się Minecraft.", "Tap “To the game”, then PLAY. Minecraft downloads on the first start."))
                Item(sign: Sign.friends, title: t("Znajomi", "Friends"), note: t("Czaty, grupy i wspólna gra", "Chats, groups and playing together")) { close(.friends) }
                Item(sign: Sign.key, title: t("Mam już profil", "I already have a profile"), note: t("Pobierz go z konta SlashClient albo kodem od znajomego", "Get it from your SlashClient account or with a friend's code")) { close(.codes) }
            }
            Primary(step == 0 ? t("Zaczynamy", "Start") : step == names.count - 1 ? t("Do gry", "To the game") : t("Dalej", "Next")) { if step == names.count - 1 { close() } else { step += 1 } }
            if step == 0 { Small(t("Pomiń kreator", "Skip all"), .muted) { close() } }
        }
    }
}

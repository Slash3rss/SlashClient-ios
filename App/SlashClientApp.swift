import SwiftUI

@main
struct SlashClientApp: App {
    init() { Notices.shared.listen() }

    var body: some Scene {
        WindowGroup { Main().modifier(TextSize()).environment(Launcher.shared).modifier(Dressed()) }
    }
}

/// The theme's colours for everything that asks for none.
private struct Dressed: ViewModifier {
    func body(content: Content) -> some View { content.preferredColorScheme(Dress.shared.scheme).font(.outfit(15)).foregroundStyle(Color.ink).tint(Launcher.shared.look.light) }
}

/// The launcher's text and the buttons that grow with it, when the player wants another size than the phone's.
struct TextSize: ViewModifier {
    @AppStorage("textSize") private var chosen = ""
    static let all: [(String, DynamicTypeSize?)] = [("", nil), ("small", .small), ("large", .xLarge), ("larger", .xxxLarge)]
    func body(content: Content) -> some View {
        if let size = Self.all.first(where: { $0.0 == chosen })?.1 { content.dynamicTypeSize(size) } else { content }
    }
}

/// The sky, and over it the menu or one page. Held sideways or on an iPad: the side bar, as on a PC.
struct Main: View {
    @Environment(Launcher.self) private var app
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var app = app
        GeometryReader { space in
            // the first start guide is over everything
            let wide = (space.size.width > 700 || space.size.width > 560 && space.size.width > space.size.height) && app.screen != .wizard
            ZStack(alignment: .top) {
                Sky()
                if wide {
                    HStack(spacing: 16) {
                        ScrollView {
                            VStack(spacing: 6) {
                                HStack(spacing: 10) {
                                    Image(app.look.logo).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
                                    Brand(text: 19)
                                }
                                .padding(.bottom, 10)
                                Tile(sign: "\u{f04b}", title: t("Graj", "Play"), on: app.screen == .home) { app.screen = .home }
                                Tiles(inRow: 1)
                            }
                            .padding(14)
                        }
                        .scrollIndicators(.hidden).frame(width: 220).glass()
                        page(wide).frame(maxWidth: .infinity)
                    }
                    .padding(12)
                } else { page(wide) }
                if app.look.snow { Lights() }
            }
            // every text again after a change of the language
            .id(app.language)
        }
        // from the left edge, like everywhere in iOS
        .simultaneousGesture(DragGesture(minimumDistance: 20, coordinateSpace: .global).onEnded { drag in
            if app.screen != .home, drag.startLocation.x < 30, drag.translation.width > 70, abs(drag.translation.height) < 60 { app.back() }
        })
        .task {
            await app.begin()
            CloudAuto.look()
        }
        .onChange(of: phase) {
            app.refresh()
            if phase == .active {
                Social.shared.hurry()
                CloudAuto.look()
            }
        }
        .alert("SlashClient", isPresented: Binding($app.message)) {} message: { Text(app.message ?? "") }
        .alert(t("Dlaczego gra się zamknęła", "Why the game closed"), isPresented: Binding($app.ended)) {} message: { Text(app.ended ?? "") }
        .modifier(LoginSheet())
        .alert(app.summary?.name ?? "", isPresented: Binding($app.summary)) {} message: { Text(app.summary?.text ?? "") }
        .alert(t("JIT się nie włączył", "JIT did not turn on"), isPresented: Binding($app.jitProblem)) {
            Button(t("Użyj StikDebug", "Use StikDebug")) { app.useStikDebug() }
            Button("OK", role: .cancel) {}
        } message: { Text(app.jitProblem ?? "") }
        .alert("Minecraft \(app.profile.version)", isPresented: $app.asksDownload) {
            Button(t("Pobierz", "Download")) { Task { await app.download() } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(t("Pobierzemy grę i mod SlashClient. To kilkaset MB, więc najlepiej przez Wi-Fi. Nie zamykaj aplikacji.", "We will download the game and the SlashClient mod. It is a few hundred MB, so best over Wi-Fi. Keep the app open.") + (app.profile.installer ? t(" Potem \(app.profile.loaderName) przygotuje swoją grę. Zajmie to kilka minut.", " Then \(app.profile.loaderName) prepares its own game. It takes a few minutes.") : "")) }
    }

    @ViewBuilder private func page(_ wide: Bool) -> some View {
        switch app.screen {
        case .home: Home(wide: wide)
        case .profiles: ProfilesPage()
        case .profile: ProfileOptions()
        case .stats: StatsPage()
        case .mods: ModsPage()
        case .worlds: WorldsPage()
        case .gallery: GalleryPage()
        case .servers: ServersPage()
        case .friends: FriendsPage()
        case .storage: StoragePage()
        case .cosmetics: CosmeticsPage()
        case .rewards: RewardsPage().id(app.friend?.id)
        case .bugs: BugsPage()
        case .clan: ClanPage()
        case .codes: SharePage()
        case .news: NewsPage(reading: false)
        case .wiki: NewsPage(reading: true)
        case .wizard: Wizard()
        case .benchmark: BenchmarkPage()
        case .keys: KeysPage()
        case .configs: ConfigsPage()
        case .communities: CommunitiesPage()
        case .community: CommunityPage()
        case .chat: ChatPage().id(app.chat?.id)
        case .social: SocialPage()
        case .skin: SkinPage()
        case .licences: LicencesPage()
        case .accounts: AccountsPage()
        case .settings: SettingsPage()
        case .phone: PhonePage()
        case .console: ConsolePage()
        }
    }
}

/// As in the launcher for a PC, in the same order.
struct Tiles: View {
    @Environment(Launcher.self) private var app
    let inRow: Int
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: inRow), spacing: 8) {
            tile(.profiles, Sign.profiles, t("Profile", "Profiles"), also: .profile, .worlds, .gallery, .stats, .codes, .keys, .configs)
            tile(.mods, Sign.mods, t("Mody", "Mods"))
            tile(.servers, Sign.servers, t("Serwery", "Servers"))
            let unread = Social.shared.unread
            tile(.friends, Sign.friends, t("Znajomi", "Friends") + (unread > 0 ? " (\(unread))" : ""), also: .chat, .social, .communities, .community, .clan)
            tile(.accounts, Sign.user, t("Konta", "Accounts"), also: .skin, .cosmetics)
            Tile(sign: Signs.of("trophy"), title: t("Osiągnięcia", "Achievements"), on: app.screen == .rewards && app.friend == nil) {
                app.friend = nil
                app.screen = .rewards
            }
            tile(.wiki, Signs.of("book-open"), "Wiki")
            tile(.settings, Sign.settings, t("Ustawienia", "Settings"), also: .phone, .benchmark, .storage, .licences, .bugs)
        }
    }

    private func tile(_ screen: Launcher.Screen, _ sign: String, _ title: String, also: Launcher.Screen...) -> some View {
        Tile(sign: sign, title: title, on: app.screen == screen || also.contains(app.screen) || screen == .friends && app.screen == .rewards && app.friend != nil) { app.screen = screen }
    }
}

/// Straight to the server or the world played last. Its gap is its own, so none stays when it is not there.
private struct ComeBack: View {
    @Environment(Launcher.self) private var app
    @State private var place: LastPlace?
    @State private var picture: UIImage?
    var body: some View {
        VStack {
            if let place, app.player != nil, app.ready, !app.starting, app.progress == nil {
                Item(sign: place.sign, title: t("Wróć do gry", "Back to the game"), note: place.words, picture: picture) { app.play(place.arguments) }.padding(.top, 8)
            }
        }
        .task(id: "\(app.profile.id) \(app.playing)") {
            let dir = app.profile.dir
            let now = await Task.detached { LastPlace.of(dir) }.value
            if now != place { picture = nil }
            place = now
            // no answer from the server this time: the icon from before stays
            if let found = await now?.picture(dir), !Task.isCancelled { picture = found }
        }
    }
}

struct Home: View {
    @Environment(Launcher.self) private var app
    let wide: Bool

    var body: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !wide {
                        VStack(spacing: 2) {
                            Image(app.look.logo).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
                            Brand(text: 26)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 26).padding(.bottom, 14)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 16) {
                            ProfilePicture(profile: app.profile, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Title(text: app.profile.name)
                                if app.profile.name != "Minecraft \(app.profile.version)" { Text("Minecraft \(app.profile.version)").font(.outfit(15, bold: true)).foregroundStyle(Color.muted) }
                                Text(app.status).foregroundStyle(Color.muted)
                            }
                        }
                        .padding(.top, wide ? 24 : 6).padding(.bottom, 10)
                        ComeBack()
                    }
                    if !wide { Tiles(inRow: 2) }
                    // on a PC these are under Play too
                    HStack(spacing: 8) {
                        Tile(sign: Signs.of("newspaper"), title: t("Nowości", "News"), on: false) { app.screen = .news }
                        Tile(sign: Sign.console, title: t("Konsola", "Console"), on: false) { app.screen = .console }
                    }
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            bar
        }
        .frame(maxWidth: 720).padding(wide ? 0 : 16).frame(maxWidth: .infinity)
    }

    /// Which game, whose account, and Play.
    private var bar: some View {
        let form = wide ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 12)) : AnyLayout(VStackLayout(spacing: 14))
        return form {
            HStack(spacing: 12) {
                Pick(label: t("Profil", "Profile"), value: app.profile.name) { ProfilePicture(profile: app.profile, size: 24) } options: {
                    ForEach(Profiles.visible()) { p in
                        Button(p.name) {
                            Profiles.choose(p)
                            app.profile = p
                        }
                    }
                    Button(t("Nowy profil…", "New profile…")) { app.screen = .profiles }
                }
                Pick(label: t("Konto", "Account"), value: app.player?.label ?? t("Brak konta", "No account")) { Head(account: app.player, size: 24) } options: {
                    ForEach(app.accounts.all, id: \.uuid) { a in Button(a.label) { app.play(as: a) } }
                    Button(t("Dodaj konto…", "Add an account…")) { app.screen = .accounts }
                }
            }
            .disabled(app.progress != nil || app.starting)
            if let progress = app.progress { ProgressView(value: progress).tint(app.look.accent).frame(height: 54) } else {
                Primary(app.account == nil ? t("Zaloguj przez Microsoft", "Sign in with Microsoft") : t("GRAJ", "PLAY")) { app.play() }.disabled(app.starting)
            }
        }
        .padding(16).glass()
    }
}

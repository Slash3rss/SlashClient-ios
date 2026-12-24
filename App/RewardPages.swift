import SwiftUI

// What is worn in the game, the shop where Sparks are spent, achievements and challenges, as the server tells of them.

/// "1 Iskra", "3 Iskry", "12 Iskier": Sparks are earned by playing, never bought.
func sparks(_ n: Int) -> String {
    let word = n == 1 ? "Iskra" : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "Iskry" : "Iskier"
    return "\(n.formatted()) " + t(word, n == 1 ? "Spark" : "Sparks")
}
private func price(_ n: Int) -> String { "✦ \(n.formatted())" }

extension Dictionary where Key == String, Value == Any {
    /// The text in the player's language: the server sends `name` and `nameEn`.
    func both(_ key: String) -> String { t(text(key), text(key + "En").isEmpty ? text(key) : text(key + "En")) }
    func double(_ key: String) -> Double { (self[key] as? NSNumber)?.doubleValue ?? 0 }
}

struct Cosmetic: Identifiable {
    let slot, item, name: String
    /// The player may put it on now.
    let available: Bool, price: Int, forSale: Bool, how: String
    var id: String { slot + "/" + item }

    init(_ j: Json) {
        slot = j.text("slot")
        item = j.text("id")
        name = j.text("name").isEmpty ? item : j.text("name")
        available = j.yes("available")
        price = j.int("price")
        forSale = !available && price > 0 && !j.yes("owned")
        let hint = j.both("hint")
        how = !j.text("rank").isEmpty ? t("Tylko dla osób z rangą.", "Only for people with a rank.") : j.int("supporter") > 0 ? t("Dla wspierających projekt.", "For supporters of the project.")
            : hint.isEmpty ? t("Ekskluzywne, przyznaje administrator.", "Exclusive, given by an administrator.") : hint
    }
}

enum Cosmetics {
    /// In the order of the launcher on a PC.
    static let slots = [
        ("cape", t("Peleryna", "Cape")), ("wings", t("Skrzydła", "Wings")), ("elytra", "Elytra"), ("trail", t("Ślad", "Trail")), ("aura", "Aura"), ("pet", t("Pupil", "Pet")),
        ("hat", t("Na głowę", "Hat")), ("top", t("Ubranie", "Clothing")), ("kill", t("Efekt zabójstwa", "Kill effect")), ("suit", t("Strój", "Suit")), ("shield", t("Tarcza", "Shield")),
        ("weapon", t("Skórka broni", "Weapon skin")), ("shoes", t("Buty", "Shoes")), ("hands", t("Dłonie", "Hands")), ("face", t("Twarz", "Face")), ("ears", t("Uszy i rogi", "Ears & horns")),
        ("back", t("Na plecy", "Back")), ("tail", t("Ogon", "Tail")), ("ring", t("Krąg pod stopami", "Ring")), ("move", t("Efekt ruchu", "Movement effect")), ("spray", "Spray"), ("prop", t("Rekwizyt", "Prop")),
    ]

    /// Where a picture of an item is on the server, and the part to show, measured as if the picture were `of` wide; the whole
    /// picture when that is 0. `pair`: one wing, to be shown twice.
    struct Cut { let path: String; var of = 0, part = CGRect.zero, pair = false }

    /// nil for effects made of the game's own particles: those get a sign.
    static func picture(_ c: Cosmetic) -> Cut? {
        let id = c.item
        guard Bridge.match(#"[\w-]{1,64}"#, id) != nil else { return nil }
        switch c.slot {
        case "cape": return Cut(path: "capes/\(id)", of: 64, part: CGRect(x: 1, y: 1, width: 10, height: 16))
        case "wings", "elytra": return Cut(path: "\(c.slot)/\(id)", of: 64, part: CGRect(x: 34, y: 2, width: 12, height: 20), pair: true)
        case "hat", "top", "shoes", "hands", "face", "ears": return Cut(path: "clothing/icon/\(id)")
        case "suit": return Cut(path: "suits/icon/\(id)")
        case "back", "tail": return Cut(path: "gear/icon/\(id)")
        case "prop": return Cut(path: "props/icon/\(id)")
        case "pet": return Cut(path: ["duszek_haze", "pet_wheelbarrow", "pet_wheelbarrow_autumn"].contains(id) ? "pets/icon/\(id)" : "mc/item/\(id)_spawn_egg")
        case "shield": return Cut(path: "held/\(id)", of: 64, part: CGRect(x: 1, y: 1, width: 12, height: 22))
        case "weapon": return Cut(path: "held/\(id)")
        case "spray": return Cut(path: "spray/\(id)")
        case "ring": return Cut(path: ["ring_runes", "ring_flame", "ring_rainbow", "ring_galaxy", "ring_toxic"].contains(id) ? "rings/\(id)_0" : "rings/\(id)", of: 2, part: CGRect(x: 0, y: 0, width: 1, height: 1))
        default: return nil
        }
    }

    /// What is worn: by the whole account, or by one Minecraft character that has a set of its own.
    static func worn(_ me: Json, _ character: String) -> [String: String] {
        var set = me.object("loadout") ?? [:]
        set["cape"] = me.text("cape")
        if let own = me.list("minecraft").first(where: { $0.text("uuid") == character })?.object("loadout") { set = own }
        return set.compactMapValues { ($0 as? String).flatMap { $0.isEmpty ? nil : $0 } }
    }

    /// The request that puts these on; an empty id takes that kind off.
    static func request(_ parts: [String: String], _ character: String) -> Json {
        var out: Json = character.isEmpty ? [:] : ["character": character], rest = parts
        if let cape = rest.removeValue(forKey: "cape") { out["cape"] = cape }
        if !rest.isEmpty { out["loadout"] = rest }
        return out
    }
}

/// Signs the server names in Font Awesome's words.
enum Signs {
    private static func table(_ s: String) -> [String: String] { Dictionary(s.split(separator: ",").map { let p = $0.split(separator: " "); return (String(p[0]), String(p[1])) }) { a, _ in a } }
    private static let codes = table("newspaper f1ea,anchor f13d,arrow-up f062,award f559,bag-shopping f290,binoculars f1e5,bolt f0e7,bolt-lightning e0b7,bomb f1e2,book f02d,book-open f518,box-open f49e,bug f188,bullhorn f0a1,burst e4dc,cake-candles f1fd,calendar-check f274,calendar-days f073,calendar-week f784,camera f030,cat f6be,certificate f0a3,champagne-glasses f79f,check-to-slot f772,chess-rook f447,circle f111,circle-dot f192,circle-notch f1ce,clock f017,cloud f0c2,cloud-moon f6c3,cloud-sun f6c4,code f121,coins f51e,comment f075,comments f086,compass f14e,crosshairs f05b,crow f520,crown f521,cube f1b2,dice f522,dolly f472,dove f4ba,dragon f6d5,droplet f043,dungeon f6d9,explosion e4e9,eye f06e,face-sad-tear f5b4,feather f52d,feather-pointed f56b,fire f06d,fire-flame-curved f7e4,fire-flame-simple f46a,fish f578,flag f024,flag-checkered f11e,flask f0c3,frog f52e,gamepad f11b,gem f3a5,ghost f6e2,gift f06b,glasses f530,guitar f7a6,hammer f6e3,hand-sparkles e05d,handshake f2b5,hat-cowboy f8c0,hat-wizard f6e8,headphones f025,heart f004,heart-crack f7a9,hourglass-half f252,house-chimney e3af,icicles f7ad,image f03e,infinity f534,key f084,leaf f06c,lightbulb f0eb,list-check f0ae,location-arrow f124,location-dot f3c5,lock f023,map f279,mask f6fa,medal f5a2,meteor f753,mitten f7b5,moon f186,mountain f6fc,mug-hot f7b6,music f001,paintbrush f1fc,palette f53f,paw f1b0,people-group e533,person-hiking f6ec,person-running f70c,plane-arrival f5af,puzzle-piece f12e,question 3f,ribbon f4d6,ring f70b,rocket f135,scroll f70e,seedling f4d8,server f233,share-nodes f1e0,shield f132,shield-halved f3ed,shirt f553,shoe-prints f54b,skull f54c,skull-crossbones f714,smog f75f,snowflake f2dc,socks f696,spa f5bb,spray-can f5bd,star f005,sun f185,tree f1bb,trophy f091,umbrella-beach f5ca,user-astronaut f4fb,user-group f500,user-plus f234,users f0c0,video f03d,wand-magic-sparkles e2ca,wand-sparkles f72b,water f773")
    /// Items without a picture.
    private static let items = table("hearts heart,sparks bolt,snow snowflake,notes music,flames fire,clouds cloud,stars star,bubbles circle,emerald gem,soulfire fire-flame-curved,crits burst,witch flask,ink droplet,ash smog,feathers feather,leaves_fall leaf,enchant book-open,portal circle-notch,cherry spa,souls ghost,royal crown,glow lightbulb,magic hat-wizard,amber droplet,sculk ghost,spores seedling,nautilus water,tears face-sad-tear,fireflies lightbulb,leaves_gold leaf,leaves_autumn leaf,infernal fire-flame-simple,frostaura snowflake,lightning bolt-lightning,blood droplet,heartburst heart-crack,firework wand-magic-sparkles,soulrise fire-flame-curved,enderpoof eye,confetti champagne-glasses,blast explosion,shatter icicles,coins coins,ghost ghost,flamering ring,move_steps shoe-prints,move_jump cloud,move_landing burst,move_arrows location-arrow,move_sprint bolt,move_bubbles circle-dot,move_petals spa")

    static func of(_ name: String) -> String {
        let code = codes[name.hasPrefix("fa-") ? String(name.dropFirst(3)) : name] ?? "f091"
        return UInt32(code, radix: 16).flatMap(Unicode.Scalar.init).map { String($0) } ?? ""
    }
    static func of(_ c: Cosmetic) -> String { of(items[c.item] ?? (c.slot == "kill" ? "skull-crossbones" : c.slot == "move" ? "person-running" : "star")) }
}

/// Asks our server and shows `content`, or why there is none. Asked again when `key` changes.
struct Asked<Content: View>: View {
    let path: String
    var key = 0
    @ViewBuilder let content: (Json) -> Content
    @State private var got: Json?
    @State private var trouble: String?
    @State private var again = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let got { content(got) } else {
                Card {
                    Note(trouble ?? t("Wczytuję…", "Loading…"))
                    if trouble != nil { Small(t("Spróbuj ponownie", "Try again")) { again += 1 } }
                }
            }
        }
        .task(id: "\(path) \(key) \(again) \(Social.shared.me != nil)") {
            do {
                got = try await Social.shared.call("GET", path)
                trouble = nil
            } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
        }
    }
}

struct CosmeticPicture: View {
    @Environment(Launcher.self) private var app
    let item: Cosmetic
    @State private var image: CGImage?
    var body: some View {
        let cut = Cosmetics.picture(item)
        ZStack {
            Color.clear
            if cut == nil { Icon(sign: Signs.of(item), color: app.look.light, size: 28) } else if let image {
                HStack(spacing: 0) {
                    shown(image)
                    if cut?.pair == true { shown(image).scaleEffect(x: -1) }
                }
            }
        }
        .accessibilityHidden(true)
        .task(id: item.id) {
            image = nil
            guard let cut, let url = URL(string: "\(Social.address)/vendor/\(cut.path).png"), let (data, _) = try? await URLSession.shared.data(from: url), let whole = UIImage(data: data)?.cgImage else { return }
            let k = cut.of == 0 ? 0 : CGFloat(whole.width / cut.of), p = cut.part
            image = cut.of == 0 ? whole : whole.cropping(to: CGRect(x: p.minX * k, y: p.minY * k, width: p.width * k, height: p.height * k))
        }
    }
    // small pictures are made of big dots, and stay sharp that way
    private func shown(_ i: CGImage) -> some View { Image(decorative: i, scale: 1).interpolation(i.height < 100 ? .none : .medium).resizable().scaledToFit() }
}

/// What the player can wear in the game, and the shop.
struct CosmeticsPage: View {
    @Environment(Launcher.self) private var app
    @State private var round = 0
    @State private var shelf = Launcher.shared.shelf ?? "items"
    @State private var slot = "cape"
    @State private var mine = false
    @State private var character = ""
    @State private var open: Cosmetic?
    @State private var shown = 24
    @State private var paid = false

    var body: some View {
        Page(title: t("Kosmetyki", "Cosmetics")) {
            if Social.shared.signedIn {
                Asked(path: "/v1/cosmetics", key: round) { all in Asked(path: "/v1/me", key: round) { me in shelves(all, me) } }
            } else { SignInCard() }
            if Social.shared.support { Item(sign: Signs.of("heart"), title: t("Wesprzyj projekt", "Support the project"), note: t("Otwiera stronę SlashClient w przeglądarce", "Opens the SlashClient website in the browser")) { if let url = URL(string: Social.address + t("/wsparcie", "/support")) { UIApplication.shared.open(url) } } }
            if Social.shared.support, Social.shared.signedIn { Item(sign: Sign.receipt, title: t("Historia płatności", "Payment history"), note: t("Twoje wpłaty na projekt, potwierdzenia i zwroty", "What you paid for the project, receipts and refunds")) { paid = true } }
        }
        .onAppear { app.shelf = nil }
        .sheet(isPresented: $paid) { Payments() }
    }

    private func history(_ list: [Json]) -> some View {
        Card {
            if list.isEmpty { Note(t("Tu pojawi się każda zdobyta i wydana Iskra.", "Every Spark earned and spent will show here.")) }
            ForEach(Array(list.enumerated()), id: \.offset) { _, e in
                let n = e.int("amount"), label = e.both("label").isEmpty ? e.text("note") : e.both("label")
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.reason(e.text("reason")) + (label.isEmpty ? "" : ": " + label))
                        Note(Date(timeIntervalSince1970: e.double("at") / 1000).formatted(date: .abbreviated, time: .shortened))
                    }
                    Text(n > 0 ? "+\(n.formatted())" : n.formatted()).font(.outfit(15, bold: true)).foregroundStyle(n < 0 ? Color.muted : Color.gold)
                }
            }
        }
    }

    private static func reason(_ s: String) -> String {
        switch s {
        case "achievement": t("Osiągnięcie", "Achievement")
        case "challenge": t("Wyzwanie", "Challenge")
        case "purchase": t("Zakup", "Purchase")
        case "referral": t("Zaproszenie", "Invite")
        default: t("Od administratora", "From an administrator")
        }
    }

    @ViewBuilder private func shelves(_ all: Json, _ me: Json) -> some View {
        let known = Set(Cosmetics.slots.map(\.0)), items = all.list("items").map(Cosmetic.init).filter { known.contains($0.slot) }
        let balance = all.object("wallet")?.int("balance"), worn = Cosmetics.worn(me, character), people = me.list("minecraft"), sets = all.list("sets")
        if let balance {
            Card {
                Heading(sign: Signs.of("star"), title: sparks(balance))
                Note(t("Iskry zbierasz za osiągnięcia i wyzwania. Nie da się ich kupić.", "You collect Sparks for achievements and challenges. They cannot be bought."))
            }
        }
        Chips(options: [("items", t("Przedmioty", "Items")), ("sets", t("Zestawy", "Sets")), ("shop", t("Sklep", "Shop")), ("history", t("Historia Iskier", "Sparks history"))].filter { $0.0 != "sets" || !sets.isEmpty }.filter { !["shop", "history"].contains($0.0) || balance != nil }, chosen: shelf) { shelf = $0; shown = 24 }
        if !people.isEmpty, shelf == "items" || shelf == "sets" {
            Card {
                Note(t("Dla kogo zakładasz", "Who you are dressing"))
                Chips(options: [("", t("Całe konto", "Whole account"))] + people.map { ($0.text("uuid"), $0.text("name") + ($0.has("loadout") ? t(" (własny zestaw)", " (own set)") : "")) }, chosen: character) { character = $0 }
                if people.contains(where: { $0.text("uuid") == character && $0.has("loadout") }) {
                    Small(t("Noś to, co całe konto", "Wear what the whole account does")) { change(t("Ta postać nosi teraz to, co całe konto.", "This character now wears what the whole account does.")) { _ = try await Social.shared.call("POST", "/v1/me", ["character": character, "own": false]) } }
                }
            }
        }
        switch shelf {
        case "sets":
            ForEach(Array(sets.enumerated()), id: \.offset) { _, s in
                let parts = (s.object("parts") ?? [:]).sorted { $0.key < $1.key }.compactMap { p in items.first { $0.slot == p.key && $0.item == p.value as? String } }, have = parts.filter(\.available)
                if !parts.isEmpty {
                    Card {
                        Heading(sign: Sign.skin, title: "\(s.both("name")) · \(have.count)/\(parts.count)")
                        grid(parts, worn)
                        if have.contains(where: { worn[$0.slot] != $0.item }) {
                            Primary(t("Załóż zestaw", "Wear the set")) { wear(Dictionary(have.map { ($0.slot, $0.item) }) { a, _ in a }, t("Założono części: \(have.count) z \(parts.count).", "Parts put on: \(have.count) of \(parts.count).")) }
                        }
                    }
                }
            }
        case "shop":
            let sold = items.filter(\.forSale).sorted { $0.price < $1.price }
            Note(sold.isEmpty ? t("Masz już wszystko, co jest w sklepie.", "You have everything the shop sells.") : t("Kupione rzeczy zostają na Twoim koncie na zawsze.", "What you buy stays on your account for good."))
            grid(sold, worn)
        case "history": Asked(path: "/v1/wallet?limit=100", key: round) { history($0.list("ledger")) }
        default:
            Chips(options: Cosmetics.slots.filter { s in items.contains { $0.slot == s.0 } }.map { ($0.0, worn[$0.0] == nil ? $0.1 : $0.1 + " ✓") }, chosen: slot) { slot = $0; shown = 24 }
            Switch(title: t("Tylko to, co mam", "Only what I have"), on: $mine)
            if let id = worn[slot] {
                Item(sign: Sign.close, title: t("Zdejmij: ", "Take off: ") + (items.first { $0.slot == slot && $0.item == id }?.name ?? id), note: t("Teraz to nosisz", "You are wearing it now")) { wear([slot: ""], t("Zdjęte.", "Taken off.")) }
            }
            let here = items.filter { $0.slot == slot }
            grid(here.filter(\.available) + (mine ? [] : here.filter { !$0.available }), worn)
        }
        // one for all of them
        Color.clear.frame(height: 0).alert(open.map { $0.forSale && balance != nil ? t("Kupić „\($0.name)”?", "Buy “\($0.name)”?") : $0.name } ?? "", isPresented: Binding($open), presenting: open) { c in
            if c.available {
                let on = worn[c.slot] == c.item
                Button(on ? t("Zdejmij", "Take off") : t("Załóż", "Put on")) { wear([c.slot: on ? "" : c.item], on ? t("Zdjęte.", "Taken off.") : t("\(c.name): założone.", "\(c.name): put on.")) }
            } else if c.forSale, let balance, balance >= c.price { Button(t("Kup za \(price(c.price))", "Buy for \(price(c.price))")) { buy(c) } }
            Button(t("Zamknij", "Close"), role: .cancel) {}
        } message: { c in Text(about(c, balance)) }
    }

    private func about(_ c: Cosmetic, _ balance: Int?) -> String {
        if c.available { return t("Widzą to gracze z SlashClient, na każdym serwerze.", "Players with SlashClient see it, on every server.") }
        guard c.forSale else { return c.how }
        guard let balance else { return t("Sklep jest teraz zamknięty.", "The shop is closed now.") }
        if balance < c.price { return t("Cena: \(sparks(c.price)). Brakuje Ci: \(sparks(c.price - balance)).", "Price: \(sparks(c.price)). You are short of \(sparks(c.price - balance)).") }
        return t("Cena: \(sparks(c.price)). Po zakupie zostanie Ci \(sparks(balance - c.price)). Przedmiot zostaje na Twoim koncie na zawsze, a Iskier nie da się odzyskać.", "Price: \(sparks(c.price)). You will have \(sparks(balance - c.price)) left. The item stays on your account for good, and the Sparks cannot be taken back.")
    }

    /// A long list grows when asked, so a page with a hundred pictures opens fast.
    @ViewBuilder private func grid(_ items: [Cosmetic], _ worn: [String: String]) -> some View {
        if items.isEmpty { Note(t("Nic tu jeszcze nie masz.", "You have nothing here yet.")) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) { ForEach(items.prefix(shown)) { tile($0, worn[$0.slot] == $0.item) } }
        if items.count > shown { Small(t("Pokaż więcej", "Show more")) { shown += 24 } }
    }

    private func tile(_ c: Cosmetic, _ on: Bool) -> some View {
        let state = on ? t("Nosisz", "Worn") : c.available ? t("Masz", "Yours") : c.forSale ? price(c.price) : t("Zablokowane", "Locked")
        return Button { open = c } label: {
            VStack(spacing: 6) {
                CosmeticPicture(item: c).frame(height: 64)
                Text(c.name).font(.outfit(13)).lineLimit(1)
                Text(state).font(.outfit(12)).foregroundStyle(on ? app.look.light : c.forSale ? Color.gold : Color.faint).lineLimit(1)
            }
            .padding(10).frame(maxWidth: .infinity).glass(10, fill: on ? app.look.accent.opacity(0.25) : .well, edge: on ? app.look.accent.opacity(0.6) : .glassEdge)
        }
        .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func change(_ done: String, _ work: @escaping () async throws -> Void) {
        app.talk(done) {
            try await work()
            round += 1
        }
    }
    private func wear(_ parts: [String: String], _ done: String) { change(done) { _ = try await Social.shared.call("POST", "/v1/me", Cosmetics.request(parts, character)) } }
    private func buy(_ c: Cosmetic) {
        change(t("Kupiono: \(c.name).", "Bought: \(c.name).")) {
            // the player said yes to this price, and an administrator could have changed it since the page was read
            let now = try await Social.shared.call("GET", "/v1/cosmetics").list("items").map(Cosmetic.init).first { $0.id == c.id }
            guard now?.price == c.price else { throw Problem(t("Cena się zmieniła. Sprawdź ją i spróbuj ponownie.", "The price has changed. Check it and try again.")) }
            _ = try await Social.shared.call("POST", "/v1/shop/\(c.item)/buy", [:])
        }
    }
}

// ---- achievements and challenges

/// What is earned by playing, and how others see the player; also a friend's achievements and profile (`app.friend`).
struct RewardsPage: View {
    @Environment(Launcher.self) private var app
    @State private var challenges: Json?
    @State private var invites: Json?
    @State private var unseen = 0
    @State private var code = ""
    @State private var part = Launcher.shared.shelf ?? UserDefaults.standard.string(forKey: "part") ?? "list"
    @State private var category = ""

    var body: some View {
        let friend = app.friend, me = Social.shared.me
        Page(title: friend?.name ?? t("Osiągnięcia", "Achievements"), back: friend == nil ? nil : { app.screen = .friends }) {
            if Social.shared.signedIn {
                if friend == nil, unseen > 0 {
                    Card {
                        Heading(sign: Signs.of("gift"), title: "+" + sparks(unseen))
                        Note(t("Tyle doszło od ostatniego razu. Iskry są już na Twoim koncie.", "This came in since last time. The Sparks are already on your account."))
                        Small("OK") { app.talk { _ = try await Social.shared.call("POST", "/v1/wallet/seen"); unseen = 0 } }
                    }
                }
                if friend == nil, Social.shared.shop {
                    Item(sign: Sign.store, title: t("Sklep", "Shop"), note: t("Kosmetyki za zebrane Iskry", "Cosmetics for the Sparks you collected")) {
                        app.shelf = "shop"
                        app.screen = .cosmetics
                    }
                }
                // challenges and invites: only some servers have them
                Chips(options: parts(friend), chosen: part) { part = $0 }
                if part == "now", let challenges { tasks(challenges) } else if part == "invites", let invites { recommend(invites) } else if part == "profile", let who = friend ?? me?.person {
                    PlayerProfile(handle: who.handle, own: friend == nil)
                } else { Asked(path: "/v1/achievements" + (friend.map { "/" + $0.id } ?? "")) { list($0) } }
            } else { SignInCard() }
        }
        .task(id: Social.shared.me?.id) {
            app.shelf = nil
            guard app.friend == nil else { return }
            challenges = try? await Social.shared.call("GET", "/v1/challenges")
            unseen = (try? await Social.shared.call("GET", "/v1/wallet?limit=1"))?.object("unseen")?.int("amount") ?? 0
            await askInvites()
        }
    }

    private func parts(_ friend: Person?) -> [(String, String)] {
        var all: [(String, String)] = [("list", t("Osiągnięcia", "Achievements"))]
        if friend == nil, challenges?.yes("enabled") == true { all.append(("now", t("Wyzwania", "Challenges"))) }
        if friend == nil, invites?.yes("enabled") == true { all.append(("invites", t("Poleć", "Recommend"))) }
        if Social.shared.profiles { all.append(("profile", t("Profil gracza", "Player's profile"))) }
        return all
    }

    private func askInvites() async {
        invites = try? await Social.shared.call("GET", "/v1/referrals")
        if code.isEmpty { code = invites?.object("suggested")?.text("code") ?? "" }
    }

    /// A friend's code as typed or pasted, also from the link /z/CODE.
    static func inviteCode(_ typed: String) -> String {
        let from = typed.range(of: "/z/").map { typed[$0.upperBound...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") } } ?? typed[...]
        return String(from.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(32))
    }

    @ViewBuilder private func recommend(_ r: Json) -> some View {
        let hours = r.double("hoursGoal").formatted(), days = r.int("daysGoal"), text = t("Zagraj ze mną w SlashClient! Mój kod: ", "Play with me in SlashClient! My code: ") + r.text("code") + "\n" + r.text("link")
        let mine = sparks(r.int("inviterSparks")), theirs = sparks(r.int("inviteeSparks"))
        Card {
            Heading(sign: Sign.invite, title: t("Poleć SlashClient znajomym", "Recommend SlashClient to friends"))
            Note(t("Znajomy wpisuje Twój kod w ciągu kilku dni od założenia konta. Gdy połączy konto Minecraft i pogra \(hours) h (dni z grą: co najmniej \(days)), dostaniesz: \(mine), a on: \(theirs).", "A friend enters your code within a few days of making an account. Once they link a Minecraft account and play \(hours) h (on at least this many days: \(days)), you get \(mine) and they get \(theirs)."))
            Text(r.text("code")).font(.outfit(28, bold: true)).foregroundStyle(Color.gold).textSelection(.enabled)
            ShareLink(item: text) { Text(t("Wyślij zaproszenie", "Send an invite")).font(.outfit(15, bold: true)).padding(.horizontal, 16).frame(minHeight: 44).glass(10) }.buttonStyle(Pressed())
        }
        if let by = r.object("redeemed") { Card { Text(t("Zaprosił(a) Cię: ", "You were invited by ") + by.text("name")) } } else if r.yes("canRedeem") {
            Card {
                Heading(sign: "\u{f145}", title: t("Masz kod od znajomego?", "Got a code from a friend?"))
                if let by = r.object("suggested") { Note(t("Zaprasza Cię \(by.text("name")).", "\(by.text("name")) invites you.")) }
                Field(name: t("Kod znajomego", "Friend's code"), text: $code).textInputAutocapitalization(.characters)
                let clean = Self.inviteCode(code)
                if !clean.isEmpty {
                    Primary(t("Zatwierdź", "Confirm")) {
                        app.talk {
                            let by = try await Social.shared.call("POST", "/v1/referrals/redeem", ["code": clean]).object("inviter")?.text("name") ?? ""
                            app.message = t("Połączono z: \(by). Nagrody dostaniecie oboje, gdy trochę pograsz.", "Connected with \(by). You both get rewards once you have played a bit.")
                            await askInvites()
                        }
                    }
                }
            }
        }
        let rewards = r.list("rewards"), invited = r.list("invited")
        if !rewards.isEmpty {
            Card {
                Heading(sign: Signs.of("gift"), title: t("Nagrody za zaproszenia", "Rewards for invites"))
                ForEach(Array(rewards.enumerated()), id: \.offset) { _, w in
                    let n = w.int("count")
                    goal(["name": t("Zaproszeni: \(n)", "Invited: \(n)"), "icon": "gift", "sparks": w.int("sparks"), "progress": Double(r.int("counted")) / Double(max(1, n))], w.text("itemName"), done: w.yes("reached"))
                }
            }
        }
        Card {
            Heading(sign: Sign.friends, title: t("Zaproszeni znajomi", "Invited friends"))
            if invited.isEmpty { Note(t("Nikt jeszcze nie wpisał Twojego kodu.", "Nobody has entered your code yet.")) }
            ForEach(Array(invited.enumerated()), id: \.offset) { _, f in Line(what: f.text("name"), value: state(f, hours, days)) }
        }
    }

    private func state(_ f: Json, _ hours: String, _ days: Int) -> String {
        switch f.text("status") {
        case "counted": return t("Zaliczone", "Counted")
        case "rejected": return t("Odrzucone", "Rejected")
        default:
            let played = f.double("hours").formatted(.number.precision(.fractionLength(0...1)))
            return t("Czeka: \(played) z \(hours) h, dni: \(f.int("days")) z \(days)", "Waiting: \(played) of \(hours) h, days: \(f.int("days")) of \(days)") + (f.yes("minecraft") ? "" : t("; brak konta Minecraft", "; no Minecraft account"))
        }
    }

    /// One thing to earn: its sign, name and how far the player is.
    private func goal(_ j: Json, _ text: String, done: Bool) -> some View {
        HStack(spacing: 14) {
            Icon(sign: Signs.of(j.text("icon")), color: done ? .gold : .faint, size: 18).frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(j.both("name")).font(.outfit(15, bold: true)).foregroundStyle(done ? Color.ink : Color.muted)
                if !text.isEmpty { Note(text) }
                if !done, j.has("progress") { ProgressView(value: min(1, max(0, j.double("progress")))).tint(app.look.accent).accessibilityHidden(true) }
            }
            if j.int("sparks") > 0 { Text(price(j.int("sparks"))).font(.outfit(14, bold: true)).foregroundStyle(done ? Color.gold : Color.faint) }
        }
    }

    /// "3 / 10"
    private func far(_ value: Double, _ goal: Double) -> String {
        let how = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
        return min(value, goal).formatted(how) + " / " + goal.formatted(how)
    }

    private func left(_ ms: Int) -> String {
        let m = max(1, ms / 60_000)
        return m >= 1440 ? "\(m / 1440) d \(m % 1440 / 60) h" : m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }

    @ViewBuilder private func tasks(_ all: Json) -> some View {
        ForEach([("daily", t("Dzisiaj", "Today")), ("weekly", t("Ten tydzień", "This week"))], id: \.0) { key, title in
            if let p = all.object(key) {
                Card {
                    Heading(sign: Signs.of("gift"), title: title)
                    Note(t("Nowe za ", "New ones in ") + left(p.int("endsAt") - all.int("now")))
                    ForEach(Array(p.list("challenges").enumerated()), id: \.offset) { _, c in goal(c, far(c.double("value"), c.double("target")), done: c.has("completedAt")) }
                    if p.int("bonus") > 0 {
                        let bonus = "+" + sparks(p.int("bonus"))
                        Note(p.has("bonusAt") ? t("Premia za wszystkie: \(bonus), już na Twoim koncie.", "Bonus for all of them: \(bonus), already on your account.") : t("Premia za ukończenie wszystkich: \(bonus).", "Bonus for completing all of them: \(bonus)."), .gold)
                    }
                }
            }
        }
        Note(t("Nagrody dochodzą same, gdy tylko ukończysz wyzwanie.", "Rewards come by themselves as soon as you complete a challenge."))
    }

    private func title(_ category: String) -> String {
        switch category {
        case "play": t("Gra", "Play")
        case "streak": t("Serie", "Streaks")
        case "social": t("Znajomi", "Friends")
        case "community": t("Grupy i klany", "Groups and clans")
        case "explore": t("Serwery", "Servers")
        case "skyup": "SkyUp.pl"
        case "sharing": t("Udostępnianie", "Sharing")
        case "style": t("Styl", "Style")
        case "invites": t("Zaproszenia", "Invites")
        case "secret": t("Ukryte", "Hidden")
        default: t("Inne", "Other")
        }
    }

    /// In the server's order, and only those with something in them.
    private func categories(_ order: [String], _ every: [Json]) -> [String] {
        let used = every.map { $0.text("category") }
        return order.filter(used.contains) + Set(used).subtracting(order).sorted()
    }

    @ViewBuilder private func list(_ all: Json) -> some View {
        let every = all.list("achievements"), got = every.filter { $0.has("unlockedAt") }.count
        let known = categories(all["categories"] as? [String] ?? [], every)
        let chosen = known.contains(category) ? category : known.first ?? ""
        Card {
            Heading(sign: Signs.of("trophy"), title: t("Zdobyte: \(got) z \(every.count)", "Unlocked: \(got) of \(every.count)"))
            if let s = all.object("sparks") { Note(t("Zdobyte Iskry: \(s.int("earned")) z \(s.int("total"))", "Sparks earned: \(s.int("earned")) of \(s.int("total"))")) }
            if let s = all.object("stats") {
                let hours = s.double("hours").formatted(.number.precision(.fractionLength(0...1)))
                Note(t("Czas gry liczony przez serwer: \(hours) h · dni z rzędu: \(s.int("streak")) (najwięcej \(s.int("bestStreak")))", "Play time counted by the server: \(hours) h · days in a row: \(s.int("streak")) (best \(s.int("bestStreak")))"))
            }
            if let r = all.object("rules") { Note(t("Dzień się liczy, gdy grasz co najmniej \(r.int("minMinutesPerDay")) min. Nagrody dochodzą same.", "A day counts when you play at least \(r.int("minMinutesPerDay")) min. Rewards come by themselves.")) }
        }
        Chips(options: known.map { c in
            let these = every.filter { $0.text("category") == c }
            return (c, "\(title(c)) \(these.filter { $0.has("unlockedAt") }.count)/\(these.count)")
        }, chosen: chosen) { category = $0 }
        Card {
            // the nearest ones first, those already earned last
            let shown = every.filter { $0.text("category") == chosen }.sorted { ($0.has("unlockedAt") ? 2 : -$0.double("progress")) < ($1.has("unlockedAt") ? 2 : -$1.double("progress")) }
            ForEach(Array(shown.enumerated()), id: \.offset) { _, a in goal(a, words(a), done: a.has("unlockedAt")) }
        }
    }

    private func words(_ a: Json) -> String {
        var out = [a.both("description")]
        if a.has("unlockedAt") { out.append(t("Zdobyte: ", "Unlocked: ") + Date(timeIntervalSince1970: a.double("unlockedAt") / 1000).formatted(date: .long, time: .omitted)) } else if a.has("value") { out.append(far(a.double("value"), a.double("goal"))) }
        if let reward = a.object("reward") { out.append(t("Nagroda: ", "Reward: ") + reward.text("name")) }
        return out.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

import SwiftUI

/// A project's page and the pictures its author put there.
struct ProjectAbout: Decodable {
    struct Picture: Decodable { let small, full, title, text: String }
    let page: String, pictures: [Picture]
}

/// How a resource pack changes the game, seen before it is added: its pictures of blocks and items next to the game's own.
enum Textures {
    struct Changed: Identifiable, Sendable { let name: String, game, pack: Data; var id: String { name } }
    /// `blocks` and `items`: how many of the game's the pack changes. `other`: what it has when it has none of these.
    struct Compared: Sendable { let all: [Changed], blocks, items: Int, other: [String] }

    private static let most = 24
    /// A 4K pack's picture takes several MB.
    private static let biggest = 1_500_000, biggestPack: Int64 = 300 << 20
    private static let blocks = [
        "grass_block_side", "grass_block_top", "dirt", "stone", "cobblestone", "oak_planks", "oak_log", "oak_leaves", "sand", "gravel", "glass", "bricks", "stone_bricks", "crafting_table_front",
        "furnace_front", "bookshelf", "tnt_side", "coal_ore", "iron_ore", "gold_ore", "diamond_ore", "obsidian", "netherrack", "glowstone",
    ]
    private static let items = [
        "diamond_sword", "iron_sword", "diamond_pickaxe", "iron_pickaxe", "bow", "arrow", "diamond", "iron_ingot", "gold_ingot", "emerald", "apple", "golden_apple", "bread", "cooked_beef",
        "ender_pearl", "stick", "totem_of_undying", "diamond_helmet", "experience_bottle", "potion",
    ]
    /// What packs for 1.12 and older call them.
    private static let old = [
        "grass_side": "grass_block_side", "grass_top": "grass_block_top", "planks_oak": "oak_planks", "log_oak": "oak_log", "leaves_oak": "oak_leaves", "stonebrick": "stone_bricks",
        "brick": "bricks", "furnace_front_off": "furnace_front", "apple_golden": "golden_apple", "beef_cooked": "cooked_beef", "bow_standby": "bow", "potion_bottle_drinkable": "potion",
    ]
    private static let textures = "assets/minecraft/textures/"

    static func compare(_ pack: Zip, _ game: Zip) -> Compared {
        let ours = Set(game.names)
        // packs are sometimes zipped with their folder around them
        let root = pack.names.filter { $0 == "pack.mcmeta" || $0.hasSuffix("/pack.mcmeta") }.min { $0.count < $1.count }.map { String($0.dropLast("pack.mcmeta".count)) } ?? ""
        // the game's name of a picture -> the file in the pack; today's names win over the old ones
        var found: [String: String] = [:], other: Set<String> = []
        for name in pack.names where name.hasPrefix(root) {
            let path = name.dropFirst(root.count), parts = path.split(separator: "/").map(String.init)
            if let kind = kindOf(parts) { other.insert(kind) }
            guard path.hasPrefix(textures), path.hasSuffix(".png"), parts.count == 5, let kind = ["block", "blocks", "item", "items"].first(where: { $0 == parts[3] }) else { continue }
            let plain = String(parts[4].dropLast(4)), many = kind.hasSuffix("s")
            let now = (many ? String(kind.dropLast()) : kind) + "/" + (many ? old[plain] ?? plain : plain)
            if ours.contains(textures + now + ".png"), !many || found[now] == nil { found[now] = name }
        }
        // well-known ones first, blocks and items in turns
        let known = (0..<max(blocks.count, items.count)).flatMap { i in (i < blocks.count ? ["block/" + blocks[i]] : []) + (i < items.count ? ["item/" + items[i]] : []) }
        func read(_ zip: Zip, _ name: String) -> Data? { (1...biggest).contains(zip.size(name)) ? zip.read(name) : nil }
        var all: [Changed] = []
        for name in known.filter({ found[$0] != nil }) + found.keys.filter({ !known.contains($0) }).sorted() {
            if all.count == most { break }
            guard let new = read(pack, found[name]!), let was = read(game, textures + name + ".png"), new != was else { continue }
            all.append(Changed(name: name, game: was, pack: new))
        }
        return Compared(all: all, blocks: found.keys.filter { $0.hasPrefix("block/") }.count, items: found.keys.filter { $0.hasPrefix("item/") }.count, other: other.sorted())
    }

    /// The part of the game a file in a pack changes, like "sounds" or "gui".
    private static func kindOf(_ parts: [String]) -> String? {
        guard parts.count > 3, parts[0] == "assets" else { return nil }
        if ["sounds", "font", "models", "shaders", "lang"].contains(parts[2]) { return parts[2] }
        return parts.count > 4 && parts[2] == "textures" && ["gui", "entity", "particle", "environment"].contains(parts[3]) ? parts[3] : nil
    }

    /// The game's own file for this version, or the newest there is whose pictures have today's names (1.13 and up).
    private static func game(_ version: String) throws -> Zip {
        let root = Install.shared.appending(path: "versions"), files = FileManager.default
        func at(_ v: String) -> Date { (try? files.attributesOfItem(atPath: root.appending(path: v).path))?[.modificationDate] as? Date ?? .distantPast }
        let all = ((try? files.contentsOfDirectory(atPath: root.path)) ?? []).sorted { at($0) > at($1) }
        for v in [version, "26.3"] + all {
            if let zip = Zip(root.appending(path: "\(v)/client.jar")), zip.size(textures + "block/stone.png") > 0 { return zip }
        }
        throw Problem(t("Do podglądu potrzebna jest pobrana gra. Uruchom raz dowolny profil.", "The preview needs the game downloaded. Start any profile once."))
    }

    /// Downloads the pack to look at it; nothing of it stays.
    static func preview(_ project: String, _ version: String) async throws -> Compared {
        let game = try await Task.detached { try Self.game(version) }.value
        let builds: [Build] = try await Core.shared.call("versionsOf", project, Kind.packs.rawValue, version)
        guard !builds.isEmpty else { throw Problem(t("Ta paczka nie ma wersji dla Minecrafta \(version).", "This pack has no version for Minecraft \(version).")) }
        let picked: [Extra] = try await Core.shared.call("pick", project, Kind.packs.rawValue, version, "[]")
        guard let one = picked.first, !one.url.isEmpty else { throw Problem(t("Autor pozwala pobrać tę paczkę tylko ze strony CurseForge, więc podglądu nie ma.", "The author lets you download this pack only from CurseForge's page, so there is no preview.")) }
        if let size = one.size, size > biggestPack { throw Problem(t("Paczka jest za duża na podgląd.", "The pack is too big for a preview.")) }
        let file: URL
        do { file = try await Install.fetch(one.url, one.sha1) } catch {
            throw Problem(t("Nie udało się pobrać paczki. Sprawdź internet.", "The pack could not be downloaded. Check your internet."))
        }
        defer { try? FileManager.default.removeItem(at: file) }
        return try await Task.detached {
            guard let pack = Zip(file) else { throw Problem(t("Tej paczki nie da się otworzyć.", "This pack cannot be opened.")) }
            return compare(pack, game)
        }.value
    }
}

/// What a mod or a pack is, before it is added: its description, its pictures and, for a resource pack, its textures.
struct Details: View {
    @Environment(\.dismiss) private var dismiss
    let found: Found, kind: Kind, profile: Profile, added: Bool
    /// nil when nothing can be added now.
    let add: (() -> Void)?, versions: (() -> Void)?
    @State private var about: ProjectAbout?
    @State private var looking = false
    @State private var big: Big?

    private struct Big: Identifiable { let id: Int }

    var body: some View {
        ZStack {
            Color.panel.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    head
                    Text(found.text)
                    if let pictures = about?.pictures, !pictures.isEmpty { row(pictures) }
                    if kind == .packs {
                        if looking { TextureCard(project: found.project, version: profile.version) } else {
                            Item(sign: Sign.picture, title: t("Pokaż tekstury", "Show the textures"), note: t("Pobierze paczkę na chwilę i porówna ją z grą", "Downloads the pack for a moment and compares it with the game")) { looking = true }
                        }
                    }
                    if let add {
                        Primary(added ? t("Zainstalowane", "Installed") : t("Zainstaluj", "Install")) {
                            dismiss()
                            if !added { add() }
                        }
                    }
                    Flow {
                        if let versions {
                            Small(t("Wybierz wersję", "Choose a version")) {
                                versions()
                                dismiss()
                            }
                        }
                        if let page = URL(string: about?.page ?? "") { Small(t("Strona na \(found.site)", "Page on \(found.site)")) { UIApplication.shared.open(page) } }
                    }
                }
                .padding(20)
            }
        }
        .font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme).presentationDetents([.large])
        // without it the description still shows, so a failure here only leaves the pictures out
        .task { about = try? await Core.shared.call("about", found.project) }
        .fullScreenCover(item: $big) { one in Pictures(all: about?.pictures ?? [], at: one.id) }
    }

    private var head: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: found.icon)) { $0.resizable() } placeholder: { Color.well }.frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(found.title).font(.outfit(19, bold: true)).accessibilityAddTraits(.isHeader)
                Note((found.author.isEmpty ? "" : t("od \(found.author)", "by \(found.author)") + " · ") + t("pobrania: ", "downloads: ") + found.downloads.formatted())
            }
            Tool(sign: Sign.close, name: t("Zamknij", "Close")) { dismiss() }
        }
    }

    private func row(_ pictures: [ProjectAbout.Picture]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(pictures.indices, id: \.self) { i in
                    Button { big = Big(id: i) } label: {
                        AsyncImage(url: URL(string: pictures[i].small)) { $0.resizable().scaledToFill() } placeholder: { Color.well }
                            .frame(width: 213, height: 120).clipShape(.rect(cornerRadius: 10)).contentShape(.rect)
                    }
                    .buttonStyle(Pressed()).accessibilityLabel(pictures[i].title.isEmpty ? t("Zdjęcie \(i + 1)", "Picture \(i + 1)") : pictures[i].title)
                }
            }
        }
        .frame(height: 120).scrollIndicators(.hidden)
    }
}

/// The author's pictures one at a time, as big as the screen; a finger moves to the next.
private struct Pictures: View {
    @Environment(\.dismiss) private var dismiss
    let all: [ProjectAbout.Picture]
    @State var at: Int

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Tool(sign: Sign.back, name: t("Wróć", "Back"), color: .ink) { dismiss() }
                Text("\(at + 1) / \(all.count)").foregroundStyle(Color.muted)
                Spacer(minLength: 0)
            }
            TabView(selection: $at) { ForEach(all.indices, id: \.self) { i in BigPicture(address: all[i].full, name: all[i].title).tag(i) } }.tabViewStyle(.page(indexDisplayMode: .never))
            if all.indices.contains(at), !all[at].title.isEmpty || !all[at].text.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    if !all[at].title.isEmpty { Text(all[at].title).font(.outfit(15, bold: true)) }
                    if !all[at].text.isEmpty { Note(all[at].text) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
        }
        .padding(.horizontal, 8).background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
    }
}

private struct BigPicture: View {
    let address: String, name: String
    @State private var picture: UIImage?
    @State private var broken = false

    var body: some View {
        ZStack {
            Color.back
            if let picture { Image(uiImage: picture).resizable().scaledToFit().accessibilityLabel(name) } else {
                Note(broken ? t("Nie udało się otworzyć zdjęcia.", "The picture could not be opened.") : t("Wczytuję…", "Loading…")).fixedSize()
            }
        }
        .task {
            guard picture == nil, let url = URL(string: address) else { return }
            broken = false
            let data = try? await URLSession.shared.data(from: url).0
            // moved on before it came: asked again when it is back on the screen
            if Task.isCancelled { return }
            picture = await Task.detached { data.flatMap { Gallery.small($0, 2600) } }.value
            broken = picture == nil
        }
    }
}

private struct TextureCard: View {
    @Environment(Launcher.self) private var app
    let project: String, version: String
    @State private var got: Textures.Compared?
    @State private var trouble: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let trouble { Note(trouble, .bad) } else if let got { show(got) } else {
                Note(t("Pobieram paczkę do podglądu…", "Downloading the pack for the preview…"), app.look.light)
            }
        }
        .task { do { got = try await Textures.preview(project, version) } catch { if !Task.isCancelled { trouble = error.localizedDescription } } }
    }

    @ViewBuilder private func show(_ c: Textures.Compared) -> some View {
        if c.all.isEmpty {
            Note(t("Ta paczka nie zmienia bloków ani przedmiotów.", "This pack changes no blocks or items.") + (c.other.isEmpty ? "" : t(" Ma za to: ", " It has: ") + c.other.joined(separator: ", ") + "."))
        } else {
            Note(t("Zmienia bloki: \(c.blocks), przedmioty: \(c.items). Po lewej gra, po prawej paczka.", "Changes blocks: \(c.blocks), items: \(c.items). The game on the left, the pack on the right."))
            Flow {
                ForEach(c.all) { one in
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            Texture(png: one.game)
                            Texture(png: one.pack)
                        }
                        Text(one.name.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "").font(.outfit(11)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                    .frame(width: 100).padding(6).glass(10, fill: .well)
                }
            }
        }
    }
}

/// Sharp squares, not a blur; of a moving texture its first frame.
private struct Texture: View {
    let png: Data
    @State private var picture: CGImage?
    var body: some View {
        ZStack { if let picture { Image(decorative: picture, scale: 1).interpolation(.none).resizable().scaledToFit() } }
            .frame(width: 48, height: 48)
            .task {
                guard let whole = UIImage(data: png)?.cgImage else { return }
                picture = whole.height > whole.width ? whole.cropping(to: CGRect(x: 0, y: 0, width: whole.width, height: whole.width)) : whole
            }
    }
}

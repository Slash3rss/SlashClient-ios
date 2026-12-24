import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A skin being drawn: 64x64 colours, what the pen may touch, and the way back.
struct SkinPaint {
    enum Layer { case both, inner, outer }

    /// One side of a body part in the skin's picture; the same layout as in the launcher on a PC (its skinLayout.ts).
    struct Side {
        let part: Int, outer: Bool, x, y, w, h: Int
        var box: CGRect { CGRect(x: x, y: y, width: w, height: h) }
        func has(_ px: Int, _ py: Int) -> Bool { (x..<(x + w)).contains(px) && (y..<(y + h)).contains(py) }
    }

    /// Red in the lowest byte and alpha in the highest, as Skin has them.
    private(set) var pixels: [UInt32]
    var slim: Bool
    var layer = Layer.both
    private let start: [UInt32], startSlim: Bool
    private var undo: [[UInt32]] = [], redo: [[UInt32]] = []

    var canUndo: Bool { !undo.isEmpty }
    var canRedo: Bool { !redo.isEmpty }
    var changed: Bool { pixels != start || slim != startSlim }
    var sides: [Side] { slim ? Self.thin : Self.classic }

    /// Without a skin a plain body to begin with, as an empty one would be black in the game.
    init(_ skin: Skin?) {
        var dots = [UInt32](repeating: 0, count: 64 * 64)
        if let skin {
            dots.withUnsafeMutableBytes { Self.canvas($0.baseAddress!)?.draw(skin.picture, in: CGRect(x: 0, y: 0, width: 64, height: 64)) }
        } else {
            for s in Self.classic where !s.outer { for y in s.y..<(s.y + s.h) { for x in s.x..<(s.x + s.w) { dots[y * 64 + x] = Self.dot("#c68863") } } }
        }
        pixels = dots
        start = dots
        slim = skin?.slim ?? false
        startSlim = slim
    }

    private static func canvas(_ memory: UnsafeMutableRawPointer) -> CGContext? {
        CGContext(data: memory, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func dot(_ hex: String) -> UInt32 {
        let c = Shade(hex) ?? Shade(0)
        func byte(_ v: Double) -> UInt32 { UInt32((v * 255).rounded()) }
        return 255 << 24 | byte(c.b) << 16 | byte(c.g) << 8 | byte(c.r)
    }

    /// The colour of a dot the pen may touch; nil for an empty one.
    func colour(_ x: Int, _ y: Int) -> String? {
        let dot = pixels[y * 64 + x], alpha = dot >> 24
        guard alpha > 0, side(x, y) != nil else { return nil }
        // half-clear colours are kept darkened by how clear they are
        func whole(_ v: UInt32) -> UInt32 { min(255, (v & 255) * 255 / alpha) }
        return Shade(whole(dot) << 16 | whole(dot >> 8) << 8 | whole(dot >> 16)).hex
    }

    func side(_ x: Int, _ y: Int) -> Side? { sides.first { $0.has(x, y) }.flatMap { layer == .both || (layer == .outer) == $0.outer ? $0 : nil } }

    /// Before each touch of the pen, so it can be taken back whole.
    mutating func begin() {
        undo.append(pixels)
        if undo.count > 60 { undo.removeFirst() }
        redo = []
    }

    /// A touch that turned out to be a move of the picture leaves nothing behind.
    mutating func drop() { if let was = undo.popLast() { pixels = was } }

    mutating func back() {
        guard let was = undo.popLast() else { return }
        redo.append(pixels)
        pixels = was
    }

    mutating func again() {
        guard let was = redo.popLast() else { return }
        undo.append(pixels)
        pixels = was
    }

    /// A quick finger skips dots, so two of its places are joined with a line.
    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ colour: UInt32) {
        let n = max(abs(x1 - x0), abs(y1 - y0))
        for i in 0...n {
            let part = n == 0 ? 0 : Double(i) / Double(n)
            let x = x0 + Int((Double(x1 - x0) * part).rounded()), y = y0 + Int((Double(y1 - y0) * part).rounded())
            if side(x, y) != nil { pixels[y * 64 + x] = colour }
        }
    }

    /// Fills what has one colour, and never runs over to another side of the body.
    mutating func fill(_ x: Int, _ y: Int, _ colour: UInt32) {
        let old = pixels[y * 64 + x]
        guard let side = side(x, y), old != colour else { return }
        var todo = [(x, y)]
        while let (px, py) = todo.popLast() {
            guard side.has(px, py), pixels[py * 64 + px] == old else { continue }
            pixels[py * 64 + px] = colour
            todo += [(px + 1, py), (px - 1, py), (px, py + 1), (px, py - 1)]
        }
    }

    private static let classic = all(4), thin = all(3)

    /// Head, body, right arm, left arm, right leg, left leg: where each starts inside and outside, and its size.
    private static func all(_ arm: Int) -> [Side] {
        let parts: [[Int]] = [
            [0, 0, 32, 0, 8, 8, 8], [16, 16, 16, 32, 8, 12, 4], [40, 16, 40, 32, arm, 12, 4],
            [32, 48, 48, 48, arm, 12, 4], [0, 16, 0, 32, 4, 12, 4], [16, 48, 0, 48, 4, 12, 4],
        ]
        var out: [Side] = []
        for (part, p) in parts.enumerated() {
            let w = p[4], h = p[5], d = p[6]
            for outer in [false, true] {
                let x = p[outer ? 2 : 0], y = p[outer ? 3 : 1]
                let boxes = [(x + d, y, w, d), (x + d + w, y, w, d), (x, y + d, d, h), (x + d, y + d, w, h), (x + d + w, y + d, d, h), (x + 2 * d + w, y + d, w, h)]
                out += boxes.map { Side(part: part, outer: outer, x: $0.0, y: $0.1, w: $0.2, h: $0.3) }
            }
        }
        return out
    }

    var picture: CGImage? {
        var dots = pixels
        return dots.withUnsafeMutableBytes { Self.canvas($0.baseAddress!)?.makeImage() }
    }

    func skin() throws -> Skin {
        let png = NSMutableData()
        guard let picture, let file = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(file, picture, nil)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return try Skin(png as Data, slim: slim)
    }
}

/// Drawing a skin with a finger; two fingers move and enlarge the picture. `done` gets the finished one and its name.
struct SkinEditor: View {
    @Environment(Launcher.self) private var app
    @Environment(\.dismiss) private var dismiss
    let done: (Skin, String) -> Void
    @State private var paint: SkinPaint
    @State private var name: String
    @State private var pen = Pen.draw
    @State private var colour = "#e53935"
    /// The colour from before the touch, which a second finger brings back.
    @State private var before = ""
    @State private var last = (x: 0, y: 0)
    @State private var mixing = false
    @State private var leaving = false
    @State private var preview: Skin?
    @State private var problem: String?
    /// The piece of the picture on screen: how much bigger than whole, and its top left corner in dots.
    @State private var zoom = 1.0
    @State private var corner = CGPoint.zero

    private enum Pen { case draw, erase, fill, pick }
    private static let colours = ["#000000", "#ffffff", "#9ca3af", "#4b5563", "#e53935", "#f97316", "#facc15", "#22c55e", "#0d9488", "#38bdf8", "#2563eb", "#7c3aed", "#ec4899", "#7c2d12", "#c68863", "#f5cba7"]

    init(from skin: Skin?, name: String, done: @escaping (Skin, String) -> Void) {
        self.done = done
        _paint = State(initialValue: SkinPaint(skin))
        _name = State(initialValue: name)
    }

    var body: some View {
        GeometryReader { space in
            if space.size.width > space.size.height {
                HStack(alignment: .top, spacing: 16) {
                    board
                    ScrollView { VStack(alignment: .leading, spacing: 12) { top; tools } }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    top
                    board
                    ScrollView { VStack(alignment: .leading, spacing: 12) { tools } }
                }
            }
        }
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        .padding(12).background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .onAppear { show() }
        .onChange(of: paint.pixels) { show() }
        .onChange(of: paint.slim) { show() }
        .alert(t("Zamknąć edytor?", "Close the editor?"), isPresented: $leaving) {
            Button(t("Zamknij bez zapisu", "Close without saving"), role: .destructive) { dismiss() }
            Button(t("Rysuj dalej", "Keep drawing"), role: .cancel) {}
        } message: { Text(t("Niezapisane zmiany przepadną.", "Changes that are not saved will be lost.")) }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding($problem)) {} message: { Text(problem ?? "") }
    }

    private func show() { preview = try? paint.skin() }

    private var top: some View {
        HStack(spacing: 4) {
            Tool(sign: Sign.back, name: t("Wróć", "Back"), color: .ink) { if paint.changed { leaving = true } else { dismiss() } }
            Title(text: t("Edytor skina", "Skin editor"), size: 22)
        }
    }

    // ---- the picture

    private var board: some View {
        Canvas { canvas, size in draw(canvas, size.width * zoom / 64) }
            .overlay { Fingers(began: began, moved: moved, second: second, pinched: pinched, ended: ended) }
            .aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 10))
            .accessibilityElement().accessibilityLabel(t("Skin do rysowania. Dwa palce przesuwają i powiększają.", "The skin to draw on. Two fingers move and enlarge it."))
    }

    private func draw(_ canvas: GraphicsContext, _ dot: Double) {
        func place(_ r: CGRect) -> CGRect { CGRect(x: (r.minX - corner.x) * dot, y: (r.minY - corner.y) * dot, width: r.width * dot, height: r.height * dot) }
        let whole = place(CGRect(x: 0, y: 0, width: 64, height: 64)), sides = paint.sides
        canvas.fill(Path(whole), with: .color(Color(hex: 0x0D1018)))
        for s in sides { canvas.fill(Path(place(s.box)), with: .color(Color(hex: 0x2A2F3A))) }
        if let picture = paint.picture { canvas.draw(Image(decorative: picture, scale: 1).interpolation(.none), in: whole) }
        for s in sides {
            // what this layer does not let the pen touch
            if paint.layer != .both, s.outer != (paint.layer == .outer) { canvas.fill(Path(place(s.box)), with: .color(Color(hex: 0x080A10, 0.72))) }
            canvas.stroke(Path(place(s.box)), with: .color(Color(hex: 0x60A5FA, 0.35)), lineWidth: 1)
        }
        guard dot > 10 else { return }
        var grid = Path()
        for i in 0...64 {
            let x = whole.minX + Double(i) * dot, y = whole.minY + Double(i) * dot
            grid.move(to: CGPoint(x: x, y: whole.minY))
            grid.addLine(to: CGPoint(x: x, y: whole.maxY))
            grid.move(to: CGPoint(x: whole.minX, y: y))
            grid.addLine(to: CGPoint(x: whole.maxX, y: y))
        }
        canvas.stroke(grid, with: .color(.white.opacity(0.12)), lineWidth: 1)
    }

    // Fingers says where they are in parts of the board, from 0 to 1

    private func dot(_ at: CGPoint) -> (x: Int, y: Int) {
        func one(_ part: Double, _ start: Double) -> Int { min(63, max(0, Int(start + part * 64 / zoom))) }
        return (one(at.x, corner.x), one(at.y, corner.y))
    }

    private func began(_ at: CGPoint) {
        before = colour
        if pen != .pick { paint.begin() }
        last = dot(at)
        if pen == .fill { paint.fill(last.x, last.y, SkinPaint.dot(colour)) } else { touched(last) }
    }

    private func moved(_ at: CGPoint) {
        let now = dot(at)
        if now != last, pen != .fill { touched(now) }
    }

    private func touched(_ now: (x: Int, y: Int)) {
        if pen == .pick { colour = paint.colour(now.x, now.y) ?? colour } else {
            paint.line(last.x, last.y, now.x, now.y, pen == .erase ? 0 : SkinPaint.dot(colour))
        }
        last = now
    }

    /// The second finger says that the first was not meant as drawing.
    private func second() {
        if pen != .pick { paint.drop() }
        colour = before
    }

    private func pinched(_ from: CGPoint, _ to: CGPoint, _ scale: Double) {
        let under = CGPoint(x: corner.x + from.x * 64 / zoom, y: corner.y + from.y * 64 / zoom)
        zoom = min(8, max(1, zoom * scale))
        look(CGPoint(x: under.x - to.x * 64 / zoom, y: under.y - to.y * 64 / zoom))
    }

    private func ended(_ drew: Bool) { if drew, pen == .pick { pen = .draw } }

    private func look(_ at: CGPoint) {
        let most = 64 - 64 / zoom
        corner = CGPoint(x: min(most, max(0, at.x)), y: min(most, max(0, at.y)))
    }

    private func look(at part: Int) {
        let boxes = paint.sides.filter { $0.part == part && $0.outer == (paint.layer == .outer) }.map(\.box)
        guard let first = boxes.first else {
            zoom = 1
            return corner = .zero
        }
        let all = boxes.reduce(first) { $0.union($1) }
        zoom = 64 / all.width
        look(all.origin)
    }

    // ---- what is around it

    @ViewBuilder private var tools: some View {
        HStack(spacing: 0) {
            choice(.draw, Sign.edit, t("Ołówek", "Pencil"))
            Spacer(minLength: 0)
            choice(.erase, Sign.eraser, t("Gumka", "Eraser"))
            Spacer(minLength: 0)
            choice(.fill, Sign.fill, t("Wypełnianie", "Fill"))
            Spacer(minLength: 0)
            choice(.pick, Sign.dropper, t("Pobierz kolor ze skina", "Pick a colour from the skin"))
            Spacer(minLength: 0)
            Tool(sign: Sign.undo, name: t("Cofnij", "Undo"), color: .ink) { paint.back() }.disabled(!paint.canUndo)
            Spacer(minLength: 0)
            Tool(sign: Sign.redo, name: t("Ponów", "Redo"), color: .ink) { paint.again() }.disabled(!paint.canRedo)
        }
        Flow {
            ForEach(Self.colours.contains(colour) ? Self.colours : [colour] + Self.colours, id: \.self) { swatch($0) }
            Tool(sign: Sign.palette, name: t("Inny kolor", "Another colour"), color: app.look.light) { mixing.toggle() }
        }
        if mixing { ColourPick(hex: $colour) }
        Chips(options: parts, chosen: -2) { look(at: $0) }
        HStack(spacing: 12) {
            ZStack { if let preview { SkinView(skin: preview) } }.frame(width: 110, height: 180)
            VStack(alignment: .leading, spacing: 8) {
                Chips(options: [(SkinPaint.Layer.both, t("Obie warstwy", "Both layers")), (.inner, t("Ciało", "Body")), (.outer, t("Ubranie", "Clothes"))], chosen: paint.layer) { paint.layer = $0 }
                Chips(options: [(false, t("Zwykłe ręce", "Classic arms")), (true, t("Cienkie", "Slim"))], chosen: paint.slim) { paint.slim = $0 }
                Note(t("Dwa palce przesuwają i powiększają.", "Two fingers move and enlarge."))
            }
        }
        Field(name: t("Nazwa skina", "The skin's name"), text: $name)
        Primary(t("Zapisz skin", "Save the skin"), action: save)
    }

    private var parts: [(Int, String)] {
        [
            (-1, t("Całość", "Whole")), (0, t("Głowa", "Head")), (1, t("Tułów", "Body")), (2, t("Prawa ręka", "Right arm")), (3, t("Lewa ręka", "Left arm")),
            (4, t("Prawa noga", "Right leg")), (5, t("Lewa noga", "Left leg")),
        ]
    }

    private func choice(_ one: Pen, _ sign: String, _ label: String) -> some View {
        let on = pen == one
        return Tool(sign: sign, name: label, color: on ? .ink : .muted) { pen = one }
            .glass(10, fill: on ? app.look.accent.opacity(0.25) : .glass, edge: on ? app.look.accent.opacity(0.6) : .glassEdge).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func swatch(_ hex: String) -> some View {
        let on = hex == colour, shade = Shade(hex) ?? Shade(0)
        return Button {
            colour = hex
            if pen == .erase || pen == .pick { pen = .draw }
        } label: {
            ZStack { if on { Icon(sign: Sign.done, color: shade.contrast > 2 ? .white : .black, size: 13) } }
                .frame(width: 34, height: 34).glass(9, fill: shade.color, edge: on ? .ink : .glassEdge).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(Pressed()).accessibilityLabel(hex).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func save() {
        let called = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        do {
            done(try paint.skin(), called.isEmpty ? "Skin" : called)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

/// Touches as the editor needs them: one finger draws, and from the second one on they move the picture until all are up.
/// SwiftUI's own gestures cannot tell these apart from the first moment.
private struct Fingers: UIViewRepresentable {
    let began: (CGPoint) -> Void, moved: (CGPoint) -> Void, second: () -> Void, pinched: (CGPoint, CGPoint, Double) -> Void, ended: (Bool) -> Void

    func makeUIView(context: Context) -> Pad {
        let pad = Pad()
        pad.isMultipleTouchEnabled = true
        return pad
    }
    func updateUIView(_ pad: Pad, context: Context) { pad.tell = self }

    final class Pad: UIView {
        var tell: Fingers?
        private var down: [(touch: UITouch, at: CGPoint)] = []
        private var moving = false

        private func place(_ touch: UITouch) -> CGPoint {
            let at = touch.location(in: self)
            return CGPoint(x: at.x / max(1, bounds.width), y: at.y / max(1, bounds.height))
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                down.append((touch, place(touch)))
                if down.count == 1 {
                    moving = false
                    tell?.began(down[0].at)
                } else if !moving {
                    moving = true
                    tell?.second()
                }
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            let was = down.map(\.at)
            for i in down.indices where touches.contains(down[i].touch) { down[i].at = place(down[i].touch) }
            if !moving {
                if let first = down.first { tell?.moved(first.at) }
            } else if down.count > 1 {
                func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
                func apart(_ a: CGPoint, _ b: CGPoint) -> Double { max(0.01, hypot(a.x - b.x, a.y - b.y)) }
                tell?.pinched(middle(was[0], was[1]), middle(down[0].at, down[1].at), apart(down[0].at, down[1].at) / apart(was[0], was[1]))
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            down.removeAll { touches.contains($0.touch) }
            if down.isEmpty { tell?.ended(!moving) }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchesEnded(touches, with: event) }
    }
}

import SwiftUI

/// A card flies in from the place it was played from.
private struct Fly: ViewModifier {
    let by: CGSize, scale: CGFloat, opacity: Double
    func body(content: Content) -> some View { content.scaleEffect(scale).offset(by).opacity(opacity) }
}

struct GameScreen: View {
    @ObservedObject var game: Game
    @ObservedObject var store: StoreManager
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    @ObservedObject private var sfx = Sfx.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showRules = false

    var body: some View {
        let ui = theme.ui
        ZStack {
            ClothView(id: theme.cloth).ignoresSafeArea()
            if let v = game.view { GeometryReader { g in board(v, g.size) } }
            if let t = game.toast {
                Text(t).font(.subheadline.bold()).multilineTextAlignment(.center).foregroundStyle(ui.onAccent).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20).fill(ui.accent)).padding(.horizontal, 24).shadow(radius: 6).allowsHitTesting(false).transition(.opacity)
            }
            if let d = game.dialog { DialogView(d: d) { game.dialog = nil } }
        }
        .safeAreaInset(edge: .bottom) { if !store.isPremium { BannerAdView().frame(maxWidth: .infinity) } }
        .navigationTitle(k((game.view?.variant ?? game.options.variant).rawValue) + (game.role == .local ? " · " + levelName(game.options.level) : ""))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button { game.askLeave() } label: { Image(systemName: "chevron.backward") }.accessibilityLabel(k("menu")) }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { sfx.enabled.toggle() } label: { Image(systemName: sfx.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill") }.accessibilityLabel(k("sound"))
                Menu {
                    if game.role == .local { Button { game.restart() } label: { Label(k("newGame"), systemImage: "plus") } }
                    Button { showRules = true } label: { Label(k("rulesBtn"), systemImage: "book") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(k("menu"))
            }
        }
        .sheet(isPresented: $showRules) { RulesView().environment(\.layoutDirection, lang.direction).preferredColorScheme(.dark) }
        .onAppear { game.begin() }
        .onChange(of: game.leave) { if $0 { game.stop(); dismiss() } }
    }

    // MARK: Places on the table

    private struct Place {
        let size: CGSize, cw: CGFloat, v: Seen
        var s: CGFloat { cw / 62 }
        var seatsH: CGFloat { 96 * s }
        var hand: CGPoint { CGPoint(x: size.width / 2, y: size.height - cw * 0.71 - 12) }
        var line: CGFloat { hand.y - cw * 0.71 - 34 * s }
        var actions: CGFloat { line - 36 * s }
        var status: CGFloat { actions - 38 * s }
        var mid: CGFloat { (seatsH + status - 16) / 2 + 4 }
        var deck: CGPoint { CGPoint(x: cw * 0.6, y: mid + cw * 0.1) }
        var discard: CGPoint { CGPoint(x: size.width - cw * 0.66, y: mid) }
        func seat(_ p: Int) -> CGPoint {
            if p == v.me { return CGPoint(x: size.width / 2, y: size.height + cw) }
            let i = (p - v.me + v.n) % v.n - 1, room = min(size.width, CGFloat(v.n - 1) * 150 * s)
            return CGPoint(x: size.width / 2 + room * ((CGFloat(i) + 0.5) / CGFloat(v.n - 1) - 0.5), y: seatsH / 2 + 2)
        }
        func pair(_ i: Int) -> CGPoint {
            let n = v.table.count, rows = (n + 2) / 3, r = i / 3, inRow = r == rows - 1 ? n - r * 3 : 3
            return CGPoint(x: size.width / 2 - cw * 0.02 + (CGFloat(i % 3) - CGFloat(inRow - 1) / 2) * cw * 1.24, y: mid + (CGFloat(r) - CGFloat(rows - 1) / 2) * cw * 1.86 - cw * 0.12)
        }
    }

    private struct Piece: Identifiable {
        let card: Card; var at: CGPoint; var angle = 0.0; var z = 0.0; var glow: Color? = nil; var dim = false; var from: CGPoint; var scale: CGFloat = 1; var tap: () -> Void
        var id: Int { card.id }
    }

    private func pieces(_ v: Seen, _ pl: Place) -> [Piece] {
        var l: [Piece] = []
        let gold = Color(0xFFD76A), green = Color(0x7EE08A), cw = pl.cw
        for (i, t) in v.table.enumerated() {
            let target = game.sel.map { v.beat[$0]?.contains(i) == true } ?? false
            var a = Piece(card: t.a, at: pl.pair(i), angle: Double(i * 5 % 7) - 3, z: Double(i), glow: target ? green : nil, from: pl.seat(v.attacker)) { game.tapPair(i) }
            var d = t.d.map { Piece(card: $0, at: CGPoint(x: pl.pair(i).x + cw * 0.17, y: pl.pair(i).y + cw * 0.32), angle: 9, z: Double(i) + 0.5, from: pl.seat(v.defender)) {} }
            if let s = game.sweep {
                let to: CGPoint, sc: CGFloat
                switch s { case .discard: to = pl.discard; sc = 1; case .seat(let p): to = p == v.me ? pl.hand : pl.seat(p); sc = p == v.me ? 1 : 0.4 }
                a.at = to; d?.at = to; a.scale = sc; d?.scale = sc; a.angle = -12; d?.angle = -12
            }
            l.append(a); if let d = d { l.append(d) }
        }
        let hand = v.hand.sorted { ($0.s == v.trump ? 9 : $0.s, $0.r) < ($1.s == v.trump ? 9 : $1.s, $1.r) }
        let n = CGFloat(hand.count), step = n > 1 ? min(cw * 0.8, (pl.size.width - 16 - cw) / (n - 1)) : 0
        for (i, c) in hand.enumerated() {
            let ok = v.playable(c.id), q = CGFloat(i) - (n - 1) / 2, lift: CGFloat = game.sel == c.id ? -18 : game.hint == c.id ? -10 : 0
            l.append(Piece(card: c, at: CGPoint(x: pl.hand.x + q * step, y: pl.hand.y + lift + abs(q) * abs(q) * (n > 1 ? 14 / (n * n) : 0)), angle: Double(q) * (n > 1 ? 10 / Double(n) : 0), z: 100 + Double(i),
                           glow: game.hint == c.id ? green : ok ? gold : nil, dim: v.myTurn && !ok, from: pl.deck) { game.tap(c) })
        }
        return l
    }

    private func board(_ v: Seen, _ size: CGSize) -> some View {
        let cw = min(size.width * 0.158, size.height * 0.112, 112), pl = Place(size: size, cw: cw, v: v), s = pl.s
        return ZStack {
            ForEach(1..<v.n, id: \.self) { i in
                let p = (v.me + i) % v.n
                seat(v, p, s).frame(width: min(size.width / CGFloat(v.n - 1) - 2, 124 * s)).position(pl.seat(p))
            }
            deckPile(v, cw).position(pl.deck)
            discardPile(v, cw).position(pl.discard)
            Text(game.status).font(.system(size: 14 * s, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                .frame(width: size.width - 24).position(x: size.width / 2, y: pl.status)
            actions(v, s).frame(width: size.width - 16).position(x: size.width / 2, y: pl.actions)
            myLine(v, s).frame(width: size.width - 16).position(x: size.width / 2, y: pl.line + 8 * s)
            ForEach(pieces(v, pl)) { c in
                CardFace(card: c.card, w: cw, glow: c.glow)
                    .overlay { if c.dim { RoundedRectangle(cornerRadius: cw * 0.11).fill(.black.opacity(0.28)) } }
                    .rotationEffect(.degrees(c.angle))
                    .scaleEffect(c.scale)
                    .onTapGesture(perform: c.tap)
                    .accessibilityAddTraits(.isButton)
                    .position(c.at)
                    .zIndex(c.z)
                    .transition(.asymmetric(insertion: .modifier(active: Fly(by: CGSize(width: c.from.x - c.at.x, height: c.from.y - c.at.y), scale: 0.7, opacity: 0.2), identity: Fly(by: .zero, scale: 1, opacity: 1)), removal: .opacity))
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: Parts

    private static let faces = ["🙂", "🧔", "👩", "👳", "🧕", "👨‍🦳"]

    private func seat(_ v: Seen, _ p: Int, _ s: CGFloat) -> some View {
        let turn = v.turn == p && !v.over, role = v.over || v.out[p] ? "" : p == v.attacker ? "⚔️" : p == v.defender ? "🛡️" : ""
        return VStack(spacing: 2 * s) {
            Text(GameScreen.faces[p % 6]).font(.system(size: 24 * s)).overlay(alignment: .trailing) { Text(role).font(.system(size: 14 * s)).fixedSize().offset(x: 19 * s) }
            Text(game.seatName(p)).font(.system(size: 11 * s, weight: .bold)).foregroundStyle(theme.ui.text).lineLimit(1).minimumScaleFactor(0.7)
            fan(v.counts[p], s)
            HStack(spacing: 4) {
                Text(v.out[p] ? "✓ " + k("outOf") : "\(v.counts[p])")
                if v.fools.indices.contains(p), v.fools[p] > 0 { Text("🃏\(v.fools[p])") }
            }
            .font(.system(size: 11 * s)).foregroundStyle(theme.ui.muted).lineLimit(1)
        }
        .padding(.vertical, 4 * s)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(0xFFD76A).opacity(turn ? 0.2 : 0)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(0xFFD76A).opacity(turn ? 0.7 : 0), lineWidth: 2)))
        .opacity(v.out[p] ? 0.45 : 1)
        .overlay { if let b = game.bubbles[p] { speech(b, s) } }
    }
    private func speech(_ t: String, _ s: CGFloat) -> some View {
        Text(t).font(.system(size: 13 * s, weight: .bold)).foregroundStyle(Color(0x222222)).lineLimit(1).fixedSize().padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(.white)).shadow(radius: 3)
    }
    private func fan(_ n: Int, _ s: CGFloat) -> some View {
        let b = Theme.back(theme.back), c = min(n, 6)
        return ZStack {
            ForEach(0..<c, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3).fill(b.base).overlay(RoundedRectangle(cornerRadius: 3).stroke(b.line, lineWidth: 1)).frame(width: 17 * s, height: 24 * s)
                    .rotationEffect(.degrees((Double(i) - Double(c - 1) / 2) * 7), anchor: .bottom).offset(x: (CGFloat(i) - CGFloat(c - 1) / 2) * 5 * s)
            }
        }
        .frame(height: 26 * s)
    }
    private func trumpSign(_ v: Seen, _ cw: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(suitSigns[v.trump]).font(.system(size: cw * 0.55)).foregroundStyle(v.trump >= 2 ? Color(0xFF8A8A) : .white)
            Text(k("trump")).font(.system(size: cw * 0.18)).foregroundStyle(theme.ui.muted)
        }
    }
    @ViewBuilder private func deckPile(_ v: Seen, _ cw: CGFloat) -> some View {
        if v.deck > 0 {
            ZStack {
                CardFace(card: v.trumpCard, w: cw).offset(y: v.deck > 1 ? -cw * 0.42 : 0)   // its corner looks out from behind the deck
                if v.deck > 1 { CardBack(w: cw) }
                Text("\(v.deck)").font(.system(size: cw * 0.24, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 7).background(Capsule().fill(.black.opacity(0.6))).offset(y: cw * 0.92)
            }
        } else { trumpSign(v, cw) }
    }
    @ViewBuilder private func discardPile(_ v: Seen, _ cw: CGFloat) -> some View {
        if v.discard > 0 {
            ZStack {
                CardBack(w: cw).rotationEffect(.degrees(-12))
                if v.discard > 8 { CardBack(w: cw).rotationEffect(.degrees(6)) }
                Text("\(v.discard)").font(.system(size: cw * 0.24, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 7).background(Capsule().fill(.black.opacity(0.6))).offset(y: cw * 0.92)
            }
        }
    }
    private func pill(_ t: String, _ s: CGFloat, _ primary: Bool = true, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(t).font(.system(size: 15 * s, weight: .heavy)).foregroundStyle(Color(0x22170A)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 18 * s).frame(minHeight: 38 * s)
                .background(Capsule().fill(primary ? theme.ui.accent : Color(0xF3EEE2)))
        }
    }
    private func actions(_ v: Seen, _ s: CGFloat) -> some View {
        HStack(spacing: 8) {
            if v.canTake { pill(k("take"), s) { game.take() } }
            if game.canTransferSelected { pill("↪︎ " + k("transfer"), s, false) { game.transfer() } }
            if v.canPass { pill(k(v.taking ? "pass" : "beaten"), s) { game.pass() } }
            if game.role == .local && v.myTurn { pill("💡", s, false) { game.askHint() }.overlay { if game.thinking { ProgressView().tint(.black) } }.accessibilityLabel(k("hint")) }
        }
    }
    private func myLine(_ v: Seen, _ s: CGFloat) -> some View {
        let role = v.out[v.me] ? "✓ " + k("outOf") : v.me == v.defender ? "🛡️ " + k("yourDef") : v.me == v.attacker ? "⚔️ " + k("yourAtt") : ""
        let fools = v.fools.indices.contains(v.me) && v.fools[v.me] > 0 ? "  🃏\(v.fools[v.me])" : ""
        return Text(GameScreen.faces[0] + " " + k("you") + (role.isEmpty || v.over ? "" : " · " + role) + fools)
            .font(.system(size: 12 * s, weight: v.myTurn ? .bold : .regular)).foregroundStyle(v.myTurn ? Color(0xFFD76A) : theme.ui.muted)
            .overlay { if let b = game.bubbles[v.me] { speech(b, s) } }
    }
}

struct DialogView: View {
    let d: Dialog
    let close: () -> Void
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 13) {
                if let x = d.icon { Text(x).font(.system(size: 46)) }
                if let x = d.title { Text(x).font(.title2.bold()).foregroundStyle(ui.accent) }
                if let x = d.body { Text(x) }
                if let x = d.sub { Text(x).font(.subheadline).foregroundStyle(ui.muted) }
                if let s = d.share {
                    ShareLink(item: s) { Label(k("share"), systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13).background(RoundedRectangle(cornerRadius: 14).fill(ui.bg2)) }
                }
                ForEach(d.buttons) { b in
                    Button { close(); b.run() } label: {
                        Text(b.label).font(.headline).foregroundStyle(b.primary ? ui.onAccent : ui.text).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 14).fill(b.primary ? ui.accent : ui.bg2))
                    }
                }
            }
            .foregroundStyle(ui.text)
            .multilineTextAlignment(.center)
            .padding(22)
            .background(RoundedRectangle(cornerRadius: 22).fill(ui.panel).overlay(RoundedRectangle(cornerRadius: 22).stroke(ui.accent.opacity(0.5), lineWidth: 1)))
            .frame(maxWidth: 380)
            .padding(24)
        }
    }
}

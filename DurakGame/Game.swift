import SwiftUI
import MultipeerConnectivity

/// Settings of the next game and the results, kept on the phone.
enum Store {
    private static let d = UserDefaults.standard
    private static func get<T: Decodable>(_ key: String) -> T? { d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func set<T: Encodable>(_ key: String, _ v: T) { if let x = try? JSONEncoder().encode(v) { d.set(x, forKey: key) } }

    struct Options: Codable { var variant = Variant.podkidnoy; var players = 3; var level = 1; var throwAll = true }
    static var options: Options { get { get("options.v2") ?? Options() } set { set("options.v2", newValue) } }

    /// The results of version 1.0 are kept and continued.
    struct Stats: Codable {
        struct Row: Codable { var played = 0, won = 0, lost = 0, draws = 0 }
        var total = Row()
        var byVariant: [String: Row] = [:]
        var byPlayers: [Int: Row] = [:]
        var byLevel: [Int: Row]? = nil
    }
    static var stats: Stats { get { get("durak.stats.v1") ?? Stats() } set { set("durak.stats.v1", newValue) } }
    static func record(_ v: Variant, _ players: Int, _ level: Int?, _ r: Int) {
        guard !Shots.active else { return }
        var s = stats
        func bump(_ x: Stats.Row?) -> Stats.Row { var x = x ?? .init(); x.played += 1; if r > 0 { x.won += 1 } else if r < 0 { x.lost += 1 } else { x.draws += 1 }; return x }
        s.total = bump(s.total)
        s.byVariant[v.rawValue] = bump(s.byVariant[v.rawValue])
        s.byPlayers[players] = bump(s.byPlayers[players])
        if let l = level { var b = s.byLevel ?? [:]; b[l] = bump(b[l]); s.byLevel = b }
        stats = s
    }
}

struct Dialog: Identifiable {
    struct Item: Identifiable { let id = UUID(); let label: String; var primary = false; var run: () -> Void = {} }
    let id = UUID()
    var icon: String? = nil
    var title: String? = nil
    var body: String? = nil
    var sub: String? = nil
    var share: String? = nil
    var buttons: [Item]
}

/// Where the cards of the table fly at the end of a bout.
enum Sweep: Equatable { case discard, seat(Int) }

/// One table: the player and bots, or phones nearby (this phone keeps the cards or is a guest).
final class Game: ObservableObject {
    enum Role { case local, host, guest }
    let role: Role
    let options: Store.Options
    private let net: Net?
    private var deal: Deal?
    private var peers: [MCPeerID?] = []      // seat -> the guest who sits there
    private var names: [String]
    private var fools: [Int]
    private var number = 0, seq = 0, gen = 0, turnId = 0
    private var recorded = -1
    private var started = false

    @Published private(set) var view: Seen?
    @Published private(set) var sweep: Sweep? = nil
    @Published private(set) var sel: Int? = nil
    @Published private(set) var hint: Int? = nil
    @Published private(set) var bubbles: [Int: String] = [:]
    @Published private(set) var thinking = false
    @Published var dialog: Dialog? = nil
    @Published var toast: String? = nil
    @Published var leave = false
    private var later: (() -> Void)? = nil

    init(_ o: Store.Options) { role = .local; options = o; net = nil; names = Array(repeating: "", count: o.players); fools = Array(repeating: 0, count: o.players) }
    init(host n: Net, _ o: Store.Options) {
        role = .host; net = n
        let l = n.tableNames; var o = o; o.players = max(o.players, l.count); options = o
        names = (0..<o.players).map { $0 < l.count ? l[$0] : "" }
        peers = (0..<o.players).map { $0 > 0 && $0 < l.count ? n.guests[$0 - 1] : nil }
        fools = Array(repeating: 0, count: o.players)
    }
    init(guest n: Net) { role = .guest; net = n; options = Store.Options(); names = []; fools = [] }

    func begin() {
        guard !started else { return }
        started = true
        net?.onMessage = { [weak self] p, m in self?.receive(p, m) }
        net?.onLost = { [weak self] p in self?.lost(p) }
        if role == .host { net?.close() }
        if role != .guest && deal == nil { newDeal() }
    }
    func stop() { gen += 1; thinking = false; if role != .local { net?.leave() } }

    private func after(_ sec: Double, _ run: @escaping (Game) -> Void) {
        let g = gen
        DispatchQueue.main.asyncAfter(deadline: .now() + sec) { [weak self] in guard let self = self, self.gen == g else { return }; run(self) }
    }
    func say(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in if self?.toast == text { self?.toast = nil } }
    }
    private func bubble(_ p: Int, _ text: String) {
        bubbles[p] = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in if self?.bubbles[p] == text { self?.bubbles[p] = nil } }
    }
    func seatName(_ p: Int) -> String {
        guard let v = view else { return "" }
        if p == v.me { return k("you") }
        let n = v.names.indices.contains(p) ? v.names[p] : ""
        return n.isEmpty ? k("bot") + " \(p)" : n
    }

    // MARK: The table

    func newDeal() {
        gen += 1; thinking = false; sel = nil; hint = nil; bubbles = [:]; dialog = nil; sweep = nil; later = nil
        number += 1
        deal = Deal(n: options.players, variant: options.variant, throwAll: options.throwAll)
        publish()
        if let l = deal?.firstLow { say(k("firstMove", ["p": seatName(l.p), "c": cardName(l.c)])) }
        turnId += 1
        let id = turnId
        after(0.9) { if $0.turnId == id { $0.run() } }
    }

    private func isBot(_ p: Int) -> Bool { p != 0 && (peers.indices.contains(p) ? peers[p] == nil : true) }

    /// Shows the table on this phone and sends every guest what that seat may see.
    private func publish() {
        guard let d = deal else { return }
        seq += 1
        if d.over && recorded != number && d.loser >= 0 { fools[d.loser] += 1 }
        for (p, x) in peers.enumerated() { if let x = x { net?.send(NetMsg(kind: .seen, seen: Seen(d, me: p, names: names, game: number, seq: seq, fools: fools)), to: x) } }
        show(Seen(d, me: 0, names: names, game: number, seq: seq, fools: fools))
    }

    private func show(_ v: Seen) {
        later?()   // the previous end of a bout is still on its way
        if let e = v.event, let old = view, old.game == v.game, old.seq != v.seq, !old.table.isEmpty, e.kind == .took || e.kind == .beaten {
            bubble(e.p, k(e.kind.rawValue)); Sfx.shared.play(e.kind == .took && e.p == v.me ? "err" : "tick")
            withAnimation(.easeIn(duration: 0.3)) { sweep = e.kind == .beaten ? .discard : .seat(e.p) }
            var done = false
            let end = { [weak self] in guard let self = self, !done else { return }; done = true; self.later = nil; self.sweep = nil; self.set(v) }
            later = end
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { end() }
            return
        }
        if let e = v.event, e.kind != .took, e.kind != .beaten {
            switch e.kind {
            case .take: bubble(e.p, k("take")); Sfx.shared.play("tick")
            case .pass: bubble(e.p, k(v.taking ? "pass" : "beaten"))
            case .transfer: bubble(e.p, k("transfers")); Sfx.shared.play("move")
            default: Sfx.shared.play("move")
            }
        }
        set(v)
    }

    private func set(_ v: Seen) {
        withAnimation(.easeOut(duration: 0.28)) { view = v }
        if let s = sel, !v.hand.contains(where: { $0.id == s }) { sel = nil }
        if let h = hint, !v.hand.contains(where: { $0.id == h }) { hint = nil }
        if v.over && recorded != v.game { recorded = v.game; finish(v) }
    }

    /// The next step of the bots or the end of a bout; a newer call replaces the one still waiting.
    private func run() {
        turnId += 1
        let id = turnId
        guard let d = deal, !d.over, let w = d.pending else { return }
        let fast = Theme.shared.fast
        if w.kind == .resolve {
            after(fast ? 0.45 : 0.8) { g in guard g.turnId == id else { return }; d.resolve(); g.publish(); g.after(0.65) { if $0.turnId == id { $0.run() } } }
            return
        }
        guard isBot(w.p) else { return }
        let copy = Deal(d), g = gen, lv = options.level, t0 = Date(), pause = fast ? 0.3 : 0.65
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let a = copy.botAct(lv, seconds: fast ? 0.3 : 0.6)
            DispatchQueue.main.async {
                guard let self = self, self.gen == g, self.turnId == id else { return }
                self.after(max(0, pause + t0.timeIntervalSinceNow)) { g in
                    guard g.turnId == id else { return }
                    if let a = a, d.legal(w.p, a) { d.make(w.p, a); g.publish() }
                    g.run()
                }
            }
        }
    }

    private func act(_ a: Act) {
        guard !thinking, sweep == nil else { return }
        sel = nil; hint = nil
        if role == .guest {
            switch a {
            case .card(let c): net?.send(NetMsg(kind: .card, card: c.id))
            case .beat(let c, let i): net?.send(NetMsg(kind: .beat, card: c.id, pair: i))
            case .transfer(let c): net?.send(NetMsg(kind: .transfer, card: c.id))
            case .take: net?.send(NetMsg(kind: .take))
            case .pass: net?.send(NetMsg(kind: .pass))
            }
            return
        }
        guard let d = deal, d.legal(0, a) else { return }
        d.make(0, a); publish(); run()
    }

    // MARK: The player

    func tap(_ c: Card) {
        guard let v = view, !thinking, sweep == nil, !v.over else { return }
        guard v.playable(c.id) else { if v.myTurn { say(k("notThis")); Sfx.shared.play("err") }; return }
        if v.lead || v.toss.contains(c.id) { act(.card(c)); return }
        let t = v.beat[c.id] ?? [], tr = v.transfer.contains(c.id)
        if t.count == 1 && !tr { act(.beat(c, t[0])) }
        else if t.isEmpty && tr { act(.transfer(c)) }
        else { withAnimation(.easeOut(duration: 0.15)) { sel = sel == c.id ? nil : c.id }; Sfx.shared.play("tick") }
    }
    func tapPair(_ i: Int) { if let v = view, let s = sel, v.beat[s]?.contains(i) == true { act(.beat(Card(id: s), i)) } }
    func take() { act(.take) }
    func pass() { act(.pass) }
    var canTransferSelected: Bool { sel.map { view?.transfer.contains($0) == true } ?? false }
    func transfer() { if let s = sel { act(.transfer(Card(id: s))) } }

    var canHint: Bool { role == .local && view?.myTurn == true && !thinking && sweep == nil }
    func askHint() {
        guard canHint else { return }
        Task { @MainActor in Ads.rewardedHint { [weak self] in self?.showHint() } }
    }
    private func showHint() {
        guard canHint, let d = deal else { return }
        thinking = true
        let copy = Deal(d), g = gen
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let a = copy.botAct(3, seconds: 0.7)
            DispatchQueue.main.async {
                guard let self = self, self.gen == g else { return }
                self.thinking = false
                switch a {
                case .take?: self.say("💡 " + k("take"))
                case .pass?: self.say("💡 " + k(d.taking ? "pass" : "beaten"))
                case .card(let c)?, .beat(let c, _)?, .transfer(let c)?: withAnimation { self.hint = c.id }
                case nil: break
                }
            }
        }
    }

    // MARK: The end

    private func finish(_ v: Seen) {
        let r = v.loser < 0 ? 0 : v.loser == v.me ? -1 : 1
        Store.record(v.variant, v.n, role == .local ? options.level : nil, r)
        Sfx.shared.play(r < 0 ? "lose" : "win")
        after(0.9) { g in g.showEnd(v, r) }
    }
    private func showEnd(_ v: Seen, _ r: Int) {
        guard view?.game == v.game else { return }
        var items: [Dialog.Item] = []
        let ad: (@escaping () -> Void) -> Void = { [weak self] f in if self?.role == .local { Task { @MainActor in Ads.afterGame(then: f) } } else { f() } }
        if role != .guest { items.append(.init(label: k("rematch"), primary: true) { [weak self] in ad { self?.newDeal() } }) }
        items.append(.init(label: k("menu"), primary: role == .guest) { [weak self] in ad { self?.leave = true } })
        let row = Store.stats.total
        dialog = Dialog(icon: r == 0 ? "🤝" : r < 0 ? "🃏" : "🎉", title: k(r == 0 ? "drawD" : r < 0 ? "durakYou" : "winOut"),
                        body: r > 0 ? k("durakOf", ["p": seatName(v.loser)]) : nil, sub: role == .guest ? k("netWaitHost") : nil,
                        share: r > 0 ? k("title") + " — " + k("winOut") + "\n" + k("notDurak") + ": \(row.won)/\(row.played)\n" + UpdateCheck.page.absoluteString : nil, buttons: items)
    }

    var playing: Bool { view.map { !$0.over } ?? false }
    /// Leaving an unfinished game counts as a loss.
    func askLeave() {
        guard let v = view, !v.over else { leave = true; return }
        dialog = Dialog(body: k("homeQ"), buttons: [.init(label: k("yes"), primary: true) { [weak self] in self?.giveUp(v); self?.leave = true }, .init(label: k("cancel"))])
    }
    func restart() { if let v = view, !v.over { giveUp(v) }; newDeal() }
    private func giveUp(_ v: Seen) {
        guard recorded != v.game else { return }
        recorded = v.game; Store.record(v.variant, v.n, role == .local ? options.level : nil, -1)
    }

    // MARK: Nearby play

    private func receive(_ p: MCPeerID, _ m: NetMsg) {
        if role == .guest {
            guard m.kind == .seen, let v = m.seen else { return }
            if v.game != view?.game { dialog = nil; sel = nil; bubbles = [:] }
            show(v); return
        }
        guard let d = deal, let seat = peers.firstIndex(of: p) else { return }
        let a: Act
        switch (m.kind, m.card.map { Card(id: $0) }) {
        case (.card, let c?): a = .card(c)
        case (.beat, let c?): a = .beat(c, m.pair ?? -1)
        case (.transfer, let c?): a = .transfer(c)
        case (.take, _): a = .take
        case (.pass, _): a = .pass
        default: return
        }
        if d.legal(seat, a) { d.make(seat, a); publish(); run() } else { publish() }
    }
    private func lost(_ p: MCPeerID) {
        if role == .guest {
            gen += 1; Sfx.shared.play("err")
            dialog = Dialog(icon: "👋", body: k("netHostLeft"), buttons: [.init(label: k("menu"), primary: true) { [weak self] in self?.leave = true }])
            return
        }
        guard let seat = peers.firstIndex(of: p) else { return }
        say(k("netBotSeat", ["p": names[seat]]))
        peers[seat] = nil; names[seat] = ""
        publish()
        if let w = deal?.pending, w.p == seat { run() }
    }

    // MARK: Texts

    var status: String {
        guard let v = view, !v.over else { return "" }
        if v.lead { return k("yourLead") }
        if v.canTake { return k("defendHint") + (v.transfer.isEmpty ? "" : k("canTransfer")) }
        if v.canPass { return (v.taking ? k("takesP", ["p": seatName(v.defender)]) + " · " : "") + k("throwQ", ["b": k(v.taking ? "pass" : "beaten")]) }
        if v.turn < 0 { return v.taking ? k("takesP", ["p": seatName(v.defender)]) : k("beaten") }
        return k("waitP", ["p": seatName(v.turn)])
    }

    #if DEBUG
    /// A game in progress for the pictures: the player defends or attacks with several cards on the table.
    func demo() {
        started = true; number = 1
        for _ in 0..<3000 {
            let d = Deal(n: options.players, variant: options.variant, throwAll: true)
            for _ in 0..<60 {
                guard let w = d.pending, d.bout < 6 else { break }
                let can = d.hands[0].filter { c in d.table.indices.contains { d.legal(0, .beat(c, $0)) } }.count
                if w.p == 0 && w.kind == .defend && d.table.count >= (options.players == 3 || options.players == 4 ? 3 : 2) && d.bout > 0 && d.table.contains(where: { $0.d != nil }) && (6...8).contains(d.hands[0].count) && can >= 2 && !d.out.contains(true) && d.deck.count > (options.players > 4 ? -1 : 2) {
                    deal = d; publish(); return
                }
                if w.kind == .resolve { d.resolve() } else if let a = d.botAct(1) { d.make(w.p, a) }
            }
        }
        deal = Deal(n: options.players, variant: options.variant, throwAll: true); publish()
    }
    #endif
}

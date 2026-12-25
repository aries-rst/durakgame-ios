import Foundation

/// Durak rules, the same as in the Android game: 36 cards, ranks 6...14, suits 0♠ 1♣ 2♥ 3♦, seats 0..<n clockwise.
struct Card: Hashable, Codable {
    let r: Int, s: Int
    var id: Int { s * 100 + r }
    init(_ r: Int, _ s: Int) { self.r = r; self.s = s }
    init(id: Int) { r = id % 100; s = id / 100 }
}

struct Pair: Codable, Equatable { let a: Card; var d: Card? = nil }

enum Variant: String, Codable, CaseIterable { case podkidnoy, perevodnoy }

/// What a seat has to do now.
struct Pending: Equatable {
    enum Kind: String, Codable { case lead, defend, toss, resolve }
    let kind: Kind, p: Int
}

/// The last thing that happened, for speech bubbles, sounds and flying cards.
struct Event: Codable, Equatable {
    enum Kind: String, Codable { case lead, toss, defend, take, pass, transfer, took, beaten }
    let kind: Kind, p: Int
}

enum Act: Equatable {
    case card(Card), beat(Card, Int), transfer(Card), take, pass
}

final class Deal {
    let n: Int, variant: Variant, throwAll: Bool
    var deck: [Card] = []
    var trumpCard = Card(6, 0)
    var trump: Int { trumpCard.s }
    var hands: [[Card]]
    var out: [Bool]
    var table: [Pair] = []
    var taking = false
    var passed: Set<Int> = []
    var firstBout = true
    var defStart = 0
    var discard = 0
    var attacker = 0
    var defender = 1
    var over = false
    var loser = -1
    var bout = 0
    var last: Event? = nil
    var firstLow: (p: Int, c: Card)? = nil
    /// Discarded cards and cards in hands that everybody has seen (taken from the table): what an attentive player remembers.
    var gone: Set<Int> = []
    var shown: Set<Int> = []

    init(n: Int, variant: Variant, throwAll: Bool, rnd: (Int) -> Int = { Int.random(in: 0..<$0) }) {
        self.n = n; self.variant = variant; self.throwAll = throwAll
        hands = Array(repeating: [], count: n); out = Array(repeating: false, count: n)
        for s in 0..<4 { for r in 6...14 { deck.append(Card(r, s)) } }
        for i in stride(from: deck.count - 1, to: 0, by: -1) { deck.swapAt(i, rnd(i + 1)) }
        trumpCard = deck[deck.count - 1]
        for _ in 0..<6 { for p in 0..<n where !deck.isEmpty { hands[p].append(deck.removeFirst()) } }
        var best = -1, br = 99
        for p in 0..<n { for c in hands[p] where c.s == trump && c.r < br { br = c.r; best = p } }
        attacker = best >= 0 ? best : rnd(n)
        defender = next(attacker)
        defStart = hands[defender].count
        if best >= 0 { firstLow = (best, Card(br, trump)) }
    }

    /// A copy for the bot, which thinks in the background.
    init(_ o: Deal) {
        n = o.n; variant = o.variant; throwAll = o.throwAll; deck = o.deck; trumpCard = o.trumpCard; hands = o.hands; out = o.out
        table = o.table; taking = o.taking; passed = o.passed; firstBout = o.firstBout; defStart = o.defStart; discard = o.discard
        attacker = o.attacker; defender = o.defender; over = o.over; loser = o.loser; bout = o.bout; last = o.last; firstLow = o.firstLow
        gone = o.gone; shown = o.shown
    }

    static func beats(_ a: Card, _ d: Card, _ trump: Int) -> Bool { (d.s == a.s && d.r > a.r) || (d.s == trump && a.s != trump) }
    func value(_ c: Card) -> Int { c.r + (c.s == trump ? 20 : 0) }
    func next(_ i: Int) -> Int { for k in 1...n { let j = (i + k) % n; if !out[j] { return j } }; return i }
    var undefended: Int { table.filter { $0.d == nil }.count }
    var limit: Int { min(firstBout ? 5 : 6, defStart) }

    /// Players allowed to throw in, the main attacker first, then clockwise.
    var throwers: [Int] {
        (0..<n).map { (attacker + $0) % n }.filter { j in j != defender && !out[j] && (throwAll || j == attacker || j == next(defender)) }
    }

    func canThrow(_ p: Int, _ c: Card) -> Bool {
        guard !over, p != defender, !out[p], !table.isEmpty, throwers.contains(p) else { return false }
        guard table.contains(where: { $0.a.r == c.r || $0.d?.r == c.r }) else { return false }
        return table.count < limit && undefended < hands[defender].count
    }

    func canTransfer(_ c: Card) -> Bool {
        guard variant == .perevodnoy, !over, !taking, !table.isEmpty, table.allSatisfy({ $0.d == nil && $0.a.r == c.r }) else { return false }
        let nd = next(defender)
        return nd != defender && hands[nd].count >= table.count + 1
    }

    var pending: Pending? {
        if over { return nil }
        if table.isEmpty { return Pending(kind: .lead, p: attacker) }
        if !taking && undefended > 0 { return Pending(kind: .defend, p: defender) }
        for j in throwers where !passed.contains(j) && hands[j].contains(where: { canThrow(j, $0) }) { return Pending(kind: .toss, p: j) }
        return Pending(kind: .resolve, p: -1)
    }

    private func remove(_ p: Int, _ c: Card) { shown.remove(c.id); if let i = hands[p].firstIndex(of: c) { hands[p].remove(at: i) } }

    /// Whether a seat may do this right now.
    func legal(_ p: Int, _ a: Act) -> Bool {
        guard let w = pending, w.p == p else { return false }
        switch a {
        case .card(let c): return hands[p].contains(c) && (w.kind == .lead || (w.kind == .toss && canThrow(p, c)))
        case .beat(let c, let i): return w.kind == .defend && hands[p].contains(c) && table.indices.contains(i) && table[i].d == nil && Deal.beats(table[i].a, c, trump)
        case .transfer(let c): return w.kind == .defend && hands[p].contains(c) && canTransfer(c)
        case .take: return w.kind == .defend
        case .pass: return w.kind == .toss
        }
    }

    func make(_ p: Int, _ a: Act) {
        switch a {
        case .card(let c): last = Event(kind: table.isEmpty ? .lead : .toss, p: p); remove(p, c); table.append(Pair(a: c)); passed = []
        case .beat(let c, let i): remove(p, c); table[i].d = c; passed = []; last = Event(kind: .defend, p: p)
        case .transfer(let c):
            remove(p, c); table.append(Pair(a: c)); attacker = p; defender = next(p); defStart = hands[defender].count
            passed = []; last = Event(kind: .transfer, p: p)
        case .take: taking = true; passed = []; last = Event(kind: .take, p: p)
        case .pass: passed.insert(p); last = Event(kind: .pass, p: p)
        }
    }

    /// Ends the bout: the cards go to the defender or to the discard pile, hands are refilled, roles move on.
    func resolve() {
        let took = taking, def = defender
        let cards = table.flatMap { [$0.a] + ($0.d.map { [$0] } ?? []) }
        if took { hands[def] += cards; shown.formUnion(cards.map { $0.id }) } else { discard += cards.count; gone.formUnion(cards.map { $0.id }) }
        table = []; taking = false; passed = []
        let order = (0..<n).map { (attacker + $0) % n }.filter { $0 != def && !out[$0] } + [def]
        for j in order { while hands[j].count < 6 && !deck.isEmpty { let c = deck.removeFirst(); hands[j].append(c); if deck.isEmpty { shown.insert(c.id) } } }
        if deck.isEmpty { for j in 0..<n where !out[j] && hands[j].isEmpty { out[j] = true } }
        firstBout = false; bout += 1
        last = Event(kind: took ? .took : .beaten, p: def)
        let left = (0..<n).filter { !out[$0] }
        if bout >= 200 { over = true; loser = -1; return }
        if left.count <= 1 { over = true; loser = left.first ?? -1; return }
        var na = took || out[def] ? next(def) : def
        if out[na] { na = next(na) }
        attacker = na; defender = next(na); defStart = hands[defender].count
    }

    // MARK: Bots: 0 easy, 1 medium, 2 hard, 3 master

    func botAct(_ level: Int, seconds: Double = 0.6) -> Act? {
        guard let w = pending, w.kind != .resolve else { return nil }
        if level >= 3 { var m = Master(); return m.choose(self, w.p, seconds) }
        switch w.kind {
        case .lead: return .card(botLead(w.p, level))
        case .defend: return botDefend(level)
        default: return botThrow(w.p, level).map { .card($0) } ?? .pass
        }
    }

    private func sorted(_ h: [Card]) -> [Card] { h.sorted { value($0) < value($1) } }

    private func botLead(_ p: Int, _ level: Int) -> Card {
        let h = hands[p]
        if level == 0 && Double.random(in: 0..<1) < 0.4 { return h.randomElement()! }
        let l = sorted(h)
        if level == 2 && !deck.isEmpty, let c = l.first(where: { c in c.s != trump && c.r <= 11 && h.filter { $0.s != trump && $0.r == c.r }.count >= 2 }) { return c }
        return l[0]
    }

    private func botThrow(_ p: Int, _ level: Int) -> Card? {
        guard let c = sorted(hands[p].filter { canThrow(p, $0) }).first else { return nil }
        if level == 0 { return Bool.random() ? c : nil }
        if deck.isEmpty { return c }
        if taking { return c.s != trump && c.r <= (level == 2 ? 11 : 10) ? c : nil }
        if c.s == trump || c.r >= 13 || (c.r >= 11 && deck.count > 10) { return nil }
        return c
    }

    private func botDefend(_ level: Int) -> Act {
        let h = hands[defender]
        var hand = h, moves: [(Card, Int)] = [], cost = 0, trumps = 0, ok = true
        for (i, t) in table.enumerated().filter({ $0.element.d == nil }).sorted(by: { value($0.element.a) > value($1.element.a) }) {
            guard let c = sorted(hand.filter { Deal.beats(t.a, $0, trump) }).first else { ok = false; break }
            hand.removeAll { $0 == c }
            moves.append((c, i)); cost += value(c); if c.s == trump { trumps += 1 }
        }
        let tr = sorted(h.filter { canTransfer($0) })
        if let c = tr.first, level > 0 {
            let cheap = c.s != trump || (level == 2 && deck.isEmpty)
            if cheap && (!ok || trumps > 0 || cost > value(c) + 8 || Bool.random()) { return .transfer(c) }
        }
        guard ok else { return tr.first.map { .transfer($0) } ?? .take }
        if level >= 1 && deck.count > 6 {
            let big = moves.contains { $0.0.s == trump && $0.0.r >= (level == 2 ? 12 : 13) }
            let low = table.allSatisfy { $0.a.r <= 9 && $0.a.s != trump }
            if (big || trumps >= 2) && low && h.count <= 6 { return .take }
        }
        return .beat(moves[0].0, moves[0].1)
    }
}

/// What one seat sees: its own hand, the numbers of cards of the others, the table and the moves it may make.
struct Seen: Codable {
    var n: Int, me: Int
    var names: [String]           // "" is a bot
    var counts: [Int], out: [Bool]
    var hand: [Card], table: [Pair]
    var deck: Int, trumpCard: Card, discard: Int
    var attacker: Int, defender: Int, taking: Bool
    var turn: Int                 // whose move it is, -1 when nobody's
    var over: Bool, loser: Int, variant: Variant, game: Int
    var lead: Bool, toss: Set<Int>, beat: [Int: [Int]], transfer: Set<Int>
    var canTake: Bool, canPass: Bool
    var event: Event?, seq: Int
    var fools: [Int]              // how many times each seat has been the fool at this table

    var trump: Int { trumpCard.s }
    var myTurn: Bool { lead || canTake || canPass }
    func playable(_ id: Int) -> Bool { lead || toss.contains(id) || beat[id] != nil || transfer.contains(id) }

    init(_ d: Deal, me: Int, names: [String], game: Int, seq: Int, fools: [Int]) {
        let w = d.pending, mine = w?.p == me, h = d.hands[me]
        n = d.n; self.me = me; self.names = names; counts = d.hands.map { $0.count }; out = d.out; hand = h; table = d.table
        deck = d.deck.count; trumpCard = d.trumpCard; discard = d.discard; attacker = d.attacker; defender = d.defender; taking = d.taking
        turn = w?.p ?? -1; over = d.over; loser = d.loser; variant = d.variant; self.game = game
        lead = mine && w?.kind == .lead
        canPass = mine && w?.kind == .toss
        canTake = mine && w?.kind == .defend
        toss = canPass ? Set(h.filter { d.canThrow(me, $0) }.map { $0.id }) : []
        beat = [:]; transfer = []
        if canTake {
            for c in h {
                let t = d.table.indices.filter { d.table[$0].d == nil && Deal.beats(d.table[$0].a, c, d.trump) }
                if !t.isEmpty { beat[c.id] = t }
                if d.canTransfer(c) { transfer.insert(c.id) }
            }
        }
        event = d.last; self.seq = seq; self.fools = fools
    }
}

import Foundation

/// The «Master» bot. It remembers every card that everybody has seen (never the hidden ones), imagines many possible deals of the
/// unseen cards and plays each candidate move to the end of the game in all of them. The same algorithm as in the Android game.
/// Inside: card = (rank - 6) * 4 + suit with the trump suit moved to 3; a hand is a bit mask, so the lowest bit is the cheapest card.
struct Master {
    private static let ALL: UInt64 = (1 << 36) - 1, SUIT: UInt64 = 0x111111111, TR: UInt64 = 0x888888888, NT: UInt64 = 0x777777777

    private struct Rnd { var x: UInt64; mutating func next(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int((x >> 20) % UInt64(n)) } }
    private var rnd = Rnd(x: UInt64.random(in: 1...UInt64.max))
    private var n = 2, transferOk = false, throwAll = true, trump = 0
    private var hands = [UInt64](repeating: 0, count: 6)
    private var deck = [Int](repeating: 0, count: 36), dp = 0, dn = 0
    private var ta = [Int](repeating: 0, count: 8), td = [Int](repeating: 0, count: 8), tn = 0
    private var ranks: UInt64 = 0, open = 0
    private var taking = false, passed = 0, out = 0
    private var first = false, defStart = 0, att = 0, def = 0, bout = 0
    private var loser = -2                       // -2: the game goes on, -1: nobody
    private var pc = [Int](repeating: 0, count: 8), pi = [Int](repeating: 0, count: 8)

    private func code(_ c: Card) -> Int { (c.r - 6) * 4 + (c.s == trump ? 3 : c.s == 3 ? trump : c.s) }
    private func card(_ i: Int) -> Card { let s = i & 3; return Card(i / 4 + 6, s == 3 ? trump : s == trump ? 3 : s) }
    @inline(__always) private func low(_ m: UInt64) -> Int { let a = m & Master.NT; return (a != 0 ? a : m).trailingZeroBitCount }
    @inline(__always) private func value(_ c: Int) -> Int { c / 4 + (c & 3 == 3 ? 20 : 0) }
    @inline(__always) private func beat(_ c: Int) -> UInt64 { ((Master.SUIT << UInt64(c & 3)) & (~UInt64(0) << UInt64(c + 1)) & Master.ALL) | (c & 3 != 3 ? Master.TR : 0) }
    @inline(__always) private func bit(_ c: Int) -> UInt64 { UInt64(1) << UInt64(c) }
    @inline(__always) private func rank(_ c: Int) -> UInt64 { UInt64(15) << UInt64(c & ~3) }
    @inline(__always) private func next(_ i: Int) -> Int { var j = i; for _ in 0..<n { j = j + 1 == n ? 0 : j + 1; if (out >> j) & 1 == 0 { return j } }; return i }
    private func thrower(_ p: Int) -> Bool { p != def && (out >> p) & 1 == 0 && (throwAll || p == att || p == next(def)) }
    private var room: Bool { tn < min(first ? 5 : 6, defStart) && open < hands[def].nonzeroBitCount }

    private mutating func put(_ p: Int, _ c: Int) { hands[p] &= ~bit(c); ta[tn] = c; td[tn] = -1; tn += 1; open += 1; ranks |= rank(c); passed = 0 }
    private mutating func cover(_ c: Int, _ i: Int) { hands[def] &= ~bit(c); td[i] = c; open -= 1; ranks |= rank(c); passed = 0 }
    private mutating func shift(_ c: Int) { let p = def; put(p, c); att = p; def = next(p); defStart = hands[def].nonzeroBitCount }
    private func shifts() -> UInt64 {
        if !transferOk || taking || tn == 0 || open != tn { return 0 }
        let r = ta[0] & ~3
        for i in 1..<max(1, tn) where ta[i] & ~3 != r { return 0 }
        let nd = next(def)
        return nd == def || hands[nd].nonzeroBitCount < tn + 1 ? 0 : hands[def] & (15 << UInt64(r))
    }

    private mutating func resolve() {
        if taking { for i in 0..<tn { hands[def] |= bit(ta[i]); if td[i] >= 0 { hands[def] |= bit(td[i]) } } }
        let took = taking
        tn = 0; open = 0; ranks = 0; taking = false; passed = 0
        for k in 0...n {
            let j = k == n ? def : (att + k) % n
            if k < n && (j == def || (out >> j) & 1 == 1) { continue }
            var c = hands[j].nonzeroBitCount
            while c < 6 && dp < dn { hands[j] |= bit(deck[dp]); dp += 1; c += 1 }
        }
        if dp >= dn { for j in 0..<n where hands[j] == 0 { out |= 1 << j } }
        first = false; bout += 1
        let left = n - out.nonzeroBitCount
        if left == 0 || bout >= 200 { loser = -1; return }
        if left == 1 { loser = (~out).trailingZeroBitCount; return }
        var na = took || (out >> def) & 1 == 1 ? next(def) : def
        if (out >> na) & 1 == 1 { na = next(na) }
        att = na; def = next(na); defStart = hands[def].nonzeroBitCount
    }

    /// Plays the game to the end the way a strong ordinary bot does, with a little variety.
    private mutating func playOut() {
        while loser == -2 {
            if tn == 0 {
                let h = hands[att]
                if h == 0 { resolve(); continue }
                var c = low(h)
                if dp < dn { for r in 0...5 { let g = h & Master.NT & rank(r * 4); if g.nonzeroBitCount >= 2 { c = g.trailingZeroBitCount; break } } }
                put(att, c); continue
            }
            if !taking && open > 0 { defendStep(); continue }
            var done = false
            if room {
                for k in 0..<n {
                    let j = (att + k) % n
                    if (passed >> j) & 1 == 1 || !thrower(j) { continue }
                    let m = hands[j] & ranks
                    if m == 0 { continue }
                    let c = low(m), tr = c & 3 == 3, r = c / 4 + 6
                    let ok = dp >= dn ? true : taking ? !tr && r <= 11 : !tr && r < 13 && !(r >= 11 && dn - dp > 10)
                    if ok && rnd.next(16) != 0 { put(j, c); done = true; break }
                    passed |= 1 << j
                }
            }
            if !done { resolve() }
        }
    }

    private mutating func defendStep() {
        let h = hands[def], tr = shifts()
        // the cheapest way to beat everything, the hardest cards first
        var left = h, k = 0, cost = 0, trumps = 0, ok = true, todo = 0
        for i in 0..<tn where td[i] < 0 { todo |= 1 << i }
        while todo != 0 {
            var b = -1
            for i in 0..<tn where (todo >> i) & 1 == 1 && (b < 0 || value(ta[i]) > value(ta[b])) { b = i }
            todo &= ~(1 << b)
            let m = left & beat(ta[b])
            if m == 0 { ok = false; break }
            let c = low(m); left &= ~bit(c)
            pc[k] = c; pi[k] = b; k += 1; cost += value(c) + 6; if c & 3 == 3 { trumps += 1 }
        }
        if tr != 0 { let c = low(tr); if !ok || ((c & 3 != 3 || dp >= dn) && (trumps > 0 || cost > value(c) + 14 || rnd.next(2) == 0)) { shift(c); return } }
        if !ok { taking = true; passed = 0; return }
        if dn - dp > 6 && h.nonzeroBitCount <= 6 {
            var big = trumps >= 2
            for i in 0..<k where pc[i] & 3 == 3 && pc[i] / 4 >= 6 { big = true }
            if big {
                var lowOnly = true
                for i in 0..<tn where ta[i] & 3 == 3 || ta[i] / 4 > 3 { lowOnly = false }
                if lowOnly { taking = true; passed = 0; return }
            }
        }
        cover(pc[0], pi[0])
    }

    private struct Option { let act: Act; let kind: Int; let c: Int; let i: Int; var sum = 0.0; var cnt = 0.0; var on = true; var rate: Double { sum / cnt } }

    mutating func choose(_ st: Deal, _ p: Int, _ seconds: Double) -> Act {
        n = st.n; trump = st.trump; transferOk = st.variant == .perevodnoy; throwAll = st.throwAll
        let own = st.hands[p]
        // ---- what everybody has seen ----
        var mine: UInt64 = 0
        for c in own { mine |= bit(code(c)) }
        var known = mine
        for t in st.table { known |= bit(code(t.a)); if let d = t.d { known |= bit(code(d)) } }
        for id in st.gone { known |= bit(code(Card(id: id))) }
        var sure = [UInt64](repeating: 0, count: n)
        for j in 0..<n where j != p { for c in st.hands[j] where st.shown.contains(c.id) { sure[j] |= bit(code(c)); known |= bit(code(c)) } }
        let last = st.deck.isEmpty ? 0 : 1       // the open trump under the deck
        if last == 1 { known |= bit(code(st.trumpCard)) }
        var free = (0..<36).filter { (known >> UInt64($0)) & 1 == 0 }
        var need = st.deck.count - last
        for j in 0..<n where j != p { need += st.hands[j].count - sure[j].nonzeroBitCount }

        // ---- moves ----
        var opts: [Option] = []
        for c in own {
            let k = code(c)
            if st.legal(p, .card(c)) { opts.append(Option(act: .card(c), kind: 0, c: k, i: 0)) }
            if st.legal(p, .transfer(c)) { opts.append(Option(act: .transfer(c), kind: 2, c: k, i: 0)) }
            for i in st.table.indices where st.legal(p, .beat(c, i)) { opts.append(Option(act: .beat(c, i), kind: 1, c: k, i: i)) }
        }
        if st.legal(p, .take) { opts.append(Option(act: .take, kind: 3, c: 0, i: 0)) }
        if st.legal(p, .pass) { opts.append(Option(act: .pass, kind: 4, c: 0, i: 0)) }
        if opts.count == 1 || need > free.count { return opts[0].act }

        let until = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9)
        var worlds = 0
        while worlds < 6000 && (worlds < 24 || DispatchTime.now().uptimeNanoseconds < until) {
            for i in 0..<need { free.swapAt(i, i + rnd.next(free.count - i)) }
            var f = 0, base = sure
            base[p] = mine
            for j in 0..<n where j != p { for _ in 0..<(st.hands[j].count - sure[j].nonzeroBitCount) { base[j] |= bit(free[f]); f += 1 } }
            dn = 0
            while dn < st.deck.count - last { deck[dn] = free[f]; f += 1; dn += 1 }
            if last == 1 { deck[dn] = code(st.trumpCard); dn += 1 }
            for x in opts.indices where opts[x].on {
                for j in 0..<n { hands[j] = base[j] }
                dp = 0; tn = 0; open = 0; ranks = 0; passed = 0; out = 0
                for t in st.table {
                    ta[tn] = code(t.a); ranks |= rank(ta[tn])
                    if let d = t.d { td[tn] = code(d); ranks |= rank(td[tn]) } else { td[tn] = -1; open += 1 }
                    tn += 1
                }
                for j in 0..<n where st.out[j] { out |= 1 << j }
                for j in st.passed { passed |= 1 << j }
                taking = st.taking; first = st.firstBout; defStart = st.defStart; att = st.attacker; def = st.defender; bout = 0; loser = -2
                let o = opts[x]
                switch o.kind {
                case 0: put(p, o.c)
                case 1: cover(o.c, o.i)
                case 2: shift(o.c)
                case 3: taking = true; passed = 0
                default: passed |= 1 << p
                }
                playOut()
                opts[x].cnt += 1
                opts[x].sum += loser == -1 ? 0.6 : loser != p ? 1 : 0
            }
            worlds += 1
            if worlds & 63 == 0 {
                let best = opts.filter { $0.on }.map { $0.rate }.max()!, gap = 1.3 / Double(worlds).squareRoot()
                for x in opts.indices where opts[x].on && opts[x].rate < best - gap { opts[x].on = false }
                if opts.filter({ $0.on }).count == 1 { break }
            }
        }
        return opts.filter { $0.on }.max { $0.rate < $1.rate }!.act
    }
}

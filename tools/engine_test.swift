import Foundation
func check(_ ok: Bool, _ what: String = "", _ line: Int = #line) { if !ok { print("FAILED", what, "line", line); exit(1) } }
// Rules and bots without the screens: swiftc -O Engine.swift Master.swift main.swift
func play(_ n: Int, _ v: Variant, _ me: Int, _ lv: Int, _ other: Int) -> Int {
    let d = Deal(n: n, variant: v, throwAll: Bool.random()); var steps = 0
    while !d.over {
        let all = d.hands.flatMap { $0 } + d.deck + d.table.flatMap { [$0.a] + ($0.d.map { [$0] } ?? []) }
        check(all.count + d.discard == 36 && Set(all).count == all.count, "cards lost")
        guard let w = d.pending else { break }
        if w.kind == .resolve { d.resolve() } else {
            let l = w.p == me ? lv : other
            guard let a = d.botAct(l, seconds: 0.02), d.legal(w.p, a) else { fatalError("illegal move") }
            d.make(w.p, a)
        }
        steps += 1; check(steps < 5000)
        let s = Seen(d, me: 0, names: [], game: 0, seq: 0, fools: [])
        let back = try! JSONDecoder().decode(Seen.self, from: JSONEncoder().encode(s))
        check(back.hand == s.hand && back.table == s.table && back.beat == s.beat)
    }
    return d.loser
}
for (n, v) in [(2, Variant.podkidnoy), (2, .perevodnoy), (4, .podkidnoy), (6, .perevodnoy)] {
    var a = 0, b = 0; let games = 100
    for g in 0..<games { if play(n, v, g % n, 2, 0) == g % n { a += 1 }; if play(n, v, g % n, 3, 2) == g % n { b += 1 } }
    print(n, v, "hard against easy is the fool", a, "master against hard", b, "of", games, "equal", games / n)
}
// Run by the workflow "Engine test".

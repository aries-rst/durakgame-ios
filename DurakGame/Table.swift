import SwiftUI

extension Color {
    init(_ hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

struct Palette { let bg, bg2, panel, text, muted, accent, danger: Color; var onAccent = Color(0x1D140A) }
struct Cloth { let c1, c2: Color; let ui: Palette; var pattern = false }
struct Back { let base, line: Color }

/// The chosen table, card back and speed.
final class Theme: ObservableObject {
    static let shared = Theme()
    static let cloths = ["felt", "wood", "suzani", "samarkand"], backs = ["classic", "blue", "ikat"]
    private let d = UserDefaults.standard
    @Published var cloth: String { didSet { if !Shots.active { d.set(cloth, forKey: "cloth") } } }
    @Published var back: String { didSet { d.set(back, forKey: "cardBack") } }
    @Published var fast: Bool { didSet { d.set(fast, forKey: "fastBots") } }
    var ui: Palette { Theme.of(cloth).ui }
    private init() { cloth = d.string(forKey: "cloth") ?? "felt"; back = d.string(forKey: "cardBack") ?? "classic"; fast = d.bool(forKey: "fastBots") }

    static func of(_ id: String) -> Cloth {
        switch id {
        case "wood": return Cloth(c1: Color(0x8A5A2E), c2: Color(0x5C3A1C), ui: Palette(bg: Color(0x22150C), bg2: Color(0x45301C), panel: Color(0x33200F), text: Color(0xFBEFD9), muted: Color(0xD8C2A0), accent: Color(0xE8A94B), danger: Color(0xFF7A66)))
        case "suzani": return Cloth(c1: Color(0x8E2430), c2: Color(0x5E1520), ui: Palette(bg: Color(0x2A0D12), bg2: Color(0x4F1A24), panel: Color(0x3A1219), text: Color(0xFBEEE0), muted: Color(0xE0BFB0), accent: Color(0xE8B24A), danger: Color(0xFF8A6A)), pattern: true)
        case "samarkand": return Cloth(c1: Color(0x1D4F8A), c2: Color(0x12305A), ui: Palette(bg: Color(0x0A1A33), bg2: Color(0x1A3A66), panel: Color(0x12284A), text: Color(0xF2ECDC), muted: Color(0xA9BDD6), accent: Color(0xE3B04B), danger: Color(0xFF7A66)), pattern: true)
        default: return Cloth(c1: Color(0x1F6B45), c2: Color(0x14512F), ui: Palette(bg: Color(0x10241A), bg2: Color(0x21452F), panel: Color(0x183626), text: Color(0xF4EFE2), muted: Color(0xB9C7B8), accent: Color(0xE0B04F), danger: Color(0xFF7A66)))
        }
    }
    static func back(_ id: String) -> Back {
        switch id {
        case "blue": return Back(base: Color(0x1E3F7A), line: Color(0xE8EEF8))
        case "ikat": return Back(base: Color(0x5A2A7A), line: Color(0xF0C75A))
        default: return Back(base: Color(0x9B1D2A), line: Color(0xF1E1C0))
        }
    }
}

/// The table: cloth with light in the middle; the national themes have rosettes or eight-pointed stars woven in.
struct ClothView: View {
    let id: String
    var body: some View {
        let c = Theme.of(id)
        ZStack {
            GeometryReader { g in RadialGradient(colors: [c.c1, c.c2], center: .center, startRadius: 0, endRadius: max(g.size.width, g.size.height) * 0.62) }
            if c.pattern || id == "wood" {
                Canvas { ctx, s in
                    if id == "wood" {
                        var y: CGFloat = 0, i = 0
                        while y < s.height {
                            var p = Path(); p.move(to: CGPoint(x: 0, y: y))
                            p.addCurve(to: CGPoint(x: s.width, y: y + CGFloat(i % 3) * 5), control1: CGPoint(x: s.width * 0.3, y: y + CGFloat(i * 7 % 11) - 5), control2: CGPoint(x: s.width * 0.7, y: y - CGFloat(i * 5 % 9) + 4))
                            ctx.stroke(p, with: .color(.black.opacity(i % 6 == 0 ? 0.22 : 0.07)), lineWidth: i % 6 == 0 ? 1.5 : 1)
                            y += 13; i += 1
                        }
                        return
                    }
                    let step: CGFloat = 86, line = GraphicsContext.Shading.color(c.ui.accent.opacity(0.16))
                    var y = step / 2, row = 0
                    while y < s.height + step {
                        var x = row % 2 == 0 ? step / 2 : 0
                        while x < s.width + step {
                            let o = CGPoint(x: x, y: y)
                            if id == "samarkand" {
                                for a in [0.0, Double.pi / 4] {
                                    var p = Path()
                                    for q in 0..<4 { let t = a + Double(q) * .pi / 2; let v = CGPoint(x: o.x + 26 * cos(t), y: o.y + 26 * sin(t)); if q == 0 { p.move(to: v) } else { p.addLine(to: v) } }
                                    p.closeSubpath(); ctx.stroke(p, with: line, lineWidth: 1.5)
                                }
                            } else {
                                for q in 0..<8 { let t = Double(q) * .pi / 4; ctx.stroke(Path(ellipseIn: CGRect(x: o.x + 19 * cos(t) - 6, y: o.y + 19 * sin(t) - 6, width: 12, height: 12)), with: line, lineWidth: 1.5) }
                                ctx.stroke(Path(ellipseIn: CGRect(x: o.x - 10, y: o.y - 10, width: 20, height: 20)), with: line, lineWidth: 1.5)
                                ctx.stroke(Path(ellipseIn: CGRect(x: o.x - 30, y: o.y - 30, width: 60, height: 60)), with: line, lineWidth: 1)
                            }
                            x += step
                        }
                        y += step * 0.87; row += 1
                    }
                }
            }
        }
    }
}

let suitSigns = ["♠\u{FE0E}", "♣\u{FE0E}", "♥\u{FE0E}", "♦\u{FE0E}"]
func rankName(_ r: Int) -> String {
    if r <= 10 { return "\(r)" }
    return (["ru", "uk", "uz", "kk"].contains(AppLang.shared.code) ? ["В", "Д", "К", "Т"] : ["J", "Q", "K", "A"])[r - 11]
}
func cardName(_ c: Card) -> String { rankName(c.r) + suitSigns[c.s] }

struct CardFace: View {
    let card: Card
    let w: CGFloat
    var glow: Color? = nil
    @ObservedObject private var lang = AppLang.shared   // the letters on the cards follow the language
    /// Where the suit signs stand on the number cards (parts of the width and the height).
    private static let spots: [Int: [(CGFloat, CGFloat)]] = [
        6: [(0.33, 0.24), (0.67, 0.24), (0.33, 0.5), (0.67, 0.5), (0.33, 0.76), (0.67, 0.76)],
        7: [(0.33, 0.24), (0.67, 0.24), (0.5, 0.37), (0.33, 0.5), (0.67, 0.5), (0.33, 0.76), (0.67, 0.76)],
        8: [(0.33, 0.24), (0.67, 0.24), (0.5, 0.37), (0.33, 0.5), (0.67, 0.5), (0.5, 0.63), (0.33, 0.76), (0.67, 0.76)],
        9: [(0.33, 0.22), (0.67, 0.22), (0.33, 0.41), (0.67, 0.41), (0.5, 0.5), (0.33, 0.59), (0.67, 0.59), (0.33, 0.78), (0.67, 0.78)],
        10: [(0.33, 0.22), (0.67, 0.22), (0.5, 0.315), (0.33, 0.41), (0.67, 0.41), (0.33, 0.59), (0.67, 0.59), (0.5, 0.685), (0.33, 0.78), (0.67, 0.78)]
    ]
    var body: some View {
        let col = card.s >= 2 ? Color(0xC3262B) : Color(0x1D1D1D), rank = rankName(card.r), suit = suitSigns[card.s]
        Canvas { ctx, s in
            let w = s.width, h = s.height, all = Path(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: w * 0.11)
            ctx.fill(all, with: .linearGradient(Gradient(colors: [Color(0xFFFEFB), Color(0xF2ECE0)]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            func text(_ t: String, _ size: CGFloat, _ weight: Font.Weight, _ design: Font.Design = .default) -> Text { Text(t).font(.system(size: size, weight: weight, design: design)).foregroundColor(col) }
            func corner(_ c: GraphicsContext) {
                c.draw(text(rank, w * 0.24, .heavy), at: CGPoint(x: w * 0.15, y: h * 0.105))
                c.draw(text(suit, w * 0.2, .regular), at: CGPoint(x: w * 0.15, y: h * 0.235))
            }
            corner(ctx)
            var turned = ctx; turned.translateBy(x: w, y: h); turned.rotate(by: .degrees(180)); corner(turned)
            if let l = CardFace.spots[card.r] {
                for (x, y) in l { ctx.draw(text(suit, w * 0.2, .regular), at: CGPoint(x: w * (0.5 + (x - 0.5) * 1.0), y: h * y)) }
            } else if card.r == 14 {
                ctx.draw(text(suit, w * 0.62, .regular), at: CGPoint(x: w * 0.5, y: h * 0.5))
            } else {  // a frame with the letter: jack, queen, king
                let f = CGRect(x: w * 0.27, y: h * 0.17, width: w * 0.46, height: h * 0.66), gold = Color(0xC9993A)
                ctx.fill(Path(roundedRect: f, cornerRadius: w * 0.05), with: .color(col.opacity(0.08)))
                ctx.stroke(Path(roundedRect: f, cornerRadius: w * 0.05), with: .color(gold), lineWidth: max(1, w * 0.018))
                ctx.draw(text(rank, w * 0.4, .bold, .serif), at: CGPoint(x: w * 0.5, y: h * 0.43))
                ctx.draw(text(suit, w * 0.22, .regular), at: CGPoint(x: w * 0.5, y: h * 0.67))
                ctx.draw(Text(Image(systemName: card.r == 13 ? "crown.fill" : card.r == 12 ? "sparkles" : "shield.fill")).font(.system(size: w * 0.13)).foregroundColor(gold), at: CGPoint(x: w * 0.5, y: h * 0.25))
            }
            ctx.stroke(all, with: .color(glow ?? .black.opacity(0.25)), lineWidth: glow == nil ? 0.7 : 5)
        }
        .frame(width: w, height: w * 1.42)
        .clipShape(RoundedRectangle(cornerRadius: w * 0.11))
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(rank + suit)
    }
}

struct CardBack: View {
    let w: CGFloat
    var id: String? = nil
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let b = Theme.back(id ?? theme.back)
        Canvas { ctx, s in
            let w = s.width, h = s.height, m = w * 0.1
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(b.base))
            var x = -h
            while x < w + h {
                var p = Path(); p.move(to: CGPoint(x: x, y: m)); p.addLine(to: CGPoint(x: x + h, y: h + m)); p.move(to: CGPoint(x: x + h, y: m)); p.addLine(to: CGPoint(x: x, y: h + m))
                ctx.stroke(p, with: .color(b.line.opacity(0.35)), lineWidth: 0.8); x += w * 0.16
            }
            ctx.stroke(Path(roundedRect: CGRect(x: m, y: m, width: w - 2 * m, height: h - 2 * m), cornerRadius: w * 0.06), with: .color(b.line.opacity(0.8)), lineWidth: 0.8)
            ctx.stroke(Path(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: w * 0.11), with: .color(b.line), lineWidth: w * 0.07)
        }
        .frame(width: w, height: w * 1.42)
        .clipShape(RoundedRectangle(cornerRadius: w * 0.11))
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
        .accessibilityHidden(true)
    }
}

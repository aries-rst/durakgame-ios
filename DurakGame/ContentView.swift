import SwiftUI

func levelName(_ l: Int) -> String { k(["easy", "medium", "hard", "master"][max(0, min(3, l))]) }

/// A wide button in the colours of the table.
struct Wide: View {
    let icon: String
    let text: String
    var badge: String? = nil
    var primary = false
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 26)
            Text(text).fontWeight(.semibold).multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if let b = badge { Text(b).font(.subheadline.bold()).foregroundStyle(primary ? ui.onAccent : ui.accent) }
            if !primary { Image(systemName: "chevron.forward").font(.caption).opacity(0.6) }
        }
        .foregroundStyle(primary ? ui.onAccent : ui.text)
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(RoundedRectangle(cornerRadius: 24).fill(primary ? ui.accent : ui.panel.opacity(0.82)))
    }
}

struct Chips: View {
    let title: String
    let items: [(String, Bool, () -> Void)]
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(.subheadline.bold()).foregroundStyle(ui.text) }
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                    Button { i.2(); Sfx.shared.play("tick") } label: {
                        Text(i.0).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                            .foregroundStyle(i.1 ? ui.onAccent : ui.text)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(i.1 ? ui.accent : ui.panel.opacity(0.82)))
                    }
                    .accessibilityAddTraits(i.1 ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Options of the next game: the level is chosen by a card, from the six up to the ace.
struct OptionsPicker: View {
    @Binding var o: Store.Options
    var levels = true
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    private static let cards = [Card(6, 3), Card(11, 1), Card(13, 2), Card(14, 0)]
    var body: some View {
        let ui = theme.ui
        VStack(spacing: 16) {
            Chips(title: "", items: Variant.allCases.map { v in (k(v.rawValue), o.variant == v, { o.variant = v }) })
            if levels {
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { l in
                        let on = o.level == l
                        Button { withAnimation(.spring(response: 0.3)) { o.level = l }; Sfx.shared.play("tick") } label: {
                            VStack(spacing: 8) {
                                CardFace(card: OptionsPicker.cards[l], w: 64, glow: on ? Color(0xFFD76A) : nil)
                                    .overlay { if !on { RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.3)) } }
                                    .rotationEffect(.degrees(Double(l) * 4 - 6)).offset(y: on ? -8 : 0)
                                Text(levelName(l)).font(.system(size: 13, weight: .bold)).foregroundStyle(on ? ui.accent : ui.text).lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel(k("level") + ": " + levelName(l)).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.top, 10)
            }
            Chips(title: k("players"), items: (2...6).map { n in ("\(n)", o.players == n, { o.players = n }) })
            Chips(title: k("throwin"), items: [(k("all"), o.throwAll, { o.throwAll = true }), (k("neighbors"), !o.throwAll, { o.throwAll = false })])
        }
    }
}

struct ContentView: View {
    @StateObject private var store = StoreManager()
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    @ObservedObject private var update = UpdateCheck.shared
    @ObservedObject private var ads = AdsState.shared
    @Environment(\.openURL) private var openURL
    @State private var options = Store.options
    @State private var game: Game? = nil
    @State private var showGame = false
    @State private var sheet: Sheet? = nil

    enum Sheet: String, Identifiable { case stats, settings, rules, premium, lobby; var id: String { rawValue } }

    var body: some View {
        let ui = theme.ui
        NavigationStack {
            ZStack {
                ClothView(id: theme.cloth).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        topRow
                        header
                        if update.available { Button { openURL(UpdateCheck.page) } label: { Wide(icon: "arrow.down.circle.fill", text: k("newVersion"), primary: true) } }
                        OptionsPicker(o: $options)
                        Button { Store.options = options; start(Game(options)) } label: { Wide(icon: "play.fill", text: k("play"), primary: true) }
                        VStack(spacing: 10) {
                            Button { sheet = .lobby } label: { Wide(icon: "antenna.radiowaves.left.and.right", text: k("netBtn")) }
                            Button { sheet = .premium } label: { Wide(icon: "crown.fill", text: k("premTitle"), badge: store.isPremium ? "✓" : store.priceText) }
                        }
                        Link(destination: SiteLinks.site) { Label(k("otherGames") + " · arestilabs.com", systemImage: "globe").font(.subheadline.weight(.semibold)).foregroundStyle(ui.text) }.padding(.top, 4)
                        LegalLinks(color: ui.muted)
                        if ads.privacyOptions && !store.isPremium {
                            Button(k("adPrivacy")) { Ads.showPrivacyOptions() }.font(.footnote).foregroundStyle(ui.muted)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .safeAreaInset(edge: .bottom) { if !store.isPremium { BannerAdView().frame(maxWidth: .infinity) } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showGame) { if let g = game { GameScreen(game: g, store: store) } }
            .sheet(item: $sheet) { s in
                Group {
                    switch s {
                    case .stats: StatsView()
                    case .settings: SettingsView(store: store)
                    case .rules: RulesView()
                    case .premium: PremiumView(store: store)
                    case .lobby: LobbyView(store: store, options: $options)
                    }
                }
                .environment(\.layoutDirection, lang.direction)
                .preferredColorScheme(.dark)
            }
        }
        .environment(\.layoutDirection, lang.direction)
        .tint(ui.accent)
        .preferredColorScheme(.dark)
        .onAppear {
            Ads.start()
            update.check()
            #if DEBUG
            openShot()
            #endif
        }
    }

    private func start(_ g: Game) { game = g; showGame = true }

    private func round(_ icon: String, _ label: String, _ s: Sheet) -> some View {
        Button { sheet = s } label: { Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ui.text).frame(width: 44, height: 44).background(Circle().fill(theme.ui.panel.opacity(0.82))) }.accessibilityLabel(label)
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            round("gearshape.fill", k("settings"), .settings)
            round("chart.bar.fill", k("stats"), .stats)
            round("book.fill", k("rulesBtn"), .rules)
            Spacer()
            Menu {
                ForEach(AppLang.all, id: \.code) { l in
                    Button { lang.code = l.code } label: { if l.code == lang.code { Label(l.name, systemImage: "checkmark") } else { Text(l.name) } }
                }
            } label: {
                HStack(spacing: 4) { Image(systemName: "globe"); Text(lang.name).fontWeight(.semibold) }
                    .font(.footnote).foregroundStyle(theme.ui.text).padding(.horizontal, 14).frame(minHeight: 44).background(Capsule().fill(theme.ui.panel.opacity(0.82)))
            }
        }
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text(k("title")).font(.system(size: 44, weight: .black, design: .serif)).foregroundStyle(theme.ui.text).shadow(color: .black.opacity(0.4), radius: 3, y: 2)
            Text(k("subtitle")).font(.footnote.weight(.semibold)).foregroundStyle(theme.ui.accent).multilineTextAlignment(.center)
        }
    }

    #if DEBUG
    /// Opens a screen for the pictures made by the GitHub build ("-shot podkidnoy_en_suzani"); not in the App Store build.
    private func openShot() {
        guard let name = Shots.name else { return }
        if name == "switch" {  // the language changes while the screen is open
            lang.code = "ru"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { lang.code = Shots.lang }
            return
        }
        lang.code = Shots.lang
        theme.cloth = Shots.theme
        options = Store.Options(); options.level = 3
        if let v = Variant(rawValue: name) { options.variant = v; options.players = v == .podkidnoy ? 4 : 3; let g = Game(options); g.demo(); start(g); return }
        if name == "six" || name == "duel" { options.players = name == "six" ? 6 : 2; let g = Game(options); g.demo(); start(g); return }
        sheet = Sheet(rawValue: name)
    }
    #endif
}

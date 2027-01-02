import SwiftUI

/// A sheet in the colours of the table with a title and a "Close" button.
struct Page<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @ObservedObject private var theme = Theme.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ZStack {
                theme.ui.bg.ignoresSafeArea()
                ScrollView { VStack(spacing: 16) { content() }.padding(18).frame(maxWidth: 600).frame(maxWidth: .infinity) }
            }
            .foregroundStyle(theme.ui.text)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(k("close")) { dismiss() } } }
        }
        .tint(theme.ui.accent)
    }
}

struct Panel<Content: View>: View {
    var title: String? = nil
    @ViewBuilder let content: () -> Content
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let t = title { Text(t).font(.headline).foregroundStyle(theme.ui.accent) }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16).background(RoundedRectangle(cornerRadius: 18).fill(theme.ui.bg2))
    }
}

struct RulesView: View {
    @ObservedObject private var lang = AppLang.shared
    var body: some View {
        Page(title: k("rulesBtn")) {
            HStack(spacing: -16) { ForEach([Card(6, 0), Card(9, 1), Card(12, 2), Card(14, 3)], id: \.self) { CardFace(card: $0, w: 54).rotationEffect(.degrees(Double($0.s) * 8 - 12)) } }.environment(\.layoutDirection, .leftToRight).padding(.vertical, 8)
            ForEach(Variant.allCases, id: \.self) { v in Panel(title: k(v.rawValue)) { Text(k("rules_" + v.rawValue)).lineSpacing(5) } }
        }
    }
}

struct StatsView: View {
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    @State private var s = Store.stats
    @State private var ask = false
    var body: some View {
        let ui = theme.ui
        Page(title: k("stats")) {
            HStack(spacing: 10) { tile(k("games"), s.total.played); tile(k("notDurak"), s.total.won); tile(k("durakCnt"), s.total.lost); tile(k("draws"), s.total.draws) }
            Text(k("notDurak") + " : " + k("durakCnt")).font(.subheadline).foregroundStyle(ui.muted)
            Panel { ForEach(Variant.allCases, id: \.self) { v in row(k(v.rawValue), s.byVariant[v.rawValue]) } }
            Panel(title: k("level")) { ForEach(0..<4, id: \.self) { l in row(levelName(l), s.byLevel?[l]) } }
            Panel(title: k("players")) { ForEach(2..<7, id: \.self) { n in row("\(n)", s.byPlayers[n]) } }
            Button(k("resetStats")) { ask = true }.foregroundStyle(ui.danger).padding(8)
        }
        .alert(k("confirmReset"), isPresented: $ask) {
            Button(k("yes"), role: .destructive) { Store.stats = .init(); s = .init() }
            Button(k("cancel"), role: .cancel) {}
        }
    }
    private func tile(_ t: String, _ n: Int) -> some View {
        VStack(spacing: 3) { Text("\(n)").font(.title2.bold().monospacedDigit()).foregroundStyle(theme.ui.accent); Text(t).font(.caption).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center) }
            .padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 72).background(RoundedRectangle(cornerRadius: 18).fill(theme.ui.bg2))
    }
    private func row(_ t: String, _ r: Store.Stats.Row?) -> some View {
        HStack { Text(t); Spacer(); Text("\(r?.won ?? 0) : \(r?.lost ?? 0)").bold().monospacedDigit().environment(\.layoutDirection, .leftToRight) }
    }
}

struct SettingsView: View {
    @ObservedObject var store: StoreManager
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    @ObservedObject private var sfx = Sfx.shared
    @ObservedObject private var ads = AdsState.shared
    @State private var showPremium = false
    var body: some View {
        let ui = theme.ui
        Page(title: k("settings")) {
            Panel {
                HStack { Text(k("lang")); Spacer(); Picker("", selection: $lang.code) { ForEach(AppLang.all, id: \.code) { Text($0.name).tag($0.code) } } }
                Toggle(k("sound"), isOn: $sfx.enabled)
                Chips(title: k("speed"), items: [(k("slow"), !theme.fast, { theme.fast = false }), (k("fast"), theme.fast, { theme.fast = true })])
            }
            Panel(title: k("cloth")) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(Theme.cloths, id: \.self) { id in
                        Button { theme.cloth = id; Sfx.shared.play("tick") } label: {
                            VStack(spacing: 5) {
                                ClothView(id: id).frame(height: 84).clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay { HStack(spacing: -10) { CardFace(card: Card(14, 2), w: 34).rotationEffect(.degrees(-9)); CardFace(card: Card(13, 0), w: 34).rotationEffect(.degrees(8)) }.environment(\.layoutDirection, .leftToRight) }
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(id == theme.cloth ? ui.accent : .clear, lineWidth: 3))
                                Text(k("th_" + id)).font(.caption).foregroundStyle(ui.text)
                            }
                        }
                        .accessibilityAddTraits(id == theme.cloth ? .isSelected : [])
                    }
                }
            }
            Panel(title: k("back")) {
                HStack {
                    ForEach(Theme.backs, id: \.self) { id in
                        Button { theme.back = id; Sfx.shared.play("tick") } label: {
                            VStack(spacing: 6) {
                                CardBack(w: 52, id: id).padding(5).overlay(RoundedRectangle(cornerRadius: 10).stroke(id == theme.back ? ui.accent : .clear, lineWidth: 3))
                                Text(k("back_" + id)).font(.caption).foregroundStyle(ui.text)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .accessibilityAddTraits(id == theme.back ? .isSelected : [])
                    }
                }
            }
            Panel {
                Button { showPremium = true } label: { HStack { Label(k("premTitle"), systemImage: "crown.fill"); Spacer(); Text(store.isPremium ? "✓" : store.priceText) } }
                if !store.isPremium { Button(k("premRestore")) { Task { await store.restorePurchases() } } }
            }
            Panel {
                Link(k("privacy"), destination: SiteLinks.privacy)
                Link(k("terms"), destination: SiteLinks.terms)
                if ads.privacyOptions && !store.isPremium { Button(k("adPrivacy")) { Ads.showPrivacyOptions() } }
                Link(k("otherGames"), destination: SiteLinks.site)
            }
        }
        .sheet(isPresented: $showPremium) { PremiumView(store: store).environment(\.layoutDirection, lang.direction).preferredColorScheme(.dark) }
    }
}

struct PremiumView: View {
    @ObservedObject var store: StoreManager
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        Page(title: k("premTitle")) {
            CardFace(card: Card(14, 0), w: 96, glow: ui.accent).padding(.top, 14)
            Panel { Text(k("premBody")).lineSpacing(5) }
            if store.isPremium {
                Label(k("premActive"), systemImage: "checkmark.seal.fill").foregroundStyle(ui.accent)
            } else {
                Button { Task { await store.purchasePremium() } } label: {
                    ZStack {
                        Text(k("premBuy", ["p": store.priceText])).opacity(store.isBusy ? 0 : 1)
                        if store.isBusy { ProgressView().tint(ui.onAccent) }
                    }.font(.headline).foregroundStyle(ui.onAccent).frame(maxWidth: .infinity).padding(.vertical, 15).background(Capsule().fill(ui.accent))
                }.disabled(store.isBusy)
                Button(k("premRestore")) { Task { await store.restorePurchases() } }.font(.footnote)
            }
            if let e = store.purchaseErrorMessage { Text(e).font(.caption).foregroundStyle(ui.danger) }
            LegalLinks(color: ui.muted)
        }
        .task { await store.loadProducts() }
    }
}

/// Play nearby, 2 to 6 phones over Wi-Fi and Bluetooth. Creating a game is part of Premium, joining is free.
struct LobbyView: View {
    @ObservedObject var store: StoreManager
    @Binding var options: Store.Options
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    @StateObject private var net = Net()
    @State private var game: Game? = nil
    @State private var play = false
    @State private var showPremium = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ui = theme.ui
        NavigationStack {
            ZStack {
                ui.bg.ignoresSafeArea()
                ScrollView { VStack(spacing: 16) { content }.padding(18).frame(maxWidth: 600).frame(maxWidth: .infinity) }
            }
            .foregroundStyle(ui.text)
            .navigationTitle(k("netTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(k("close")) { net.leave(); dismiss() } } }
            .navigationDestination(isPresented: $play) { if let g = game { GameScreen(game: g, store: store) } }
            .onReceive(net.objectWillChange) { _ in DispatchQueue.main.async { if net.dealt && !play { game = Game(guest: net); play = true } } }
            .onChange(of: play) { if !$0 { net.leave(); game = nil } }
            .sheet(isPresented: $showPremium) { PremiumView(store: store).environment(\.layoutDirection, lang.direction).preferredColorScheme(.dark) }
        }
        .tint(ui.accent)
        .interactiveDismissDisabled(play)
    }

    @ViewBuilder private var content: some View {
        let ui = theme.ui
        switch net.state {
        case .idle:
            Text(k("netIntro")).foregroundStyle(ui.muted).frame(maxWidth: .infinity, alignment: .leading)
            OptionsPicker(o: $options)
            Button { Store.options = options; if store.isPremium { net.create(options.variant, options.players) } else { showPremium = true } } label: { Wide(icon: "plus.circle.fill", text: k("netCreate"), badge: store.isPremium ? nil : "Premium", primary: true) }
            Button { net.search() } label: { Wide(icon: "magnifyingglass", text: k("netFind")) }
            Text(k("netRadios")).font(.footnote).foregroundStyle(ui.muted).multilineTextAlignment(.center)
        case .hosting:
            Text(k(options.variant.rawValue) + " · " + k("players") + ": \(options.players)").font(.headline)
            list(net.tableNames)
            Text(k("netSeats", ["a": net.guests.count + 1, "b": options.players])).font(.footnote).foregroundStyle(ui.muted)
            if net.guests.isEmpty { waiting(k("netWaiting")) }
            Button { game = Game(host: net, options); play = true } label: { Wide(icon: "play.fill", text: k("netStart"), primary: true) }.disabled(net.guests.isEmpty).opacity(net.guests.isEmpty ? 0.45 : 1)
            cancel
        case .searching:
            waiting(k("netSearching"))
            if net.failed { Text(k("netFail")).foregroundStyle(ui.danger).multilineTextAlignment(.center) }
            else if net.found.isEmpty { Text(k("netNone")).foregroundStyle(ui.muted).multilineTextAlignment(.center) }
            ForEach(net.found) { f in Button { net.join(f) } label: { Wide(icon: "iphone", text: f.peer.displayName + "\n" + k(f.variant.rawValue) + " · " + k("players") + ": \(f.players)", badge: k("netJoin")) } }
            cancel
        case .connecting: waiting(k("netConnecting")); cancel
        case .joined: list(net.names); waiting(k("netWaitHost")); cancel
        }
    }
    private func waiting(_ t: String) -> some View { VStack(spacing: 12) { ProgressView().tint(theme.ui.accent); Text(t).multilineTextAlignment(.center) }.padding(.vertical, 14) }
    private var cancel: some View { Button(k("cancel")) { net.leave() }.foregroundStyle(theme.ui.muted).padding(8) }
    private func list(_ names: [String]) -> some View {
        Panel { ForEach(Array(names.enumerated()), id: \.offset) { i, n in Label(n, systemImage: i == 0 ? "crown.fill" : "iphone") } }
    }
}

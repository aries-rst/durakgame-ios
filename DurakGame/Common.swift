import SwiftUI
import AVFoundation

/// 18 languages; all texts are in game.json (language -> key -> text), the same keys as in the Android game.
final class AppLang: ObservableObject {
    static let shared = AppLang()
    static let all: [(code: String, name: String)] = [
        ("en", "English"), ("ru", "Русский"), ("uk", "Українська"), ("uz", "O‘zbekcha"), ("kk", "Қазақша"), ("tr", "Türkçe"),
        ("de", "Deutsch"), ("es", "Español"), ("fr", "Français"), ("pt", "Português"), ("id", "Bahasa Indonesia"), ("hi", "हिन्दी"),
        ("ar", "العربية"), ("fa", "فارسی"), ("ja", "日本語"), ("ko", "한국어"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文")
    ]
    @Published var code: String {
        didSet {
            if !Shots.active { UserDefaults.standard.set(code, forKey: "appLang") }
            table = tables[code] ?? [:]
        }
    }
    var name: String { AppLang.all.first { $0.code == code }?.name ?? "English" }
    var direction: LayoutDirection { code == "ar" || code == "fa" ? .rightToLeft : .leftToRight }
    fileprivate var table: [String: String]
    fileprivate let tables: [String: [String: String]]

    private init() {
        var all: [String: [String: String]] = [:]
        if let url = Bundle.main.url(forResource: "game", withExtension: "json"), let data = try? Data(contentsOf: url) {
            all = (try? JSONDecoder().decode([String: [String: String]].self, from: data)) ?? [:]
        }
        let d = UserDefaults.standard
        let c: String
        if let saved = d.string(forKey: "appLang"), AppLang.all.contains(where: { $0.code == saved }) { c = saved }
        else if let old = d.object(forKey: "appIsRussian") as? Bool { c = old ? "ru" : "en" }  // chosen in an earlier version
        else { c = AppLang.deviceLanguage() }
        tables = all
        code = c
        table = all[c] ?? [:]
    }

    /// First launch: the language of the phone if the game has it; Russian for the neighbouring countries; otherwise English.
    private static func deviceLanguage() -> String {
        let l = Locale(identifier: Locale.preferredLanguages.first ?? "en")
        let c = l.language.languageCode?.identifier ?? "en"
        if c == "zh" {
            let hant = l.language.script?.identifier == "Hant" || ["TW", "HK", "MO"].contains(l.region?.identifier ?? "")
            return hant ? "zh-Hant" : "zh-Hans"
        }
        if all.contains(where: { $0.code == c }) { return c }
        return ["be", "ky", "tg", "tk", "az", "hy", "ka"].contains(c) ? "ru" : "en"
    }
}

/// The text by its key in the chosen language; {p}, {n}… are replaced.
func k(_ key: String, _ args: [String: Any] = [:]) -> String {
    let l = AppLang.shared
    var s = l.table[key] ?? l.tables["en"]?[key] ?? key
    for (a, v) in args { s = s.replacingOccurrences(of: "{\(a)}", with: "\(v)") }
    return s
}

/// Short sounds, the same files as in the Android game; silent when the ring switch is off.
final class Sfx: ObservableObject {
    static let shared = Sfx()
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "soundOn"); if enabled { play("move") } }
    }
    private var players: [String: AVAudioPlayer] = [:]

    private init() {
        enabled = UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        for n in ["tick", "move", "err", "win", "lose"] {
            if let u = Bundle.main.url(forResource: n, withExtension: "wav"), let p = try? AVAudioPlayer(contentsOf: u) {
                p.prepareToPlay(); players[n] = p
            }
        }
    }

    func play(_ name: String) {
        guard enabled, let p = players[name] else { return }
        p.currentTime = 0
        p.play()
    }
}

/// Links of the studio: the site with the other games, the privacy policy and the terms.
enum SiteLinks {
    static let site = URL(string: "https://arestilabs.com")!
    static var privacy: URL { URL(string: "https://arestilabs.com/privacy#" + part)! }
    static var terms: URL { URL(string: "https://arestilabs.com/terms#" + part)! }
    /// The policy and the terms are written in Russian, English and Uzbek; the other languages get the English part.
    private static var part: String {
        switch AppLang.shared.code {
        case "ru", "kk": return "ru"
        case "uz": return "uz"
        default: return "en"
        }
    }
}

struct LegalLinks: View {
    let color: Color
    @ObservedObject private var lang = AppLang.shared
    var body: some View {
        HStack(spacing: 18) {
            Link(k("privacy"), destination: SiteLinks.privacy)
            Link(k("terms"), destination: SiteLinks.terms)
        }
        .font(.footnote)
        .foregroundStyle(color)
        .tint(color)
        .frame(minHeight: 30)
    }
}

/// Asks the App Store once a day whether a newer version is out; the main screen then shows a line that opens the store page.
final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()
    static let page = URL(string: "https://apps.apple.com/app/id6828567846")!
    @Published private(set) var available = false
    private let d = UserDefaults.standard

    private init() { compare(d.string(forKey: "storeVersion")) }

    private func compare(_ v: String?) {
        guard let v = v, let own = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return }
        available = !Shots.active && own.compare(v, options: .numeric) == .orderedAscending
    }

    func check() {
        guard !Shots.active, Date().timeIntervalSince1970 - d.double(forKey: "storeAsked") > 86400 else { return }
        let country = Locale.current.region?.identifier ?? "US"
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=6828567846&country=\(country)") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let r = (j["results"] as? [[String: Any]])?.first, let v = r["version"] as? String else { return }
            DispatchQueue.main.async {
                self?.d.set(Date().timeIntervalSince1970, forKey: "storeAsked")
                self?.d.set(v, forKey: "storeVersion")
                self?.compare(v)
            }
        }.resume()
    }
}

/// Screens for the store pictures: launch with "-shot podkidnoy_en_suzani". Debug builds only; the App Store build ignores it.
enum Shots {
    #if DEBUG
    private static let parts = (UserDefaults.standard.string(forKey: "shot") ?? "").split(separator: "_").map(String.init)
    static let active = parts.count >= 2
    static var name: String? { active ? parts[0] : nil }
    static var lang: String { active ? parts[1] : "en" }
    static var theme: String { parts.count > 2 ? parts[2] : "felt" }
    #else
    static let active = false
    #endif
}

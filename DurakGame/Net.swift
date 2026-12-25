import Foundation
import MultipeerConnectivity
import UIKit

/// Messages between the phones at one table. The phone that created the game keeps the cards and sends each guest only what
/// that seat may see; the guests send their moves.
struct NetMsg: Codable {
    enum Kind: String, Codable { case names, seen, card, beat, transfer, take, pass }
    var kind: Kind
    var names: [String]? = nil
    var seen: Seen? = nil
    var card: Int? = nil
    var pair: Int? = nil
}

/// Up to six phones nearby over Wi-Fi and Bluetooth.
final class Net: NSObject, ObservableObject {
    enum State { case idle, hosting, searching, connecting, joined }
    struct Found: Identifiable { let peer: MCPeerID; let variant: Variant; let players: Int; var id: Int { peer.hashValue } }
    static let service = "ar-durak2"

    @Published private(set) var state = State.idle
    @Published private(set) var guests: [MCPeerID] = []
    @Published private(set) var found: [Found] = []
    @Published private(set) var names: [String] = []       // the table as a guest sees it before the start
    @Published private(set) var failed = false
    var seats = 6
    var onMessage: ((MCPeerID, NetMsg) -> Void)? {
        didSet { guard let f = onMessage, !early.isEmpty else { return }; let l = early; early = []; l.forEach { f($0.0, $0.1) } }
    }
    var onLost: ((MCPeerID) -> Void)?
    private var early: [(MCPeerID, NetMsg)] = []
    private var host: MCPeerID?
    private let me = MCPeerID(displayName: UIDevice.current.name)
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?

    private func open() -> MCSession { let s = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required); s.delegate = self; session = s; return s }

    func create(_ v: Variant, _ players: Int) {
        leave(); seats = players; _ = open()
        let a = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["v": v.rawValue, "n": "\(players)"], serviceType: Net.service)
        a.delegate = self; a.startAdvertisingPeer(); advertiser = a; state = .hosting
    }
    func search() {
        leave(); _ = open()
        let b = MCNearbyServiceBrowser(peer: me, serviceType: Net.service)
        b.delegate = self; b.startBrowsingForPeers(); browser = b; state = .searching
    }
    func join(_ f: Found) { guard let s = session else { return }; failed = false; host = f.peer; state = .connecting; browser?.invitePeer(f.peer, to: s, withContext: nil, timeout: 20) }
    /// The game begins: nobody else can come in.
    func close() { advertiser?.stopAdvertisingPeer() }
    func leave() {
        onMessage = nil; onLost = nil; early = []
        advertiser?.stopAdvertisingPeer(); advertiser = nil; browser?.stopBrowsingForPeers(); browser = nil
        session?.delegate = nil; session?.disconnect(); session = nil
        host = nil; guests = []; found = []; names = []; failed = false; state = .idle
    }
    func send(_ m: NetMsg, to p: MCPeerID? = nil) {
        guard let s = session, let to = p ?? host, s.connectedPeers.contains(to), let d = try? JSONEncoder().encode(m) else { return }
        try? s.send(d, toPeers: [to], with: .reliable)
    }
    /// Phones of one model have the same name since iOS 16, so repeated names get a number.
    var tableNames: [String] {
        var l: [String] = []
        for p in [me] + guests { var n = p.displayName, i = 2; while l.contains(n) { n = "\(p.displayName) \(i)"; i += 1 }; l.append(n) }
        return l
    }
    private func tellNames() { for g in guests { send(NetMsg(kind: .names, names: tableNames), to: g) } }
}

extension Net: MCSessionDelegate {
    func session(_ session: MCSession, peer: MCPeerID, didChange st: MCSessionState) {
        DispatchQueue.main.async {
            guard session === self.session else { return }
            if self.advertiser != nil {
                if st == .connected, !self.guests.contains(peer) { self.guests.append(peer); self.tellNames() }
                if st == .notConnected, self.guests.contains(peer) {
                    if let f = self.onLost { f(peer) }
                    self.guests.removeAll { $0 == peer }; self.tellNames()
                }
            } else if peer == self.host {
                if st == .connected { self.browser?.stopBrowsingForPeers(); self.state = .joined }
                if st == .notConnected {
                    if let f = self.onLost { f(peer) } else { self.host = nil; self.names = []; self.failed = true; self.state = .searching; self.browser?.startBrowsingForPeers() }
                }
            }
        }
    }
    func session(_ session: MCSession, didReceive data: Data, fromPeer peer: MCPeerID) {
        guard let m = try? JSONDecoder().decode(NetMsg.self, from: data) else { return }
        DispatchQueue.main.async {
            guard session === self.session else { return }
            if m.kind == .names { self.names = m.names ?? [] } else if let f = self.onMessage { f(peer, m) } else { self.early.append((peer, m)); self.objectWillChange.send() }
        }
    }
    /// A guest's screen opens the game when the first cards have come.
    var dealt: Bool { early.contains { $0.1.kind == .seen } }
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}
extension Net: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ a: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peer: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        DispatchQueue.main.async { let ok = a === self.advertiser && self.guests.count + 1 < self.seats; invitationHandler(ok, ok ? self.session : nil) }
    }
}
extension Net: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peer: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async {
            guard let v = Variant(rawValue: info?["v"] ?? "") else { return }
            self.found.removeAll { $0.peer == peer }
            self.found.append(Found(peer: peer, variant: v, players: Int(info?["n"] ?? "") ?? 2))
        }
    }
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peer: MCPeerID) { DispatchQueue.main.async { self.found.removeAll { $0.peer == peer } } }
}

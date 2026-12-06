import Foundation
import Network
import QuartzCore
import SwiftUI
import UIKit

/// Liaison Bluetooth avec le serveur PC + toutes les commandes (souris, clavier, manette…).
/// Tout s'exécute sur le fil principal.
final class RemoteClient: ObservableObject {
    enum Status { case bluetoothOff, unauthorized, waiting, authenticating, online }

    @Published private(set) var status: Status = .waiting
    @Published private(set) var serverName = ""
    @Published private(set) var latency: Int?
    @Published private(set) var powerAllowed = true
    @Published private(set) var gamepadAvailable = true
    @Published private(set) var saved: [SavedPC] = PCStore.load()
    @Published private(set) var nearby: [NearbyPC] = []
    @Published private(set) var mods: [String: Int] = ["ctrl": 0, "alt": 0, "shift": 0, "win": 0]
    @Published var pinRequest: NearbyPC?
    @Published var pinError: String?
    @Published var toast: String?
    @Published var liveKeyboard = false
    @Published var selectedTab = 0
    @Published var showPairing: Bool
    @Published var showSettings = false
    @Published private(set) var pcLocked = false
    @Published var askUnlockPin = false
    @Published private(set) var unlockPinError: String?
    @Published private(set) var hasSavedUnlockCode = false
    var padVibration = true
    var autoFaceID = true

    private let link = BluetoothLink()
    private let rumbler = Rumbler()
    private var active: UUID?
    private var activeName = ""
    private var hellos: [UUID: String] = [:]
    private var inbox: [String: Data] = [:]
    private var pendingX = 0.0
    private var pendingY = 0.0
    private var pendingV = 0
    private var pendingH = 0
    private var pendingPad: Data?
    private var ticker: Ticker?
    private var pingTimer: Timer?
    private var lastOfflineToast = Date.distantPast
    private var toastItem: DispatchWorkItem?
    private var gamepadActive = false
    private var lastReceived = Date()
    private let wifiMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
    private var onWifi = true
    private var offerFaceID = true // proposer Face ID à la prochaine info « PC verrouillé »
    private var faceIDInProgress = false
    private var pendingSecret: String?
    private var pendingFromVault = false

    init() {
        showPairing = PCStore.load().isEmpty
        link.onPower = { [weak self] power in self?.powerChanged(power) }
        link.onUnsubscribe = { [weak self] id in self?.centralGone(id) }
        link.onWrite = { [weak self] id, data in self?.received(id, data) }
        ticker = Ticker { [weak self] in self?.tick() ?? false }
        wifiMonitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            DispatchQueue.main.async { self?.onWifi = connected }
        }
        wifiMonitor.start(queue: DispatchQueue.global(qos: .utility))
    }

    // MARK: - PC courant

    var currentPC: SavedPC? {
        saved.first(where: { $0.name == activeName }) ?? saved.first
    }

    var currentName: String {
        status == .online ? serverName : (currentPC?.displayName ?? "PC")
    }

    // MARK: - Appairage

    func startPairing() {
        showPairing = true
        link.setAdvertising(true)
    }

    func cancelPairing() {
        guard !saved.isEmpty else { return }
        showPairing = false
        link.setAdvertising(active == nil)
    }

    /// Code PIN saisi pour un PC à portée.
    func pair(_ pc: NearbyPC, pin: String) {
        guard link.isConnected(pc.id) else {
            showToast("\(pc.name) n’est plus à portée.")
            return
        }
        if active != nil && active != pc.id { endSession() }
        active = pc.id
        activeName = pc.name
        status = .authenticating
        pinError = nil
        var d = Data([Wire.authPin])
        d.append(contentsOf: Array(pin.utf8))
        link.send(d, to: pc.id)
    }

    func forget(_ pc: SavedPC) {
        saved.removeAll { $0.name == pc.name }
        PCStore.save(saved)
        if pc.name == activeName && active != nil {
            active = nil
            endSession()
            status = .waiting
            link.setAdvertising(true)
        }
        if saved.isEmpty { startPairing() }
    }

    func removeSaved(at offsets: IndexSet) {
        offsets.map { saved[$0] }.forEach(forget)
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            link.setAdvertising(active == nil || showPairing)
            // Retour dans l'app alors que le PC est verrouillé : Face ID directement.
            if status == .online && pcLocked && autoFaceID {
                unlockWithFaceID(auto: true)
            } else {
                offerFaceID = true
            }
        case .background:
            releaseMods()
            if gamepadActive, status == .online, let id = active {
                pendingPad = nil
                link.send(GamepadState().encoded(), to: id) // manette au repos
            }
            rumbler.stop()
        default:
            break
        }
    }

    // MARK: - Événements Bluetooth

    private func powerChanged(_ power: BluetoothLink.Power) {
        switch power {
        case .on:
            if active == nil { status = .waiting }
            link.setAdvertising(active == nil || showPairing)
        case .off, .unsupported:
            status = .bluetoothOff
        case .unauthorized:
            status = .unauthorized
        case .unknown:
            break
        }
    }

    private func centralGone(_ id: UUID) {
        hellos[id] = nil
        nearby.removeAll { $0.id == id }
        if pinRequest?.id == id { pinRequest = nil }
        guard id == active else { return }
        active = nil
        endSession()
        status = .waiting
        link.setAdvertising(true)
        for other in hellos.keys where link.isConnected(other) {
            if tryTokenAuth(other) { break }
        }
    }

    private func endSession() {
        pingTimer?.invalidate()
        pingTimer = nil
        latency = nil
        pcLocked = false
        rumbler.stop()
        mods = mods.mapValues { _ in 0 }
        pendingX = 0
        pendingY = 0
        pendingV = 0
        pendingH = 0
        pendingPad = nil
        ticker?.stop()
    }

    /// Les messages du PC peuvent arriver en plusieurs morceaux : [type][suite?][données].
    private func received(_ id: UUID, _ raw: Data) {
        let bytes = [UInt8](raw)
        guard bytes.count >= 2 else { return }
        if id == active { lastReceived = Date() }
        let type = bytes[0]
        let key = "\(id.uuidString)-\(type)"
        var payload = inbox[key] ?? Data()
        payload.append(contentsOf: bytes[2...])
        if bytes[1] & 1 != 0 {
            inbox[key] = payload.count < 65536 ? payload : nil
            return
        }
        inbox[key] = nil
        handle(id, type, payload)
    }

    private func handle(_ id: UUID, _ type: UInt8, _ payload: Data) {
        let p = [UInt8](payload)
        switch type {
        case Wire.hello:
            let name = String(decoding: p, as: UTF8.self)
            hellos[id] = name
            if active == nil && tryTokenAuth(id) { return }
            if active != id && !nearby.contains(where: { $0.id == id }) {
                nearby.append(NearbyPC(id: id, name: name))
            }

        case Wire.authOK:
            guard id == active, p.count >= 16 else { return }
            let token = Data(p.prefix(16)).hexString
            var pc = saved.first(where: { $0.name == activeName }) ?? SavedPC(name: activeName, token: token)
            pc.token = token
            store(pc)
            nearby.removeAll { $0.id == id }
            serverName = activeName
            status = .online
            lastReceived = Date()
            showPairing = false
            pinRequest = nil
            pinError = nil
            link.setAdvertising(false)
            startPing()
            if gamepadActive { link.send(Data([Wire.padOn]), to: id) }
            offerFaceID = true // si le PC est verrouillé, Face ID sera proposé tout de suite
            refreshVaultState()

        case Wire.authFail:
            guard id == active else { return }
            let code = p.first ?? 1
            let name = activeName
            active = nil
            status = .waiting
            if code == 3, let i = saved.firstIndex(where: { $0.name == name }) {
                saved[i].token = ""
                PCStore.save(saved)
            }
            switch code {
            case 2: pinError = "Trop d’essais. Réessayez dans une minute."
            case 3: pinError = "\(name) demande un nouvel appairage (son code PIN a changé)."
            default: pinError = "Code PIN incorrect."
            }
            let pc = NearbyPC(id: id, name: name)
            if !nearby.contains(where: { $0.id == id }) { nearby.append(pc) }
            showPairing = true
            pinRequest = pc

        case Wire.rumble:
            if p.count >= 2 && padVibration && gamepadActive {
                rumbler.set(large: p[0], small: p[1])
            }

        case Wire.info:
            showToast(String(decoding: p, as: UTF8.self))

        case Wire.lockState:
            guard id == active else { return }
            let locked = (p.first ?? 0) != 0
            pcLocked = locked
            if locked && offerFaceID && autoFaceID {
                offerFaceID = false
                unlockWithFaceID(auto: true)
            }
            if !locked {
                offerFaceID = false
                askUnlockPin = false
            }

        case Wire.unlockResult:
            guard id == active else { return }
            unlockResult((p.first ?? 0) != 0)

        case Wire.heartbeat:
            // Un PC déjà appairé est toujours là alors qu'on l'avait perdu : on se réauthentifie.
            if active == nil && hellos[id] != nil { tryTokenAuth(id) }

        case Wire.pong:
            guard p.count >= 8 else { return }
            var sent: UInt64 = 0
            for i in 0..<8 { sent |= UInt64(p[i]) << (8 * UInt64(i)) }
            let now = UInt64(ProcessInfo.processInfo.systemUptime * 1000)
            if now >= sent { latency = max(1, Int(now - sent)) }

        case Wire.pcInfo:
            guard let obj = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] else { return }
            powerAllowed = (obj["power"] as? Bool) ?? true
            gamepadAvailable = (obj["gamepad"] as? Bool) ?? true
            if let i = saved.firstIndex(where: { $0.name == activeName }) {
                if let macs = obj["macs"] as? [String], !macs.isEmpty { saved[i].macs = macs }
                if let ips = obj["ips"] as? [String], !ips.isEmpty { saved[i].ips = ips }
                if let wolOK = obj["wol_ok"] as? Bool { saved[i].wolOK = wolOK }
                PCStore.save(saved)
            }

        default:
            break
        }
    }

    /// PC déjà appairé : connexion automatique avec son jeton, sans PIN.
    @discardableResult
    private func tryTokenAuth(_ id: UUID) -> Bool {
        guard let name = hellos[id], let pc = saved.first(where: { $0.name == name }),
              let token = Data(hex: pc.token), token.count == 16 else { return false }
        active = id
        activeName = name
        status = .authenticating
        var d = Data([Wire.authToken])
        d.append(token)
        link.send(d, to: id)
        return true
    }

    private func store(_ pc: SavedPC) {
        var pc = pc
        if let old = saved.first(where: { $0.name == pc.name }) {
            if pc.macs == nil { pc.macs = old.macs }
            if pc.ips == nil { pc.ips = old.ips }
        }
        saved.removeAll { $0.name == pc.name }
        saved.insert(pc, at: 0)
        PCStore.save(saved)
    }

    private func startPing() {
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.ping()
        }
        ping()
    }

    private func ping() {
        guard status == .online, let id = active else { return }
        if Date().timeIntervalSince(lastReceived) > 8 {
            // Le PC ne donne plus signe de vie (serveur arrêté, hors de portée…) : on le recherche.
            active = nil
            endSession()
            status = .waiting
            link.setAdvertising(true)
            return
        }
        var d = Data([Wire.ping])
        d.appendLE(UInt64(ProcessInfo.processInfo.systemUptime * 1000))
        link.send(d, to: id)
    }

    // MARK: - Envoi

    @discardableResult
    private func send(_ data: Data) -> Bool {
        guard status == .online, let id = active else {
            offlineToast()
            return false
        }
        flushCoalesced(force: true) // garde l'ordre : un clic arrive après le déplacement qui le précède
        link.send(data, to: id)
        return true
    }

    private func sendChunked(_ type: UInt8, _ payload: [UInt8]) -> Bool {
        guard status == .online, let id = active else {
            offlineToast()
            return false
        }
        flushCoalesced(force: true)
        let size = max(18, link.maxPayload(id) - 2)
        var i = 0
        repeat {
            let end = min(payload.count, i + size)
            var d = Data([type, end < payload.count ? 1 : 0])
            d.append(contentsOf: payload[i..<end])
            link.send(d, to: id)
            i = end
        } while i < payload.count
        return true
    }

    private func offlineToast() {
        if Date().timeIntervalSince(lastOfflineToast) > 2.5 {
            lastOfflineToast = Date()
            showToast("PC non connecté")
        }
    }

    func showToast(_ text: String) {
        toast = text
        toastItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + max(2.0, Double(text.count) / 16), execute: item)
    }

    // Les déplacements, la molette et la manette sont regroupés et envoyés à chaque image (60/120 Hz).
    private func tick() -> Bool {
        flushCoalesced(force: false)
        return hasPending
    }

    private var hasPending: Bool {
        abs(pendingX) * 16 >= 0.5 || abs(pendingY) * 16 >= 0.5 || pendingV != 0 || pendingH != 0 || pendingPad != nil
    }

    private func flushCoalesced(force: Bool) {
        guard status == .online, let id = active else {
            pendingX = 0
            pendingY = 0
            pendingV = 0
            pendingH = 0
            pendingPad = nil
            return
        }
        if !force && link.backlog(id) > 1 { return } // lien saturé : on continue d'accumuler
        let qx = Int16(clamping: Int((pendingX * 16).rounded()))
        let qy = Int16(clamping: Int((pendingY * 16).rounded()))
        if qx != 0 || qy != 0 {
            pendingX -= Double(qx) / 16
            pendingY -= Double(qy) / 16
            var d = Data([Wire.move])
            d.appendLE(qx)
            d.appendLE(qy)
            link.send(d, to: id)
        }
        if pendingV != 0 || pendingH != 0 {
            let v = Int16(clamping: pendingV)
            let h = Int16(clamping: pendingH)
            pendingV -= Int(v)
            pendingH -= Int(h)
            var d = Data([Wire.scroll])
            d.appendLE(v)
            d.appendLE(h)
            link.send(d, to: id)
        }
        if let pad = pendingPad {
            pendingPad = nil
            link.send(pad, to: id)
        }
    }

    // MARK: - Souris

    func move(_ dx: Double, _ dy: Double) {
        guard dx.isFinite, dy.isFinite, status == .online else { return }
        pendingX += dx
        pendingY += dy
        ticker?.start()
    }

    func scroll(v: Int, h: Int) {
        guard status == .online, v != 0 || h != 0 else { return }
        pendingV += v
        pendingH += h
        ticker?.start()
    }

    func click(_ button: String) {
        send(Data([Wire.click, Wire.buttonCode(button)]))
        afterAction()
    }

    func buttonDown(_ button: String) {
        send(Data([Wire.buttonDown, Wire.buttonCode(button)]))
    }

    func buttonUp(_ button: String) {
        send(Data([Wire.buttonUp, Wire.buttonCode(button)]))
        afterAction()
    }

    func zoom(_ steps: Int) {
        guard steps != 0 else { return }
        send(Data([Wire.zoom, UInt8(bitPattern: Int8(clamping: steps))]))
    }

    // MARK: - Clavier

    func key(_ k: String, mods extra: [String] = [], count: Int = 1) {
        var d = Data([Wire.key, UInt8(clamping: max(1, count)), Wire.modMask(extra)])
        d.append(contentsOf: Array(k.utf8))
        send(d)
        afterAction()
    }

    @discardableResult
    func text(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        let ok = sendChunked(Wire.text, Array(s.utf8))
        afterAction()
        return ok
    }

    /// Caractère tapé sur le clavier iOS en saisie directe.
    func typed(_ s: String) {
        if s == "\n" {
            key("enter")
        } else if cmdModActive && s.count == 1 {
            key(s.lowercased()) // ex. Ctrl + C
        } else {
            text(s)
        }
    }

    // MARK: - Déverrouillage avec Face ID

    /// Nom sous lequel le code PIN Windows de ce PC est rangé dans le trousseau.
    private var vaultKey: String? {
        let name = serverName.isEmpty ? (currentPC?.name ?? "") : serverName
        return name.isEmpty ? nil : name
    }

    private func refreshVaultState() {
        hasSavedUnlockCode = vaultKey.map { UnlockVault.has($0) } ?? false
    }

    /// Face ID, puis envoi du code enregistré. Sans code enregistré : saisie (une seule fois).
    func unlockWithFaceID(auto: Bool = false) {
        guard status == .online, let key = vaultKey else {
            if !auto { offlineToast() }
            return
        }
        guard !faceIDInProgress else { return }
        guard UnlockVault.has(key) else {
            unlockPinError = nil
            askUnlockPin = true
            return
        }
        faceIDInProgress = true
        UnlockVault.read(key, reason: "Déverrouiller \(key)") { [weak self] secret in
            guard let self = self else { return }
            self.faceIDInProgress = false
            if let secret = secret {
                self.sendUnlock(secret, fromVault: true)
            } else if !auto {
                // Face ID annulé ou indisponible : saisie manuelle
                self.unlockPinError = nil
                self.askUnlockPin = true
            }
        }
    }

    /// Code saisi à la main : il sera enregistré (protégé par Face ID) si le PC l'accepte.
    func submitUnlockPin(_ secret: String) {
        guard !secret.isEmpty else { return }
        sendUnlock(secret, fromVault: false)
    }

    func forgetUnlockCode() {
        if let key = vaultKey { UnlockVault.delete(key) }
        refreshVaultState()
    }

    private func sendUnlock(_ secret: String, fromVault: Bool) {
        pendingSecret = secret
        pendingFromVault = fromVault
        if sendChunked(Wire.unlock, Array(secret.utf8)) {
            showToast("Déverrouillage en cours…")
        }
    }

    private func unlockResult(_ ok: Bool) {
        let key = vaultKey
        if ok {
            if let secret = pendingSecret, !pendingFromVault, let key = key {
                UnlockVault.save(secret, for: key)
                showToast("PC déverrouillé. Code enregistré : la prochaine fois, Face ID suffira.")
            } else {
                showToast("PC déverrouillé")
            }
        } else {
            if pendingFromVault, let key = key { UnlockVault.delete(key) } // code Windows changé
            unlockPinError = "Le PC a refusé ce code. Entrez votre code PIN Windows."
            askUnlockPin = true
        }
        pendingSecret = nil
        refreshVaultState()
    }

    func power(_ action: String) {
        var d = Data([Wire.power])
        d.append(contentsOf: Array(action.utf8))
        send(d)
    }

    @discardableResult
    func openURL(_ url: String) -> Bool {
        sendChunked(Wire.url, Array(url.utf8))
    }

    // MARK: - Modificateurs (0 = relâché, 1 = une fois, 2 = verrouillé)

    var cmdModActive: Bool {
        (mods["ctrl"] ?? 0) > 0 || (mods["alt"] ?? 0) > 0 || (mods["win"] ?? 0) > 0
    }

    func tapMod(_ m: String) {
        switch mods[m] ?? 0 {
        case 0:
            if sendKeyEdge(Wire.keyDown, m) { mods[m] = 1 }
        case 1:
            mods[m] = 2
        default:
            mods[m] = 0
            sendKeyEdge(Wire.keyUp, m)
        }
    }

    @discardableResult
    private func sendKeyEdge(_ type: UInt8, _ name: String) -> Bool {
        var d = Data([type])
        d.append(contentsOf: Array(name.utf8))
        return send(d)
    }

    func afterAction() {
        for (m, state) in mods where state == 1 {
            mods[m] = 0
            sendKeyEdge(Wire.keyUp, m)
        }
    }

    private func releaseMods() {
        if status == .online {
            for (m, state) in mods where state > 0 { sendKeyEdge(Wire.keyUp, m) }
        }
        mods = mods.mapValues { _ in 0 }
    }

    // MARK: - Manette Xbox

    func gamepadOn() {
        gamepadActive = true
        if status == .online, let id = active {
            link.send(Data([Wire.padOn]), to: id)
        }
    }

    func gamepadOff() {
        guard gamepadActive else { return }
        gamepadActive = false
        rumbler.stop()
        pendingPad = nil
        if status == .online, let id = active {
            link.send(GamepadState().encoded(), to: id)
            link.send(Data([Wire.padOff]), to: id)
        }
    }

    func updateGamepad(_ state: GamepadState) {
        guard gamepadActive, status == .online else { return }
        pendingPad = state.encoded()
        ticker?.start()
    }

    // MARK: - Allumer le PC (Wake-on-LAN, par le Wi-Fi)

    var canWake: Bool { !(currentPC?.macs ?? []).isEmpty }

    /// Le PC peut-il être réveillé à distance ? (nil : inconnu)
    var wakeSupported: Bool? { currentPC?.wolOK }

    func wake(_ pc: SavedPC? = nil) {
        // PC connecté (écran éteint par PadRemote) : on rallume l'écran par le Bluetooth.
        if status == .online && (pc == nil || pc?.name == activeName) {
            power("display_on")
            Haptics.click()
            showToast("Écran du PC rallumé")
            return
        }
        guard let pc = pc ?? currentPC, let macs = pc.macs, !macs.isEmpty else {
            showToast("Connectez-vous une fois au PC allumé pour activer « Allumer le PC ».")
            return
        }
        guard onWifi else {
            showToast("Le PC est hors de portée. Pour le réveiller, connectez l’iPhone au même Wi-Fi que lui.")
            return
        }
        var hosts: [String?] = (pc.ips ?? []).map { $0 }
        if hosts.isEmpty { hosts = [nil] }
        DispatchQueue.global(qos: .userInitiated).async {
            for _ in 0..<3 {
                for host in hosts { WakeOnLan.send(macs: macs, host: host) }
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        Haptics.click()
        if pc.wolOK == false {
            showToast("Signal envoyé, mais \(pc.displayName) ne peut être réveillé qu’avec un câble Ethernet (sa carte Wi-Fi ne le permet pas). Sinon, touchez le PC.")
        } else {
            showToast("Signal de réveil envoyé à \(pc.displayName) (Wi-Fi)")
        }
    }
}

/// Appelle `step` à chaque image tant qu'il renvoie true.
final class Ticker: NSObject {
    private var link: CADisplayLink?
    private let step: () -> Bool

    init(_ step: @escaping () -> Bool) {
        self.step = step
        super.init()
    }

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(fire))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func fire() {
        if !step() { stop() }
    }
}

/// Retour de force de la manette : vibrations de l'iPhone tant que le jeu fait vibrer.
final class Rumbler {
    private var timer: Timer?
    private var strength: CGFloat = 0
    private let generator = UIImpactFeedbackGenerator(style: .heavy)

    func set(large: UInt8, small: UInt8) {
        strength = CGFloat(max(large, small)) / 255
        if strength > 0.03 { start() } else { stop() }
    }

    private func start() {
        guard timer == nil else { return }
        generator.prepare()
        timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.generator.impactOccurred(intensity: max(0.25, min(1, self.strength)))
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

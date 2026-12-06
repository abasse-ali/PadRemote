import Foundation

/// Un PC appairé en Bluetooth (le jeton remplace le code PIN aux connexions suivantes).
struct SavedPC: Codable, Equatable, Identifiable {
    var name: String
    var token: String
    /// Adresses MAC et IP du PC, pour « Allumer le PC » (réveil par le Wi-Fi).
    var macs: [String]? = nil
    var ips: [String]? = nil
    /// false : aucune carte réseau du PC ne sait le réveiller (fréquent en Wi-Fi sur les portables).
    var wolOK: Bool? = nil

    var id: String { name }
    var displayName: String { name.isEmpty ? "PC" : name }
}

/// Un PC à portée Bluetooth, pas encore authentifié.
struct NearbyPC: Identifiable, Equatable {
    let id: UUID
    let name: String
}

enum PCStore {
    private static let listKey = "pcs.bluetooth"

    static func load() -> [SavedPC] {
        guard let data = UserDefaults.standard.data(forKey: listKey),
              let list = try? JSONDecoder().decode([SavedPC].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [SavedPC]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: listKey)
        }
    }
}

/// Réglages de l'app, enregistrés automatiquement.
final class AppSettings: ObservableObject {
    private static let store = UserDefaults.standard

    @Published var sens: Double { didSet { Self.store.set(sens, forKey: "sens") } }
    @Published var accel: Double { didSet { Self.store.set(accel, forKey: "accel") } }
    @Published var tapToClick: Bool { didSet { Self.store.set(tapToClick, forKey: "tap") } }
    @Published var longPressDrag: Bool { didSet { Self.store.set(longPressDrag, forKey: "longpress") } }
    @Published var scrollSpeed: Double { didSet { Self.store.set(scrollSpeed, forKey: "scroll") } }
    @Published var natural: Bool { didSet { Self.store.set(natural, forKey: "natural") } }
    @Published var smooth: Bool { didSet { Self.store.set(smooth, forKey: "smooth") } }
    @Published var inertia: Bool { didSet { Self.store.set(inertia, forKey: "inertia") } }
    @Published var strip: Bool { didSet { Self.store.set(strip, forKey: "strip") } }
    @Published var haptics: Bool {
        didSet {
            Self.store.set(haptics, forKey: "haptic")
            Haptics.enabled = haptics
        }
    }
    // Manette
    @Published var padGyro: Bool { didSet { Self.store.set(padGyro, forKey: "padGyro") } }
    @Published var padGyroSens: Double { didSet { Self.store.set(padGyroSens, forKey: "padGyroSens") } }
    @Published var padVibration: Bool { didSet { Self.store.set(padVibration, forKey: "padVibration") } }
    @Published var padGyroInvert: Bool { didSet { Self.store.set(padGyroInvert, forKey: "padGyroInvert") } }
    // Air Mouse
    @Published var airMouse: Bool { didSet { Self.store.set(airMouse, forKey: "airMouse") } }
    @Published var airSens: Double { didSet { Self.store.set(airSens, forKey: "airSens") } }
    @Published var airAlways: Bool { didSet { Self.store.set(airAlways, forKey: "airAlways") } }
    /// Face ID proposé automatiquement à l'ouverture de l'app quand le PC est verrouillé.
    @Published var autoFaceID: Bool { didSet { Self.store.set(autoFaceID, forKey: "autoFaceID") } }

    init() {
        let d = Self.store
        d.register(defaults: [
            "sens": 1.5, "accel": 0.6, "tap": true, "longpress": false, "scroll": 1.0,
            "natural": true, "smooth": true, "inertia": true, "strip": true, "haptic": true,
            "padGyro": false, "padGyroSens": 1.0, "padVibration": true, "padGyroInvert": false,
            "airMouse": false, "airSens": 1.0, "airAlways": false, "autoFaceID": true,
        ])
        sens = d.double(forKey: "sens")
        accel = d.double(forKey: "accel")
        tapToClick = d.bool(forKey: "tap")
        longPressDrag = d.bool(forKey: "longpress")
        scrollSpeed = d.double(forKey: "scroll")
        natural = d.bool(forKey: "natural")
        smooth = d.bool(forKey: "smooth")
        inertia = d.bool(forKey: "inertia")
        strip = d.bool(forKey: "strip")
        haptics = d.bool(forKey: "haptic")
        padGyro = d.bool(forKey: "padGyro")
        padGyroSens = d.double(forKey: "padGyroSens")
        padVibration = d.bool(forKey: "padVibration")
        padGyroInvert = d.bool(forKey: "padGyroInvert")
        airMouse = d.bool(forKey: "airMouse")
        airSens = d.double(forKey: "airSens")
        airAlways = d.bool(forKey: "airAlways")
        autoFaceID = d.bool(forKey: "autoFaceID")
        Haptics.enabled = haptics
    }
}

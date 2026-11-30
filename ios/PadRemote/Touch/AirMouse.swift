import CoreMotion
import Foundation

/// Air Mouse : la rotation de l'iPhone déplace le curseur, comme un pointeur laser.
///
/// La rotation mesurée par le gyroscope est ramenée au repère du monde grâce à la gravité :
/// tourner à gauche / à droite (autour de la verticale) déplace le curseur horizontalement,
/// incliner vers le haut / le bas le déplace verticalement, quelle que soit la tenue de l'iPhone.
final class AirMouse {
    weak var client: RemoteClient?
    var settings: AppSettings?

    /// Vrai pendant que le pouce est posé sur le pavé (ou en permanence en mode « toujours actif »).
    var engaged = false {
        didSet { if engaged && !oldValue { travel = 0 } }
    }

    /// Rotation totale (radians) depuis que le pouce s'est posé : sert à distinguer un clic d'un déplacement.
    private(set) var travel = 0.0

    private let motion = CMMotionManager()
    private var lastTimestamp: TimeInterval = 0

    var isRunning: Bool { motion.isDeviceMotionActive }

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        lastTimestamp = 0
        motion.deviceMotionUpdateInterval = 1.0 / 100.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self = self, let m = data else { return }
            self.process(m)
        }
    }

    func stop() {
        if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
        engaged = false
    }

    private func process(_ m: CMDeviceMotion) {
        let dt = lastTimestamp == 0 ? 0.01 : min(0.05, max(0.001, m.timestamp - lastTimestamp))
        lastTimestamp = m.timestamp
        guard let s = settings, s.airMouse, engaged || s.airAlways else { return }

        // Verticale (vers le haut) dans le repère de l'iPhone
        var ux = -m.gravity.x
        var uy = -m.gravity.y
        var uz = -m.gravity.z
        let ul = (ux * ux + uy * uy + uz * uz).squareRoot()
        guard ul > 0.1 else { return }
        ux /= ul
        uy /= ul
        uz /= ul

        // Direction pointée : le haut de l'iPhone, ou son dos s'il est tenu presque droit
        var px = 0.0
        var py = 1.0
        var pz = 0.0
        if abs(uy) > 0.8 {
            px = 0
            py = 0
            pz = -1
        }

        // Axe d'inclinaison = direction pointée × verticale
        var ax = py * uz - pz * uy
        var ay = pz * ux - px * uz
        var az = px * uy - py * ux
        let al = (ax * ax + ay * ay + az * az).squareRoot()
        guard al > 0.05 else { return }
        ax /= al
        ay /= al
        az /= al

        let r = m.rotationRate
        let yaw = r.x * ux + r.y * uy + r.z * uz   // > 0 : l'iPhone tourne vers la gauche
        let pitch = r.x * ax + r.y * ay + r.z * az // > 0 : l'iPhone pointe plus haut

        // Zone morte (tremblements de la main) puis accélération douce
        let deadZone = 0.02
        func clean(_ v: Double) -> Double {
            abs(v) < deadZone ? 0 : v - (v > 0 ? deadZone : -deadZone)
        }
        let speed = (yaw * yaw + pitch * pitch).squareRoot()
        travel += speed * dt
        let gain = 1500.0 * s.airSens * (1 + min(speed, 3) * 0.35) // pixels par radian
        let dx = -clean(yaw) * dt * gain
        let dy = -clean(pitch) * dt * gain
        if dx != 0 || dy != 0 {
            client?.move(dx, dy)
        }
    }
}

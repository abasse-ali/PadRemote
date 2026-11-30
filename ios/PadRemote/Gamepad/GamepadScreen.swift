import CoreMotion
import SwiftUI
import UIKit

/// Visée au gyroscope : la rotation de l'iPhone pilote le stick droit.
final class GyroAim {
    var onUpdate: ((CGPoint) -> Void)?
    private let motion = CMMotionManager()
    private var sensitivity = 1.0
    private var invertY = false
    private var smoothed = CGPoint.zero

    func start(sensitivity: Double, invertY: Bool) {
        self.sensitivity = sensitivity
        self.invertY = invertY
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 100.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self = self, let rate = data?.rotationRate else { return }
            // En paysage, l'axe x de l'iPhone est vertical (gauche/droite) et l'axe y horizontal (haut/bas).
            let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
            let sign: Double = scene?.interfaceOrientation == .landscapeLeft ? 1 : -1
            let right = sign * rate.x
            var up = sign * rate.y
            if self.invertY { up = -up }
            let target = CGPoint(x: self.shape(right), y: -self.shape(up))
            self.smoothed = CGPoint(x: self.smoothed.x * 0.4 + target.x * 0.6,
                                    y: self.smoothed.y * 0.4 + target.y * 0.6)
            self.onUpdate?(self.smoothed)
        }
    }

    func stop() {
        if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
        smoothed = .zero
        onUpdate?(.zero)
    }

    private func shape(_ radiansPerSecond: Double) -> Double {
        guard abs(radiansPerSecond) >= 0.04 else { return 0 } // évite la dérive au repos
        return max(-1, min(1, radiansPerSecond * sensitivity * 0.45))
    }
}

/// Orientation de l'app : portrait partout, paysage pour la manette.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationMask
    }
}

enum Orientation {
    static func lock(_ mask: UIInterfaceOrientationMask) {
        AppDelegate.orientationMask = mask
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}

/// Écran plein écran de la manette Xbox.
struct GamepadScreen: View {
    @EnvironmentObject private var client: RemoteClient
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var gyro = GyroAim()

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            GamepadView(gyro: gyro) { state in
                client.updateGamepad(state)
            }
            .ignoresSafeArea()

            HStack(spacing: 10) {
                Circle()
                    .fill(client.status == .online ? Theme.ok : Theme.bad)
                    .frame(width: 8, height: 8)
                Text(client.status == .online ? client.currentName : "PC non connecté")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Button {
                    settings.padGyro.toggle()
                } label: {
                    Image(systemName: "gyroscope")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 42, height: 32)
                        .background(Capsule().fill(settings.padGyro ? Theme.accent : Theme.surface3))
                }
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 42, height: 32)
                        .background(Capsule().fill(Theme.surface3))
                }
            }
            .foregroundStyle(.white)
            .padding(.top, 6)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            Orientation.lock(.landscape)
            client.padVibration = settings.padVibration
            client.gamepadOn()
            applyGyro()
        }
        .onDisappear {
            gyro.stop()
            client.gamepadOff()
            Orientation.lock(.portrait)
        }
        .onChange(of: settings.padGyro) { _, _ in applyGyro() }
        .onChange(of: settings.padGyroSens) { _, _ in applyGyro() }
        .onChange(of: settings.padGyroInvert) { _, _ in applyGyro() }
    }

    private func applyGyro() {
        if settings.padGyro {
            gyro.stop()
            gyro.start(sensitivity: settings.padGyroSens, invertY: settings.padGyroInvert)
        } else {
            gyro.stop()
        }
    }
}

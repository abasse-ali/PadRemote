import SwiftUI

@main
struct PadRemoteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var client = RemoteClient()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(client)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var client: RemoteClient
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if client.showPairing {
                ConnectView()
            } else {
                MainView()
            }
        }
        .overlay(alignment: .top) {
            if let message = client.toast {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.1)))
                    .padding(.top, 54)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: client.toast)
        .onAppear {
            client.padVibration = settings.padVibration
            client.autoFaceID = settings.autoFaceID
        }
        .onChange(of: settings.autoFaceID) { _, on in client.autoFaceID = on }
        .onChange(of: scenePhase) { _, phase in client.scenePhaseChanged(phase) }
    }
}

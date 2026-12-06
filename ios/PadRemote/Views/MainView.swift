import SwiftUI

struct MainView: View {
    @EnvironmentObject private var client: RemoteClient
    @EnvironmentObject private var settings: AppSettings
    @State private var unlockCode = ""

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader()
            if client.status == .online && client.pcLocked {
                Button {
                    client.unlockWithFaceID()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                        Text("PC verrouillé")
                            .fontWeight(.semibold)
                        Spacer()
                        Label("Déverrouiller", systemImage: "faceid")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent.opacity(0.22)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.accent.opacity(0.6), lineWidth: 1))
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            }
            TabView(selection: $client.selectedTab) {
                MouseTab()
                    .tabItem { Label("Souris", systemImage: "computermouse") }
                    .tag(0)
                KeysTab()
                    .tabItem { Label("Clavier", systemImage: "keyboard") }
                    .tag(1)
                GamepadTab()
                    .tabItem { Label("Manette", systemImage: "gamecontroller") }
                    .tag(2)
                MediaTab()
                    .tabItem { Label("Médias", systemImage: "play.circle") }
                    .tag(3)
                ShortcutsTab()
                    .tabItem { Label("Raccourcis", systemImage: "bolt") }
                    .tag(4)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .sheet(isPresented: $client.showSettings) {
            NavigationStack {
                SettingsTab()
                    .navigationTitle("Réglages")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("OK") { client.showSettings = false }
                        }
                    }
            }
            .environmentObject(client)
            .environmentObject(settings)
            .preferredColorScheme(.dark)
        }
        .alert("Code PIN Windows", isPresented: $client.askUnlockPin) {
            SecureField("Code PIN Windows", text: $unlockCode)
            Button("Annuler", role: .cancel) { unlockCode = "" }
            Button("Déverrouiller") {
                client.submitUnlockPin(unlockCode)
                unlockCode = ""
            }
        } message: {
            Text(client.unlockPinError
                 ?? "À saisir une seule fois : il sera gardé dans le trousseau de cet iPhone, protégé par Face ID.")
        }
    }
}

struct StatusHeader: View {
    @EnvironmentObject private var client: RemoteClient

    private var color: Color {
        switch client.status {
        case .online: return Theme.ok
        case .authenticating, .waiting: return Theme.warn
        case .bluetoothOff, .unauthorized: return Theme.bad
        }
    }

    private var title: String {
        switch client.status {
        case .online: return client.serverName.isEmpty ? "Connecté" : client.serverName
        case .authenticating: return "Connexion à \(client.currentName)…"
        case .waiting: return "Recherche de \(client.currentName)…"
        case .bluetoothOff: return "Bluetooth désactivé"
        case .unauthorized: return "Bluetooth non autorisé"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
                .background(Circle().fill(color.opacity(0.22)).frame(width: 17, height: 17))
            Text(title)
                .font(.headline)
                .lineLimit(1)
            Spacer()
            if client.status == .online, let ms = client.latency {
                Label("\(ms) ms", systemImage: "dot.radiowaves.left.and.right")
                    .labelStyle(.titleAndIcon)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.muted)
            }
            Menu {
                Button {
                    client.showSettings = true
                } label: {
                    Label("Réglages", systemImage: "slider.horizontal.3")
                }
                Button {
                    client.wake()
                } label: {
                    Label("Allumer le PC (Wi-Fi)", systemImage: "power")
                }
                Button {
                    client.startPairing()
                } label: {
                    Label("Appairer un autre PC", systemImage: "plus.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 36, height: 36)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }
}

import SwiftUI
import UIKit

/// Appairage Bluetooth : le PC (serveur lancé) se connecte tout seul à l'iPhone, on confirme avec le code PIN.
struct ConnectView: View {
    @EnvironmentObject private var client: RemoteClient
    @State private var pinInput = ""
    @State private var pinTarget: NearbyPC?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(colors: [Theme.accent, Theme.accent2],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                        Text("Pavé tactile, clavier, télécommande et manette Xbox pour votre PC, par Bluetooth.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color.clear)

                if client.status == .bluetoothOff {
                    Section {
                        Label("Activez le Bluetooth de l’iPhone (Centre de contrôle).",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.warn)
                    }
                }
                if client.status == .unauthorized {
                    Section {
                        Label("PadRemote n’a pas accès au Bluetooth.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.warn)
                        Button("Ouvrir les Réglages") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }

                Section {
                    if client.nearby.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("En attente d’un PC…")
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    ForEach(client.nearby) { pc in
                        Button {
                            client.pinRequest = pc
                        } label: {
                            row(icon: "desktopcomputer", title: pc.name, detail: "Touchez pour appairer avec le code PIN")
                        }
                    }
                } header: {
                    Text("PC à proximité")
                } footer: {
                    Text("Sur le PC : lancez Demarrer_PadRemote.bat, Bluetooth activé. Gardez cette app ouverte, l’iPhone à moins de 10 mètres : le PC apparaît ici en quelques secondes.")
                }

                if !client.saved.isEmpty {
                    Section {
                        ForEach(client.saved) { pc in
                            row(icon: "checkmark.seal.fill", title: pc.displayName,
                                detail: "Appairé : connexion automatique", chevron: false)
                                .contextMenu {
                                    if !(pc.macs ?? []).isEmpty {
                                        Button {
                                            client.wake(pc)
                                        } label: {
                                            Label("Allumer le PC (Wi-Fi)", systemImage: "power")
                                        }
                                    }
                                    Button(role: .destructive) {
                                        client.forget(pc)
                                    } label: {
                                        Label("Oublier ce PC", systemImage: "trash")
                                    }
                                }
                        }
                        .onDelete { client.removeSaved(at: $0) }
                    } header: {
                        Text("PC appairés")
                    } footer: {
                        Text("Appui long : allumer ou oublier un PC.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("PadRemote")
            .toolbar {
                if !client.saved.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fermer") { client.cancelPairing() }
                    }
                }
            }
        }
        .onChange(of: client.pinRequest) { _, request in
            if let request = request {
                pinTarget = request
                pinInput = ""
            }
        }
        .alert("Appairer \(pinTarget?.name ?? "le PC")", isPresented: Binding(
            get: { client.pinRequest != nil },
            set: { if !$0 { client.pinRequest = nil } }
        )) {
            TextField("Code PIN", text: $pinInput)
                .keyboardType(.numberPad)
            Button("Annuler", role: .cancel) {}
            Button("Appairer") {
                if let pc = pinTarget, !pinInput.isEmpty {
                    client.pair(pc, pin: pinInput)
                }
            }
        } message: {
            Text(client.pinError ?? "Entrez le code PIN affiché dans la fenêtre PadRemote du PC.")
        }
    }

    private func row(icon: String, title: String, detail: String, chevron: Bool = true) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(Theme.accent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.white)
                    .fontWeight(.semibold)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.vertical, 4)
    }
}

import SwiftUI

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value))
                    .foregroundStyle(Theme.muted)
                    .monospacedDigit()
            }
            Slider(value: $value, in: range, step: step)
        }
        .padding(.vertical, 2)
    }
}

struct SettingsTab: View {
    @EnvironmentObject private var client: RemoteClient
    @EnvironmentObject private var settings: AppSettings
    @State private var confirmForget = false

    var body: some View {
        Form {
            Section("Connexion") {
                LabeledContent("PC", value: client.currentName)
                LabeledContent("Liaison", value: client.status == .online ? "Bluetooth" : "Non connecté")
                LabeledContent("Latence", value: client.latency.map { "\($0) ms" } ?? "—")
                Button("Appairer un autre PC") {
                    client.showSettings = false
                    client.startPairing()
                }
                if client.currentPC != nil {
                    Button("Oublier ce PC", role: .destructive) { confirmForget = true }
                }
            }

            Section {
                Toggle("Face ID automatique quand le PC est verrouillé", isOn: $settings.autoFaceID)
                if client.hasSavedUnlockCode {
                    Button("Oublier le code PIN Windows enregistré", role: .destructive) {
                        client.forgetUnlockCode()
                    }
                }
            } header: {
                Text("Déverrouillage du PC")
            } footer: {
                Text("Votre code PIN Windows est saisi une seule fois, puis gardé dans le trousseau de cet iPhone, protégé par Face ID. Nécessite le service de déverrouillage sur le PC.")
            }

            Section {
                Toggle("Activer l’Air Mouse", isOn: $settings.airMouse)
                SliderRow(title: "Sensibilité", value: $settings.airSens, range: 0.3...3, step: 0.1) {
                    String(format: "%.1f×", $0)
                }
                Toggle("Toujours actif (sans garder le pouce posé)", isOn: $settings.airAlways)
            } header: {
                Text("Air Mouse")
            } footer: {
                Text("Pointez l’iPhone vers l’écran comme un pointeur laser : tournez-le à gauche ou à droite, inclinez-le vers le haut ou le bas.")
            }

            Section("Manette Xbox") {
                Toggle("Viser avec le gyroscope", isOn: $settings.padGyro)
                SliderRow(title: "Sensibilité du gyroscope", value: $settings.padGyroSens, range: 0.3...3, step: 0.1) {
                    String(format: "%.1f×", $0)
                }
                Toggle("Inverser haut / bas (gyroscope)", isOn: $settings.padGyroInvert)
                Toggle("Vibrations (retour de force du jeu)", isOn: $settings.padVibration)
            }

            Section("Pavé tactile") {
                SliderRow(title: "Vitesse du curseur", value: $settings.sens, range: 0.4...4, step: 0.1) {
                    String(format: "%.1f×", $0)
                }
                SliderRow(title: "Accélération", value: $settings.accel, range: 0...1.5, step: 0.05) {
                    "\(Int(($0 * 100).rounded())) %"
                }
                Toggle("Toucher pour cliquer", isOn: $settings.tapToClick)
                Toggle("Appui long pour glisser", isOn: $settings.longPressDrag)
            }

            Section("Défilement") {
                SliderRow(title: "Vitesse de défilement", value: $settings.scrollSpeed, range: 0.3...3, step: 0.1) {
                    String(format: "%.1f×", $0)
                }
                Toggle("Défilement naturel (comme l’iPhone)", isOn: $settings.natural)
                Toggle("Défilement fluide (sinon par crans)", isOn: $settings.smooth)
                Toggle("Inertie après le geste", isOn: $settings.inertia)
                Toggle("Molette sur le bord droit", isOn: $settings.strip)
            }

            Section("Général") {
                Toggle("Retour haptique", isOn: $settings.haptics)
            }

            Section("Gestes") {
                VStack(alignment: .leading, spacing: 6) {
                    helpLine("1 doigt", "déplacer · toucher = clic · 2 touchers = double-clic")
                    helpLine("Toucher puis glisser", "sélectionner, glisser-déposer")
                    helpLine("2 doigts", "défiler · toucher = clic droit · pincer = zoom")
                    helpLine("3 doigts", "toucher = clic milieu · ↑ vue des tâches · ↓ bureau · ←/→ app précédente")
                    helpLine("Bouton Gauche maintenu", "+ un doigt sur le pavé = glisser-déposer")
                    helpLine("Modificateurs", "1 toucher = pour la prochaine touche ou le prochain clic, 2 = verrouillé")
                }
                .font(.footnote)
                .padding(.vertical, 4)
            }

            Section {
                EmptyView()
            } footer: {
                Text("PadRemote 2.5.1 · Bluetooth · le serveur doit tourner sur le PC (Demarrer_PadRemote.bat).")
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
        .scrollContentBackground(.hidden)
        .confirmationDialog("Oublier ce PC ? Il faudra le réappairer avec son code PIN.",
                            isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Oublier", role: .destructive) {
                if let pc = client.currentPC {
                    client.showSettings = false
                    client.forget(pc)
                }
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    private func helpLine(_ bold: String, _ rest: String) -> some View {
        (Text(bold).fontWeight(.semibold) + Text(" : " + rest).foregroundColor(Theme.muted))
    }
}

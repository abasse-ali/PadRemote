import SwiftUI

struct GamepadTab: View {
    @EnvironmentObject private var client: RemoteClient
    @EnvironmentObject private var settings: AppSettings
    @State private var showPad = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 12) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 54))
                        .foregroundStyle(
                            LinearGradient(colors: [Theme.accent, Theme.accent2],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                    Text("Manette Xbox")
                        .font(.title2.bold())
                    Text("Le PC voit une vraie manette Xbox 360 : jeux, Steam, émulateurs… Tenez l’iPhone à l’horizontale.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                    KeyButton(title: "Lancer la manette", icon: "play.fill",
                              look: .cap(height: 52, fill: Theme.accent, stroke: .clear)) {
                        showPad = true
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .card(padding: 18)
                .padding(.top, 6)

                if !client.gamepadAvailable {
                    Label("Le pilote ViGEmBus est absent sur le PC : la manette ne peut pas être créée.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.warn)
                        .card(padding: 12)
                }

                SectionTitle(title: "Options")
                VStack(spacing: 10) {
                    Toggle("Viser avec le gyroscope", isOn: $settings.padGyro)
                    if settings.padGyro {
                        SliderRow(title: "Sensibilité du gyroscope", value: $settings.padGyroSens,
                                  range: 0.3...3, step: 0.1) { String(format: "%.1f×", $0) }
                        Toggle("Inverser haut / bas", isOn: $settings.padGyroInvert)
                    }
                    Toggle("Vibrations (retour de force du jeu)", isOn: $settings.padVibration)
                }
                .card(padding: 14)

                SectionTitle(title: "Commandes")
                VStack(alignment: .leading, spacing: 6) {
                    help("Sticks", "posez le pouce n’importe où sur la moitié gauche (stick gauche) ou droite (stick droit) de l’écran")
                    help("A B X Y", "glissez d’un bouton à l’autre sans lever le doigt")
                    help("L3 / R3", "petits boutons en bas au centre (clic des sticks)")
                    help("Gyroscope", "bouton en haut de la manette : la rotation de l’iPhone pilote le stick droit")
                }
                .font(.footnote)
                .card(padding: 14)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .onChange(of: settings.padVibration) { _, on in client.padVibration = on }
        .fullScreenCover(isPresented: $showPad) {
            GamepadScreen()
                .environmentObject(client)
                .environmentObject(settings)
        }
    }

    private func help(_ bold: String, _ rest: String) -> some View {
        (Text(bold).fontWeight(.semibold) + Text(" : " + rest).foregroundColor(Theme.muted))
    }
}

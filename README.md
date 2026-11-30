# PadRemote : souris, clavier, télécommande et manette Xbox pour PC, par Bluetooth

Application **iOS native** (SwiftUI + UIKit) qui transforme l'iPhone en **pavé tactile multi-touch**, **clavier**, **télécommande multimédia**, **panneau de raccourcis** et **manette Xbox** pour un PC Windows. La connexion se fait **uniquement en Bluetooth** : pas d'adresse IP, pas de Wi-Fi, pas de pare-feu à configurer.

## Comment ça marche

```
iPhone (app PadRemote)  ── Bluetooth Low Energy ──>  PC Windows (serveur PadRemote)
  périphérique BLE                                     - souris et clavier : SendInput
  service « PadRemote »                                - manette : Xbox 360 virtuelle (ViGEmBus)
```

iOS interdit aux apps de se présenter comme une vraie souris, un clavier ou une manette Bluetooth. L'app se présente donc comme un périphérique Bluetooth Low Energy, et le serveur PC, qui la trouve et s'y connecte tout seul, exécute les commandes reçues. Pour la manette, le serveur crée une **manette Xbox 360 virtuelle** : Windows, Steam et les jeux la voient comme une vraie manette, vibrations comprises.

## 1. Installer le serveur sur le PC (une fois)

1. Double-cliquez sur `Installer.bat` : il installe le module Bluetooth Python (`bleak`).
2. Pour la manette, le pilote **ViGEmBus** doit être installé (https://github.com/nefarius/ViGEmBus/releases). `Installer.bat` indique s'il est présent.
3. Lancez `Demarrer_PadRemote.bat`. La fenêtre affiche le **code PIN d'appairage**. Le Bluetooth du PC doit être activé.
4. Pour démarrer automatiquement avec Windows, en arrière-plan : `Demarrage_auto_activer.bat`.

## 2. Installer l'app sur l'iPhone

L'app est compilée automatiquement sur un Mac de GitHub Actions (onglet **Actions** du dépôt → artefact **PadRemote-ipa**, ou `gh run download --repo abasse-ali/PadRemote -n PadRemote-ipa`).

Installez l'IPA avec **Sideloadly** depuis Windows :

1. Glissez l'IPA dans Sideloadly, entrez votre identifiant Apple, puis cliquez sur **Start**.
2. Sur l'iPhone, activez **Réglages → Confidentialité et sécurité → Mode développeur**.
3. Puis allez dans **Réglages → Général → VPN et gestion de l'appareil** et touchez **Faire confiance**.

Avec un identifiant Apple gratuit, l'app fonctionne 7 jours avant de devoir être réinstallée, et un iPhone ne peut en avoir que 3 de ce type. Un compte développeur payant porte la durée à 1 an.

## 3. Appairer l'iPhone et le PC (une fois)

1. Serveur lancé sur le PC, ouvrez l'app et **autorisez le Bluetooth**.
2. Gardez l'app ouverte près du PC (moins de 10 m) : le PC apparaît dans « PC à proximité » en quelques secondes.
3. Touchez-le et entrez le **code PIN** affiché par le serveur.

Ensuite, la connexion est **automatique** : ouvrez l'app, le PC s'y connecte tout seul.

## Utilisation

| Onglet | Contenu |
|---|---|
| **Souris** | Pavé tactile, molette sur le bord droit, boutons Gauche / Milieu / Droit, bouton ⌨ pour taper en direct avec le clavier iOS |
| **Clavier** | Zone de texte (idéale pour la dictée) + Envoyer, Ctrl/Alt/Maj/Win, touches spéciales, flèches, F1 à F12 |
| **Manette** | Manette Xbox plein écran en paysage, options gyroscope et vibrations |
| **Médias** | Volume, lecture/pause, pistes, présentation (diapos, écran noir), vidéo |
| **Raccourcis** | Édition, Windows, navigateur, ouvrir une URL sur le PC, verrouiller / veille / redémarrer / arrêter |

Le menu **« … »** en haut donne accès aux **Réglages** (vitesse du curseur, défilement, manette…), à **Allumer le PC** et à **Appairer un autre PC**.

### Pavé tactile

| Geste | Action |
|---|---|
| 1 doigt glissé | Déplacer le curseur |
| Toucher / 2 touchers | Clic / double-clic |
| Toucher puis glisser | Sélectionner, glisser-déposer |
| 2 doigts glissés | Défiler (avec inertie) |
| Toucher à 2 doigts | Clic droit |
| Pincer / écarter | Zoom |
| Toucher à 3 doigts | Clic milieu |
| 3 doigts ↑ / ↓ / ← → | Vue des tâches / Bureau / App précédente |

### Manette Xbox

- **Sticks** : posez le pouce n'importe où sur la moitié gauche (stick gauche) ou droite (stick droit) de l'écran. Le stick apparaît sous le pouce.
- **A B X Y** : on peut glisser d'un bouton à l'autre sans lever le doigt.
- **LT / RT, LB / RB** dans les coins supérieurs. **View, Xbox, Menu** au centre. **L3 / R3** (clic des sticks) en bas au centre.
- **Gyroscope** (bouton en haut) : la rotation de l'iPhone pilote le stick droit, pour viser.
- **Vibrations** : quand le jeu fait vibrer la manette, l'iPhone vibre.

## Allumer le PC à distance

Le Bluetooth ne peut pas allumer un PC éteint. **Allumer le PC** envoie donc un signal Wake-on-LAN par le **Wi-Fi** :

- l'iPhone doit être sur le même réseau que le PC ;
- le PC doit être relié par câble Ethernet, sur secteur ;
- le Wake-on-LAN doit être activé sur la carte réseau, et le démarrage rapide de Windows désactivé.

Sans l'autorisation spéciale *multicast* d'Apple (réservée aux comptes développeurs payants), cela fonctionne surtout quand le PC est **en veille**.

## Dépannage

- **Le PC n'apparaît pas**
  - Vérifiez que le Bluetooth est activé sur les deux appareils et que le serveur tourne.
  - Gardez l'app au premier plan, près du PC.
  - Relancez `Demarrer_PadRemote.bat` si besoin.
- **« Bluetooth non autorisé »** : allez dans *Réglages → PadRemote → Bluetooth* et activez-le.
- **« Ce PC demande un nouvel appairage »** : le code PIN du PC a changé (`--new-pin`). Entrez le nouveau.
- **La manette n'apparaît pas dans le jeu** : vérifiez que le pilote ViGEmBus est installé, puis relancez le jeu après avoir ouvert la manette. Certains anti-triche refusent les manettes virtuelles.
- **Clics sans effet dans certaines fenêtres** (Gestionnaire des tâches, apps administrateur) : lancez le serveur en tant qu'administrateur.

## Configuration du serveur (`server/config.json`, non publié)

```json
{ "pin": "123456", "allow_power": true, "tokens": { "...": { "appairé": "2026-11-30 12:00" } } }
```

- **Nouveau code PIN** (révoque tous les iPhone appairés) : `Demarrer_PadRemote.bat --new-pin`.
- **Interdire veille, arrêt et redémarrage depuis l'iPhone** : `"allow_power": false`.

## Structure

```
ios/                          app iPhone (SwiftUI + UIKit), projet XcodeGen (project.yml)
  PadRemote/Model/            liaison Bluetooth (CoreBluetooth), protocole, commandes, réglages
  PadRemote/Touch/            pavé multi-touch, molette, boutons souris, clavier iOS
  PadRemote/Gamepad/          manette Xbox tactile, gyroscope, orientation paysage
  PadRemote/Views/            écrans : appairage, souris, clavier, manette, médias, raccourcis, réglages
.github/workflows/ios.yml     compilation de l'IPA sur macOS (GitHub Actions)
server/padremote.py           serveur Bluetooth (bleak) : appairage, commandes
server/wininput.py            injection souris/clavier (SendInput via ctypes)
server/gamepad.py             manette Xbox 360 virtuelle (ViGEmBus)
server/vigem/                 ViGEmClient.dll (licence MIT)
Installer.bat                 installe le module Bluetooth Python
Demarrer_PadRemote.bat        lance le serveur
```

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
3. Double-cliquez sur **`PadRemote.pyw`** : PadRemote démarre **sans aucune fenêtre**. Une notification confirme le lancement, et son icône apparaît près de l'horloge (flèche ^). `Demarrer_PadRemote.bat` fait la même chose, mais affiche une fenêtre noire pendant un instant. Le Bluetooth du PC doit être activé.
   - Clic droit sur l'icône : état, **code PIN d'appairage**, journal, **Quitter**. Double-clic : afficher le code PIN.
   - Un seul serveur tourne à la fois : relancer le .bat ne crée pas de doublon.
4. Recommandé : `Demarrage_auto_activer.bat`, pour lancer PadRemote à chaque ouverture de session Windows.
5. Facultatif : `Installer_deverrouillage.bat` (validation administrateur) pour pouvoir **déverrouiller le PC depuis l'iPhone** (voir plus bas).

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

**Reconnexion automatique.** Le PC vérifie toutes les 2 secondes que l'app répond, et l'app surveille aussi le PC. Fermer ou relancer l'app, s'éloigner puis revenir, ou redémarrer le serveur ne bloque plus rien : la connexion se rétablit seule en quelques secondes, dès que l'app est ouverte.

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

### Air Mouse (gyroscope)

Bouton **Air** en haut à gauche du pavé tactile. Gardez le pouce posé sur le pavé et bougez l'iPhone comme un pointeur laser : tournez-le à gauche ou à droite, inclinez-le vers le haut ou le bas. Levez le pouce pour arrêter. Un toucher bref reste un clic.

- Cela fonctionne que l'iPhone soit tenu à plat (le haut pointé vers l'écran) ou droit (le dos face à l'écran).
- Réglages → Air Mouse : sensibilité, et mode « toujours actif » (sans garder le pouce posé).
- Déplacer l'iPhone à plat sur une table, comme une vraie souris, n'est pas possible de façon fiable : l'accéléromètre dérive trop. C'est pourquoi l'Air Mouse utilise la rotation, comme les télécommandes de type Wii ou les pointeurs de présentation.

### Déverrouiller le PC depuis l'iPhone

Windows isole volontairement l'écran de verrouillage : aucune application ordinaire ne peut y taper. Le service **PadRemoteLock** (`Installer_deverrouillage.bat`) lève cette limite de façon contrôlée :

- c'est un service Windows (compte Système) installé dans `C:\Program Files\PadRemote`, dossier non modifiable sans droits administrateur ;
- il n'agit **que lorsque la session est verrouillée** et que l'écran de verrouillage est affiché. Il refuse toujours les fenêtres d'autorisation administrateur (UAC) et les fenêtres ordinaires ;
- dans l'app : Raccourcis → Alimentation → **Déverrouiller**. Entrez votre code PIN Windows : l'app fait apparaître le champ, tape le code et valide. Le code n'est pas enregistré. Le clavier et la souris de l'app fonctionnent aussi sur cet écran ;
- limite : après un **redémarrage**, la toute première ouverture de session se fait au clavier du PC, car le serveur PadRemote ne démarre qu'avec votre session ;
- à savoir : la liaison Bluetooth n'est pas chiffrée. Préférez votre **code PIN Windows Hello**, propre à ce PC, plutôt que le mot de passe de votre compte Microsoft ;
- suppression : `Desinstaller_deverrouillage.bat`.

### Manette Xbox

- **Sticks** : posez le pouce n'importe où sur la moitié gauche (stick gauche) ou droite (stick droit) de l'écran. Le stick apparaît sous le pouce.
- **A B X Y** : on peut glisser d'un bouton à l'autre sans lever le doigt.
- **LT / RT, LB / RB** dans les coins supérieurs. **View, Xbox, Menu** au centre. **L3 / R3** (clic des sticks) en bas au centre.
- **Gyroscope** (bouton en haut) : la rotation de l'iPhone pilote le stick droit, pour viser.
- **Vibrations** : quand le jeu fait vibrer la manette, l'iPhone vibre.

## Allumer le PC et éteindre l'écran

- **Éteindre l'écran** (Raccourcis → Alimentation) affiche un **écran noir** et met la luminosité au minimum, mais **garde le PC éveillé**. Sur les portables récents (« veille moderne »), éteindre vraiment l'écran endormirait le PC, et Windows suspendrait alors PadRemote. Ici, le moindre geste sur l'iPhone, **Allumer le PC**, ou la souris et le clavier du PC rallument l'écran. Au bout d'une heure, le PC reprend son comportement normal.
- **Allumer le PC** :
  - si le PC est connecté, il rallume l'écran ;
  - sinon, il envoie un signal de réveil (Wake-on-LAN) **par le Wi-Fi**, car le Bluetooth du PC est coupé quand il dort. L'iPhone doit être sur le même réseau que le PC.
- **Réveil par le Wi-Fi** (portables à « veille moderne ») : la carte Wi-Fi peut réveiller le PC si elle **reste connectée pendant la veille**. Sur batterie, Windows la coupe par défaut. Activer_reveil_wifi.bat règle « Connectivité réseau en veille » sur *Activer*, sur secteur et sur batterie (un peu plus de consommation en veille).
- Depuis l'**arrêt complet** ou la **veille prolongée**, le Wi-Fi est éteint : seul un câble **Ethernet** permet le réveil. Le serveur détecte ce qui est possible, et l'app prévient avant une mise en veille ou un arrêt.
- Avec un câble Ethernet : `Activer_reveil_wifi.bat` (validation administrateur) autorise le réveil par le paquet magique. Désactivez aussi le démarrage rapide de Windows pour un réveil depuis l'arrêt complet.
- Sans l'autorisation spéciale *multicast* d'Apple (réservée aux comptes développeurs payants), l'iPhone envoie le signal directement à l'adresse du PC, ce qui fonctionne quand le PC est en veille.

## Dépannage

- **Le PC n'apparaît pas**
  - Vérifiez que le Bluetooth est activé sur les deux appareils et que le serveur tourne.
  - Gardez l'app au premier plan, près du PC.
  - Relancez `Demarrer_PadRemote.bat` si besoin.
- **« Bluetooth non autorisé »** : allez dans *Réglages → PadRemote → Bluetooth* et activez-le.
- **« Ce PC demande un nouvel appairage »** : le code PIN du PC a changé (`--new-pin`). Entrez le nouveau.
- **La manette n'apparaît pas dans le jeu** : vérifiez que le pilote ViGEmBus est installé, puis relancez le jeu après avoir ouvert la manette. Certains anti-triche refusent les manettes virtuelles.
- **L'app « ne marche plus » au bout d'un moment** : vérifiez que l'icône PadRemote est bien près de l'horloge. Si elle n'y est pas, relancez `Demarrer_PadRemote.bat` et activez `Demarrage_auto_activer.bat`. Le journal (clic droit sur l'icône → Ouvrir le journal) indique ce qui s'est passé.
- **Clics sans effet dans certaines fenêtres** (Gestionnaire des tâches, apps lancées en administrateur) : Windows empêche une application normale de contrôler une application administrateur. Quittez PadRemote, puis relancez `Demarrer_PadRemote.bat` avec clic droit → *Exécuter en tant qu'administrateur*.
- **Rien sur l'écran de verrouillage** : installez le service avec `Installer_deverrouillage.bat`.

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
server/tray.py                icône près de l'horloge (menu, notifications)
server/lockpipe.py            relais vers le service de déverrouillage
server/lock/PadRemoteLock.cs  service Windows de l'écran de verrouillage (C#, compilé à l'installation)
server/vigem/                 ViGEmClient.dll (licence MIT)
Installer.bat                 installe le module Bluetooth Python
Demarrer_PadRemote.bat        lance le serveur
```

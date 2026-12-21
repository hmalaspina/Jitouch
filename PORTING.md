# Jitouch sur macOS 27

La configuration et le moteur se trouvent dans `Jitouch.app`. Le projet Xcode, les aperçus et les tests sont autonomes. La dernière version des sources de l’ancien panneau est conservée dans Git au commit `403d29b`.

## Repères

- `AppDelegate.swift` gère le menu, le démarrage du moteur, la sortie de veille et le rechargement sur SIGHUP. Le fichier `MainMenu.xib` instancie le délégué sous son nom Objective-C `JitouchAppDelegate`.
- Les cinq panneaux utilisent SwiftUI. `GeneralSettingsView.swift` regroupe le lancement à l’ouverture de session, l’aide aux autorisations, le suivi et le calibrage. `DeviceSettingsView.swift` affiche les options de Trackpad, Magic Mouse et Recognition. `AboutView.swift` affiche les informations de version.
- `SettingsModel.swift` synchronise les réglages partagés entre les panneaux et le menu. `PrefsWindowController.m` héberge les vues SwiftUI dans la fenêtre AppKit, mémorise le dernier onglet dans `LastTab` et gère les autorisations et le lancement automatique. Les dialogues de configuration sont dans `SettingsDialogs.swift`. Chaque panneau de périphérique conserve son `NSOutlineView` pour la sélection, les aperçus au survol et l’édition des commandes.
- `GestureCatalog.m` définit les listes et les commandes imposées. `One-Fix One-Slide` et `V-Shape` utilisent `Move / Resize`. Les défilements latéraux utilisent `Auto Scroll`. Les valeurs des gestes et des commandes sont persistées en anglais. Conserver ces identifiants pour les configurations existantes.
- `PreviewMotion.swift` contient les trajectoires et les durées. `GesturePreviewView.swift` anime les gestes au survol et dans le sélecteur. Les gestes de reconnaissance suivent le réglage d’écartement. Les clics apparaissent entourés d’un cercle.
- `PreferenceStore.swift` gère les valeurs par défaut, la validation et la sauvegarde dans le domaine `com.jitouch.Jitouch`. Une lecture conserve les clés inconnues et les listes vides. Si une sauvegarde échoue, l’éditeur conserve les anciennes valeurs.
- `MappingEditor.swift` modifie les règles d’une application en conservant les champs inconnus. Le contrôleur enregistre les changements dans `Settings.m` avant d’appeler `publishSettings`. Les valeurs lues par les callbacks sont atomiques.
- `CommandResolver.swift` construit une table immuable par périphérique. Les filtres de clic respectent les désactivations par application. Les autres actions consultent aussi la règle « All Unassigned Gestures » avant la règle globale.
- `StrokeRecognizer.swift` contient les 39 modèles de tracés et calcule les scores. La souris et le trackpad ont chacun leur instance. `StrokeOverlay.swift` dessine le tracé et l’indication sur le fil principal.
- `WindowHistory.swift` conserve les 128 dernières fenêtres agrandies sur la file série des commandes. Un redimensionnement manuel invalide le point de restauration. `ApplicationLauncher.swift` résout et lance le Finder, le navigateur par défaut ou Dashboard.
- `Gesture.m` gère les périphériques et le filtrage des événements. `Multitouch.h` décrit l’interface privée du pilote. `GestureInternal.h` déclare les fonctions des modules et l’état partagé `JTInputState`.
- `TrackpadGestures.m` et `MouseGestures.m` détectent les gestes et traitent les actions continues pendant le contact. `StrokeInput.m` suit les tracés. `CommandAction.swift` choisit l’action selon la commande et l’application. `GestureCommands.m` exécute les commandes sur une file série.
- Le calibrage mesure dix contacts index–majeur puis dix contacts index–annulaire sur un même trackpad. Seul « Apply » enregistre la moyenne entre le plus grand écart du premier groupe et le plus petit du second. Si les groupes se chevauchent, recommencer. « Use Default » rétablit 0,33.
- L’application et les tests utilisent ARC. Les ressources Core Foundation, IOKit et les ports Mach demandent toujours une gestion explicite de leur durée de vie. Les opérations AppKit restent sur le fil principal. Éviter les opérations AX sur les fenêtres du processus Jitouch depuis les fils de commande. Pour les raccourcis capturés, conserver le code physique sans le remappage des actions prédéfinies.

## Validation

Le projet Xcode et le lanceur de tests compilent Swift 6 et Objective-C ensemble. `JitouchBridge.h` expose les interfaces Objective-C à Swift. `GestureDevice.h` partage les identifiants de périphériques. Le compilateur génère `Jitouch-Swift.h`. Ajouter chaque nouveau fichier Swift à la cible Jitouch dans Xcode.

Compiler avec la commande du [README](README.md). Exécuter `jitouch/Tests/run.sh --sanitize` depuis la racine. Les tests chargent le menu compilé, utilisent un domaine temporaire, ouvrent brièvement les panneaux et simulent les contacts, les autorisations et les éléments d’ouverture. Ils n’installent aucun filtre d’événements global.

### Vérifications sur matériel après modification du moteur ou de la signature

- Autoriser la copie installée dans « System & App Protection Override » sur macOS 27.3 ou ultérieur, « Accessibility » auparavant.
- Tester les deux séries de contacts, l’annulation du calibrage et la reconnaissance après validation.
- Vérifier le passage d’une application à une autre, les règles par application et le lancement du navigateur par défaut.
- Vérifier le déplacement et le redimensionnement de fenêtres, le défilement latéral et les gestes de souris.
- Contrôler le lancement à l’ouverture de session depuis une copie installée à un emplacement durable. Les anciens LaunchAgents éventuellement installés par une version antérieure ne sont pas modifiés.

## Distribution

- `scripts/package.sh --local` reconstruit Release dans un dossier temporaire et produit une archive à signature locale dans `build/packages`. Le script décompresse le ZIP et vérifie la signature de la copie extraite. La somme SHA-256 accompagne le ZIP.
- `scripts/package.sh --distribution` utilise le nom complet du certificat « Developer ID Application » fourni dans `DEVELOPER_ID_APPLICATION`. Le fichier `scripts/Distribution.entitlements` permet à la version signée de demander l’[autorisation Apple Events](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.security.automation.apple-events) pour les commandes Finder et AppleScript.
- `scripts/package.sh --notarize` ajoute l’envoi à Apple avec un profil `notarytool` enregistré dans le trousseau et indiqué dans `NOTARY_PROFILE`. Le script agrafe le ticket à l’application, le valide, vérifie Gatekeeper puis recrée le ZIP. Voir la [procédure Apple](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). Le script ne publie aucune release.
- `scripts/bump-version.sh 2.82.2` est un exemple de préparation de version. Cette commande modifie les deux versions du bundle, crée un commit et signe un tag Git. Elle suppose une clé de signature Git configurée. Le numéro de version Swift reste inchangé.

### Mises à jour automatiques

[Sparkle 2](https://sparkle-project.org/documentation/) permettrait de distribuer les mises à jour depuis les releases du fork. Il faudrait publier le flux XML des versions sur une URL HTTPS stable, intégrer la clé publique EdDSA et réserver la clé privée au processus de publication. Les versions distribuées doivent avoir des numéros de build croissants. Prévoir un test de mise à jour entre deux versions signées dans `~/Applications`, puis contrôler le lancement automatique et l’autorisation de contrôle du Mac.

Le projet ne contient encore aucun mécanisme de mise à jour automatique. Valider d’abord une distribution signée et notariée. Le choix du flux et la conservation des clés appartiennent au mainteneur du fork.

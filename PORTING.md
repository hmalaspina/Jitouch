# Jitouch sur macOS 27

La configuration et le moteur se trouvent dans `Jitouch.app`. Le projet Xcode, les aperçus et les tests sont autonomes. La dernière version des sources de l’ancien panneau est conservée dans Git au commit `403d29b`.

## Repères

- Les cinq panneaux utilisent SwiftUI. `GeneralSettingsView.swift` regroupe le lancement à l’ouverture de session, l’aide aux autorisations, le suivi et le calibrage. `DeviceSettingsView.swift` affiche les options de Trackpad, Magic Mouse et Recognition. `AboutView.swift` affiche les informations de version.
- `SettingsModel.swift` synchronise les réglages partagés entre les panneaux et le menu. `PrefsWindowController.m` héberge les vues SwiftUI dans la fenêtre AppKit, mémorise le dernier onglet dans `LastTab` et gère les autorisations et le lancement automatique. Chaque panneau conserve son `NSOutlineView` pour la sélection, les aperçus au survol et l’édition des commandes.
- `GestureCatalog.m` définit les listes et les commandes imposées. `One-Fix One-Slide` et `V-Shape` utilisent `Move / Resize`. Les défilements latéraux utilisent `Auto Scroll`. Les valeurs des gestes et des commandes sont persistées en anglais. Conserver ces identifiants pour les configurations existantes.
- `GesturePreviewView.m` anime les gestes au survol et dans le sélecteur. Les gestes de reconnaissance suivent le réglage d’écartement. Les clics apparaissent entourés d’un cercle.
- `PreferenceStore.swift` gère les valeurs par défaut, la validation et la sauvegarde dans le domaine `com.jitouch.Jitouch`. Une lecture conserve les clés inconnues et les listes vides. Si une sauvegarde échoue, l’éditeur conserve les anciennes valeurs.
- `Settings.m` publie les réglages atomiques pour les callbacks. Pour modifier les associations, enregistrer une copie mutable via `setKey:with:` puis appeler `publishSettings` après succès. `CommandResolver.swift` construit une table immuable par périphérique. Les filtres de clic respectent les désactivations par application. Les autres actions consultent aussi la règle « All Unassigned Gestures » avant la règle globale.
- `StrokeRecognizer.swift` contient les 39 modèles de tracés et calcule les scores. La souris et le trackpad ont chacun leur instance. `StrokeOverlay.swift` dessine le tracé et l’indication sur le fil principal.
- `WindowHistory.swift` conserve les 128 dernières fenêtres agrandies sur la file série des commandes. Un redimensionnement manuel invalide le point de restauration. `ApplicationLauncher.swift` résout et lance le Finder, le navigateur par défaut ou Dashboard.
- `Gesture.m` traite les contacts. Le calibrage mesure dix contacts index–majeur puis dix contacts index–annulaire sur un même trackpad. Seul « Apply » enregistre la moyenne entre le plus grand écart du premier groupe et le plus petit du second. Si les groupes se chevauchent, recommencer. « Use Default » rétablit 0,33.
- Le code Objective-C utilise la gestion manuelle de mémoire. Les opérations AppKit restent sur le fil principal. Éviter les opérations AX sur les fenêtres du processus Jitouch depuis les fils de commande. Pour les raccourcis capturés, conserver le code physique sans le remappage des actions prédéfinies.

## Validation

Le projet Xcode et le lanceur de tests compilent Swift 6 et Objective-C ensemble. `GestureDevice.h` partage les identifiants de périphériques. Le compilateur génère `Jitouch-Swift.h`. Ajouter chaque nouveau fichier Swift à la cible Jitouch dans Xcode.

Compiler avec la commande du [README](README.md). Exécuter `jitouch/Tests/run.sh --sanitize` depuis la racine. Les tests utilisent un domaine temporaire, ouvrent brièvement les panneaux et simulent les contacts, les autorisations et les éléments d’ouverture.

### Vérifications sur matériel après modification du moteur ou de la signature

- Autoriser la copie installée dans « System & App Protection Override » sur macOS 27.3 ou ultérieur, « Accessibility » auparavant.
- Tester les deux séries de contacts, l’annulation du calibrage et la reconnaissance après validation.
- Vérifier le passage d’une application à une autre, les règles par application et le lancement du navigateur par défaut.
- Vérifier le déplacement et le redimensionnement de fenêtres, le défilement latéral et les gestes de souris.
- Contrôler le lancement à l’ouverture de session depuis une copie installée à un emplacement durable. Les anciens LaunchAgents éventuellement installés par une version antérieure ne sont pas modifiés.

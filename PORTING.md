# Jitouch sur macOS 27

La configuration et le moteur se trouvent dans `Jitouch.app`. Le projet Xcode, les aperçus et les tests sont autonomes. La dernière version des sources de l’ancien panneau est conservée dans Git au commit `403d29b`.

## Repères

- `jitouch/Jitouch/PrefsWindowController.m` construit les réglages AppKit. General regroupe les réglages communs, le lancement à l’ouverture de session et l’aide aux autorisations. Trackpad et Magic Mouse permettent de choisir la main et d’activer les gestes indépendamment. Recognition configure le dessin à un ou deux doigts et le bouton de la souris. L’app mémorise le dernier onglet dans `LastTab`.
- `GestureCatalog.m` définit les listes et les commandes imposées. `One-Fix One-Slide` et `V-Shape` utilisent `Move / Resize`. Les défilements latéraux utilisent `Auto Scroll`. Les valeurs des gestes et des commandes sont persistées en anglais. Conserver ces identifiants pour les configurations existantes.
- `GesturePreviewView.m` anime les gestes au survol et dans le sélecteur. Les gestes de reconnaissance suivent le réglage d’écartement. Les clics apparaissent entourés d’un cercle.
- `Settings.m` conserve le domaine `com.jitouch.Jitouch` et les clés des anciennes versions. Pour modifier les associations, travailler sur une copie mutable, enregistrer avec `setKey:with:` et reconstruire les tables via `loadSettings2:settings`. Les lecteurs accèdent à une copie immuable via `mappingForDevice:application:gesture:includeUnassigned:`.
- `Gesture.m` traite les contacts. Le calibrage mesure dix contacts index–majeur puis dix contacts index–annulaire sur un même trackpad. Seul « Apply » enregistre la moyenne entre le plus grand écart du premier groupe et le plus petit du second. Si les groupes se chevauchent, recommencer. « Use Default » rétablit 0,33.
- Le code Objective-C utilise la gestion manuelle de mémoire. Les opérations AppKit restent sur le fil principal. Éviter les opérations AX sur les fenêtres du processus Jitouch depuis les fils de commande. Pour les raccourcis capturés, conserver le code physique sans le remappage des actions prédéfinies.

## Validation

Compiler avec la commande du [README](README.md). Exécuter `jitouch/Tests/run.sh --sanitize` depuis la racine. Les tests utilisent un domaine temporaire, ouvrent brièvement les panneaux et simulent les contacts, les autorisations et les éléments d’ouverture.

À vérifier sur matériel après une modification du moteur ou de la signature de l’app :

- Autoriser la copie installée dans « System & App Protection Override » sur macOS 27.3 ou ultérieur, « Accessibility » auparavant.
- Tester les deux séries de contacts, l’annulation du calibrage et la reconnaissance après validation.
- Vérifier le déplacement et le redimensionnement de fenêtres, le défilement latéral et les gestes de souris.
- Contrôler le lancement à l’ouverture de session depuis une copie installée à un emplacement durable. Les anciens LaunchAgents éventuellement installés par une version antérieure ne sont pas modifiés.

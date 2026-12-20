# Jitouch — port macOS 27 & remplacement du prefPane (document de passation)

## Objectif
Porter Jitouch sur macOS 27.3 et remplacer le `.prefPane` déprécié par une **fenêtre de préférences dans Jitouch.app**, ouverte via le menu de l'icône menu bar → « Open Preferences… ».

## État : build vert, cœur validé, fenêtre de prefs fonctionnelle
Commits (branche `main`, du plus ancien au plus récent) :
- `3032e13` — Phase 0+1+2 : correctifs de build (deployment target 27.0, signature ad-hoc locale), correctif simulation clavier (`CGPostKeyboardEvent` → `CGEventCreateKeyboardEvent` + flags), `kIOMainPortDefault`, `@autoreleasepool`, `NSControlStateValueOn`, icône menu bar (`button.image`), `launchctl bootstrap/bootout`, suppression `LSSharedFileList`, `NSAppleEventsUsageDescription`.
- `a4766e3` — Phase A : `PrefsWindowController` (fenêtre programmatique, onglet « General » : enable, show icon, click speed, sensitivity, character recognition, finger spacing, log level).
- `2227bee` — C1+C2 : `GestureCatalog` (listes gestes/commandes par device copiées du prefpane) + arbre de config en lecture seule dans 3 onglets device (Trackpad / Magic Mouse / Recognition), fenêtre 780px redimensionnable, apps dépliées par défaut.
- `98a9237` — C3 : colonnes Command (popup) + Enable (checkbox) éditables sur les lignes geste, application à chaud via `loadSettings2:` (mémoire), persistance via `setKey:`.
- `4c37a5a` — mise en page : fenêtre 780×520 redimensionnable, contenu de l'onglet Général centré.

Le tout a été **validé au runtime** par l'utilisateur sur macOS 27.3 (gestes, reco de caractères, simulation clavier, édition des mappings).

## Architecture
- Cible app : `jitouch/Jitouch/Jitouch.xcodeproj` (MRC, non-ARC). Cible prefpane : `prefpane/` (buildée mais NON installée ; en cours de remplacement).
- `PrefsWindowController` (singleton `NSWindowController`, UI 100 % programmatique, `NSTabView`) : onglet « General » + 3 onglets device, chacun avec un `NSOutlineView` (apps → gestes), colonnes Gesture/Command/Enable.
- `GestureCatalog` : `+gesturesForDevice:` / `+commandsForDevice:` (device 0=trackpad, 1=magicMouse, 2=recognition), listes copiées à l'identique des onglets du prefpane.
- Modèle de config (globales `extern` de `Settings.h`) : `trackpadCommands` / `magicMouseCommands` / `recognitionCommands` = tableau de dicts app `{Application, Path, Gestures:[{Gesture,Command,IsAction,ModifierFlags,KeyCode,Enable,OpenFilePath?,OpenURL?}]}`. Le moteur résout via `trackpadMap` etc. (reconstruits par `loadSettings2:`) avec fallback app → « All Unassigned Gestures » → « All Applications ».

## Pièges rencontrés (important !)
- **Ne jamais appliquer une édition via `[Settings loadSettings]`** (relit le fichier plist, périmé à cause du cache cfprefsd). Utiliser **`[Settings loadSettings2:settings]`** (en mémoire) pour reconstruire les maps du moteur. `setKey:with:` sert uniquement à la persistance inter-lancements.
- Dans `willDisplayCell:`, **ne pas ré-appliquer `setObjectValue:`** pour les checkboxes des lignes geste (cela bloque le toggle). Juste `setEnabled:`.
- `NSPopUpButtonCell` : son `objectValue` est l'**index** (NSNumber), pas le titre.
- `initWithWindow:nil` n'appelle **pas** `loadWindow` automatiquement → forcer `if ([self window]==nil) { [self loadWindow]; }` dans `showWindow:`.
- Device multitouch : family ID **111** (0x6f), géré par le fallback `>=98` (liste en dur obsolète).
- Projet **MRC** : préférer une petite fuite à un over-release pour les singletons long-lived.
- Ne pas utiliser `sed` pour supprimer du code (logs multi-lignes → corruption). Déléguer les suppressions soignées.

## Build & test
- Builder l'app : `cd jitouch/Jitouch && xcodebuild -project Jitouch.xcodeproj -scheme Jitouch -configuration Debug build`.
- Lancer l'app de test : binaire dans `~/Library/Developer/Xcode/DerivedData/Jitouch-*/Build/Products/Debug/Jitouch.app/Contents/MacOS/Jitouch` (nécessite la permission Accessibilité). Plist de test : `~/Library/Preferences/com.jitouch.Jitouch.plist` (éditer via `plistlib` ; changer une valeur nécessite de **redémarrer** l'app — globales lues au lancement).
- Le build du prefpane requiert `prefpane/Jitouch.app` présent (gitignored).

## Reste à faire (roadmap Option C)
- **C4** : ajout/suppression de mappings gesture→commande (insertion triée selon `allGestures`).
- **C5** : règles par application (ajout d'apps spécifiques, édition par app, fallback).
- **C6** : cas spéciaux — panels/sheets d'édition, capture de raccourci clavier (`IsAction=NO` → `ModifierFlags`+`KeyCode`), « Open File… »/« Open Website… » (`OpenFilePath`/`OpenURL`), gestes à commande imposée (Move/Resize, Auto Scroll), `GesturePreviewView`.
- Annexes : ajouter le family ID 111 à la liste en dur ; migration ARC (chantier lourd) ; test runtime du `launchctl` (nécessite un LaunchAgent configuré).

## Pour continuer
Lire ce fichier + `git log`. Le code de l'UI de prefs est dans `jitouch/Jitouch/PrefsWindowController.{h,m}` et `GestureCatalog.{h,m}`. Méthode de travail ayant bien fonctionné : déléguer l'implémentation à des sous-agents, vérifier par build + test runtime, committer chaque incrément.

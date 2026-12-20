# Jitouch — port macOS 27 & remplacement du prefPane (document de passation)

## Objectif
Porter Jitouch sur macOS 27.3 et remplacer le `.prefPane` déprécié par une **fenêtre de préférences dans Jitouch.app**, ouverte via le menu de l'icône menu bar → « Open Preferences… ».

## État : build vert, cœur validé, fenêtre de prefs fonctionnelle, C4/C5 terminés, C6a (raccourcis) terminé
Commits (branche `main`, du plus ancien au plus récent) :
- `c24855a` — Phase 0+1+2 : correctifs de build (deployment target 27.0, signature ad-hoc locale), correctif simulation clavier (`CGPostKeyboardEvent` → `CGEventCreateKeyboardEvent` + flags), `kIOMainPortDefault`, `@autoreleasepool`, `NSControlStateValueOn`, icône menu bar (`button.image`), `launchctl bootstrap/bootout`, suppression `LSSharedFileList`, `NSAppleEventsUsageDescription`.
- `b5c613b` — Phase A : `PrefsWindowController` (fenêtre programmatique, onglet « General » : enable, show icon, click speed, sensitivity, character recognition, finger spacing, log level).
- `cd5998c` — C1+C2 : `GestureCatalog` (listes gestes/commandes par device copiées du prefpane) + arbre de config en lecture seule dans 3 onglets device (Trackpad / Magic Mouse / Recognition), fenêtre 780px redimensionnable, apps dépliées par défaut.
- `298b9d4` — C3 : colonnes Command (popup) + Enable (checkbox) éditables sur les lignes geste, application à chaud via `loadSettings2:` (mémoire), persistance via `setKey:`.
- `7b68b4b` — mise en page : fenêtre 780×520 redimensionnable, contenu de l'onglet Général centré.
- `697643a` — fix crash : `activateWindowAtPosition` (Gesture.m) ignore désormais les éléments AX de **notre propre pid**. Un geste dont la commande lève la fenêtre sous la souris (Full Screen, Close, Quit, Hide, Minimize, Zoom…) plantait (EXC_BREAKPOINT) quand la fenêtre sous la souris était la fenêtre de prefs in-app : l'action AX est traitée en synchrone dans le process → AppKit (`makeKeyAndOrderFront:`) sur le thread d'arrière-plan de `dispatchCommand`.
- `d2d0003` — C4a : bouton « − » dans une barre en bas de chaque onglet device ; supprime le mapping de la ligne geste sélectionnée (ligne app parente conservée, suppression d'apps = C5). Activé ssi la sélection de SON onglet est une ligne geste.
- `16e5710` — C4b : bouton « + » (à gauche du « − ») ; panel modal unique avec UN popup des gestes non mappés (ordre `allGestures`) ; insertion triée selon `allGestures` (algorithme prefpane) ; nouvelle ligne avec Command « - » à éditer via le popup C3 ; Return=Add, Esc/Cmd-W=Cancel.
- `443aefd` — C5a : bouton « + App » (à droite du « − ») ; panel modal avec popup des apps candidates (Finder, /Applications triées, « Other… » avec NSOpenPanel filtré .app via `panel:shouldEnableURL:`) ; ajoute la règle `{Application, Path, Gestures:[]}` en fin d'arbre via le pattern C3 ; doublons de nom refusés (maps moteur clés par nom).
- `e76232c` — C5b : « − » étendu aux lignes app → supprime TOUTE la règle app (comportement prefpane, pas de garde sur « All Applications") ; `deselectAll:` après suppression d'app (évite un double-clic destructeur).
- `de2a962` — fix layout : placeholder « (aucune config) » centré (frame 22pt + 4 marges flexibles ; NSTextField aligne son texte en haut d'une frame haute).
- `6799df2` — C5c : « All Applications » re-créable via « + App » (premier candidat, Path "" ) ; bouton « Defaults » par onglet device (alerte de confirmation prefpane → restaure la config par défaut de CE device via le pattern C3) ; refactor Settings : `+defaultCommandsForDevice:` extrait (les `*Default` deviennent des wrappers `setKey:`).
- `4535e1a` — C6a : capture de raccourci clavier. Item « Shortcut… » en fin du popup Command → panel modal de capture (champ privé `ShortcutCaptureField` : keyDown: pour touches simples, performKeyEquivalent: pour les combos à modificateurs — dispatchés comme key equivalents AVANT keyDown: —, flagsChanged: pour l'affichage live des modificateurs). Stockage format prefpane {Command: string d'affichage, IsAction:NO, ModifierFlags, KeyCode} via le pattern C3. Colonne Command : items dynamiques de menu (representedObject = combo complète → clic = ré-application du vrai raccourci, historique cliquable, accumulation intra-session acceptée, relancement = reset). Moteur : les raccourcis capturés stockent les keyCodes BRUTS et la branche shortcut de doCommand poste via la nouvelle `-[KeyUtility simulatePhysicalKeyCode:]` (SANS remap a[]) → reproduction des touches physiques sur tout layout (corrige l'inversion AZERTY a/q z/w préexistante du prefpane) ; les commandes action gardent leur remap. Log DEBUG = string Command layout-aware.

Le tout a été **validé au runtime** par l'utilisateur sur macOS 27.3 (gestes, reco de caractères, simulation clavier, édition des mappings, ajout/suppression de mappings C4, règles par app et restauration C5).

## Architecture
- Cible app : `jitouch/Jitouch/Jitouch.xcodeproj` (MRC, non-ARC). Cible prefpane : `prefpane/` (buildée mais NON installée ; en cours de remplacement).
- `PrefsWindowController` (singleton `NSWindowController`, UI 100 % programmatique, `NSTabView`) : onglet « General » + 3 onglets device, chacun avec un `NSOutlineView` (apps → gestes), colonnes Gesture/Command/Enable, et une **barre de boutons en bas** : « + » (ajout mapping), « − » (suppression mapping ou règle app), « + App » (ajout règle app), « Defaults » (restauration config par défaut du device, alerte de confirmation). Panels modaux temporaires (NSPanel + `runModalForWindow:`), Return=Add / Esc=Cancel / Cmd-W=Cancel via `windowShouldClose:`.
- `GestureCatalog` : `+gesturesForDevice:` / `+commandsForDevice:` (device 0=trackpad, 1=magicMouse, 2=recognition), listes copiées à l'identique des onglets du prefpane.
- Modèle de config (globales `extern` de `Settings.h`) : `trackpadCommands` / `magicMouseCommands` / `recognitionCommands` = tableau de dicts app `{Application, Path, Gestures:[{Gesture,Command,IsAction,ModifierFlags,KeyCode,Enable,OpenFilePath?,OpenURL?}]}`. Le moteur résout via `trackpadMap` etc. (reconstruits par `loadSettings2:`) avec fallback app → « All Unassigned Gestures » → « All Applications ».

## Pièges rencontrés (important !)
- **Ne jamais appliquer une édition via `[Settings loadSettings]`** (relit le fichier plist, périmé à cause du cache cfprefsd). Utiliser **`[Settings loadSettings2:settings]`** (en mémoire) pour reconstruire les maps du moteur. `setKey:with:` sert uniquement à la persistance inter-lancements.
- Dans `willDisplayCell:`, **ne pas ré-appliquer `setObjectValue:`** pour les checkboxes des lignes geste (cela bloque le toggle). Juste `setEnabled:`.
- `NSPopUpButtonCell` : son `objectValue` est l'**index** (NSNumber), pas le titre.
- `initWithWindow:nil` n'appelle **pas** `loadWindow` automatiquement → forcer `if ([self window]==nil) { [self loadWindow]; }` dans `showWindow:`.
- Device multitouch : family ID **111** (0x6f), géré par le fallback `>=98` (liste en dur obsolète).
- Projet **MRC** : préférer une petite fuite à un over-release pour les singletons long-lived.
- **Ne jamais lever nos propres fenêtres depuis le thread de commande** : `activateWindowAtPosition` (Gesture.m) ignore les éléments AX dont le pid est le nôtre (fix `697643a`). Sans ce garde-fou, un geste exécuté avec la fenêtre de prefs sous la souris déclenche un AX-raise traité en synchrone dans le process → AppKit sur thread secondaire → crash EXC_BREAKPOINT (macOS 27).
- Ne pas utiliser `sed` pour supprimer du code (logs multi-lignes → corruption). Déléguer les suppressions soignées.
- `NSAlert` en sheet : le completionHandler reçoit `NSAlertFirstButtonReturn` (**1000**), pas `NSModalResponseOK` (1) — vérifier dans NSAlert.h du SDK.
- SDK macOS 27 : `-[NSOpenPanel allowedFileExtensions:]` n'existe plus (et `allowedContentTypes`/UTType exige de lier UniformTypeIdentifiers) → filtrer les .app via le delegate `panel:shouldEnableURL:` + filet de sécurité post-sélection.
- Les configs par défaut des devices sont dans `Settings.m` : `+defaultCommandsForDevice:` (listes de gestes via la macro `ADD_GESTURE`) ; les `*Default` ne font que persister via `setKey:` — pour appliquer en mémoire, passer par le pattern C3 (`loadSettings2:`), jamais de relecture plist/cfprefsd.
- **Capture de raccourcis** : les events avec modificateur Command arrivent en `performKeyEquivalent:` AVANT `keyDown:` → un champ de capture doit surcharger les DEUX (pattern MASShortcut/ShortcutRecorder). Ne pas reproduire l'event tap global du prefpane (interférence avec les taps du moteur).
- **Convention keyCode du moteur** : la table `a[]` (KeyUtility.m) remappe des codes QWERTY-centriques vers le layout courant — elle ne sert que les commandes ACTION (`simulateKey:`). Les raccourcis capturés stockent des codes BRUTS et sont simulés via `simulatePhysicalKeyCode:` (sans remap) = sémantique « touche physique ». Ne pas mélanger les deux conventions.

## Build & test
- Builder l'app : `cd jitouch/Jitouch && xcodebuild -project Jitouch.xcodeproj -scheme Jitouch -configuration Debug build`.
- Lancer l'app de test : binaire dans `~/Library/Developer/Xcode/DerivedData/Jitouch-*/Build/Products/Debug/Jitouch.app/Contents/MacOS/Jitouch` (autoriser Jitouch dans « System & App Protection Override » depuis macOS 27.3, « Accessibility » auparavant). Plist de test : `~/Library/Preferences/com.jitouch.Jitouch.plist` (éditer via `plistlib` ; changer une valeur nécessite de **redémarrer** l'app — globales lues au lancement).
- Le build du prefpane requiert `prefpane/Jitouch.app` présent (gitignored).

## Reste à faire (roadmap Option C)
- ~~**C4** : ajout/suppression de mappings gesture→commande~~ **fait** (C4a `d2d0003` + C4b `16e5710`, validés au runtime).
- ~~**C5** : règles par application~~ **fait** (C5a `443aefd` ajout d'apps, C5b `e76232c` suppression de règles app, C5c `6799df2` « All Applications » re-créable + bouton « Defaults » par onglet ; fallback moteur déjà en place et validé au runtime).
- **C6** couvre les commandes spéciales. La capture de raccourcis clavier (C6a `4535e1a`) est disponible. « Open File… » (`OpenFilePath`) ouvre une application, un fichier ou un dossier. Restent « Open Website… » (`OpenURL`), les gestes à commande imposée (Move/Resize, Auto Scroll) et les panneaux d’édition avancés.
- **Aperçu des gestes terminé**. Dans Trackpad, Magic Mouse et Recognition, survoler le nom d’un geste pendant 0,2 s pour voir le mouvement. « Add Mapping » anime le geste sélectionné. Un cercle autour d’un doigt indique un clic ou une pression. « All Unassigned Gestures » est une règle de repli sans animation. L’app compile directement `prefpane/GesturePreviewView.{h,m}`. Les tests `jitouch/Tests/run.sh --sanitize` couvrent les trois catalogues et la fermeture de la bulle au survol.
- **Lancement automatique**. Dans General, « Launch at login » utilise `SMAppService.mainAppService`. L’état est relu quand la fenêtre reprend le focus. L’ancien LaunchAgent du prefPane reste indépendant.
- Annexes : ajouter le family ID 111 à la liste en dur ; migration ARC (chantier lourd) ; test runtime du `launchctl` (nécessite un LaunchAgent configuré).

## Pour continuer
Lire ce fichier + `git log`. Le code de l'UI de prefs est dans `jitouch/Jitouch/PrefsWindowController.{h,m}` et `GestureCatalog.{h,m}`. Méthode de travail ayant bien fonctionné : déléguer l'implémentation à des sous-agents, vérifier par build + test runtime, committer chaque incrément.

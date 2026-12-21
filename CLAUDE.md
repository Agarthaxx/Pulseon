# Pulseon

App native macOS, pour l'usage personnel d'Arthur, qui mesure le temps passé
devant ses écrans : le Mac et la télé. L'app native « Temps d'écran » dit
**combien** ; Pulseon montre **quand**.

Ce fichier garde les décisions et les pièges encore vrais. L'historique des
séances vit dans `git log` et dans les PR, pas ici.

## Périmètre

| Source      | Statut | Méthode |
|-------------|--------|---------|
| Mac         | Tourne | `NSWorkspace` (app active) + `Quartz` (inactivité) + assertion vidéo |
| TV          | Tourne | API HTTP locale de la télé Samsung (`:8001`), `PowerState` + app visible |
| PlayStation | Retirée le 2026-09-01 | La PS5 est branchée sur la télé : son temps y est déjà mesuré, avec de vrais horaires. Ne pas reproposer. |
| iPhone      | Hors sujet | DeviceActivity ne donne pas de chiffres bruts à une app tierce. |

**Pulseon est une app Mac, et seulement une app Mac** (décision d'Arthur le
2026-12-08). Pas d'app iOS, donc pas de CloudKit ni de compte Apple payant.
`PulseonUI` reste sans AppKit — c'est une hygiène qui ne coûte rien et garde la
porte ouverte — mais aucune décision ne se justifie plus par « l'iPhone en
aura besoin ».

**App perso, jamais commercialisée** (2026-08-24, dit deux fois). Pas de
signature Developer ID, pas de notarisation, pas d'onboarding pour un inconnu.
Le test à passer pour toute idée : « qu'est-ce que ça change pour Arthur, chez
lui, sur sa machine ? ». Une idée qui suppose un autre utilisateur ou un autre
réseau est hors sujet — c'est ce qui a écarté la découverte réseau de la télé.

## Règles non négociables

Elles valent pour le calcul comme pour le dessin (détail dans la skill
`pulseon-design`) :

1. **Ne jamais inventer un horaire ni une durée.** Sous-compter est permis,
   inventer ne l'est pas : une session se ferme au dernier instant *observé*,
   jamais à l'heure courante.
2. **« Pas mesuré » n'est pas « zéro ».** Une journée où le collecteur était
   éteint n'a ni courbe ni ligne à zéro ; elle le dit en toutes lettres.
3. **Tronquer, jamais arrondir.** Afficher 1 h à 59 min 40 annoncerait du temps
   qui n'a pas eu lieu. Un pourcentage non nul ne s'écrit jamais « 0 % ».
4. **Aucune comparaison ne juge.** Pas de rouge, pas d'objectif, pas de flèche
   verte. Pulseon est un miroir.
5. **Aucune animation perpétuelle.** Tout mouvement se joue une fois puis se
   tait (voir « Ce que coûte l'affichage »).
6. **Rien de mesuré n'est caché.** Ce qui ne tient pas à l'écran est dit
   (« et 4 autres · 12 min »), jamais tronqué en silence.
7. **Pas de code mort.** Une API publique sans appelant ressemble à une
   feature livrée : chercher l'appelant, pas la déclaration, et supprimer ce
   qui n'en a plus — tests compris.
8. **Rien ne sort de la machine.** Aucun service tiers, aucun secret : le Mac
   se lit par des API système, la télé répond sans authentification. Si une
   source exigeait un jeton un jour : le Trousseau, jamais un `.env`, et jamais
   une valeur de secret dans un log.

## Stack et paquets

Swift / SwiftUI / SwiftData, en SwiftPM sans projet Xcode (stack arrêtée le
2026-08-14 après un premier essai Tauri + Svelte + Python, abandonné).

| Paquet | Rôle | Pourquoi à part |
|---|---|---|
| `PulseonCore` | modèles, agrégation, formats | pur, sans SwiftUI ni SwiftData : se teste en ligne de commande |
| `PulseonUI` | toutes les vues | sans AppKit ; rendable hors écran par la preview |
| `PulseonMacKit` | collecteurs, base, fenêtres AppKit | une bibliothèque, pour être testable |
| `PulseonMac` | `PulseonApp.swift` seul | le `@main` démarre SwiftUI : tout ce qu'il contient échappe aux tests |

**Le cœur ne devine rien.** Il reçoit une fonction de classement des apps et
une définition d'« actif » décidée par chaque collecteur pour son appareil.

### Prérequis machine

- **Xcode complet** : les Command Line Tools n'ont pas les macros SwiftData ni
  un `Testing.framework` complet.
- **Toujours `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`**
  tant que `xcode-select -p` pointe sur les CLT. Sans lui, `@Model` ne s'expanse
  pas et le build casse sur des erreurs `PersistentModel` trompeuses. Pour s'en
  passer : `sudo xcode-select -s /Applications/Xcode.app`, dans un vrai
  terminal (le `!` de Claude Code n'a pas de TTY).
- **La licence Xcode est à ré-accepter après chaque mise à jour** :
  `sudo xcodebuild -license accept`, dans un vrai terminal.

## Le collecteur Mac

L'app est un **agent sans barre de menu, qui vit au bord droit de l'écran**
et collecte en continu, fenêtre ouverte ou non. La fenêtre ne fait que lire ce qui est déjà en base.

**Ce que « actif » veut dire.** Clavier/souris **ou** l'assertion
`PreventUserIdleDisplaySleep` (une vidéo en lecture) — sans elle, deux heures
de film comptaient zéro. Pas `PreventUserIdleSystemSleep`, levée par Handoff,
les sauvegardes et `caffeinate`. Une pause de moins d'une minute compte comme
du temps d'écran (`graceInterval`) ; la session se fragmente après deux minutes
d'inactivité (`idleThreshold`). **La grâce doit rester plus courte que le
seuil**, sinon le compteur de la barre recule.

**La fin d'une session est le plus tardif des signaux observés**
(`endOfActivity`) : à la fin d'un film, le dernier geste peut dater d'une heure.
Le compteur de la barre et la fermeture de session appellent la **même**
fonction, ce qui l'empêche de reculer.

Pièges payés, tous invisibles à la compilation :

- **Le store est nommé explicitement** (`StoreLocation`,
  `~/Library/Application Support/Pulseon/Pulseon.store`). Un exécutable SwiftPM
  n'a pas de bundle identifier, et SwiftData a ouvert la base d'une autre app.
- **`entity` et `entityName` sont interdits dans un `@Model`** : le premier
  plante, le second **échoue en silence** (colonne NULL). D'où `appName` en
  base, traduit en `entity` à la frontière du cœur.
- **`closeDanglingSessions`** ferme au démarrage *toutes* les sessions qu'un
  arrêt brutal a laissées ouvertes, à la date du dernier signe de vie — ou sur
  leur propre début s'il n'y en a pas.
- **Le signe de vie n'est pas en base.** Un champ réécrit à chaque tick coûtait
  78 Ko par écriture (~450 Mo/jour). `Heartbeat` est un fichier vide dont la
  date de modification est l'information. La base n'est écrite que sur de vrais
  événements.
- **Un seul collecteur** (`InstanceLock`, un `flock`). Le 2026-08-18, deux
  instances ont produit « 51 h de Mac sur 2 h » et, pire, des heures de machine
  éteinte **écrites en base** comme du temps d'écran. `Lane.total` fusionne ses
  propres intervalles : un appareil ne peut pas être allumé deux fois à la
  fois. Leçon : une donnée fausse mais *fermée* ne se distingue plus d'une vraie.
- **Un `@State` avec valeur par défaut s'évalue avant `init`** : le moteur est
  assigné à `_engine` après le verrou, sinon la base s'ouvre avant le contrôle.
- **Chaque collecteur ferme sa propre session** (`closeOpenSession(device:at:)`).
  La veille du Mac ne doit pas couper la soirée de télé.
- **SwiftData refuse `!` dans un prédicat** (`session.end! > from` compile puis
  lève) : écrire `(session.end ?? horizon) > from`. Les lectures sont `throws`,
  pour qu'un échec ne se déguise pas en journée vide.
- **Jamais de `Calendar` dans une boucle chaude** : agréger un an coûtait 11,5 s,
  155 ms avec des frontières de journées calculées une fois puis une dichotomie.
  Et jamais une multiplication par 86 400 : les jours de changement d'heure font
  23 ou 25 h.
- **`ModelContext` ne retient pas son `ModelContainer`** : en test, garder le
  conteneur vivant aussi longtemps que le contexte.

### Identité des apps et catégories

`StoredApp` est une table à part (bundle id, catégorie déclarée brute,
appareil), écrite par `noteApp` **seulement si quelque chose a changé**. Pas
d'`@Attribute(.unique)` (incompatible CloudKit à l'époque, et inutile).

**La catégorie déclarée par macOS est un point de départ** : Firefox et Safari
se disent `productivity`, Brave ne dit rien. Ordre de `AppCategoryRules` :
correction manuelle, liste des navigateurs, déclaration de macOS, `other`.
**Jamais de classement d'après le nom** — un faux rangement est pire qu'un
`other` honnête. La catégorie brute est stockée telle quelle, donc tout
l'historique se reclasse si la table change d'avis.

**Un écran n'est pas un contenu.** La télé sans app nommée a sa propre
catégorie, « Télé » — elle était rangée en « Vidéo et musique », qui affichait
2 h 52 un soir où Musique avait tourné 6 s. Deux catégories simultanées
comptent chacune leur temps : leur somme peut dépasser le total.

**Icônes** : `AppRegistry` les résout par bundle id et les met en cache ;
`nil` est une vraie réponse, l'appelant affiche un glyphe. `loginwindow` reçoit
le cadenas du système. YouTube, sans app macOS, a un logo **dessiné** en
SwiftUI (`BrandLogo`), jamais téléchargé. Les apps utilisées avant le
2026-08-17 à 13 h 16 n'ont pas d'identité en base : **ne pas la deviner
d'après le nom**.

## La télé

`GET http://Samsung.local:8001/api/v2/` rend `PowerState`. Réglage unique du
projet : `defaults write com.arthurlanllier.pulseon TVHost "Samsung.local"`.

Mesuré sur la télé d'Arthur (Samsung `TQ55S90CATXXC`), pas lu dans une doc :

- **Ping et mDNS répondent télé éteinte** : inutilisables. Seul `PowerState`
  tranche.
- **Éteinte, elle refuse le port, répond `standby` ou un `PowerState` vide.**
  Le code teste l'égalité à `on` : tester ce qu'on veut affirmer, jamais son
  complément.
- **Interroger ne la rallume pas**, et l'API répond sans authentification.
- **Trois états** (`TVReading` : `on`, `off`, `unknown`). Sans réseau, on ne
  sait rien ; `unknown` est toléré deux minutes puis la session se ferme au
  dernier instant observé. Une réponse incompréhensible vaut `unknown`.
- **L'app à l'écran** : `/api/v2/applications/<id>` pour chaque identifiant
  d'un catalogue (`TVAppCatalog`), la liste installée n'étant pas exposée.
  **`running` ment, seul `visible` compte.** Le nom vient de la télé ; un 404
  s'apprend une fois. Une app absente du catalogue reste « Télé ».
- **L'entrée HDMI n'est pas lisible** : treize points d'entrée, treize 404. Le
  temps de PS5 reste donc « Télé » — c'est l'essentiel du temps de télé, et
  c'est tout ce qu'on en sait. Seules voies restantes, fermées : le WebSocket
  d'appairage (ne donne pas la source active) et l'API cloud SmartThings
  (dépendance externe et jeton).
- **Le Mac doit être sur le réseau de la maison.** Ce n'est pas un bug : le Mac
  est le seul collecteur, et il part avec Arthur.

**Leçon de la PlayStation**, qui vaut pour toute source future : elle ne savait
dire que *combien*, jamais *quand*, et ce seul défaut a imposé une précaution
dans chaque calcul et chaque écran. Une source à compteur demanderait de
réintroduire tout ce vocabulaire. Ce que l'API Sony fait vraiment est dans
l'historique git de ce fichier (commit de la PR #61), le code est parti.

## La fenêtre et ses écrans

**Fenêtre fixe de 1280 × 720, sans barre de titre**, identité **noire et
blanche à une seule couleur** (bleu électrique), qui suit le thème du Mac
(2026-12-08). **En clair, le fond est du verre** voilé de blanc à 30 %
(`PulseonGround`, 2026-12-09) : la fenêtre est transparente et le verre la
peint. En sombre, le noir reste opaque. Règles visuelles dans la skill
`pulseon-design`.

- **Le logo de l'en-tête est le bouton d'accueil** : il ramène au jour
  d'aujourd'hui depuis n'importe quel écran (2026-12-09).
- **Jour** (`CompactDay`) : l'anneau de la journée par appareil, quatre faits
  (premier écran, dernier écran ou « jusqu'ici », plus longue traite,
  coupures, écart à l'habitude), le pouls de la journée par quart d'heure, les
  apps. Le survol nomme l'app qui occupait l'instant
  (`dominantMoment(from:to:)`, à égalité la première rencontrée).
- **Semaine** (`CompactWeek`) : le même anneau, des faits écrits — jamais une
  moyenne tracée, elle se lirait comme une barre à battre — et les sept
  journées en pied, qui ouvrent le jour au clic. Quatre états de rond : mesuré,
  vrai zéro (point plein), non mesuré (pointillé), à venir (rien).
- **Chronologie** (`CompactTimeline`) : une ligne par app, choisie sur planche
  contre un journal et un cadran. Le nom dans sa colonne, l'axe rogné sur les
  heures vécues, **un morceau par période d'usage** — des passages à moins de
  vingt minutes fusionnent, l'opacité dit la part réellement utilisée. Sur la
  vraie base, Ghostty fait 92 sessions dont 87 de moins de deux minutes : un
  trait par passage donnait une poussière illisible.
- **Deux totaux, deux sens** : `summedTotal` additionne les appareils,
  `coveredTotal` fusionne les instants partagés. Le temps « sur deux écrans »
  vient de `IntervalMath.simultaneity`, pas d'une soustraction (fausse dès
  trois appareils).
- **La comparaison se fait à la même heure du jour**, sur au moins trois
  journées mesurées, en excluant les journées non mesurées. Moins de cinq
  minutes d'écart n'est pas un écart.

**La languette du bord droit** (`EdgeReveal`, `EdgeDock`) : un trait lumineux
toujours visible au milieu du bord droit, qui **devient** le panneau (total,
app du moment, pouls, trois apps) après 0,15 s de survol. Une seule forme qui
change de taille, jamais deux vues qui se remplacent — **pas d'`if` dans la
forme** : un `if` fond deux vues l'une dans l'autre, et la languette allumée
s'effaçait sur place en un flash blanc-bleu (2026-12-09). Fond et pointillé
sont des calques dont seule l'opacité change. **La fermeture a sa propre
courbe**, sans rebond (un rebond sur 4 points faisait trembler la
languette), et le contenu est rogné par la carte qui rétrécit au lieu d'en
déborder. Pas de moniteur global de la souris : la fenêtre fait 12 × 160 points au repos et ne grandit qu'à
l'ouverture, **avec 44 points de marge pour la lueur** — à la taille exacte de
la carte, le flou était coupé net et dessinait un carré bleu.

**Plus de barre de menu** (2026-12-09, « pas de pollution visuelle en haut »).
Tout ce qu'elle portait est dans l'écran **Réglages** (⌘4 ou ⌘,) ; ses alertes
sont passées au bord : la languette devient **pointillée** quand rien n'est
mesuré (collecte suspendue ou en panne — pas la télé injoignable, le Mac
quitte la maison), et le panneau le dit en toutes lettres. On ouvre la
fenêtre d'un **clic sur le panneau**, et c'est tout : un balayage à deux
doigts puis un aperçu de la fenêtre à gauche du panneau ont été essayés et
retirés le même jour — Arthur ne veut pas de geste, et l'aperçu ne montrait
rien de plus que le panneau. **Relancer l'app**
(Spotlight, Finder) sort le panneau du bord, pas la fenêtre (2026-12-09) — le
filet si le bord devenait inaccessible ; il se range seul après 5 s si le
curseur n'y vient pas. Lancée par le `LaunchAgent`, l'app ne reçoit aucun
Apple Event et ne sort rien. La fenêtre est une `NSWindow` faite à la main
(`Agent`) : une scène SwiftUI ne s'ouvre que depuis une vue vivante, et il
n'y en a plus quand la fenêtre est fermée. **Pas d'`App` SwiftUI du tout** :
elle exige une scène, et la scène `Settings` vide laissait une fenêtre
« Pulseon Settings » fantôme à côté de la vraie. Le `@main` démarre AppKit et
pose une barre de menus minimale, sans « Quitter » ⌘Q. Le panneau lit la journée à la
seconde (le disque chaque minute, le tick n'additionne) ; un échec de lecture
y affiche un tiret, jamais un zéro.

**L'app n'apparaît dans le Dock que fenêtre ouverte** (`DockPresence`) :
`LSUIElement` garde ⌘Q hors de portée, sans quoi quitter la fenêtre
arrêterait la collecte. Deux pièges : la fenêtre qui se ferme est encore dans
`NSApp.windows` au moment de `willClose`, et la languette du bord porte elle
aussi une fenêtre (d'où le critère `.titled`). Le retour en `.accessory`
attend 250 ms que l'animation de fermeture soit finie. Le plein écran est
désactivé, et la racine porte `.ignoresSafeArea()` — sans elle la fenêtre
mesurait 1280 × 748.

**Le mouvement part éteint** (`\.pulseonMotion = false` hors de la fenêtre) :
`ImageRenderer` rend une image synchrone, et une animation d'apparition y
sortirait un anneau vide. L'écran de lancement (`LaunchSplash`, 1,1 s) se joue
à l'ouverture de la fenêtre, pas du processus, et sa barre ne porte aucun
pourcentage.

**L'icône** est dessinée en SwiftUI (`PulseonAppIcon`), chaque taille redessinée
plutôt que réduite, d'après la référence `Design/icon-reference-2026-08-19.jpg`.
`Scripts/make-icon.sh` produit le `.icns`, commité dans `Resources/`.

## Ce que coûte l'affichage

Mesuré, pas supposé (banc `Tools/Preview`, cible `Bench`) :

- **Une animation sans fin tient le cycle d'affichage éveillé** : un halo en
  `repeatForever` coûtait un cœur entier, et un point de 8 px seul dans une
  fenêtre vide aussi. D'où la règle 5.
- **Le coût d'une valeur qui change se paie sur toute la vue qui la lit.** Le
  titre de l'ancienne barre de menu, lu dans le corps de l'app, faisait
  réévaluer toutes les scènes chaque seconde : 6,4 % d'un cœur, 1,6 % une fois
  isolé dans une petite vue. Lire ce qui change depuis la plus petite vue
  possible.
- **Optimiser avant d'avoir isolé la cause ne coûte que du temps** : trois
  optimisations du halo n'avaient rien changé.

## Données

**L'export** (`DataExport`, CSV ou JSON depuis les Réglages) sort le **brut**,
jamais l'agrégat : une session ouverte n'a pas de fin, une entité absente reste
vide, les champs inconnus sortent en `null`, chaque instant porte son décalage
horaire, l'échappement RFC 4180 est complet, et les noms commençant par `=` ne
sont pas falsifiés pour protéger un tableur.

**L'historique** : `buildPeriod` rend toutes les journées d'une plage, vides
comprises. La semaine est celle du calendrier, pas les sept derniers jours.

## Construire, installer, vérifier

```
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build && swift test
```

- **`#expect` sur un optionnel comparé à une expression échoue à tort**
  (« 7200.0 == 7200 ») : déballer avec `try #require` d'abord.
- **Un test qui échoue sans raison, ou une suite qui meurt sur un signal 11,
  c'est un build incrémental périmé** : `swift package clean` (et
  `--package-path Tools/Preview` pour la preview).
- **La base sur disque a ses propres tests** (`OnDiskBase`, dossier
  temporaire) : relecture après réouverture, réparation d'un crash, fichier
  abîmé jamais écrasé, aucune écriture sans vrai événement, et les lectures
  de l'app sur un an synthétique à la densité réelle (~300 sessions/jour),
  écrit une fois pour toutes les suites. Ils font passer `swift test` à
  ~15 s. Les plafonds sont des filets loin au-dessus des mesures, notées
  dans `StorePerformanceTests`.
- **Nommer la variable d'une fermeture imbriquée** : un `$0` dans un `map`
  dans un `map` a fait calculer des durées nulles qui compilaient sans un mot.

**Regarder avant de livrer** : `./Scripts/preview.sh` rend les vues en PNG
hors écran (skill `pulseon-preview`). `ImageRenderer` ne dessine ni le verre
(`\.pulseonGlass = false`) ni l'intérieur d'un `ScrollView`. Pour voir le
verre : `--verre` ouvre une vraie fenêtre devant le fond d'écran et ne capture
que sa zone, jamais l'écran entier. Ses PNG sont
redessinés en sRGB : laissés avec leur profil HDR (BT.2100 PQ), ils sortaient
ternes partout, README compris. **Une preview
doit traverser le code testé et ressembler à la vraie base** : une démo à longs
blocs propres a validé une chronologie illisible sur les vraies données. Les
PNG s'ouvrent sur l'écran d'Arthur, pas seulement dans la conversation.

**Rebâtir et réinstaller à la fin de chaque feature**, sans demander :

```
./Scripts/build-app.sh && osascript -e 'quit app "Pulseon"'; sleep 2
rm -rf /Applications/Pulseon.app && cp -R .build/release/Pulseon.app /Applications/ \
  && open /Applications/Pulseon.app
```

Puis vérifier, aucune vérification ne se déduisant des autres : `pgrep -x
Pulseon | wc -l` vaut 1 ; `sfltool dumpbtm | grep -A6 -i pulseon` montre une
seule inscription `legacy agent` ; `PulseonBuildCommit` de l'`Info.plist` vaut
le commit courant ; la base a écrit une session dans la minute. Deux fois, des
« bugs » n'étaient qu'un binaire périmé : c'est pour ça que les Réglages affichent la
date et le commit du build (`BuildStamp`, `+` si l'arbre était modifié).

**Démarrage automatique** : un `LaunchAgent`, activé depuis les Réglages et
seulement de là. `SMAppService` exige une vraie signature, la signature ad-hoc
n'en est pas une. Ne jamais lancer une seconde instance sur la vraie base.
**Le plist porte `ProcessType` `Interactive`** : sans lui, launchd lance l'app
en daemon bridé (CPU et disque), et le panneau saccadait après chaque
redémarrage alors qu'il était fluide lancé depuis Spotlight (2026-12-10).
Un plist périmé est réécrit au lancement (`refreshIfEnabled`).

## Conventions

- **Une branche et une PR par feature**, commits réguliers, front et back
  ensemble. **Arthur relit et fusionne lui-même.**
- **Pas de dette de doc** : ce fichier suit le code, et ne garde que ce qui est
  encore vrai.
- **Les choix visuels se font sur planche** : plusieurs variantes rendues côte
  à côte sur les mêmes données, une seule variable à la fois. Les perdantes
  sont supprimées le jour du choix.
- **Ne pas reproposer** ce qu'Arthur a écarté : la PlayStation, les graphiques
  en colonnes, les objectifs quotidiens, la direction « verre » en sombre et le
  verre presque transparent en clair, le rail unique
  de la chronologie, la découverte réseau de la télé, l'app iOS, un geste ou
  un aperçu pour ouvrir la fenêtre depuis le bord.

## Références

- **Visite guidée du code**, pour Arthur qui apprend Swift :
  https://claude.ai/code/artifact/65616a6f-3229-4a29-bc5f-4b3302b2926a — à
  republier quand l'architecture bouge.
- **Skills maison** : `pulseon-design` (règles et direction visuelle, à charger
  avant de toucher une vue) et `pulseon-preview` (rendre et regarder).
- **Agents** (`.claude/agents/`) : `pulseon-front`, `pulseon-back`,
  `pulseon-tests`, et `pulseon-security` (lecture seule). Chacun recopie les
  pièges de son domaine : **une règle qui change ici change aussi dans l'agent
  qui la recopie.**

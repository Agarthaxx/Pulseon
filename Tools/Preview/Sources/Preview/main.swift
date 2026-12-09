import AppKit
import PulseonCore
import PulseonUI
import SwiftUI

// Rend les vues de Pulseon en PNG, sans lancer l'app.
//
// Deux raisons de ne pas simplement lancer l'app pour regarder : elle démarre
// le collecteur, qui écrirait dans la vraie base en parallèle de l'instance
// déjà en cours ; et une capture d'écran suppose que quelqu'un soit devant
// l'écran pour la prendre.

let day: TimeInterval = 86_400
let dayStart = Calendar.current.startOfDay(for: Date())
let outputDirectory = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp"

// MARK: - Une journée de démonstration

private func block(_ startHour: Double, _ hours: Double, _ entity: String) -> TraceBlock {
    TraceBlock(entity: entity, startOffset: startHour * 3600, duration: hours * 3600)
}

/// Une journée plausible : matinée hachée, coupure du midi, après-midi dense,
/// et un film le soir. Les blocs très courts sont là exprès — c'est le cas qui
/// casse les mises en page.
let macBlocks: [TraceBlock] = [
    block(8.6, 0.4, "Mail"), block(9.1, 1.4, "Xcode"), block(10.6, 0.2, "Brave Browser"),
    block(10.9, 1.1, "Xcode"), block(12.2, 0.3, "Slack"),
    block(14.0, 2.3, "Xcode"), block(16.4, 0.6, "Brave Browser"), block(17.1, 1.2, "Ghostty"),
    block(21.0, 2.1, "IINA"),
    block(23.2, 0.05, "Ghostty"),
    // Volontairement minuscule : c'est le cas qui teste le plancher de
    // visibilité de l'anneau et de la jauge.
    block(13.05, 0.05, "Pixelmator"),
]

/// La télé, avec les horaires réels de la soirée du 2026-08-19 : c'est le cas
/// qui a fait poser la question. Elle recouvre en partie le film sur le Mac,
/// donc la journée porte aussi une simultanéité entre deux écrans.
///
/// **Les deux cas de la télé, côte à côte, parce qu'ils coexistent vraiment.**
/// Depuis que la télé sait nommer l'app à l'écran, elle écrit une entité —
/// mais seulement pour ce que son catalogue reconnaît. Les huit premières
/// minutes n'ont pas de nom : c'est l'entrée HDMI (la PS5 est branchée sur
/// cette télé), ou une app hors catalogue. Ce temps-là reste « Télé », l'autre
/// part vers une vraie catégorie de contenu.
let tvBlocksToday: [TraceBlock] = [
    TraceBlock(entity: nil, startOffset: 19.0 * 3600, duration: 8 * 60),
    TraceBlock(entity: "YouTube", startOffset: 19.16 * 3600, duration: 164 * 60),
]

let macTotal = macBlocks.reduce(0) { $0 + $1.duration }
let tvTotal = tvBlocksToday.reduce(0) { $0 + $1.duration }
let digest = DayDigest(
    date: Calendar.current.dateComponents([.year, .month, .day], from: dayStart),
    lanes: [
        Lane(
            device: .mac, total: macTotal, blocks: macBlocks,
            topEntities: [
                EntityTotal(entity: "Xcode", total: 4.8 * 3600),
                EntityTotal(entity: "Ghostty", total: 1.2 * 3600),
                EntityTotal(entity: "Brave Browser", total: 0.8 * 3600),
            ],
            isConnected: true
        ),
        Lane(
            device: .tv, total: tvTotal, blocks: tvBlocksToday,
            topEntities: [EntityTotal(entity: "YouTube", total: 164 * 60)],
            isConnected: true
        ),
    ],
    summedTotal: macTotal + tvTotal,
    // La télé finit à 21 h 53 et le film sur le Mac démarre à 21 h : les deux
    // écrans se recouvrent de 53 min, décomptées une seule fois ici — c'est tout
    // l'écart entre `summedTotal` et `coveredTotal`.
    coveredTotal: macTotal + tvTotal - 53 * 60
)

/// Une journée sans rien : aucune source branchée. L'état qu'on oublie de
/// dessiner, et celui qu'on voit le premier jour d'utilisation.
let emptyDigest = DayDigest(
    date: digest.date,
    lanes: Device.allCases.map {
        Lane(device: $0, total: 0, blocks: [], topEntities: [], isConnected: false)
    },
    summedTotal: 0, coveredTotal: 0
)

// MARK: - Rendu

@MainActor
func shoot(_ view: some View, size: CGSize, named name: String) {
    let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
    // 2× : on regarde le rendu de près, et l'anticrénelage cache les défauts
    // d'alignement d'un point.
    renderer.scale = 2

    // Redessiné dans un contexte sRGB : sans ça, le PNG sortait avec un profil
    // HDR (BT.2100 PQ) que les visionneuses et GitHub lisaient ternes.
    guard let source = renderer.cgImage,
        let srgb = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
            bytesPerRow: 0, space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else {
        print("échec du rendu : \(name)")
        return
    }
    context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
    guard let flattened = context.makeImage(),
        let png = NSBitmapImageRep(cgImage: flattened).representation(using: .png, properties: [:])
    else {
        print("échec du rendu : \(name)")
        return
    }

    let path = "\(outputDirectory)/\(name).png"
    do {
        try png.write(to: URL(fileURLWithPath: path))
        print(path)
    } catch {
        print("écriture impossible (\(name)) : \(error.localizedDescription)")
    }
}


/// Les icônes de la journée de démonstration.
///
/// L'app, elle, trouve l'identifiant de bundle dans la base (`StoredApp`) ; ici
/// il n'y a pas de base, donc la correspondance est écrite à la main — c'est de
/// la donnée de démonstration, au même titre que les blocs de la journée.
///
/// **Toutes les apps n'y figurent pas exprès** : une app désinstallée, ou
/// utilisée avant que `noteApp` ne tourne, n'a aucune icône — et c'est le cas
/// qu'il faut regarder, la ligne devant rester droite avec un nom sans image au
/// milieu d'apps qui en ont une.
let demoBundleIDs = [
    "Mail": "com.apple.mail",
    "Xcode": "com.apple.dt.Xcode",
    "Brave Browser": "com.brave.Browser",
    "Slack": "com.tinyspeck.slackmacgap",
    "Ghostty": "com.mitchellh.ghostty",
    "IINA": "com.colliderli.iina",
    "Firefox Developer Edition": "org.mozilla.firefoxdeveloperedition",
    "Safari": "com.apple.Safari",
]

let demoIcons = AppIconSource { name in
    // YouTube est l'app de la télé du jeu de démonstration, et n'a pas d'app
    // macOS : c'est le logo dessiné qui le montre, comme dans la vraie app.
    if name == "YouTube", let logo = BrandLogo.youtube.cgImage() {
        return Image(decorative: logo, scale: 2)
    }
    guard
        let bundleID = demoBundleIDs[name],
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    else { return nil }
    return Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
}

/// À quoi la journée a servi.
///
/// **Passe par le vrai `CategoryDigestBuilder`**, et plus par une liste écrite à
/// la main. L'ancienne version décrivait le résultat attendu au lieu de le
/// calculer : le jour où la télé a cessé de tomber dans « Vidéo et musique »,
/// la preview a continué d'afficher l'ancien classement, donc elle ne pouvait
/// pas montrer le changement qu'on lui demandait de vérifier.
///
/// Seul le dictionnaire est écrit ici — c'est ce que le côté macOS résout en
/// lisant la catégorie déclarée de chaque app. Ce qui n'y figure pas retombe
/// sur le défaut de l'appareil.
let assignment = CategoryAssignment(byEntity: [
    "Xcode": .development,
    "Ghostty": .development,
    "IINA": .media,
    "Brave Browser": .web,
    "Slack": .communication,
    "Mail": .communication,
    "Pixelmator": .creation,
    // Nommée par la télé, donc classée par son contenu — ce que `AppRegistry`
    // résout depuis `TVAppCatalog`. Le temps de télé sans nom, lui, n'est pas
    // dans ce dictionnaire et retombe sur « Télé ».
    "YouTube": .media,
])

let categories = CategoryDigestBuilder(classify: assignment.category(for:entity:))
    .build(from: digest)

// MARK: - La journée la plus chargée possible

/// Une journée qui touche **les dix catégories**. `AppCategory` n'en a pas
/// davantage : c'est donc une borne, pas une hypothèse. Elle ne sert qu'à
/// regarder ce que la grille fait quand sa colonne de droite est pleine.
let denseAssignment = CategoryAssignment(byEntity: [
    "Xcode": .development,
    "Brave Browser": .web,
    "Slack": .communication,
    "IINA": .media,
    "Pixelmator": .creation,
    "Notion": .productivity,
    "Baldur's Gate 3": .game,
    // « Sans nom » n'est dans aucune case : il retombe sur `other`, ce qui est
    // précisément la dixième catégorie qu'on cherche à faire apparaître.
])

let denseBlocks: [TraceBlock] = [
    block(8.0, 3.0, "Xcode"),
    block(11.0, 1.0, "Brave Browser"),
    block(12.0, 0.7, "Slack"),
    block(13.0, 1.2, "IINA"),
    block(14.5, 0.6, "Pixelmator"),
    block(15.5, 0.8, "Notion"),
    block(16.5, 1.5, "Baldur's Gate 3"),
    block(18.5, 0.4, "Sans nom"),
]

let denseDigest = DayDigest(
    date: digest.date,
    lanes: [
        Lane(
            device: .mac, total: denseBlocks.reduce(0) { $0 + $1.duration }, blocks: denseBlocks,
            topEntities: [EntityTotal(entity: "Xcode", total: 3 * 3600)], isConnected: true
        ),
        Lane(
            device: .tv, total: 2.0 * 3600,
            blocks: [TraceBlock(entity: nil, startOffset: 20 * 3600, duration: 2 * 3600)],
            topEntities: [], isConnected: true
        ),
    ],
    summedTotal: denseBlocks.reduce(0) { $0 + $1.duration } + 2.0 * 3600,
    coveredTotal: denseBlocks.reduce(0) { $0 + $1.duration } + 2.0 * 3600
)

let denseCategories = CategoryDigestBuilder(classify: denseAssignment.category(for:entity:))
    .build(from: denseDigest)

// MARK: - La semaine

/// Une journée de démonstration réduite à son total.
///
/// Les trois états d'une colonne y sont représentés, parce que ce sont eux qui
/// se confondent si on les dessine mal : une journée **non mesurée** (le
/// collecteur était éteint), un **vrai zéro** mesuré, et une journée **qui n'a
/// pas encore eu lieu**.
private func weekDay(
    mac: Double, tv: Double = 0, measured: Bool = true
) -> DayDigest {
    let hour: TimeInterval = 3600
    return DayDigest(
        date: DateComponents(),
        lanes: [
            Lane(
                device: .mac, total: mac * hour, blocks: [], topEntities: [],
                isConnected: measured
            ),
            Lane(
                device: .tv, total: tv * hour, blocks: [], topEntities: [],
                isConnected: measured && tv > 0
            ),
        ],
        summedTotal: (mac + tv) * hour,
        // Aucun chevauchement dans cette démo : les journées y sont simples.
        coveredTotal: (mac + tv) * hour
    )
}

MainActor.assumeIsolated {
    let calendar = Calendar.current
    let weekStart = calendar.dateInterval(of: .weekOfYear, for: dayStart)?.start ?? dayStart

    /// Volontairement contrastée, et **à plusieurs appareils** : c'est la
    /// composition par couleur qu'il faut pouvoir juger sur un petit rond, pas
    /// seulement la taille. Une journée non mesurée, un vrai zéro, une soirée
    /// de télé, et le week-end qui n'a pas eu lieu.
    let totals: [(mac: Double, tv: Double, measured: Bool)] = [
        (5.4, 0.8, true),
        (0, 0, false),
        (7.1, 1.5, true),
        (0, 0, true),
        (2.3, 2.6, true),
        (0, 0, true),
        (0, 0, true),
    ]
    let todayIndex = 4

    let days = totals.enumerated().map { index, day in
        PeriodPresentation.Day(
            start: calendar.date(byAdding: .day, value: index, to: weekStart) ?? weekStart,
            digest: weekDay(mac: day.mac, tv: day.tv, measured: day.measured),
            isToday: index == todayIndex,
            isFuture: index > todayIndex
        )
    }

    let weekTotal = totals.reduce(0) { $0 + ($1.mac + $1.tv) * 3600 }
    let macTotalWeek = totals.reduce(0) { $0 + $1.mac * 3600 }
    let tvTotalWeek = totals.reduce(0) { $0 + $1.tv * 3600 }

    let weekDigest = PeriodDigest(
        days: days.map(\.digest),
        lanes: [
            Lane(
                device: .mac, total: macTotalWeek, blocks: [],
                topEntities: [
                    EntityTotal(entity: "Xcode", total: 9 * 3600),
                    EntityTotal(entity: "Ghostty", total: 4.2 * 3600),
                    EntityTotal(entity: "Brave Browser", total: 2.4 * 3600),
                ],
                isConnected: true
            ),
            Lane(
                device: .tv, total: tvTotalWeek, blocks: [], topEntities: [],
                isConnected: true
            ),
        ],
        summedTotal: weekTotal,
        coveredTotal: weekTotal,
        daysWithActivity: totals.count { $0.mac + $0.tv > 0 }
    )

    let weekCategories: [CategoryTotal] = [
        CategoryTotal(
            category: .development, total: 13.2 * 3600,
            entities: [
                EntityTotal(entity: "Xcode", total: 9 * 3600),
                EntityTotal(entity: "Ghostty", total: 4.2 * 3600),
            ]
        ),
        CategoryTotal(
            category: .media, total: 3.4 * 3600,
            entities: [EntityTotal(entity: "IINA", total: 3.4 * 3600)]
        ),
        CategoryTotal(
            category: .web, total: 2.4 * 3600,
            entities: [EntityTotal(entity: "Brave Browser", total: 2.4 * 3600)]
        ),
        // Minuscule exprès : le cas qui teste le « < 1 % » et le plancher de la
        // jauge.
        CategoryTotal(
            category: .communication, total: 4 * 60,
            entities: [EntityTotal(entity: "Slack", total: 4 * 60)]
        ),
    ]

    let week = PeriodPresentation(
        digest: weekDigest, days: days, categories: weekCategories)

    @MainActor
    func weekView(_ load: PeriodLoad, canGoForward: Bool, scheme: ColorScheme)
        -> some View
    {
        let palette = PulseonTheme.palette(for: scheme)
        let title: String
        if case .loaded(let period) = load { title = period.title } else { title = "" }
        return VStack(spacing: 0) {
            CompactHeader(
                screen: .constant(.week), title: title, canGoForward: canGoForward,
                palette: palette, onPrevious: {}, onNext: {}
            )
            if case .loaded(let period) = load {
                CompactWeek(period: period, palette: palette)
            }
        }
        .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
        .background(palette.groundGradient)
        .environment(\.colorScheme, scheme)
        .environment(\.appIcons, demoIcons)
    }

    shoot(
        weekView(.loaded(week), canGoForward: false, scheme: .dark),
        size: CompactWindow.size, named: "pulseon-week-dark"
    )
    shoot(
        weekView(.loaded(week), canGoForward: true, scheme: .light),
        size: CompactWindow.size, named: "pulseon-week-light"
    )

    // Une semaine dont rien n'a été mesuré : elle ne doit pas se lire « zéro ».
    let emptyWeek = PeriodPresentation(
        digest: PeriodDigest(
            days: [],
            lanes: Device.allCases.map {
                Lane(device: $0, total: 0, blocks: [], topEntities: [], isConnected: false)
            },
            summedTotal: 0, coveredTotal: 0, daysWithActivity: 0
        ),
        days: days.map {
            PeriodPresentation.Day(
                start: $0.start, digest: weekDay(mac: 0, measured: false),
                isToday: $0.isToday, isFuture: $0.isFuture
            )
        }
    )
    shoot(
        weekView(.loaded(emptyWeek), canGoForward: true, scheme: .dark),
        size: CompactWindow.size, named: "pulseon-week-empty"
    )

}

// MARK: - La chronologie

MainActor.assumeIsolated {
    @MainActor
    func timeline(_ load: DayLoad, canGoForward: Bool, scheme: ColorScheme, cursor: TimeInterval? = nil)
        -> some View
    {
        let palette = PulseonTheme.palette(for: scheme)
        return VStack(spacing: 0) {
            CompactHeader(
                screen: .constant(.timeline), title: "Mar. 08 déc.", canGoForward: canGoForward,
                palette: palette, onPrevious: {}, onNext: {}
            )
            if case .loaded(let day) = load {
                CompactTimeline(day: day, palette: palette, cursor: cursor)
            }
        }
        .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
        .background(palette.groundGradient)
        .environment(\.colorScheme, scheme)
        .environment(\.appIcons, demoIcons)
        .environment(\.pulseonGlass, false)
    }

    // **Après le dernier bloc de la journée, et c'est important.** Le jeu de
    // démonstration s'arrêtait à 19 h 24 alors que ses blocs courent jusqu'à
    // 23 h 15 : la tête de lecture précédait donc du temps d'écran, un état que
    // la vraie app ne peut pas produire (une session ouverte est bornée à
    // l'horizon d'activité). Trouvé en regardant la carte « Déroulé », qui
    // annonçait « dernier écran 23:15 — jusqu'ici » à 19 h 24.
    let now = dayStart.addingTimeInterval(23.4 * 3600)

    // **Le cas qui teste le rail : deux écrans en même temps.** Le film du soir
    // recouvre une session Mac, donc le rail doit se diviser en hauteur — c'est
    // là que se voit ce qu'un total ne dira jamais.
    // Sans entité : une télé allumée ne dit pas ce qu'elle diffuse.
    let tvBlocks: [TraceBlock] = [
        TraceBlock(entity: nil, startOffset: 21.4 * 3600, duration: 1.4 * 3600),
        TraceBlock(entity: nil, startOffset: 13.0 * 3600, duration: 0.6 * 3600),
    ]
    let tvTotal = tvBlocks.reduce(0) { $0 + $1.duration }

    let mixed = DayDigest(
        date: digest.date,
        lanes: [
            Lane(
                device: .mac, total: macTotal, blocks: macBlocks,
                topEntities: [EntityTotal(entity: "Xcode", total: 4.8 * 3600)],
                isConnected: true
            ),
            Lane(device: .tv, total: tvTotal, blocks: tvBlocks, topEntities: [], isConnected: true),
        ],
        summedTotal: macTotal + tvTotal,
        coveredTotal: macTotal + tvTotal
    )

    let mixedDay = DayPresentation(
        digest: mixed, dayStart: dayStart, dayLength: day, now: now,
        categories: CategoryDigestBuilder(classify: assignment.category(for:entity:)).build(from: mixed))

    shoot(
        timeline(.loaded(mixedDay), canGoForward: false, scheme: .dark),
        size: CompactWindow.size, named: "pulseon-timeline-dark"
    )
    shoot(
        timeline(.loaded(mixedDay), canGoForward: false, scheme: .dark, cursor: 20.5 * 3600),
        size: CompactWindow.size, named: "pulseon-timeline-survol"
    )

    shoot(
        timeline(.loaded(mixedDay), canGoForward: true, scheme: .light),
        size: CompactWindow.size, named: "pulseon-timeline-light"
    )

    // Une journée passée : aucune tête de lecture, elle est entièrement jouée.
    let pastDay = DayPresentation(
        digest: digest, dayStart: dayStart.addingTimeInterval(-2 * day),
        dayLength: day, now: nil, categories: categories, today: dayStart
    )
    shoot(
        timeline(.loaded(pastDay), canGoForward: true, scheme: .dark),
        size: CompactWindow.size, named: "pulseon-timeline-past"
    )

    // Rien de mesuré : ça ne doit pas se lire « journée à zéro ».
    let emptyDay = DayPresentation(
        digest: emptyDigest, dayStart: dayStart.addingTimeInterval(-3 * day),
        dayLength: day, now: nil, today: dayStart
    )
    shoot(
        timeline(.loaded(emptyDay), canGoForward: true, scheme: .dark),
        size: CompactWindow.size, named: "pulseon-timeline-empty"
    )

}

// MARK: - L'écran du jour à la taille de la fenêtre d'Arthur

/// La direction éditoriale, arrêtée le 2026-08-24, sur sa fenêtre de
/// 1512 × 949. C'est ce rendu qui a servi à la choisir parmi trois.
let editorialDay = DayPresentation(
    digest: digest, dayStart: dayStart, dayLength: day,
    now: dayStart.addingTimeInterval(23.4 * 3600),
    categories: categories,
    comparison: DayComparison(
        subject: macTotal, average: macTotal - 4_800, referenceDays: 7, isPartial: true
    ),
    anatomy: DayAnatomyBuilder().build(from: digest)
)


// MARK: - L'en-tête d'une journée passée

/// **Le cas signalé par Arthur le 2026-08-25** — « c'est marqué aujourd'hui
/// partout ». Une journée passée porte un bouton de retour à aujourd'hui, et
/// c'est lui qu'il lisait comme une étiquette : il s'écrivait en or, sans
/// cadre, à côté d'un titre qui ne portait que le mot « Journée ».
///
/// Le rendu vérifie les deux moitiés du correctif : la date est le titre, et le
/// retour a la forme d'un bouton. Sans ce cas, l'écran ne se regardait qu'avec
/// `canGoForward: false` — donc jamais avec le bouton qui posait problème.
let pastDay = DayPresentation(
    digest: digest, dayStart: dayStart.addingTimeInterval(-4 * day), dayLength: day,
    now: nil,
    categories: categories,
    anatomy: DayAnatomyBuilder().build(from: digest),
    today: dayStart
)


// MARK: - L'écran de lancement

for scheme in [ColorScheme.dark, .light] {
    shoot(
        LaunchSplash(palette: PulseonTheme.palette(for: scheme), scheme: scheme)
            .environment(\.colorScheme, scheme),
        size: CGSize(width: 860, height: 560),
        named: "pulseon-lancement-\(scheme == .dark ? "sombre" : "clair")"
    )
}

// MARK: - La fenêtre compacte

@MainActor
func compact(_ day: DayPresentation, scheme: ColorScheme, hover: CompactHover? = nil) -> some View {
    let palette = PulseonTheme.palette(for: scheme)
    return VStack(spacing: 0) {
        CompactHeader(
            screen: .constant(.day), title: "Mar 08 déc", canGoForward: false, palette: palette,
            onPrevious: {}, onNext: {}
        )
        CompactDay(day: day, palette: palette, hover: hover)
    }
    .background(palette.groundGradient)
    .environment(\.colorScheme, scheme)
    .environment(\.appIcons, demoIcons)
    .environment(\.pulseonGlass, false)
}

for scheme in [ColorScheme.dark, .light] {
    shoot(
        compact(editorialDay, scheme: scheme), size: CompactWindow.size,
        named: "pulseon-compact-\(scheme == .dark ? "sombre" : "clair")"
    )
}
for (name, hover) in [
    ("anneau", CompactHover.device(.tv)), ("pouls", .moment(offset: 15.6 * 3600)), ("app", .app("Xcode")),
] {
    shoot(compact(editorialDay, scheme: .dark, hover: hover), size: CompactWindow.size, named: "pulseon-survol-\(name)")
}

shoot(
    MomentBubble(
        clock: "15:30", moment: DayMoment(device: .mac, entity: "Xcode", duration: 900), category: .development,
        palette: PulseonTheme.dark
    )
    .padding(30).background(Color.black).environment(\.colorScheme, .dark).environment(\.pulseonGlass, false).environment(\.appIcons, demoIcons),
    size: CGSize(width: 280, height: 130), named: "pulseon-bulle"
)

let denseDay = DayPresentation(
    digest: denseDigest, dayStart: dayStart, dayLength: day, now: nil,
    categories: denseCategories, anatomy: DayAnatomyBuilder().build(from: denseDigest), today: dayStart
)
let emptyCompactDay = DayPresentation(
    digest: emptyDigest, dayStart: dayStart.addingTimeInterval(-3 * day), dayLength: day, now: nil, today: dayStart
)
for (name, presented) in [("dense", denseDay), ("vide", emptyCompactDay), ("passee", pastDay)] {
    shoot(compact(presented, scheme: .dark), size: CompactWindow.size, named: "pulseon-compact-\(name)")
}

// MARK: - La languette du bord de l'écran

for (name, scheme) in [("sombre", ColorScheme.dark), ("clair", .light)] {
    let palette = PulseonTheme.palette(for: scheme)
    // « alerte » : la collecte suspendue. La languette au repos passe en
    // pointillé, le panneau ouvert le dit en toutes lettres.
    for (state, open, alert) in [
        ("repos", false, false), ("ouvert", true, false),
        ("alerte-repos", false, true), ("alerte-ouvert", true, true),
    ] {
        let dock = EdgeDockState()
        dock.isOpen = open
        dock.needsAttention = alert
        shoot(
            // **À la taille de la vraie fenêtre, rognée comme elle** : rendue
            // dans un cadre plus grand, la lueur coupée par la fenêtre ne se
            // voyait pas.
            ZStack(alignment: .trailing) {
                Color(white: scheme == .dark ? 0.3 : 0.75)
                EdgeDock(state: dock, palette: palette) {
                    EdgePanel(day: editorialDay, palette: palette, notice: alert ? "Collecte suspendue" : nil)
                }
                .frame(
                    width: (open ? EdgePanelMetrics.openWindow : EdgePanelMetrics.restingWindow).width,
                    height: (open ? EdgePanelMetrics.openWindow : EdgePanelMetrics.restingWindow).height
                )
                .clipped()
            }
            .frame(width: 420, height: 520)
            .environment(\.colorScheme, scheme)
            .environment(\.appIcons, demoIcons),
            size: CGSize(width: 420, height: 520), named: "pulseon-bord-\(state)-\(name)"
        )
    }
}


// MARK: - L'aperçu de la fenêtre, à gauche du panneau

for (name, scheme) in [("sombre", ColorScheme.dark), ("clair", .light)] {
    let palette = PulseonTheme.palette(for: scheme)
    let dock = EdgeDockState()
    dock.isOpen = true
    dock.isPreviewing = true
    let window = EdgePanelMetrics.previewWindow
    shoot(
        ZStack(alignment: .trailing) {
            Color(white: scheme == .dark ? 0.3 : 0.75)
            EdgeDock(state: dock, palette: palette) {
                EdgePanel(day: editorialDay, palette: palette)
            } preview: {
                DashboardPreview(day: editorialDay, title: "Mercredi 9 décembre", palette: palette)
            }
            .frame(width: window.width, height: window.height)
            .clipped()
        }
        .frame(width: window.width + 60, height: window.height + 40)
        .environment(\.colorScheme, scheme)
        .environment(\.appIcons, demoIcons),
        size: CGSize(width: window.width + 60, height: window.height + 40), named: "pulseon-bord-apercu-\(name)"
    )
}


// MARK: - Les réglages

/// Tout ce que portait le menu de la barre, retirée le 2026-12-09. Deux états :
/// tout va bien, et la collecte suspendue avec la télé injoignable.
for (name, scheme) in [("sombre", ColorScheme.dark), ("clair", .light)] {
    let palette = PulseonTheme.palette(for: scheme)
    for (state, snapshot) in [
        ("normal", SettingsSnapshot(
            isCollecting: true, tvUnreachable: false, launchAtLogin: .enabled,
            lastExport: "28 564 sessions exportées", storePath: "~/Library/Application Support/Pulseon/Pulseon.store",
            build: "Compilée le 9 déc. à 21:40 · e0bd3a1")),
        ("suspendu", SettingsSnapshot(
            isCollecting: false, tvUnreachable: true, launchAtLogin: .disabled,
            storePath: "~/Library/Application Support/Pulseon/Pulseon.store",
            build: "Compilée le 9 déc. à 21:40 · e0bd3a1")),
    ] {
        shoot(
            VStack(spacing: 0) {
                CompactHeader(
                    screen: .constant(.settings), title: nil, canGoForward: false, palette: palette,
                    onPrevious: {}, onNext: {}
                )
                CompactSettings(snapshot: snapshot, actions: .inert, palette: palette)
            }
            .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
            .background(palette.groundGradient)
            .environment(\.colorScheme, scheme),
            size: CompactWindow.size, named: "pulseon-reglages-\(state)-\(name)"
        )
    }
}


// MARK: - La chronologie d'une vraie journée : des centaines de passages

/// **Comme la base d'Arthur, pas comme une démo** : le 2026-12-08, Ghostty
/// comptait 92 sessions dont 87 de moins de deux minutes. La première version
/// de la chronologie, validée sur des blocs longs, devenait une poussière de
/// pilules sur ses vraies données.
MainActor.assumeIsolated {
    var blocks: [TraceBlock] = []
    let apps = ["Ghostty", "Firefox Developer Edition", "Ghostty", "Finder", "Ghostty", "Firefox Developer Edition"]
    for (from, to) in [(9.2, 12.1), (13.6, 17.8), (21.0, 22.4)] {
        var t = from * 3600
        var i = 0
        while t < to * 3600 {
            let length = TimeInterval(40 + (i * 37) % 160)
            blocks.append(TraceBlock(entity: apps[i % apps.count], startOffset: t, duration: length))
            t += length + TimeInterval((i * 13) % 50)
            i += 1
        }
    }
    let total = blocks.reduce(0) { $0 + $1.duration }
    let choppy = DayDigest(
        date: digest.date,
        lanes: [Lane(device: .mac, total: total, blocks: blocks, topEntities: [], isConnected: true)],
        summedTotal: total, coveredTotal: total
    )
    let presented = DayPresentation(
        digest: choppy, dayStart: dayStart, dayLength: 86_400,
        now: dayStart.addingTimeInterval(22.5 * 3600),
        categories: CategoryDigestBuilder(classify: assignment.category(for:entity:)).build(from: choppy)
    )
    for (name, scheme) in [("sombre", ColorScheme.dark), ("clair", .light)] {
        let palette = PulseonTheme.palette(for: scheme)
        shoot(
            VStack(spacing: 0) {
                CompactHeader(
                    screen: .constant(.timeline), title: "Mar. 08 déc.", canGoForward: false,
                    palette: palette, onPrevious: {}, onNext: {}
                )
                CompactTimeline(day: presented, palette: palette)
            }
            .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
            .background(palette.groundGradient)
            .environment(\.colorScheme, scheme)
            .environment(\.appIcons, demoIcons),
            size: CompactWindow.size, named: "pulseon-timeline-vraie-\(name)"
        )
    }
}

// MARK: - La vitrine du README : la fenêtre et la languette, sur un bureau

/// Ce que montre le README : l'app comme on la voit, une fenêtre posée sur un
/// bureau et la languette ouverte contre le bord droit de l'écran. Le fond
/// n'est pas un vrai fond d'écran, juste assez pour détacher la fenêtre.
MainActor.assumeIsolated {
    // À 23 h 15, le dernier instant mesuré : le panneau a une app à nommer.
    let showcaseDay = DayPresentation(
        digest: editorialDay.digest, dayStart: dayStart, dayLength: day,
        now: dayStart.addingTimeInterval(23.25 * 3600),
        categories: editorialDay.categories, comparison: editorialDay.comparison,
        anatomy: editorialDay.anatomy
    )
    for (name, scheme) in [("sombre", ColorScheme.dark), ("clair", .light)] {
        let palette = PulseonTheme.palette(for: scheme)
        let dock = EdgeDockState()
        dock.isOpen = true
        let scene = CGSize(width: 1760, height: 940)
        let wallpaper = scheme == .dark
            ? [Color(red: 0.06, green: 0.08, blue: 0.16), Color(red: 0.01, green: 0.01, blue: 0.03)]
            : [Color(red: 0.80, green: 0.85, blue: 0.96), Color(red: 0.93, green: 0.94, blue: 0.97)]
        shoot(
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: wallpaper, startPoint: .topLeading, endPoint: .bottomTrailing)
                compact(showcaseDay, scheme: scheme)
                    .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(palette.ink.opacity(0.12), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(scheme == .dark ? 0.7 : 0.3), radius: 40, y: 18)
                    .offset(x: 70, y: 110)
                EdgeDock(state: dock, palette: palette) {
                    EdgePanel(day: showcaseDay, palette: palette)
                }
                .frame(width: EdgePanelMetrics.openWindow.width, height: EdgePanelMetrics.openWindow.height)
                .offset(
                    x: scene.width - EdgePanelMetrics.openWindow.width,
                    y: (scene.height - EdgePanelMetrics.openWindow.height) / 2)
            }
            .frame(width: scene.width, height: scene.height)
            .environment(\.colorScheme, scheme)
            .environment(\.appIcons, demoIcons)
            .environment(\.pulseonGlass, false),
            size: scene, named: "pulseon-vitrine-\(name)"
        )
    }
}

// MARK: - Le verre, capturé à l'écran

/// Le verre ne se rend pas par `ImageRenderer` : il est composé par le serveur
/// de fenêtres, d'après ce qui se trouve **derrière** la fenêtre. Ce mode ouvre
/// donc une vraie fenêtre transparente, en clair, avec le vrai fond
/// (`PulseonGround`), devant un fond fait du fond d'écran d'Arthur, et capture
/// **cette zone seulement** — jamais l'écran entier, qui montrerait le reste du
/// bureau.
///
/// C'est ainsi que le verre a été choisi, sur planche, le 2026-12-09.
///
///   swift run --package-path Tools/Preview Preview <dossier> --verre
if CommandLine.arguments.contains("--verre") {
    MainActor.assumeIsolated { GlassShot.run() }
}

@MainActor
enum GlassShot {
    static var windows: [NSWindow] = []

    static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let screen = NSScreen.main!.frame
        let size = CompactWindow.size
        let margin: CGFloat = 48
        let origin = CGPoint(x: (screen.width - size.width) / 2, y: (screen.height - size.height) / 2)
        let zone = CGRect(
            x: origin.x - margin, y: origin.y - margin,
            width: size.width + 2 * margin, height: size.height + 2 * margin)

        // Le fond d'écran d'Arthur, rempli et non ajusté : une bande grise sur
        // les côtés ferait croire que le verre est sombre.
        let backdrop = NSWindow(contentRect: zone, styleMask: [.borderless], backing: .buffered, defer: false)
        backdrop.level = .floating
        let wallpaper = NSView(frame: CGRect(origin: .zero, size: zone.size))
        wallpaper.wantsLayer = true
        if let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) {
            wallpaper.layer?.contents = NSImage(contentsOf: url)
        }
        wallpaper.layer?.contentsGravity = .resizeAspectFill
        backdrop.contentView = wallpaper
        backdrop.orderFrontRegardless()

        let window = NSWindow(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: content)
        window.orderFrontRegardless()
        windows = [backdrop, window]

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            capture(zone, screenHeight: screen.height, named: "pulseon-verre-clair")
            exit(0)
        }
        app.run()
    }

    static var content: some View {
        let palette = PulseonTheme.palette(for: .light)
        return VStack(spacing: 0) {
            CompactHeader(
                screen: .constant(.day), title: "Mar 08 déc", canGoForward: false, palette: palette,
                onPrevious: {}, onNext: {}
            )
            CompactDay(day: editorialDay, palette: palette)
        }
        .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
        .ignoresSafeArea()
        .background(PulseonGround(Rectangle(), palette: palette))
        .environment(\.colorScheme, .light)
        .environment(\.appIcons, demoIcons)
        // Le chiffre qui monte s'arrêterait n'importe où, et le pointeur
        // d'Arthur allumerait un survol : on regarde un fond, pas un instant.
        .environment(\.pulseonMotion, false)
        .allowsHitTesting(false)
    }

    /// Capture la zone, en points depuis le coin haut gauche de l'écran.
    static func capture(_ zone: CGRect, screenHeight: CGFloat, named name: String) {
        let top = screenHeight - zone.maxY
        let rect = "\(Int(zone.minX)),\(Int(top)),\(Int(zone.width)),\(Int(zone.height))"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-R", rect, "\(outputDirectory)/\(name).png"]
        try? task.run()
        task.waitUntilExit()
        print("\(outputDirectory)/\(name).png")
    }
}

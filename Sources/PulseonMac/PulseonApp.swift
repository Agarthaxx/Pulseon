import PulseonCore
import PulseonMacKit
import PulseonUI
import SwiftData
import SwiftUI

/// Le verrou de collecte, tenu tant que le processus vit. Global et non local,
/// pour qu'il ne soit jamais libéré avant la fin — un `flock` relâché rouvrirait
/// la porte à un second collecteur.
@MainActor private let collectionLock = InstanceLock()

/// Agent en barre de menu. Il n'a pas de fenêtre principale : la collecte
/// doit tourner en continu, indépendamment de toute fenêtre ouverte, et
/// c'est ce qui remplace le trio script + venv + launchd de la v1.
@main
struct PulseonApp: App {
    // Déclaré sans valeur initiale, et c'est volontaire : l'expression par
    // défaut d'un `@State` est évaluée **avant** le corps d'`init`, donc un
    // `= CollectionEngine()` ici ouvrirait la base et lancerait la collecte
    // avant même le contrôle d'instance unique juste en dessous.
    @State private var engine: CollectionEngine

    init() {
        // Un seul Pulseon écrit dans la base. Deux se sont partagé la même le
        // 2026-08-18 — le `LaunchAgent` et un élément d'ouverture ajouté à la
        // main — et la journée affichait 51 h au lieu de 2 h. Voir
        // `InstanceLock` pour le détail du dégât.
        //
        // Le second part sans rien dire : c'est un agent, il n'a pas de fenêtre
        // où s'expliquer, et celui qui tient déjà le verrou mesure très bien.
        // `exit` et pas `NSApp.terminate` — AppKit n'a pas fini de démarrer.
        guard collectionLock.acquire() else {
            FileHandle.standardError.write(
                Data("Pulseon tourne déjà : cette instance s'arrête.\n".utf8)
            )
            exit(0)
        }

        // L'agent devient une vraie app tant qu'une fenêtre est ouverte : icône
        // Dock, menus, ⌘W, ⌘Tab, plein écran. Puis il redevient invisible, pour
        // que ⌘Q ne soit jamais à portée de main — la collecte ne doit pas
        // pouvoir s'arrêter en fermant une fenêtre.
        DockPresence.shared.start()

        _engine = State(wrappedValue: CollectionEngine())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(engine: engine)
        } label: {
            MenuBarLabel(engine: engine)
        }
        .menuBarExtraStyle(.menu)
        .modelContainer(engine.container)

        // La fenêtre du dashboard. Elle n'existe que si on l'ouvre : l'app
        // reste un agent, et la collecte n'a jamais dépendu d'une fenêtre.
        Window("Pulseon", id: DashboardWindow.id) {
            DashboardWindow(browser: engine.browser, periods: engine.periods)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .modelContainer(engine.container)
    }
}

/// Le libellé de la barre de menu : l'icône et le total du jour.
///
/// **Une vue à part, et c'est une correction de performance mesurée.** Le
/// libellé était écrit directement dans le corps de `PulseonApp`, qui lisait
/// donc `engine.menuBarTitle` — une valeur qui change **chaque seconde**. À
/// chaque changement, SwiftUI réévaluait tout le corps de l'app :
/// `MenuBarExtra`, mais aussi la scène `Window` du dashboard et ses deux
/// `.modelContainer`, alors même qu'aucune fenêtre n'est ouverte.
///
/// Coût relevé sur l'app installée, agent seul, aucune fenêtre : **6,4 % d'un
/// cœur en continu**, contre 0,38 % le titre gelé — et 1,4 % pour ce même geste
/// dans une sonde minimale. On payait donc quatre fois le prix du compteur.
///
/// Ici, seule cette vue-ci dépend du titre : le graphe de scènes n'est plus
/// reconstruit. **Même leçon que le halo du fond : isoler ce qui change.**
///
/// `Label(_:systemImage:)` ne convient pas, et ça a été vu à l'exécution : le
/// libellé d'un `MenuBarExtra` est traité comme une icône de barre de menu,
/// donc le texte est silencieusement jeté et le total n'apparaît qu'en ouvrant
/// le menu. Un `Text` qui *interpole* l'image garde les deux, parce que tout
/// est alors un seul texte aux yeux du système.
private struct MenuBarLabel: View {
    let engine: CollectionEngine
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("\(Image(systemName: engine.menuBarSymbol)) \(engine.menuBarTitle)")
            // Le libellé vit aussi longtemps que l'agent : c'est le seul
            // endroit toujours présent qui tienne `openWindow`.
            .onAppear { installEdge() }
    }

    private func installEdge() {
        guard edgeReveal == nil else { return }
        let engine = engine
        let openWindow = openWindow
        let reveal = EdgeReveal { state in
            EdgeRoot(state: state, engine: engine) {
                edgeReveal?.close()
                engine.browser.goToToday()
                DockPresence.shared.prepareForWindow()
                openWindow(id: DashboardWindow.id)
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
        }
        reveal.start()
        edgeReveal = reveal
    }
}

/// Tenu pour toute la vie du processus : la bande du bord doit survivre à
/// toute vue qui l'a installée.
@MainActor private var edgeReveal: EdgeReveal?

/// La languette et son panneau. La journée n'est lue que panneau ouvert :
/// au repos, rien ici ne dépend du tick de la seconde.
private struct EdgeRoot: View {
    let state: EdgeDockState
    let engine: CollectionEngine
    let onOpen: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = PulseonTheme.palette(for: scheme)
        EdgeDock(state: state, palette: palette) {
            if let day = engine.todayPresentation() {
                EdgePanel(day: day, palette: palette)
                    .environment(\.appIcons, engine.browser.appIcons)
                    .environment(\.pulseonMotion, true)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onOpen)
            }
        }
    }
}

/// La fenêtre du dashboard, et rien d'autre : elle relit la journée à
/// l'ouverture et chaque minute, puis laisse `CompactDay` dessiner.
private struct DashboardWindow: View {
    static let id = "dashboard"

    let browser: DayBrowser
    let periods: PeriodBrowser

    /// L'écran affiché. Un `@State` et non un réglage persistant : rouvrir
    /// Pulseon doit montrer la journée, qui est la question à laquelle l'app
    /// répond en premier.
    @State private var screen: PulseonScreen = .day

    /// Dans quel sens la dernière navigation est allée, pour que la journée
    /// glisse **dans le sens du geste**. Sans ça, reculer et avancer produisent
    /// la même transition et l'animation ne dit plus rien.
    @State private var direction: SlideDirection = .forward

    @Environment(\.colorScheme) private var scheme

    /// Vrai tant que l'écran de lancement couvre la fenêtre.
    ///
    /// Il se rejoue à **chaque ouverture de fenêtre**, et non une fois par
    /// démarrage du processus : Pulseon est un agent qui vit des jours sans
    /// fenêtre, donc « une fois par lancement » voudrait dire « presque
    /// jamais ». Le lancement, pour qui s'en sert, c'est l'ouverture de la
    /// fenêtre — et c'est aussi le moment où la journée se lit sur le disque,
    /// donc le seul où il y a quelque chose à couvrir.
    @State private var launching = true

    /// La journée en cours grandit pendant qu'on la regarde. Une minute suffit
    /// — un bloc d'une minute fait moins d'un point de large sur 24 h, donc
    /// rafraîchir plus vite ne changerait rien à ce qu'on voit. Ici, à la
    /// différence de la barre de menu, ce sont de vraies lectures de base.
    private let refresh = Timer.publish(every: 60, tolerance: 15, on: .main, in: .common)
        .autoconnect()

    var body: some View {
        let palette = PulseonTheme.palette(for: scheme)

        ZStack {
            VStack(spacing: 0) {
                CompactHeader(
                    screen: $screen,
                    title: headerTitle,
                    canGoForward: screen == .week ? periods.canGoForward : browser.canGoForward,
                    palette: palette,
                    onPrevious: goBack,
                    onNext: goForward
                )

                switch screen {
                case .day:
                    Group {
                        switch browser.load {
                        case .loaded(let day):
                            CompactDay(day: day, palette: palette)
                        case .failed(let reason):
                            failure(reason, palette: palette)
                        }
                    }
                    .id(browser.dayStart)
                    .transition(direction.transition)
                case .week:
                    Group {
                        switch periods.load {
                        case .loaded(let period):
                            CompactWeek(period: period, palette: palette) { date in
                                direction = .forward
                                browser.go(to: date)
                                withAnimation(PulseonMotion.slide) { screen = .day }
                            }
                        case .failed(let reason):
                            failure(reason, palette: palette)
                        }
                    }
                    .id(periods.weekStart)
                    .transition(direction.transition)
                case .timeline:
                    Group {
                        switch browser.load {
                        case .loaded(let day):
                            CompactTimeline(day: day, palette: palette)
                        case .failed(let reason):
                            failure(reason, palette: palette)
                        }
                    }
                    .id(browser.dayStart)
                    .transition(direction.transition)
                }
            }
            .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
            .clipped()
            .background(PulseonGround(Rectangle(), palette: palette))
            .ignoresSafeArea()
            .background(keyboard)
            // Les icônes descendent par l'environnement : les lignes qui les
            // affichent sont imbriquées loin sous le dashboard, et les traverser
            // toutes avec un argument de plus rendrait chaque vue intermédiaire
            // dépendante d'une chose qu'elle n'utilise pas.
            .environment(\.appIcons, browser.appIcons)
            .onAppear { reloadVisible() }
            // **Seul l'écran visible est relu.** Relire les deux chaque minute
            // doublerait les requêtes pour une vue que personne ne regarde ; celle
            // qu'on découvre est rafraîchie au moment où on l'affiche.
            .onChange(of: screen) { reloadVisible() }
            .onReceive(refresh) { _ in reloadVisible() }
            .onKeyPress(.leftArrow) { goBack(); return .handled }
            .onKeyPress(.rightArrow) { goForward(); return .handled }

            if launching {
                // Au-dessus de tout : il couvre la lecture du disque, donc
                // l'instant où le dashboard n'a encore rien à montrer. En clair,
                // son verre floute le dashboard qui se prépare dessous.
                LaunchSplash(palette: palette, scheme: scheme)
                    .transition(.opacity)
            }
        }
        // La taille est posée sur tout, écran de lancement compris : il
        // s'étire à la place offerte, et avec `.contentSize` la fenêtre
        // aurait alors suivi la taille mémorisée de l'ancienne fenêtre.
        .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
        // La barre de titre masquée garde sa place dans la zone sûre : sans
        // ça, la fenêtre mesurait 720 + 28 points, une bande vide en haut.
        // L'en-tête est dessiné pour accueillir les feux de la fenêtre.
        .ignoresSafeArea()
        // La fenêtre elle-même est transparente : c'est `PulseonGround` qui
        // peint, du verre en clair. Sans ça, le fond opaque de la fenêtre
        // passait derrière le verre et il n'y avait plus rien à voir à travers.
        .modifier(TransparentWindow())
        // **Le mouvement n'est allumé qu'ici.** Partout ailleurs — previews,
        // rendus hors écran — les vues se dessinent complètes. Voir
        // `PulseonMotion`.
        .environment(\.pulseonMotion, true)
        .task {
            try? await Task.sleep(
                nanoseconds: UInt64(PulseonMotion.launchHold * 1_000_000_000))
            withAnimation(PulseonMotion.launchFade) { launching = false }
        }
    }

    /// Navigue, en retenant le sens pour la transition.
    private var headerTitle: String {
        switch screen {
        case .day, .timeline: Self.headerDate.string(from: browser.dayStart)
        case .week:
            if case .loaded(let period) = periods.load { period.title } else { "Semaine" }
        }
    }

    /// Une lecture qui échoue se dit, au lieu de passer pour une journée vide.
    private func failure(_ reason: String, palette: PulseonPalette) -> some View {
        Text("Lecture impossible — \(reason)")
            .foregroundStyle(palette.inkSoft)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static let headerDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEE dd MMM")
        return formatter
    }()

    private func navigate(_ way: SlideDirection, _ move: () -> Void) {
        direction = way
        withAnimation(PulseonMotion.slide) { move() }
    }

    /// Les raccourcis clavier.
    ///
    /// Des boutons cachés plutôt qu'un `.commands` : la fenêtre appartient à un
    /// agent en barre de menu, dont la barre de menus n'existe que le temps
    /// d'une fenêtre ouverte (voir `DockPresence`). Un raccourci porté par la
    /// vue vit exactement aussi longtemps que la fenêtre qu'il pilote.
    ///
    /// **Les flèches ne sont pas des `keyboardShortcut`** : une flèche seule
    /// n'est pas un raccourci de menu, et l'affecter à un bouton invisible la
    /// volerait à tout champ de saisie. `onKeyPress` la rend au premier
    /// répondant qui en veut.
    @ViewBuilder
    private var keyboard: some View {
        ZStack {
            Button("") { screen = .day }.keyboardShortcut("1", modifiers: .command)
            Button("") { screen = .week }.keyboardShortcut("2", modifiers: .command)
            Button("") { screen = .timeline }.keyboardShortcut("3", modifiers: .command)
            Button("") { goToStart() }.keyboardShortcut("t", modifiers: .command)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// Ramène à aujourd'hui — ou à la semaine en cours, selon l'écran regardé.
    private func goToStart() {
        switch screen {
        case .day, .timeline: navigate(.forward, browser.goToToday)
        case .week: navigate(.forward, periods.goToCurrentWeek)
        }
    }

    private func goBack() {
        switch screen {
        case .day, .timeline: navigate(.backward, browser.goToPreviousDay)
        case .week: navigate(.backward, periods.goToPreviousWeek)
        }
    }

    private func goForward() {
        switch screen {
        case .day, .timeline:
            guard browser.canGoForward else { return }
            navigate(.forward, browser.goToNextDay)
        case .week:
            guard periods.canGoForward else { return }
            navigate(.forward, periods.goToNextWeek)
        }
    }

    private func reloadVisible() {
        switch screen {
        case .day, .timeline: browser.reload()
        case .week: periods.reload()
        }
    }
}

private struct MenuContent: View {
    let engine: CollectionEngine
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // On lit la journée déjà relue par le moteur, sans relancer de requête
        // à chaque ouverture du menu : elle date d'une minute au plus.
        let digest = engine.today

        if let failure = engine.failure {
            Text("⚠︎ Rien n'est enregistré — \(failure)")
        }

        if let digest {
            Text("Aujourd'hui — \(format(digest.coveredTotal)) devant un écran")

            ForEach(digest.lanes.filter(\.isConnected), id: \.device) { lane in
                Text("\(lane.device.label) · \(format(lane.total))")
            }
        } else {
            // Pas « 0 min » : on ne sait pas, et le dire est plus honnête.
            Text("⚠︎ Lecture impossible — \(engine.readFailure ?? "raison inconnue")")
        }

        // Injoignable n'est pas éteinte : le dire évite de croire à une soirée
        // sans télé alors qu'on n'en sait rien.
        if engine.tvIsUnreachable {
            Text("⚠︎ TV injoignable — état inconnu")
        }

        Divider()

        Button("Ouvrir la journée") {
            engine.browser.goToToday()
            // Devenir une vraie app *avant* d'ouvrir, sinon la fenêtre apparaît
            // un instant sans sa barre de menus. Voir `DockPresence`.
            DockPresence.shared.prepareForWindow()
            openWindow(id: DashboardWindow.id)
            // Sans ça la fenêtre s'ouvre derrière : une app en barre de menu
            // n'est pas active au moment du clic.
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut("j")

        Divider()

        Button("Exporter en CSV…") { engine.export(.csv) }
        Button("Exporter en JSON…") { engine.export(.json) }
        if let lastExport = engine.lastExport {
            Text(lastExport)
        }

        Divider()

        Button(engine.isCollecting ? "Suspendre la collecte" : "Reprendre la collecte") {
            engine.isCollecting ? engine.stop() : engine.start()
        }

        launchAtLoginItem

        Button("Quitter Pulseon") {
            engine.stop()
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")

        Divider()

        // **De quand date ce qui tourne.** Deux fois, une app périmée dans
        // /Applications a fait passer du travail réel pour des bugs : rien ne
        // distinguait « le correctif ne marche pas » de « le correctif n'est
        // pas là ». Cette ligne répond sans rien lancer. Voir `BuildStamp`.
        //
        // En dernière position et sans action : c'est une information de
        // diagnostic, pas une commande, et elle ne doit pas se disputer la
        // place avec ce dont on se sert tous les jours.
        Text(BuildStamp.current)
    }

    /// Le menu dit toujours la vérité sur l'état réel du système : si l'app
    /// tourne hors bundle, on l'annonce au lieu d'afficher une case à cocher
    /// qui ne cocherait rien.
    @ViewBuilder
    private var launchAtLoginItem: some View {
        switch engine.launchAtLogin {
        case .unavailable:
            Text("Démarrage auto — installe Pulseon dans Applications")
        case .enabled:
            Button("✓ Lancer au démarrage") { engine.setLaunchAtLogin(false) }
        case .disabled:
            Button("Lancer au démarrage") { engine.setLaunchAtLogin(true) }
        }
    }

    private func format(_ seconds: TimeInterval) -> String {
        DurationFormat.long(seconds)
    }
}

/// Retire le fond que macOS peint sous le contenu d'une fenêtre.
private struct TransparentWindow: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.containerBackground(.clear, for: .window)
        } else {
            content
        }
    }
}

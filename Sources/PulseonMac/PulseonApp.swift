import AppKit
import PulseonCore
import PulseonMacKit
import PulseonUI
import SwiftData
import SwiftUI

/// Le verrou de collecte, tenu tant que le processus vit. Global et non local,
/// pour qu'il ne soit jamais libéré avant la fin — un `flock` relâché rouvrirait
/// la porte à un second collecteur.
@MainActor private let collectionLock = InstanceLock()

/// Un agent sans barre de menu : Pulseon vit au bord droit de l'écran.
///
/// **La barre de menu est partie le 2026-12-09**, à la demande d'Arthur : pas
/// de « pollution visuelle en haut ». Ce qu'elle portait est passé dans
/// l'écran Réglages, et ses deux rôles d'alerte dans la languette (pointillé
/// quand rien n'est mesuré) et le panneau (la phrase qui le dit).
///
/// Relancer l'app (Spotlight, Finder) sort le panneau du bord ; un clic sur
/// le panneau ouvre la fenêtre.
@main
enum PulseonApp {
    /// AppKit pur, sans `App` SwiftUI : une `App` exige une scène, et la seule
    /// qui ne s'ouvre pas d'elle-même — `Settings` — laissait quand même une
    /// fenêtre « Pulseon Settings » vide dans la liste, visible à côté de la
    /// vraie (2026-12-09). Sans scène, plus de fenêtre fantôme.
    @MainActor
    static func main() {
        // Un seul Pulseon écrit dans la base. Deux se sont partagé la même le
        // 2026-08-18 — le `LaunchAgent` et un élément d'ouverture ajouté à la
        // main — et la journée affichait 51 h au lieu de 2 h. Voir
        // `InstanceLock` pour le détail du dégât.
        //
        // Le second part sans rien dire : celui qui tient déjà le verrou mesure
        // très bien. Relancer l'app qui tourne n'arrive pas ici : macOS
        // réveille l'instance en place.
        guard collectionLock.acquire() else {
            FileHandle.standardError.write(
                Data("Pulseon tourne déjà : cette instance s'arrête.\n".utf8)
            )
            exit(0)
        }

        let app = NSApplication.shared
        let delegate = AgentDelegate()
        app.delegate = delegate
        app.mainMenu = AgentMenu.make()

        // L'agent devient une vraie app tant qu'une fenêtre est ouverte : icône
        // Dock, menus, ⌘W, ⌘Tab. Puis il redevient invisible.
        DockPresence.shared.start()

        Agent.shared.engine = CollectionEngine()
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// La barre de menus, quand la fenêtre est ouverte. Faite à la main, donc
/// réduite à ce qui sert : **pas de « Quitter » ⌘Q**, un réflexe qui
/// arrêterait la collecte en croyant fermer une fenêtre. Quitter se fait
/// depuis les Réglages, exprès.
@MainActor
enum AgentMenu {
    static func make() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu(title: "Pulseon")
        appMenu.addItem(withTitle: "Masquer Pulseon", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = appMenu.addItem(
            withTitle: "Masquer les autres", action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        main.addItem(submenu: appMenu)

        let windowMenu = NSMenu(title: "Fenêtre")
        windowMenu.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Placer dans le Dock", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu: windowMenu)
        NSApplication.shared.windowsMenu = windowMenu
        return main
    }
}

private extension NSMenu {
    func addItem(submenu: NSMenu) {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        addItem(item)
    }
}

/// Le démarrage et la relance de l'app.
@MainActor
final class AgentDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Agent.shared.installEdge()
        // Lancée à la main, l'app sort son panneau du bord, pas sa fenêtre
        // (choix d'Arthur, 2026-12-09) : c'est ce qui dit qu'elle tourne, et
        // la fenêtre n'est qu'à un clic. Lancée par le `LaunchAgent` à
        // l'ouverture de session, elle n'a reçu aucun Apple Event et ne sort
        // rien.
        if NSAppleEventManager.shared().currentAppleEvent?.eventID == AEEventID(kAEOpenApplication) {
            Agent.shared.revealEdge()
        }
    }

    /// Relancer l'app qui tourne déjà (Spotlight, Finder) : le panneau du
    /// bord — ou la fenêtre ramenée devant, si elle est ouverte.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Agent.shared.revealEdge()
        return false
    }
}

/// L'agent : le moteur, le bord de l'écran et la fenêtre. Tenu pour toute la
/// vie du processus.
@MainActor
final class Agent {
    static let shared = Agent()

    var engine: CollectionEngine!
    private var edge: EdgeReveal?
    private var dashboard: NSWindow?

    func installEdge() {
        guard edge == nil else { return }
        let engine = engine!
        let reveal = EdgeReveal { state in
            EdgeRoot(state: state, engine: engine) { Agent.shared.showDashboard() }
        }
        reveal.start()
        edge = reveal
    }

    /// Le panneau du bord, sauf si la fenêtre est déjà ouverte : alors elle.
    func revealEdge() {
        if let dashboard, dashboard.isVisible {
            showDashboard()
        } else {
            edge?.reveal()
        }
    }

    /// Ouvre la fenêtre sur la journée, ou la ramène devant si elle l'est déjà.
    func showDashboard() {
        edge?.close()
        if let dashboard, dashboard.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            dashboard.makeKeyAndOrderFront(nil)
            return
        }
        engine.browser.goToToday()
        // Devenir une vraie app *avant* d'ouvrir, sinon la fenêtre apparaît un
        // instant sans sa barre de menus. Voir `DockPresence`.
        DockPresence.shared.prepareForWindow()
        // Une fenêtre neuve à chaque ouverture : l'écran de lancement se joue
        // à l'ouverture, et une vue réutilisée aurait gardé son état d'avant.
        let window = makeWindow()
        dashboard = window
        window.center()
        // Sans ça la fenêtre s'ouvre derrière : un agent n'est pas l'app active.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// La fenêtre, faite à la main plutôt qu'en scène SwiftUI : une scène ne
    /// s'ouvre que depuis une vue vivante (`openWindow`), et sans barre de
    /// menu il n'y en a plus aucune quand la fenêtre est fermée.
    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: CompactWindow.size),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Pulseon"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.collectionBehavior = [.fullScreenNone]
        window.isReleasedWhenClosed = false
        // Transparente : c'est `PulseonGround` qui peint, du verre en clair.
        window.isOpaque = false
        window.backgroundColor = .clear
        let host = NSHostingView(rootView: DashboardWindow(engine: engine))
        host.sizingOptions = []
        window.contentView = host
        return window
    }
}

/// La languette et son panneau. La journée n'est lue que panneau ouvert :
/// au repos, rien ici ne dépend du tick de la seconde.
private struct EdgeRoot: View {
    let state: EdgeDockState
    let engine: CollectionEngine
    let onOpen: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = PulseonTheme.palette(for: scheme)
        let settings = engine.settings
        EdgeDock(state: state, palette: palette) {
            if let day = engine.todayPresentation() {
                EdgePanel(day: day, palette: palette, notice: settings.notice)
                    .environment(\.appIcons, engine.browser.appIcons)
                    .environment(\.pulseonMotion, true)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onOpen)
            }
        } preview: {
            if let day = engine.todayPresentation() {
                DashboardPreview(
                    day: day, title: DashboardWindow.headerDate.string(from: Date()), palette: palette)
                    .environment(\.appIcons, engine.browser.appIcons)
                    // L'aperçu ne réagit à rien, sauf au clic, qui ouvre.
                    .overlay { Color.clear.contentShape(Rectangle()).onTapGesture(perform: onOpen) }
            }
        }
        .onChange(of: settings.needsAttention, initial: true) { _, attention in
            state.needsAttention = attention
        }
    }
}

/// La fenêtre du dashboard, et rien d'autre : elle relit la journée à
/// l'ouverture et chaque minute, puis laisse `CompactDay` dessiner.
private struct DashboardWindow: View {
    let engine: CollectionEngine

    private var browser: DayBrowser { engine.browser }
    private var periods: PeriodBrowser { engine.periods }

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
    /// différence du panneau du bord, ce sont de vraies lectures de base.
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
                case .settings:
                    CompactSettings(snapshot: engine.settings, actions: settingsActions, palette: palette)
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
    /// Nil sur les réglages : rien à parcourir, l'en-tête n'a pas de flèches.
    private var headerTitle: String? {
        switch screen {
        case .day, .timeline: Self.headerDate.string(from: browser.dayStart)
        case .week:
            if case .loaded(let period) = periods.load { period.title } else { "Semaine" }
        case .settings: nil
        }
    }

    private var settingsActions: SettingsActions {
        let engine = engine
        return SettingsActions(
            toggleCollecting: { engine.isCollecting ? engine.stop() : engine.start() },
            setLaunchAtLogin: { engine.setLaunchAtLogin($0) },
            exportCSV: { engine.export(.csv) },
            exportJSON: { engine.export(.json) },
            quit: {
                engine.stop()
                NSApplication.shared.terminate(nil)
            }
        )
    }

    /// Une lecture qui échoue se dit, au lieu de passer pour une journée vide.
    private func failure(_ reason: String, palette: PulseonPalette) -> some View {
        Text("Lecture impossible — \(reason)")
            .foregroundStyle(palette.inkSoft)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static let headerDate: DateFormatter = {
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
    /// agent, dont la barre de menus n'existe que le temps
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
            Button("") { screen = .settings }.keyboardShortcut("4", modifiers: .command)
            Button("") { screen = .settings }.keyboardShortcut(",", modifiers: .command)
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
        case .settings: break
        }
    }

    private func goBack() {
        switch screen {
        case .day, .timeline: navigate(.backward, browser.goToPreviousDay)
        case .week: navigate(.backward, periods.goToPreviousWeek)
        case .settings: break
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
        case .settings: break
        }
    }

    private func reloadVisible() {
        switch screen {
        case .day, .timeline: browser.reload()
        case .week: periods.reload()
        case .settings: break
        }
    }
}

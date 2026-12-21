import SwiftUI

/// Ce que l'écran des réglages affiche : l'état réel du collecteur, lu au
/// moment de l'ouvrir. Une valeur, pour que la preview le rende sans moteur.
public struct SettingsSnapshot: Equatable, Sendable {
    public enum LaunchAtLogin: Equatable, Sendable {
        case enabled, disabled
        /// Hors de `/Applications`, l'agent de démarrage pointerait vers un
        /// binaire qui peut disparaître : on le dit plutôt que d'offrir une case.
        case unavailable
    }

    public var isCollecting: Bool
    /// L'écriture en base a échoué : plus rien n'est enregistré.
    public var collectionFailure: String?
    /// La lecture a échoué : ce qui s'affiche n'est pas fiable.
    public var readFailure: String?
    public var tvUnreachable: Bool
    public var launchAtLogin: LaunchAtLogin
    public var lastExport: String?
    public var storePath: String
    public var build: String

    public init(
        isCollecting: Bool, collectionFailure: String? = nil, readFailure: String? = nil,
        tvUnreachable: Bool, launchAtLogin: LaunchAtLogin, lastExport: String? = nil,
        storePath: String, build: String
    ) {
        self.isCollecting = isCollecting
        self.collectionFailure = collectionFailure
        self.readFailure = readFailure
        self.tvUnreachable = tvUnreachable
        self.launchAtLogin = launchAtLogin
        self.lastExport = lastExport
        self.storePath = storePath
        self.build = build
    }

    /// Quelque chose n'est pas mesuré en ce moment. Pas la télé injoignable :
    /// le Mac quitte la maison avec Arthur, et ce n'est pas une panne.
    public var needsAttention: Bool {
        !isCollecting || collectionFailure != nil || readFailure != nil
    }

    /// La phrase qui le dit, pour le panneau du bord.
    public var notice: String? {
        if let collectionFailure { return "Rien n'est enregistré — \(collectionFailure)" }
        if let readFailure { return "Lecture impossible — \(readFailure)" }
        if !isCollecting { return "Collecte suspendue" }
        return nil
    }
}

/// Ce que l'écran des réglages sait faire. Le moteur vit de l'autre côté de la
/// frontière (`PulseonMacKit`) : l'écran ne reçoit que des fonctions.
public struct SettingsActions {
    public var toggleCollecting: () -> Void
    public var setLaunchAtLogin: (Bool) -> Void
    public var exportCSV: () -> Void
    public var exportJSON: () -> Void
    public var quit: () -> Void

    public init(
        toggleCollecting: @escaping () -> Void, setLaunchAtLogin: @escaping (Bool) -> Void,
        exportCSV: @escaping () -> Void, exportJSON: @escaping () -> Void, quit: @escaping () -> Void
    ) {
        self.toggleCollecting = toggleCollecting
        self.setLaunchAtLogin = setLaunchAtLogin
        self.exportCSV = exportCSV
        self.exportJSON = exportJSON
        self.quit = quit
    }

    /// Des boutons qui ne font rien : pour la preview.
    public static var inert: SettingsActions { SettingsActions(
        toggleCollecting: {}, setLaunchAtLogin: { _ in }, exportCSV: {}, exportJSON: {}, quit: {}) }
}

/// Les réglages : tout ce que portait le menu de la barre, retirée le
/// 2026-12-09 pour que Pulseon ne vive plus qu'au bord droit de l'écran.
public struct CompactSettings: View {
    private let snapshot: SettingsSnapshot
    private let actions: SettingsActions
    private let palette: PulseonPalette

    public init(snapshot: SettingsSnapshot, actions: SettingsActions, palette: PulseonPalette) {
        self.snapshot = snapshot
        self.actions = actions
        self.palette = palette
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 72) {
            VStack(alignment: .leading, spacing: 34) {
                block("Collecte") {
                    value(snapshot.isCollecting ? "En cours" : "Suspendue")
                    if let failure = snapshot.collectionFailure {
                        detail("Rien n'est enregistré — \(failure)")
                    }
                    if let failure = snapshot.readFailure {
                        detail("Lecture impossible — \(failure)")
                    }
                    detail(snapshot.isCollecting
                        ? "Le Mac et la télé sont mesurés, fenêtre ouverte ou non."
                        : "Rien n'est mesuré tant que la collecte est suspendue.")
                    action(snapshot.isCollecting ? "Suspendre" : "Reprendre", perform: actions.toggleCollecting)
                }
                block("Télé") {
                    value(snapshot.tvUnreachable ? "Injoignable" : "Joignable")
                    detail(snapshot.tvUnreachable
                        ? "État inconnu : le Mac n'est pas sur le réseau de la maison, ou la télé ne répond pas."
                        : "Interrogée sur le réseau de la maison toutes les 30 secondes.")
                }
                block("Démarrage") {
                    switch snapshot.launchAtLogin {
                    case .enabled:
                        value("À l'ouverture de session")
                        action("Ne plus lancer au démarrage") { actions.setLaunchAtLogin(false) }
                    case .disabled:
                        value("À la main")
                        action("Lancer au démarrage") { actions.setLaunchAtLogin(true) }
                    case .unavailable:
                        value("Indisponible")
                        detail("Installer Pulseon dans Applications pour le lancer au démarrage.")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 34) {
                block("Données") {
                    value("Sur ce Mac, et nulle part ailleurs")
                    detail(snapshot.storePath)
                    HStack(spacing: 10) {
                        action("Exporter en CSV", perform: actions.exportCSV)
                        action("Exporter en JSON", perform: actions.exportJSON)
                    }
                    if let lastExport = snapshot.lastExport {
                        detail(lastExport)
                    }
                }
                block("Pulseon") {
                    value(snapshot.build)
                    detail("Quitter arrête la collecte jusqu'au prochain lancement.")
                    action("Quitter Pulseon", perform: actions.quit)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 56)
        .padding(.top, 44)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func block(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
                .foregroundStyle(palette.inkFaint)
            content()
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).font(.system(size: 22, weight: .light)).foregroundStyle(palette.ink)
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(palette.inkSoft)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Un bouton de réglage : un filet, un libellé en capitales. Le style
    /// `.plain` est aussi celui que `ImageRenderer` sait dessiner.
    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(PulseonTheme.label).tracking(1.8).textCase(.uppercase)
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }
}

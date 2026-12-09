import AppKit
import PulseonUI
import SwiftUI

/// La languette du bord droit de l'écran, et le panneau qu'elle devient.
///
/// **Une seule petite fenêtre, pas une surveillance de la souris.** Un moniteur
/// global recevrait chaque mouvement du curseur toute la journée pour un geste
/// fait quelques fois. La fenêtre au repos ne fait que 12 × 160 points et ne
/// réveille rien tant qu'on n'y entre pas. Son prix : elle prend les clics sur
/// cette surface.
///
/// **Elle ne grandit qu'au moment d'ouvrir**, et rétrécit une fois la forme
/// refermée : une fenêtre transparente de la taille du panneau prendrait les
/// clics de tout ce qu'elle couvre.
///
/// **Le panneau n'active jamais Pulseon** : l'app en cours garde le clavier.
@MainActor
public final class EdgeReveal {
    /// Plus court qu'une zone invisible : la languette se voit, on la vise
    /// exprès. Assez pour ne pas ouvrir en traversant.
    static let dwell: TimeInterval = 0.15
    /// Le délai avant de refermer, pour pardonner un curseur qui déborde.
    static let linger: TimeInterval = 0.25
    /// La durée du ressort de fermeture, avant de rendre la place.
    static let settle: TimeInterval = 0.45
    /// Ouvert sans survol (l'app relancée), le panneau attend le curseur ce
    /// temps-là, puis se range. Assez pour le lire, et pour y aller.
    static let unattended: TimeInterval = 5

    /// S'attarder à gauche du panneau ouvert le temps de ce délai montre
    /// l'aperçu de la fenêtre. Le même que pour ouvrir : on sort du panneau
    /// vers la gauche en moins de temps, donc sortir ne le déclenche pas.
    static let previewDwell: TimeInterval = 0.15

    public let state = EdgeDockState()
    private let root: (EdgeDockState) -> AnyView
    private var window: NSPanel?
    private var pending: DispatchWorkItem?
    private var pendingPreview: DispatchWorkItem?
    private var observer: NSObjectProtocol?

    public init(root: @escaping (EdgeDockState) -> some View) {
        self.root = { AnyView(root($0)) }
    }

    public func start() {
        guard window == nil else { return }
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Explicitement : sinon les pixels transparents laissent passer la
        // souris, et la marge autour de la languette ne la verrait pas.
        panel.ignoresMouseEvents = false

        let tracking = TrackingView()
        tracking.onEnter = { [weak self] in self?.entered() }
        tracking.onExit = { [weak self] in self?.scheduleClose() }
        tracking.onMove = { [weak self] point in self?.moved(to: point) }
        let host = NSHostingView(rootView: root(state))
        host.autoresizingMask = [.width, .height]
        tracking.addSubview(host)
        panel.contentView = tracking
        window = panel
        place(open: false)
        host.frame = tracking.bounds
        panel.orderFrontRegardless()

        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self.map { $0.place(open: $0.state.isOpen) } }
        }
    }

    /// Ouvre le panneau sans survol : l'app relancée depuis Spotlight ou le
    /// Finder. Il se range seul si le curseur n'y vient pas ; s'il y vient, il
    /// se comporte comme ouvert au survol et se referme quand on en sort.
    public func reveal() {
        pending?.cancel()
        open()
        schedule(after: Self.unattended) { [weak self] in
            guard let self, let window = self.window else { return }
            if !window.frame.contains(NSEvent.mouseLocation) { self.close() }
        }
    }

    /// Ferme le panneau, par exemple après un clic qui ouvre la fenêtre.
    public func close() {
        pending?.cancel()
        pendingPreview?.cancel()
        state.isArmed = false
        guard state.isOpen else { return }
        state.isOpen = false
        state.isPreviewing = false
        schedule(after: Self.settle) { [weak self] in
            guard let self, !self.state.isOpen else { return }
            self.place(open: false)
        }
    }

    // MARK: Géométrie

    /// La fenêtre, collée au bord droit et centrée sur la hauteur utile. Au
    /// repos comme ouverte, le même centre : la languette ne bouge pas quand
    /// la fenêtre grandit autour d'elle.
    nonisolated static func frame(size: CGSize, in screen: CGRect, visible: CGRect) -> CGRect {
        CGRect(x: screen.maxX - size.width, y: visible.midY - size.height / 2,
               width: size.width, height: size.height)
    }

    /// L'écran de la barre de menu, celui qu'on regarde.
    private var screen: NSScreen? { NSScreen.screens.first }

    private func place(open: Bool) {
        guard let screen, let window else { return }
        let size = !open ? EdgePanelMetrics.restingWindow
            : state.isPreviewing ? EdgePanelMetrics.previewWindow : EdgePanelMetrics.openWindow
        window.setFrame(Self.frame(size: size, in: screen.frame, visible: screen.visibleFrame), display: true)
    }

    // MARK: Ouverture

    private func entered() {
        pending?.cancel()
        guard !state.isOpen else { return }
        // Un glisser vers le bord n'est pas une demande : on déplace une
        // fenêtre, on ne veut rien voir sortir.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        state.isArmed = true
        schedule(after: Self.dwell) { [weak self] in self?.open() }
    }

    private func open() {
        guard !state.isOpen else { return }
        place(open: true)
        state.isOpen = true
    }

    private func scheduleClose() {
        schedule(after: Self.linger) { [weak self] in
            guard let self, let window = self.window else { return }
            if !window.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) {
                self.close()
            }
        }
    }

    /// Le curseur dans la fenêtre du bord, en points de la fenêtre. Les
    /// mouvements n'arrivent que tant qu'il y est : rien à payer ailleurs.
    ///
    /// À gauche de la carte, dans la marge laissée à la lueur, c'est qu'on va
    /// vers l'écran : s'y attarder montre l'aperçu, la traverser ne fait rien.
    private func moved(to point: CGPoint) {
        guard state.isOpen, !state.isPreviewing else { return }
        let leftOfCard = point.x < EdgePanelMetrics.glow - 2
        guard leftOfCard else {
            pendingPreview?.cancel()
            pendingPreview = nil
            return
        }
        guard pendingPreview == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingPreview = nil
                self.showPreview()
            }
        }
        pendingPreview = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.previewDwell, execute: item)
    }

    private func showPreview() {
        guard state.isOpen, !state.isPreviewing, let window,
              window.frame.contains(NSEvent.mouseLocation) else { return }
        // La fenêtre d'abord, la forme ensuite : sinon la carte s'élargirait
        // dans une fenêtre encore étroite et serait coupée.
        state.isPreviewing = true
        place(open: true)
    }

    private func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem { MainActor.assumeIsolated { action() } }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}

/// Une vue qui dit quand le curseur entre et sort.
private final class TrackingView: NSView {
    var onEnter: () -> Void = {}
    var onExit: () -> Void = {}
    var onMove: (CGPoint) -> Void = { _ in }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func mouseExited(with event: NSEvent) { onExit() }
    override func mouseMoved(with event: NSEvent) { onMove(convert(event.locationInWindow, from: nil)) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

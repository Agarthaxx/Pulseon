import AppKit
import PulseonUI
import SwiftUI

/// Un panneau qui sort du bord droit de l'écran quand le curseur s'y attarde.
///
/// **Une bande invisible de deux points, pas une surveillance de la souris.**
/// Un moniteur global recevrait chaque mouvement du curseur, toute la journée,
/// pour un geste fait quelques fois. La bande ne réveille rien tant qu'on n'y
/// entre pas. Son prix : elle prend les clics sur ces deux points.
///
/// **Le panneau n'active jamais Pulseon.** L'app qu'on utilise reste au premier
/// plan : on regarde, on repart. Seul un clic ouvre la fenêtre.
///
/// **Sa vue n'existe que le temps de l'affichage.** Elle lit la journée, qui
/// change chaque seconde ; vivante dans une fenêtre cachée, elle se
/// redessinerait pour personne.
@MainActor
public final class EdgeReveal {
    /// Le temps d'attente contre le bord : assez pour ne pas sortir en passant,
    /// ni en visant une barre de défilement.
    static let dwell: TimeInterval = 0.3
    /// Le délai avant de refermer, pour pardonner un curseur qui déborde.
    static let linger: TimeInterval = 0.25

    private let content: () -> AnyView
    private let onOpen: () -> Void
    private var trigger: NSPanel?
    private var panel: NSPanel?
    private var pending: DispatchWorkItem?
    private var observer: NSObjectProtocol?

    public init(onOpen: @escaping () -> Void, content: @escaping () -> some View) {
        self.onOpen = onOpen
        self.content = { AnyView(content()) }
    }

    public func start() {
        guard trigger == nil else { return }
        let strip = Self.makePanel()
        let view = TrackingView()
        view.onEnter = { [weak self] in self?.triggerEntered() }
        view.onExit = { [weak self] in self?.scheduleHide() }
        strip.contentView = view
        // Presque transparente plutôt que transparente : un pixel entièrement
        // transparent laisse passer la souris, et la bande ne verrait rien.
        strip.backgroundColor = NSColor.black.withAlphaComponent(0.004)
        strip.ignoresMouseEvents = false
        trigger = strip
        place()
        strip.orderFrontRegardless()

        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    // MARK: Géométrie

    /// La bande : le tiers central du bord droit, loin des coins actifs.
    nonisolated static func triggerFrame(in screen: CGRect) -> CGRect {
        let height = screen.height * 0.5
        return CGRect(x: screen.maxX - 2, y: screen.midY - height / 2, width: 2, height: height)
    }

    /// Le panneau, collé au bord et centré sur la hauteur utile.
    nonisolated static func panelFrame(size: CGSize, in screen: CGRect, visible: CGRect) -> CGRect {
        CGRect(x: screen.maxX - size.width, y: visible.midY - size.height / 2,
               width: size.width, height: size.height)
    }

    /// L'écran de la barre de menu, celui qu'on regarde.
    private var screen: NSScreen? { NSScreen.screens.first }

    private func place() {
        guard let screen else { return }
        trigger?.setFrame(Self.triggerFrame(in: screen.frame), display: false)
    }

    // MARK: Affichage

    private func triggerEntered() {
        pending?.cancel()
        guard panel == nil else { return }
        // Un glisser vers le bord n'est pas une demande : on déplace une
        // fenêtre, on ne veut rien voir sortir.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        schedule(after: Self.dwell) { [weak self] in self?.show() }
    }

    private func show() {
        guard panel == nil, let screen else { return }
        let size = EdgePanelMetrics.window
        let frame = Self.panelFrame(size: size, in: screen.frame, visible: screen.visibleFrame)

        let window = Self.makePanel()
        window.backgroundColor = .clear
        window.hasShadow = false
        let host = NSHostingView(rootView: content()
            .frame(width: size.width, height: size.height, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { [weak self] in self?.open() })
        let tracking = TrackingView()
        tracking.onEnter = { [weak self] in self?.pending?.cancel() }
        tracking.onExit = { [weak self] in self?.scheduleHide() }
        host.frame = CGRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        tracking.addSubview(host)
        window.contentView = tracking

        window.setFrame(frame.offsetBy(dx: 24, dy: 0), display: false)
        window.alphaValue = 0
        window.orderFrontRegardless()
        panel = window
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(frame, display: true)
            window.animator().alphaValue = 1
        }
    }

    private func scheduleHide() {
        schedule(after: Self.linger) { [weak self] in
            guard let self else { return }
            let mouse = NSEvent.mouseLocation
            let inside = [self.panel?.frame, self.trigger?.frame]
                .compactMap { $0 }
                .contains { $0.insetBy(dx: -2, dy: -2).contains(mouse) }
            if !inside { self.hide() }
        }
    }

    private func hide() {
        pending?.cancel()
        guard let window = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            window.animator().setFrame(window.frame.offsetBy(dx: 24, dy: 0), display: true)
            window.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                window.orderOut(nil)
                window.contentView = nil
            }
        })
    }

    private func open() {
        hide()
        onOpen()
    }

    private func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem { MainActor.assumeIsolated { action() } }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

/// Une vue qui dit quand le curseur entre et sort.
private final class TrackingView: NSView {
    var onEnter: () -> Void = {}
    var onExit: () -> Void = {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func mouseExited(with event: NSEvent) { onExit() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

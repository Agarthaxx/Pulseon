import Observation
import PulseonCore
import SwiftUI

/// La languette du bord droit et le panneau qu'elle devient.
public enum EdgePanelMetrics {
    public static let card = CGSize(width: 300, height: 420)
    /// La languette au repos : un trait de lumière contre le bord.
    public static let tab = CGSize(width: 4, height: 72)
    /// L'écart entre le bord de l'écran et la languette comme le panneau.
    public static let margin: CGFloat = 6
    /// La fenêtre au repos : un peu plus que la languette, pour qu'elle soit
    /// facile à viser sans prendre les clics de toute une colonne d'écran.
    public static let restingWindow = CGSize(width: 12, height: 160)
    /// La place laissée à la lueur autour du panneau. **Une fenêtre de la
    /// taille exacte de la carte coupait le flou net sur ses bords**, et la
    /// lueur se lisait comme un carré bleu derrière l'arrondi.
    public static let glow: CGFloat = 44
    public static var openWindow: CGSize { CGSize(width: card.width + margin + glow, height: card.height + 2 * glow) }
}

/// L'état partagé entre la fenêtre (AppKit) et le dessin.
@MainActor @Observable
public final class EdgeDockState {
    public var isOpen = false
    /// Le curseur est sur la languette : elle s'allume avant de s'ouvrir.
    public var isArmed = false
    /// Quelque chose n'est pas mesuré (collecte suspendue ou en panne). Depuis
    /// que la barre de menu est partie, la languette est le seul signe
    /// toujours visible : elle passe en pointillé, la forme de l'inconnu.
    public var needsAttention = false
    public init() {}
}

/// **Une seule forme qui change de taille**, jamais deux vues qui se
/// remplacent : la languette *devient* le panneau. C'est ce qui donne au geste
/// sa continuité — le trait de lumière reste au même endroit et le panneau
/// naît de lui.
public struct EdgeDock<Content: View>: View {
    private let state: EdgeDockState
    private let palette: PulseonPalette
    private let content: () -> Content

    public init(state: EdgeDockState, palette: PulseonPalette, @ViewBuilder content: @escaping () -> Content) {
        self.state = state
        self.palette = palette
        self.content = content
    }

    public var body: some View {
        let open = state.isOpen
        let size = open ? EdgePanelMetrics.card : EdgePanelMetrics.tab
        let radius: CGFloat = open ? 22 : 2
        let dashed = !open && !state.isArmed && state.needsAttention

        ZStack(alignment: .trailing) {
            // La lueur est portée par une forme à part, *derrière* : posée sur
            // la carte, elle passerait aussi sous le contour et éclaircirait
            // l'intérieur en un rectangle flou.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(palette.accent.opacity(open || state.isArmed ? 0.5 : 0.2))
                .blur(radius: open ? 18 : 6)
                .opacity(max(palette.glow, 0.3))
                .frame(width: size.width, height: size.height)

            // **Une seule forme, jamais un `if`** : un `if` remplace une vue
            // par une autre, et SwiftUI les fond l'une dans l'autre — la
            // languette allumée s'effaçait sur place pendant que le fond
            // apparaissait déjà grand, un flash blanc-bleu à chaque ouverture
            // (2026-12-09). Ici la forme grandit et change de teinte d'un seul
            // mouvement ; le fond et le pointillé ne sont que des calques
            // posés dessus, dont seule l'opacité change.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(open ? palette.ground
                      : state.isArmed ? palette.accentSoft
                      : dashed ? Color.clear : palette.ink.opacity(0.55))
                .overlay {
                    PulseonGround(RoundedRectangle(cornerRadius: radius, style: .continuous), palette: palette)
                        .opacity(open ? 1 : 0)
                }
                .overlay {
                    // Le même trait, découpé : un contour pointillé sur une
                    // forme de quelques points de large se lisait en double.
                    VerticalLine()
                        .stroke(palette.ink.opacity(0.55), style: StrokeStyle(lineWidth: size.width, dash: [7, 5]))
                        .opacity(dashed ? 1 : 0)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [palette.hairline, palette.accent.opacity(0.9)],
                                startPoint: .leading, endPoint: .trailing),
                            lineWidth: open ? 1 : 0)
                }
                .frame(width: size.width, height: size.height)

            // Le trait d'origine reste visible, collé au bord du panneau ouvert :
            // on voit d'où il est sorti.
            Capsule()
                .fill(palette.accent)
                .frame(width: 2, height: open ? EdgePanelMetrics.card.height * 0.42 : 0)
                .shadow(color: palette.accent.opacity(max(palette.glow, 0.4)), radius: 6)
                .offset(x: -1)
                .opacity(open ? 1 : 0)

            if open {
                content()
                    .frame(width: EdgePanelMetrics.card.width, height: EdgePanelMetrics.card.height)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.12)),
                        // En sortant, le contenu est rogné par la carte qui
                        // rétrécit, au lieu d'en déborder le temps de son fondu.
                        removal: .modifier(active: Collapse(progress: 0), identity: Collapse(progress: 1))
                            .combined(with: .opacity)
                            .animation(EdgeDockMotion.close)))
            }
        }
        .padding(.trailing, EdgePanelMetrics.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .animation(open ? EdgeDockMotion.open : EdgeDockMotion.close, value: open)
        .animation(.easeOut(duration: 0.15), value: state.isArmed)
    }
}

/// Le contenu du panneau ouvert. Il se compose en cascade à l'ouverture, une
/// fois, puis se tait : aucune animation perpétuelle dans Pulseon.
public struct EdgePanel: View {
    private let day: DayPresentation
    private let palette: PulseonPalette
    /// Ce qui ne va pas, dit en toutes lettres : la languette en pointillé
    /// annonce un problème, le panneau le nomme.
    private let notice: String?
    @Environment(\.pulseonMotion) private var motion
    @State private var shown = false

    public init(day: DayPresentation, palette: PulseonPalette, notice: String? = nil) {
        self.day = day
        self.palette = palette
        self.notice = notice
    }

    private static let recent: TimeInterval = 60

    public var body: some View {
        let apps = CompactApp.top(in: day, limit: 3)
        let live = shown || !motion
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                PulseonMark().frame(width: 14, height: 14)
                Text("Pulseon").font(PulseonTheme.label).tracking(4).textCase(.uppercase)
                    .foregroundStyle(palette.ink)
                Spacer()
                Text("Aujourd'hui").font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
                    .foregroundStyle(palette.inkFaint)
            }
            .rise(live, rank: 0)

            Rectangle().fill(palette.hairline).frame(height: 1).padding(.top, 14)
                .scaleEffect(x: live ? 1 : 0, anchor: .trailing)
                .animation(.easeOut(duration: 0.4).delay(0.05), value: live)

            if let notice {
                Text(notice).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.ink)
                    .lineLimit(2)
                    .padding(.top, 10)
                    .rise(live, rank: 0)
            }

            AnimatedReadout(
                total: live && day.digest.hasMeasuredSource ? day.digest.coveredTotal : 0,
                size: 58, palette: palette
            )
            .opacity(day.digest.hasMeasuredSource ? 1 : 0)
            .overlay(alignment: .leading) {
                if !day.digest.hasMeasuredSource {
                    Text("—").font(.system(size: 58, weight: .thin)).foregroundStyle(palette.inkSoft)
                }
            }
            .animation(.easeOut(duration: 0.6).delay(0.08), value: live)
            .padding(.top, 14)
            .rise(live, rank: 1)

            section("En ce moment").padding(.top, 16).rise(live, rank: 2)
            current.padding(.top, 8).rise(live, rank: 2)

            section("Pouls").padding(.top, 18).rise(live, rank: 3)
            pulse(drawn: live).frame(height: 42).padding(.top, 8)

            if !apps.isEmpty {
                section("Apps").padding(.top, 16).rise(live, rank: 4)
                VStack(spacing: 0) {
                    ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                        HStack(spacing: 10) {
                            AppBadge(app: app.name, category: app.category, palette: palette, size: 16)
                            Text(app.name).font(.system(size: 13)).lineLimit(1)
                                .foregroundStyle(palette.ink)
                            Spacer(minLength: 8)
                            Text(DurationFormat.compact(app.total))
                                .font(.system(size: 13, weight: .light).monospacedDigit())
                                .foregroundStyle(palette.inkSoft)
                        }
                        .frame(height: 26)
                        .rise(live, rank: 5 + index)
                    }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.inkFaint)
                .padding(14)
                .opacity(live ? 1 : 0)
        }
        .onAppear { shown = true }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
            .foregroundStyle(palette.inkFaint)
    }

    /// Ce qui a occupé l'écran dans la dernière minute, ou rien.
    @ViewBuilder private var current: some View {
        let offset = day.now.map { $0.timeIntervalSince(day.dayStart) }
        let moment = offset.flatMap { day.digest.dominantMoment(from: $0 - Self.recent, to: $0) }
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(moment.map { PulseonTheme.color(for: $0.device, in: palette) } ?? palette.hairline,
                                lineWidth: 1.5)
                if let moment, let name = moment.entity {
                    AppBadge(app: name, category: category(of: name), palette: palette, size: 18)
                } else if let moment {
                    Image(systemName: PulseonTheme.symbol(for: moment.device)).font(.system(size: 11))
                        .foregroundStyle(palette.ink)
                }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(moment.map { $0.entity ?? "Écran sans app nommée" } ?? "Aucun écran depuis une minute")
                    .font(.system(size: 14)).lineLimit(1)
                    .foregroundStyle(moment == nil ? palette.inkSoft : palette.ink)
                if let moment {
                    Text(moment.device.label.uppercased()).font(PulseonTheme.label).tracking(1.6)
                        .foregroundStyle(PulseonTheme.color(for: moment.device, in: palette))
                }
            }
        }
    }

    /// La courbe se trace de gauche à droite, comme l'anneau s'enroule.
    private func pulse(drawn: Bool) -> some View {
        let intensities = day.pulse.intensities
        return ZStack {
            if day.digest.hasMeasuredSource {
                PulseShape(intensities: intensities, closed: true)
                    .fill(LinearGradient(colors: [palette.accent.opacity(0.28), palette.accent.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                    .opacity(drawn ? 1 : 0)
                    .animation(.easeOut(duration: 0.5).delay(0.45), value: drawn)
                PulseShape(intensities: intensities, closed: false)
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(palette.ink, style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
                    .shadow(color: palette.accent.opacity(palette.glow * 0.8), radius: 4)
                    .animation(.easeInOut(duration: 0.7).delay(0.18), value: drawn)
            }
        }
    }

    private func category(of name: String) -> AppCategory {
        day.categories.first { $0.entities.contains { $0.entity == name } }?.category ?? .other
    }
}

private extension View {
    /// Monte de quelques points en apparaissant, à son rang dans la cascade.
    func rise(_ shown: Bool, rank: Int) -> some View {
        opacity(shown ? 1 : 0)
            .offset(x: shown ? 0 : 14)
            .animation(.spring(response: 0.38, dampingFraction: 0.85).delay(0.06 + Double(rank) * 0.04), value: shown)
    }
}

/// Un trait vertical au milieu du cadre : la languette, quand on la découpe.
private struct VerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

/// Les deux mouvements du panneau, qui ne se ressemblent pas exprès.
enum EdgeDockMotion {
    /// L'ouverture rebondit d'un rien : le panneau *sort* de la languette.
    static let open = Animation.spring(response: 0.42, dampingFraction: 0.8)
    /// La fermeture ne rebondit pas (amortissement critique) : un rebond sur
    /// une languette de 4 points la faisait trembler en arrivant. Plus courte
    /// que l'ouverture, et finie avant que la fenêtre ne rapetisse
    /// (`EdgeReveal.settle`, 0,45 s).
    static let close = Animation.spring(response: 0.3, dampingFraction: 1)
}

/// Rogne le contenu à la taille de la carte qui se referme, depuis le bord
/// droit : à 1 la carte entière, à 0 la languette.
private struct Collapse: ViewModifier, Animatable {
    var progress: CGFloat
    // `nonisolated`, comme `AnimatedReadout` : SwiftUI interpole depuis son
    // propre moteur.
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let card = EdgePanelMetrics.card, tab = EdgePanelMetrics.tab
        content.mask(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 2 + 20 * progress, style: .continuous)
                .frame(width: tab.width + (card.width - tab.width) * progress,
                       height: tab.height + (card.height - tab.height) * progress)
        }
    }
}

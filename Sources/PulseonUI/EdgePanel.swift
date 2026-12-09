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

    /// L'aperçu de la fenêtre, à 45 % : assez pour reconnaître sa journée,
    /// assez petit pour ne pas couvrir l'écran qu'on regarde.
    public static let previewScale: CGFloat = 0.45
    public static var preview: CGSize {
        CGSize(width: CompactWindow.size.width * previewScale, height: CompactWindow.size.height * previewScale)
    }
    /// La marge à gauche de l'aperçu, dans la carte élargie.
    public static let previewGap: CGFloat = 18
    /// La carte quand elle montre l'aperçu : la même, élargie vers la gauche.
    public static var previewCard: CGSize {
        CGSize(width: card.width + preview.width + previewGap, height: card.height)
    }
    public static var previewWindow: CGSize {
        CGSize(width: previewCard.width + margin + glow, height: previewCard.height + 2 * glow)
    }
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
    /// Le curseur s'est attardé à gauche du panneau : la carte s'élargit et
    /// montre l'aperçu de la fenêtre.
    public var isPreviewing = false
    public init() {}
}

/// **Une seule forme qui change de taille**, jamais deux vues qui se
/// remplacent : la languette *devient* le panneau. C'est ce qui donne au geste
/// sa continuité — le trait de lumière reste au même endroit et le panneau
/// naît de lui.
public struct EdgeDock<Content: View, Preview: View>: View {
    private let state: EdgeDockState
    private let palette: PulseonPalette
    private let content: () -> Content
    private let preview: () -> Preview

    public init(
        state: EdgeDockState, palette: PulseonPalette,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder preview: @escaping () -> Preview = { EmptyView() }
    ) {
        self.state = state
        self.palette = palette
        self.content = content
        self.preview = preview
    }

    public var body: some View {
        let open = state.isOpen
        let previewing = open && state.isPreviewing
        let size = previewing ? EdgePanelMetrics.previewCard : open ? EdgePanelMetrics.card : EdgePanelMetrics.tab
        let radius: CGFloat = open ? 22 : 2

        ZStack(alignment: .trailing) {
            // La lueur est portée par une forme à part, *derrière* : posée sur
            // la carte, elle passerait aussi sous le contour et éclaircirait
            // l'intérieur en un rectangle flou.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(palette.accent.opacity(open || state.isArmed ? 0.5 : 0.2))
                .blur(radius: open ? 18 : 6)
                .opacity(max(palette.glow, 0.3))
                .frame(width: size.width, height: size.height)

            Group {
                if open {
                    PulseonGround(RoundedRectangle(cornerRadius: radius, style: .continuous), palette: palette)
                } else if state.needsAttention && !state.isArmed {
                    // Le même trait, découpé : un contour pointillé sur une
                    // forme de quelques points de large se lisait en double.
                    VerticalLine()
                        .stroke(palette.ink.opacity(0.55), style: StrokeStyle(lineWidth: size.width, dash: [7, 5]))
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(state.isArmed ? palette.accentSoft : palette.ink.opacity(0.55))
                }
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
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }

            // L'aperçu naît dans la partie gauche de la même carte : elle
            // s'élargit, rien ne se pose à côté.
            if previewing {
                preview()
                    .frame(width: EdgePanelMetrics.preview.width, height: EdgePanelMetrics.preview.height)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: 1)
                    }
                    .padding(.trailing, EdgePanelMetrics.card.width)
                    .transition(.opacity.animation(.easeOut(duration: 0.18).delay(0.08)))
            }
        }
        .padding(.trailing, EdgePanelMetrics.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: open)
        .animation(.spring(response: 0.42, dampingFraction: 0.85), value: previewing)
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

/// La fenêtre en réduction, telle qu'elle s'ouvrira : l'en-tête et le jour.
/// Rendue à sa vraie taille puis réduite, pour que l'aperçu soit exactement
/// la fenêtre et pas une maquette qui lui ressemble.
public struct DashboardPreview: View {
    private let day: DayPresentation
    private let title: String
    private let palette: PulseonPalette

    public init(day: DayPresentation, title: String, palette: PulseonPalette) {
        self.day = day
        self.title = title
        self.palette = palette
    }

    public var body: some View {
        VStack(spacing: 0) {
            CompactHeader(
                screen: .constant(.day), title: title, canGoForward: false, palette: palette,
                onPrevious: {}, onNext: {})
            CompactDay(day: day, palette: palette)
        }
        .frame(width: CompactWindow.size.width, height: CompactWindow.size.height)
        .background(palette.groundGradient)
        // Une image, pas une fenêtre : ni survol, ni animation d'apparition.
        .environment(\.pulseonMotion, false)
        .allowsHitTesting(false)
        .scaleEffect(EdgePanelMetrics.previewScale, anchor: .topLeading)
        .frame(width: EdgePanelMetrics.preview.width, height: EdgePanelMetrics.preview.height, alignment: .topLeading)
    }
}

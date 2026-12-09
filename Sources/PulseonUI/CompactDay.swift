import PulseonCore
import SwiftUI

/// La fenêtre compacte : taille fixe, comme un client de jeu qu'on ouvre et
/// referme. Arrêtée le 2026-12-08 avec l'identité noire.
public enum CompactWindow {
    public static let size = CGSize(width: 1280, height: 720)
    public static let headerHeight: CGFloat = 58
    /// La place laissée aux boutons de fenêtre du système, en haut à gauche.
    static let trafficLights: CGFloat = 78
}

/// Ce que la souris désigne. Injectable pour que la preview rende un survol.
public enum CompactHover: Equatable, Sendable {
    case device(Device)
    case moment(offset: TimeInterval)
    case app(String)
}

// MARK: - L'en-tête

public struct CompactHeader: View {
    @Binding private var screen: PulseonScreen
    /// Nil : l'écran porte sa propre navigation, l'en-tête n'en montre pas.
    private let title: String?
    private let canGoForward: Bool
    private let palette: PulseonPalette
    private let onPrevious: () -> Void
    private let onNext: () -> Void
    /// Le logo ramène à l'accueil : le jour d'aujourd'hui. Nil hors de la
    /// fenêtre (la preview), où il reste une image.
    private let onHome: (() -> Void)?

    public init(
        screen: Binding<PulseonScreen>, title: String?, canGoForward: Bool, palette: PulseonPalette,
        onPrevious: @escaping () -> Void, onNext: @escaping () -> Void, onHome: (() -> Void)? = nil
    ) {
        self.onHome = onHome
        self._screen = screen
        self.title = title
        self.canGoForward = canGoForward
        self.palette = palette
        self.onPrevious = onPrevious
        self.onNext = onNext
    }

    private var brand: some View {
        HStack(spacing: 12) {
            PulseonMark().frame(width: 22, height: 22)
            Text("PULSEON")
                .font(.system(size: 13, weight: .semibold).width(.expanded))
                .tracking(5)
                .foregroundStyle(palette.ink)
        }
        .contentShape(Rectangle())
    }

    public var body: some View {
        ZStack {
            HStack(spacing: 12) {
                if let onHome {
                    Button(action: onHome) { brand }
                        .buttonStyle(.plain)
                        .help("Revenir à aujourd'hui")
                } else {
                    brand
                }
                Spacer()
                if let title {
                HStack(spacing: 6) {
                    chevron("chevron.left", enabled: true, action: onPrevious)
                    Text(title.uppercased())
                        .font(PulseonTheme.label.weight(.medium))
                        .tracking(2.4)
                        .foregroundStyle(palette.ink)
                        .frame(minWidth: 120)
                    chevron("chevron.right", enabled: canGoForward, action: onNext)
                }
                }
            }
            .padding(.leading, CompactWindow.trafficLights)
            .padding(.trailing, 22)

            HStack(spacing: 34) {
                ForEach(PulseonScreen.allCases) { item in
                    Button { screen = item } label: {
                        Text(item.label.uppercased())
                            .font(PulseonTheme.label)
                            .tracking(2.4)
                            .foregroundStyle(item == screen ? palette.ink : palette.inkFaint)
                            .padding(.bottom, 6)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(item == screen ? palette.ink : .clear).frame(height: 1)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(height: CompactWindow.headerHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(palette.hairline).frame(height: 1) }
    }

    private func chevron(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(enabled ? palette.ink : palette.inkFaint.opacity(0.4))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - La journée

public struct CompactDay: View {
    private let day: DayPresentation
    private let palette: PulseonPalette
    @State private var hover: CompactHover?

    public init(day: DayPresentation, palette: PulseonPalette, hover: CompactHover? = nil) {
        self.day = day
        self.palette = palette
        self._hover = State(initialValue: hover)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                CompactRing(figure: RingFigure(day: day), palette: palette, hover: $hover)
                    .frame(width: 600)
                VStack(alignment: .leading, spacing: 28) {
                    CompactFacts(day: day, palette: palette)
                    if apps.isEmpty {
                        Text(day.digest.hasMeasuredSource
                             ? "Aucune app ce jour-là."
                             : "Le collecteur ne tournait pas ce jour-là.")
                            .font(.system(size: 15))
                            .foregroundStyle(palette.inkSoft)
                    } else {
                        CompactApps(apps: apps, palette: palette, hover: $hover)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 34)
                .padding(.trailing, 40)
                .padding(.leading, 10)
            }
            CompactPulse(day: day, apps: apps, palette: palette, hover: $hover)
                .frame(height: 118)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hover)
    }

    private var apps: [CompactApp] {
        CompactApp.top(in: day, limit: 5)
    }
}

/// Une app de la journée, avec ce qu'il faut pour la ranger et la nommer.
struct CompactApp: Identifiable, Equatable {
    let name: String
    let total: TimeInterval
    let category: AppCategory
    let isTV: Bool
    var id: String { name }

    static func top(in day: DayPresentation, limit: Int) -> [CompactApp] {
        top(categories: day.categories, digests: [day.digest], limit: limit)
    }

    static func top(categories: [CategoryTotal], digests: [DayDigest], limit: Int) -> [CompactApp] {
        let tvNames = Set(digests.flatMap(\.lanes).filter { $0.device == .tv }.flatMap(\.blocks).compactMap(\.entity))
        let all = categories.flatMap { total in
            total.entities.map {
                CompactApp(name: $0.entity, total: $0.total, category: total.category, isTV: tvNames.contains($0.entity))
            }
        }
        return Array(all.sorted { $0.total > $1.total }.prefix(limit))
    }
}

// MARK: L'anneau

/// Ce que l'anneau montre : une journée ou une semaine, même dessin.
struct RingFigure {
    let lanes: [Lane]
    let total: TimeInterval
    let isEmpty: Bool
    /// Le temps passé sur deux écrans à la fois. Nil quand on ne le sait pas.
    let shared: TimeInterval?
    let caption: String

    init(day: DayPresentation) {
        lanes = day.digest.lanes.filter { $0.total > 0 }
        total = day.digest.coveredTotal
        isEmpty = day.isEmpty
        shared = day.digest.simultaneity.duration
        caption = "Devant un écran"
    }

    init(period: PeriodPresentation) {
        lanes = period.digest.lanes.filter { $0.total > 0 }
        total = period.digest.coveredTotal
        isEmpty = period.isEmpty
        shared = nil
        caption = "Cette semaine-là"
    }
}

struct CompactRing: View {
    let figure: RingFigure
    let palette: PulseonPalette
    @Binding var hover: CompactHover?

    static let diameter: CGFloat = 360

    private var lanes: [Lane] { figure.lanes }

    var body: some View {
        let arcs = RingLayout.arcs(for: lanes.map(\.total))
        let hovered: Device? = if case .device(let device) = hover { device } else { nil }

        ZStack {
            Circle().stroke(palette.hairline.opacity(0.6), lineWidth: 1)
                .frame(width: Self.diameter + 52, height: Self.diameter + 52)
            Circle().stroke(palette.sunken, lineWidth: 6)
            ForEach(Array(zip(lanes, arcs)), id: \.0.device) { lane, arc in
                if let arc {
                    let color = PulseonTheme.color(for: lane.device, in: palette)
                    let lit = hovered == nil || hovered == lane.device
                    Circle()
                        .trim(from: arc.start + 0.004, to: max(arc.start + 0.004, arc.end - 0.004))
                        .stroke(color, style: StrokeStyle(lineWidth: hovered == lane.device ? 10 : 6, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                        .opacity(lit ? 1 : 0.22)
                        .shadow(color: color.opacity(0.7 * palette.glow), radius: 9)
                }
            }
            center(hovered)
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                let device = Self.device(at: point, in: frameSize, lanes: lanes, arcs: arcs)
                if let device { hover = .device(device) } else if case .device = hover { hover = nil }
            case .ended:
                if case .device = hover { hover = nil }
            }
        }
    }

    /// La place de l'anneau dans sa colonne : 600 de large, le reste de la
    /// fenêtre sous l'en-tête et au-dessus du pouls.
    private var frameSize: CGSize {
        CGSize(width: 600, height: CompactWindow.size.height - CompactWindow.headerHeight - 118)
    }

    /// L'appareil sous la souris, si elle est sur la couronne.
    static func device(at point: CGPoint, in size: CGSize, lanes: [Lane], arcs: [RingLayout.Arc?]) -> Device? {
        let dx = point.x - size.width / 2
        let dy = point.y - size.height / 2
        let radius = (dx * dx + dy * dy).squareRoot()
        guard abs(radius - diameter / 2) <= 22 else { return nil }
        var turn = atan2(dx, -dy) / (2 * .pi)
        if turn < 0 { turn += 1 }
        for (lane, arc) in zip(lanes, arcs) {
            if let arc, turn >= arc.start, turn < arc.end { return lane.device }
        }
        return nil
    }

    @ViewBuilder
    private func center(_ hovered: Device?) -> some View {
        let lane = lanes.first { $0.device == hovered }
        VStack(spacing: 8) {
            Text(lane?.device.label ?? (figure.isEmpty ? "Rien de branché" : figure.caption))
                .font(PulseonTheme.label)
                .tracking(2.2)
                .textCase(.uppercase)
                .foregroundStyle(lane.map { PulseonTheme.color(for: $0.device, in: palette) } ?? palette.inkFaint)
            if figure.isEmpty {
                Text("—").font(PulseonTheme.readout(110)).foregroundStyle(palette.inkFaint)
            } else {
                AnimatedReadout(total: lane?.total ?? figure.total, size: 118, palette: palette)
                    .contentTransition(.numericText())
            }
            if let lane, let shared = sharedLine(for: lane) {
                Text(shared).font(PulseonTheme.label).tracking(1.8).foregroundStyle(palette.inkFaint)
            } else if !figure.isEmpty {
                HStack(spacing: 24) {
                    ForEach(lanes, id: \.device) { lane in
                        HStack(spacing: 8) {
                            Rectangle().fill(PulseonTheme.color(for: lane.device, in: palette)).frame(width: 14, height: 2)
                            Text("\(lane.device.label) \(DurationFormat.compact(lane.total))".uppercased())
                                .font(PulseonTheme.label.weight(.medium))
                                .tracking(2)
                                .foregroundStyle(palette.ink)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: Self.diameter - 60)
    }

    private func sharedLine(for lane: Lane) -> String? {
        guard let shared = figure.shared, lanes.count > 1, shared >= 60 else { return nil }
        let other = lane.device == .mac ? "la télé" : "le Mac"
        return "DONT \(DurationFormat.compact(shared).uppercased()) AVEC \(other.uppercased())"
    }
}

// MARK: Les relevés

struct CompactFacts: View {
    let day: DayPresentation
    let palette: PulseonPalette

    var body: some View {
        FactGrid(facts: facts, palette: palette)
    }

    private var facts: [(String, String)] {
        var facts: [(String, String)] = []
        if let anatomy = day.anatomy {
            facts.append(("Premier écran", day.clockLabel(atOffset: anatomy.firstScreen)))
            facts.append((day.now == nil ? "Dernier écran" : "Jusqu'ici", day.clockLabel(atOffset: anatomy.lastScreen)))
        }
        let shared = day.digest.simultaneity.duration
        if shared >= 60 { facts.append(("Deux écrans", DurationFormat.compact(shared))) }
        if let anatomy = day.anatomy {
            facts.append(("Plus longue traite", DurationFormat.compact(anatomy.longestStretch.duration)))
            facts.append(("Coupures", "\(anatomy.breaks.count)"))
        }
        if let comparison = day.comparison {
            let delta = comparison.delta
            let value = comparison.isTypical
                ? "Habituel"
                : (delta > 0 ? "+" : "−") + DurationFormat.compact(abs(delta))
            facts.append((comparison.isPartial ? "À cette heure" : "Vs habitude", value))
        }
        return facts
    }
}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

// MARK: Les apps

struct CompactApps: View {
    let apps: [CompactApp]
    let palette: PulseonPalette
    @Binding var hover: CompactHover?

    var body: some View {
        let hovered: String? = if case .app(let name) = hover { name } else { nil }
        VStack(alignment: .leading, spacing: 0) {
            Text("Apps").font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
                .foregroundStyle(palette.inkFaint)
                .padding(.bottom, 6)
            ForEach(apps) { app in
                HStack(spacing: 14) {
                    AppBadge(app: app.name, category: app.category, palette: palette, size: 22)
                    HStack(spacing: 8) {
                        Text(app.name).font(.system(size: 15)).lineLimit(1)
                        if app.isTV {
                            Text("TÉLÉ").font(PulseonTheme.label).tracking(1.6).foregroundStyle(palette.accent)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(app.category.label.uppercased())
                        .font(PulseonTheme.label.weight(.medium)).tracking(1.6)
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 190, alignment: .leading)
                    Text(DurationFormat.compact(app.total))
                        .font(.system(size: 16, weight: .light).monospacedDigit())
                        .frame(width: 60, alignment: .trailing)
                }
                .foregroundStyle(palette.ink)
                .frame(height: 38)
                .padding(.horizontal, 10)
                .background {
                    if hovered == app.name {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LinearGradient(colors: [palette.accent.opacity(0.14), .clear], startPoint: .leading, endPoint: .trailing))
                    }
                }
                .overlay(alignment: .bottom) { Rectangle().fill(palette.hairline.opacity(0.6)).frame(height: 1).padding(.horizontal, 10) }
                .opacity(hovered == nil || hovered == app.name ? 1 : 0.32)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside { hover = .app(app.name) } else if hover == .app(app.name) { hover = nil }
                }
            }
            .padding(.horizontal, -10)
        }
    }
}

/// L'icône d'une app, ou le glyphe de sa catégorie à défaut : jamais un carré vide.
struct AppBadge: View {
    let app: String
    let category: AppCategory
    let palette: PulseonPalette
    let size: CGFloat
    @Environment(\.appIcons) private var icons

    var body: some View {
        if let icon = icons.icon(for: app) {
            icon.resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: PulseonTheme.symbol(for: category))
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(palette.ink)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(palette.sunken))
        }
    }
}

// MARK: Le pouls

struct CompactPulse: View {
    let day: DayPresentation
    let apps: [CompactApp]
    let palette: PulseonPalette
    @Binding var hover: CompactHover?

    private static let inset: CGFloat = 28
    private static let quarter: TimeInterval = 15 * 60

    var body: some View {
        let pulse = day.pulse
        let focused: CompactApp? = if case .app(let name) = hover { apps.first { $0.name == name } } else { nil }

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Group {
                    if let focused {
                        Text("\(focused.name) — \(DurationFormat.compact(focused.total))\(spansLabel(focused.name))")
                            .foregroundStyle(palette.ink)
                    } else {
                        Text("Pouls de la journée").foregroundStyle(palette.inkFaint)
                    }
                }
                .font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
                Spacer()
            }
            GeometryReader { geometry in
                let size = geometry.size
                ZStack(alignment: .topLeading) {
                    // Une journée non mesurée n'a pas de courbe : une ligne à
                    // zéro affirmerait un zéro que personne n'a mesuré.
                    if day.digest.hasMeasuredSource {
                    PulseShape(intensities: pulse.intensities, closed: true)
                        .fill(LinearGradient(colors: [palette.accentSoft.opacity(0.22), palette.accentSoft.opacity(0)], startPoint: .top, endPoint: .bottom))
                    PulseShape(intensities: pulse.intensities, closed: false)
                        .stroke(palette.ink, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                        .shadow(color: palette.accentSoft.opacity(0.9 * palette.glow), radius: 5)
                        .opacity(focused == nil ? 1 : 0.25)
                    if let focused {
                        PulseShape(intensities: pulse.intensities, closed: false)
                            .stroke(palette.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            .shadow(color: palette.accentSoft.opacity(palette.glow), radius: 6)
                            .mask(spansMask(for: focused.name, width: size.width))
                    }
                    }
                }
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .topLeading) {
                    if case .moment(let offset) = hover {
                        momentMarker(offset: offset, size: size, pulse: pulse)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let offset = point.x / size.width * day.dayLength
                        if let limit = day.nowOffset, offset > limit { hover = nil } else {
                            hover = .moment(offset: max(0, min(day.dayLength - 1, offset)))
                        }
                    case .ended:
                        if case .moment = hover { hover = nil }
                    }
                }
            }
            .frame(height: 62)
            HStack {
                ForEach(["00", "06", "12", "18", "24"], id: \.self) { hour in
                    Text(hour)
                    if hour != "24" { Spacer() }
                }
            }
            .font(PulseonTheme.label).tracking(2).foregroundStyle(palette.inkFaint.opacity(0.7))
        }
        .padding(.horizontal, Self.inset)
        .padding(.bottom, 16)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 1) }
    }

    private func spansLabel(_ name: String) -> String {
        let spans = day.digest.spans(of: name).filter { $0.end - $0.start >= 10 * 60 }.prefix(3)
        guard !spans.isEmpty else { return "" }
        return " · " + spans.map { "\(day.clockLabel(atOffset: $0.start))–\(day.clockLabel(atOffset: $0.end))" }.joined(separator: " · ")
    }

    private func spansMask(for name: String, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(day.digest.spans(of: name).enumerated()), id: \.offset) { _, span in
                Rectangle()
                    .frame(width: max(2, (span.end - span.start) / day.dayLength * width))
                    .offset(x: span.start / day.dayLength * width)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func momentMarker(offset: TimeInterval, size: CGSize, pulse: DayPulse) -> some View {
        let x = offset / day.dayLength * size.width
        let index = min(pulse.intensities.count - 1, max(0, Int(offset / pulse.bucket)))
        let y = PulseShape.y(for: pulse.intensities.isEmpty ? 0 : pulse.intensities[index], height: size.height)
        let start = floor(offset / Self.quarter) * Self.quarter
        let moment = day.digest.dominantMoment(from: start, to: start + Self.quarter)

        ZStack(alignment: .topLeading) {
        Rectangle().fill(palette.ink.opacity(0.5)).frame(width: 1, height: size.height + 20)
            .offset(x: x, y: -10)
        Circle().fill(palette.ink).frame(width: 8, height: 8)
            .shadow(color: palette.accentSoft.opacity(palette.glow), radius: 6)
            .offset(x: x - 4, y: y - 4)
        MomentBubble(
            clock: day.clockLabel(atOffset: start), moment: moment,
            category: moment?.entity.flatMap { name in apps.first { $0.name == name }?.category },
            palette: palette
        )
        .fixedSize()
        .offset(x: min(max(0, x - 110), size.width - 220), y: -96)
        .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// La courbe du pouls, d'un bord à l'autre de sa place.
struct PulseShape: Shape {
    let intensities: [Double]
    let closed: Bool

    static func y(for intensity: Double, height: CGFloat) -> CGFloat {
        height - 8 - CGFloat(intensity) * (height - 14)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard intensities.count > 1 else { return path }
        let step = rect.width / CGFloat(intensities.count - 1)
        for (index, value) in intensities.enumerated() {
            let point = CGPoint(x: CGFloat(index) * step, y: Self.y(for: value, height: rect.height))
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        if closed {
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
        return path
    }
}

/// La bulle de verre du survol : l'heure, et un rond d'aperçu de ce qui
/// occupait l'écran.
public struct MomentBubble: View {
    let clock: String
    let moment: DayMoment?
    let category: AppCategory?
    let palette: PulseonPalette

    public init(clock: String, moment: DayMoment?, category: AppCategory?, palette: PulseonPalette) {
        self.clock = clock
        self.moment = moment
        self.category = category
        self.palette = palette
    }

    public var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(moment.map { PulseonTheme.color(for: $0.device, in: palette) } ?? palette.hairline, lineWidth: 2)
                if let moment, let entity = moment.entity {
                    AppBadge(app: entity, category: category ?? .other, palette: palette, size: 22)
                } else if let moment {
                    Image(systemName: PulseonTheme.symbol(for: moment.device)).font(.system(size: 13))
                        .foregroundStyle(palette.ink)
                }
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(clock).font(PulseonTheme.label).tracking(2).foregroundStyle(palette.ink)
                Text(moment.map { $0.entity ?? "Écran sans app nommée" } ?? "Aucun écran")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(palette.ink).lineLimit(1)
                if let moment {
                    Text(moment.device.label.uppercased()).font(PulseonTheme.label).tracking(1.6)
                        .foregroundStyle(PulseonTheme.color(for: moment.device, in: palette))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 220, alignment: .leading)
        .pulseonGlass(cornerRadius: 16)
    }
}

extension EnvironmentValues {
    /// Faux pour la preview : `ImageRenderer` ne dessine pas le verre du
    /// système, la bulle sortirait vide.
    @Entry public var pulseonGlass: Bool = true
}

extension View {
    /// Le verre du système là où il existe, le flou classique ailleurs.
    func pulseonGlass(cornerRadius: CGFloat) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius))
    }
}

private struct GlassSurface: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.pulseonGlass) private var glass
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if !glass {
            content
                .background(shape.fill(PulseonTheme.palette(for: scheme).surface.opacity(0.92)))
                .overlay(shape.strokeBorder(PulseonTheme.palette(for: scheme).hairline))
        } else if #available(macOS 26, iOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.12)))
        }
    }
}

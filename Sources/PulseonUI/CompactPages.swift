import PulseonCore
import SwiftUI

// MARK: - La semaine

/// La semaine dans la fenêtre compacte : le même anneau que la journée, ses
/// relevés, ses apps, et les sept journées en pied — cliquables.
public struct CompactWeek: View {
    private let period: PeriodPresentation
    private let palette: PulseonPalette
    private let onSelectDay: (Date) -> Void
    @State private var hover: CompactHover?

    public init(period: PeriodPresentation, palette: PulseonPalette, onSelectDay: @escaping (Date) -> Void = { _ in }) {
        self.period = period
        self.palette = palette
        self.onSelectDay = onSelectDay
    }

    public var body: some View {
        let apps = CompactApp.top(categories: period.categories, digests: period.days.map(\.digest), limit: 5)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                CompactRing(figure: RingFigure(period: period), palette: palette, hover: $hover)
                    .frame(width: 600)
                VStack(alignment: .leading, spacing: 28) {
                    FactGrid(facts: facts, palette: palette)
                    if apps.isEmpty {
                        Text("Le collecteur ne tournait pas cette semaine-là.")
                            .font(.system(size: 15)).foregroundStyle(palette.inkSoft)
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
            WeekStrip(period: period, palette: palette, onSelect: onSelectDay)
                .frame(height: 150)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hover)
    }

    /// Des faits écrits, jamais tracés : une moyenne à l'horizontale se lit
    /// comme une barre à battre.
    private var facts: [(String, String)] {
        var facts: [(String, String)] = []
        if let average = period.dailyAverage {
            facts.append(("Moyenne / jour", DurationFormat.compact(average)))
        }
        let measured = period.days.filter { !$0.isFuture && $0.isMeasured }
        facts.append(("Jours mesurés", "\(measured.count) / \(period.days.filter { !$0.isFuture }.count)"))
        if let busiest = measured.filter({ !$0.isToday }).max(by: { $0.total < $1.total }), busiest.total > 0 {
            facts.append(("Plus chargé", busiest.start.formatted(.dateTime.weekday(.wide)).capitalized))
        }
        let extra = period.digest.summedTotal - period.digest.coveredTotal
        if extra >= 60 { facts.append(("Deux écrans", DurationFormat.compact(extra))) }
        return facts
    }
}

/// Une grille de faits, trois par ligne.
struct FactGrid: View {
    let facts: [(String, String)]
    let palette: PulseonPalette

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 22) {
            ForEach(Array(facts.chunked(3).enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row, id: \.0) { fact in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(fact.0).font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
                                .foregroundStyle(palette.inkFaint)
                            Text(fact.1).font(.system(size: 26, weight: .light).monospacedDigit())
                                .foregroundStyle(palette.ink)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

/// Les sept journées, en pied. Un clic ouvre la journée.
struct WeekStrip: View {
    let period: PeriodPresentation
    let palette: PulseonPalette
    let onSelect: (Date) -> Void
    @State private var hovered: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Jour par jour").font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
                .foregroundStyle(palette.inkFaint)
            HStack(spacing: 0) {
                ForEach(period.days) { day in
                    let lit = hovered == day.start
                    DayRing(day: day, diameter: 36, palette: palette)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.accent.opacity(lit ? 0.14 : 0))
                        )
                        .scaleEffect(lit ? 1.06 : 1)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            guard !day.isFuture else { return }
                            hovered = inside ? day.start : (hovered == day.start ? nil : hovered)
                        }
                        .onTapGesture { if !day.isFuture { onSelect(day.start) } }
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hovered)
        }
        .padding(.horizontal, 28)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .top) { Rectangle().fill(palette.hairline).frame(height: 1) }
    }
}

// MARK: - La chronologie

/// Qui a occupé l'écran, et quand : une ligne par app, le nom dans sa propre
/// colonne, l'axe rogné sur les heures réellement vécues.
///
/// Choisie sur planche le 2026-12-08, contre un journal par traites et un
/// cadran de 24 h. L'ancien rail unique disait *quand* un écran était allumé
/// sans dire *quoi* : un mur blanc, illisible.
public struct CompactTimeline: View {
    private let day: DayPresentation
    private let palette: PulseonPalette
    @State private var cursor: TimeInterval?

    public init(day: DayPresentation, palette: PulseonPalette, cursor: TimeInterval? = nil) {
        self.day = day
        self.palette = palette
        self._cursor = State(initialValue: cursor)
    }

    private static let rowHeight: CGFloat = 50
    private static let axisHeight: CGFloat = 26
    private static let limit = 9

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if day.isEmpty {
                label("Qui a occupé l'écran, et quand")
                Text("Le collecteur ne tournait pas ce jour-là.")
                    .font(.system(size: 15)).foregroundStyle(palette.inkSoft)
                    .padding(.top, 40)
            } else {
                tracks(TimelineTrack.tracks(in: day))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40).padding(.top, 30).padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func tracks(_ all: [TimelineTrack]) -> some View {
        let rows = Array(all.prefix(Self.limit))
        let rest = all.dropFirst(Self.limit)
        let window = TimelineTrack.window(of: all, in: day)
        let height = Self.axisHeight + CGFloat(rows.count) * Self.rowHeight

        HStack {
            label("Qui a occupé l'écran, et quand")
            Spacer()
            label("\(day.clockLabel(atOffset: window.lowerBound)) → \(day.clockLabel(atOffset: window.upperBound))")
        }
        .padding(.bottom, 18)

        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: Self.axisHeight)
                ForEach(rows) { row in
                    let lit = cursor.map { row.isActive(at: $0) } ?? true
                    HStack(spacing: 10) {
                        badge(row)
                        Text(row.name).font(.system(size: 14)).lineLimit(1)
                            .foregroundStyle(lit ? palette.ink : palette.inkFaint)
                        Spacer(minLength: 6)
                        Text(DurationFormat.compact(row.total))
                            .font(.system(size: 13, weight: .light).monospacedDigit())
                            .foregroundStyle(palette.inkSoft)
                    }
                    .frame(height: Self.rowHeight)
                }
                // Rien de mesuré ne disparaît : ce qui dépasse est dit.
                if !rest.isEmpty {
                    Text("et \(rest.count) autre\(rest.count > 1 ? "s" : "") · \(DurationFormat.compact(rest.reduce(0) { $0 + $1.total }))")
                        .font(.system(size: 12)).foregroundStyle(palette.inkFaint)
                        .padding(.top, 4)
                }
            }
            .frame(width: 230)

            GeometryReader { proxy in
                grid(rows, window: window, width: proxy.size.width, height: height)
            }
            .frame(height: height)
        }
        .animation(.easeOut(duration: 0.12), value: cursor)
    }

    private func grid(_ rows: [TimelineTrack], window: ClosedRange<TimeInterval>, width: CGFloat, height: CGFloat) -> some View {
        let span = window.upperBound - window.lowerBound
        let x = { (t: TimeInterval) in CGFloat((t - window.lowerBound) / span) * width }
        // Une graduation toutes les deux heures sur une longue journée, pour
        // que les libellés ne se touchent pas.
        let step: TimeInterval = span > 16 * 3600 ? 7200 : 3600
        let hours = Array(stride(from: window.lowerBound, through: window.upperBound, by: step))

        return ZStack(alignment: .topLeading) {
            ForEach(hours, id: \.self) { hour in
                Rectangle().fill(palette.hairline).frame(width: 1, height: height).offset(x: x(hour))
                Text(day.clockLabel(atOffset: hour).prefix(2))
                    .font(PulseonTheme.label).tracking(1.4).foregroundStyle(palette.inkFaint)
                    .fixedSize().offset(x: min(x(hour) + 5, width - 18), y: 2)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                let lit = cursor.map { row.isActive(at: $0) } ?? true
                ForEach(row.pieces, id: \.start) { piece in
                    let color = PulseonTheme.color(for: row.device, in: palette)
                    // Un seul morceau par période d'usage ; sa densité dit la
                    // part du créneau réellement passée sur l'app.
                    let density = 0.2 + 0.75 * piece.density
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(color.opacity((row.isNamed ? density : density * 0.8) * (lit ? 1 : 0.35)))
                        .frame(width: max(3, x(piece.end) - x(piece.start)), height: 18)
                        .offset(x: x(piece.start), y: Self.axisHeight + CGFloat(index) * Self.rowHeight + 16)
                }
            }
            // La tête de lecture n'existe que sur aujourd'hui.
            if let now = day.nowOffset {
                Rectangle().fill(palette.ink.opacity(0.6)).frame(width: 1, height: height - Self.axisHeight + 6)
                    .offset(x: x(now), y: Self.axisHeight - 6)
            }
            if let cursor {
                Rectangle().fill(palette.accent).frame(width: 1.5, height: height)
                    .shadow(color: palette.accent.opacity(palette.glow), radius: 4)
                    .offset(x: x(cursor))
                Text(day.clockLabel(atOffset: cursor))
                    .font(PulseonTheme.label.weight(.bold)).tracking(1.4)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(palette.accent))
                    .foregroundStyle(palette.ground)
                    .fixedSize()
                    .offset(x: min(max(0, x(cursor) - 22), width - 48), y: height + 6)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                let offset = window.lowerBound + Double(point.x / max(1, width)) * span
                cursor = min(max(window.lowerBound, offset), day.nowOffset ?? window.upperBound)
            case .ended:
                cursor = nil
            }
        }
    }

    @ViewBuilder
    private func badge(_ row: TimelineTrack) -> some View {
        if row.isNamed {
            AppBadge(app: row.name, category: category(of: row.name), palette: palette, size: 20)
        } else {
            Image(systemName: PulseonTheme.symbol(for: row.device)).font(.system(size: 12))
                .foregroundStyle(PulseonTheme.color(for: row.device, in: palette)).frame(width: 20)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(PulseonTheme.label).tracking(2.2).textCase(.uppercase).foregroundStyle(palette.inkFaint)
    }

    private func category(of name: String) -> AppCategory {
        day.categories.first { $0.entities.contains { $0.entity == name } }?.category ?? .other
    }
}

/// Une ligne de la chronologie : une app, ou un écran sans app nommée — la
/// télé sur son entrée HDMI garde sa propre ligne, jamais un faux nom.
struct TimelineTrack: Identifiable {
    let id: String
    let name: String
    let device: Device
    let isNamed: Bool
    let total: TimeInterval
    let spans: [DaySpan]
    /// Les périodes d'usage : des passages séparés de moins de vingt minutes
    /// forment un seul morceau. Sur une vraie journée, on passe d'une app à
    /// l'autre sans arrêt — Ghostty, 92 sessions dont 87 de moins de deux
    /// minutes le 2026-12-08 — et chaque passage dessiné à part donnait une
    /// poussière de pilules illisible.
    var pieces: [Piece] { Self.pieces(of: spans) }

    struct Piece {
        let start: TimeInterval
        let end: TimeInterval
        /// La part du morceau où l'app occupait vraiment l'écran, de 0 à 1.
        let density: Double
    }

    static let pieceGap: TimeInterval = 20 * 60

    static func pieces(of spans: [DaySpan]) -> [Piece] {
        var groups: [[DaySpan]] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = groups.last?.last, span.start - last.end < pieceGap {
                groups[groups.count - 1].append(span)
            } else {
                groups.append([span])
            }
        }
        return groups.map { group in
            let start = group[0].start
            let end = group.map(\.end).max() ?? start
            let used = group.reduce(0) { $0 + $1.end - $1.start }
            return Piece(start: start, end: end, density: end > start ? min(1, used / (end - start)) : 1)
        }
    }

    func isActive(at offset: TimeInterval) -> Bool {
        spans.contains { $0.start <= offset && offset < $0.end }
    }

    /// Les lignes, de la plus longue à la plus courte. Les blocs d'une même
    /// ligne sont fusionnés : une app ne peut pas tourner deux fois à la fois.
    static func tracks(in day: DayPresentation) -> [TimelineTrack] {
        var groups: [String: (name: String, device: Device, named: Bool, blocks: [TraceBlock])] = [:]
        for lane in day.digest.lanes {
            for block in lane.blocks where block.duration > 0 {
                let key = "\(lane.device.rawValue)|\(block.entity ?? "")"
                groups[key, default: (block.entity ?? lane.device.label, lane.device, block.entity != nil, [])]
                    .blocks.append(block)
            }
        }
        return groups.map { key, group in
            let spans = IntervalMath.mergedSpans(of: group.blocks)
            return TimelineTrack(
                id: key, name: group.name, device: group.device, isNamed: group.named,
                total: spans.reduce(0) { $0 + $1.end - $1.start }, spans: spans
            )
        }
        .sorted { ($0.total, $1.id) > ($1.total, $0.id) }
    }

    /// Les heures montrées : de l'heure pleine avant le premier écran à
    /// l'heure pleine après le dernier — ou maintenant, sur aujourd'hui.
    static func window(of tracks: [TimelineTrack], in day: DayPresentation) -> ClosedRange<TimeInterval> {
        let spans = tracks.flatMap(\.spans)
        let first = spans.map(\.start).min() ?? 0
        let last = max(spans.map(\.end).max() ?? day.dayLength, day.nowOffset ?? 0)
        let from = max(0, floor((first - 1800) / 3600) * 3600)
        let to = min(day.dayLength, ceil((last + 1800) / 3600) * 3600)
        return from...max(to, from + 3600)
    }
}

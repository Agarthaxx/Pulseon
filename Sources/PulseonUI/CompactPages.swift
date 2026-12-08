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

/// La journée sur un seul rail, divisé en hauteur quand deux écrans
/// tournaient ensemble — jamais une piste par appareil. Sous lui, *quand*
/// chaque app a servi. Le survol suit le curseur sur toute la hauteur.
public struct CompactTimeline: View {
    private let day: DayPresentation
    private let palette: PulseonPalette
    @State private var cursor: TimeInterval?

    public init(day: DayPresentation, palette: PulseonPalette, cursor: TimeInterval? = nil) {
        self.day = day
        self.palette = palette
        self._cursor = State(initialValue: cursor)
    }

    private static let inset: CGFloat = 40
    private static let railHeight: CGFloat = 132
    private static let quarter: TimeInterval = 15 * 60

    public var body: some View {
        let apps = CompactApp.top(in: day, limit: 6)
        let segments = RailLayout.segments(from: day.digest.lanes)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                label("La journée, heure par heure")
                Spacer()
                HStack(spacing: 18) {
                    ForEach(day.digest.lanes.filter { $0.total > 0 }, id: \.device) { lane in
                        HStack(spacing: 8) {
                            Rectangle().fill(PulseonTheme.color(for: lane.device, in: palette)).frame(width: 14, height: 2)
                            Text("\(lane.device.label) \(DurationFormat.compact(lane.total))".uppercased())
                                .font(PulseonTheme.label.weight(.medium)).tracking(2)
                                .foregroundStyle(palette.ink)
                        }
                    }
                }
            }
            .padding(.top, 30)

            if day.isEmpty {
                Text("Le collecteur ne tournait pas ce jour-là.")
                    .font(.system(size: 15)).foregroundStyle(palette.inkSoft)
                    .padding(.top, 40)
                Spacer(minLength: 0)
            } else {
                GeometryReader { proxy in
                    let geometry = TimelineGeometry(width: proxy.size.width, dayLength: day.dayLength)
                    VStack(alignment: .leading, spacing: 0) {
                        rail(segments, geometry: geometry).frame(height: Self.railHeight)
                        axis(geometry).frame(height: 30)
                        label("Quand chaque app a servi").padding(.top, 18).padding(.bottom, 8)
                        ForEach(apps) { app in
                            appLine(app, geometry: geometry)
                        }
                        Spacer(minLength: 0)
                    }
                    .overlay(alignment: .topLeading) { cursorLayer(geometry: geometry, height: proxy.size.height, apps: apps) }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point):
                            let offset = Double(point.x / max(1, proxy.size.width)) * day.dayLength
                            cursor = min(max(0, offset), day.nowOffset ?? day.dayLength)
                        case .ended:
                            cursor = nil
                        }
                    }
                }
                .padding(.top, 18)
            }
        }
        .padding(.horizontal, Self.inset)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(PulseonTheme.label).tracking(2.2).textCase(.uppercase).foregroundStyle(palette.inkFaint)
    }

    private func rail(_ segments: [RailSegment], geometry: TimelineGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.sunken)
            ForEach(segments) { segment in
                let rect = geometry.rect(offset: segment.startOffset, duration: segment.duration)
                let count = CGFloat(segment.devices.count)
                let slot = (Self.railHeight - 12 - 3 * (count - 1)) / count
                ForEach(Array(segment.devices.enumerated()), id: \.element) { index, device in
                    let color = PulseonTheme.color(for: device, in: palette)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(color.opacity(0.9))
                        .shadow(color: color.opacity(0.6 * palette.glow), radius: 6)
                        .frame(width: rect.width, height: slot)
                        .offset(x: rect.x, y: 6 + (slot + 3) * CGFloat(index))
                }
            }
            // La tête de lecture n'existe que sur aujourd'hui.
            if let now = day.nowOffset {
                Rectangle().fill(palette.accent).frame(width: 1.5, height: Self.railHeight + 12)
                    .shadow(color: palette.accent.opacity(palette.glow), radius: 4)
                    .offset(x: geometry.x(atOffset: now), y: -6)
            }
        }
    }

    private func axis(_ geometry: TimelineGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(geometry.hourTicks(), id: \.self) { hour in
                Text(String(format: "%02d", hour)).font(PulseonTheme.label).tracking(1.6)
                    .foregroundStyle(palette.inkFaint)
                    .fixedSize()
                    .offset(x: min(geometry.x(atOffset: TimeInterval(hour) * 3600), geometry.width - 16), y: 10)
            }
        }
    }

    private func appLine(_ app: CompactApp, geometry: TimelineGeometry) -> some View {
        let spans = day.digest.spans(of: app.name)
        return HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Rectangle().fill(palette.hairline).frame(height: 1)
                ForEach(spans, id: \.start) { span in
                    let rect = geometry.rect(offset: span.start, duration: span.end - span.start)
                    Capsule().fill(app.isTV ? palette.accent : palette.ink)
                        .frame(width: max(2, rect.width), height: 6)
                        .offset(x: rect.x)
                }
            }
        }
        .frame(height: 30)
        .overlay(alignment: .leading) {
            HStack(spacing: 8) {
                AppBadge(app: app.name, category: app.category, palette: palette, size: 14)
                Text(app.name).font(.system(size: 12)).foregroundStyle(palette.inkSoft).lineLimit(1)
            }
            .padding(.trailing, 8)
            .background(palette.ground.opacity(0.85))
            .offset(y: -11)
        }
    }

    @ViewBuilder
    private func cursorLayer(geometry: TimelineGeometry, height: CGFloat, apps: [CompactApp]) -> some View {
        if let cursor {
            let x = geometry.x(atOffset: cursor)
            let start = floor(cursor / Self.quarter) * Self.quarter
            let moment = day.digest.dominantMoment(from: start, to: start + Self.quarter)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(palette.ink.opacity(0.5)).frame(width: 1, height: height)
                    .offset(x: x)
                MomentBubble(
                    clock: day.clockLabel(atOffset: start), moment: moment,
                    category: moment?.entity.flatMap { name in apps.first { $0.name == name }?.category },
                    palette: palette
                )
                .fixedSize()
                .offset(x: x + 230 > geometry.width ? x - 232 : x + 12, y: Self.railHeight + 40)
                .transition(.opacity)
            }
            .allowsHitTesting(false)
        }
    }
}

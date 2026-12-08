import PulseonCore
import SwiftUI

/// Le panneau qui sort du bord droit de l'écran : la journée en un coup d'œil,
/// sans ouvrir la fenêtre.
public enum EdgePanelMetrics {
    /// La carte elle-même.
    public static let card = CGSize(width: 320, height: 468)
    /// L'écart entre la carte et le bord de l'écran. La fenêtre le couvre
    /// quand même : le curseur qui vient du bord doit être *dans* le panneau,
    /// sinon il le refermerait en sortant de la zone de déclenchement.
    public static let margin: CGFloat = 10
    public static var window: CGSize { CGSize(width: card.width + margin, height: card.height) }
}

public struct EdgePanel: View {
    private let day: DayPresentation
    private let palette: PulseonPalette

    public init(day: DayPresentation, palette: PulseonPalette) {
        self.day = day
        self.palette = palette
    }

    /// La dernière minute : assez pour dire « en ce moment » sans prétendre
    /// à la seconde, et c'est la grâce que le collecteur tolère déjà.
    private static let recent: TimeInterval = 60

    public var body: some View {
        let apps = CompactApp.top(in: day, limit: 3)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                PulseonMark().frame(width: 16, height: 16)
                Text("Aujourd'hui").font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
                    .foregroundStyle(palette.inkFaint)
            }

            Text(day.digest.hasMeasuredSource ? DurationFormat.compact(day.digest.coveredTotal) : "—")
                .font(.system(size: 64, weight: .thin))
                .foregroundStyle(palette.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .padding(.top, 6)

            section("En ce moment").padding(.top, 14)
            current.padding(.top, 8)

            section("Pouls").padding(.top, 20)
            pulse.frame(height: 46).padding(.top, 8)

            if !apps.isEmpty {
                section("Apps").padding(.top, 20)
                VStack(spacing: 0) {
                    ForEach(apps) { app in
                        HStack(spacing: 10) {
                            AppBadge(app: app.name, category: app.category, palette: palette, size: 18)
                            Text(app.name).font(.system(size: 13)).lineLimit(1)
                                .foregroundStyle(palette.ink)
                            Spacer(minLength: 8)
                            Text(DurationFormat.compact(app.total)).font(.system(size: 13).monospacedDigit())
                                .foregroundStyle(palette.inkSoft)
                        }
                        .frame(height: 30)
                    }
                }
                .padding(.top, 4)
            }

            Spacer(minLength: 0)
            Text("Cliquer pour ouvrir").font(PulseonTheme.label).tracking(1.8).textCase(.uppercase)
                .foregroundStyle(palette.inkFaint)
                .frame(maxWidth: .infinity)
        }
        .padding(22)
        .frame(width: EdgePanelMetrics.card.width, height: EdgePanelMetrics.card.height, alignment: .topLeading)
        .pulseonGlass(cornerRadius: 22)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(PulseonTheme.label).tracking(2.2).textCase(.uppercase)
            .foregroundStyle(palette.inkFaint)
    }

    /// Ce qui a occupé l'écran dans la dernière minute, ou rien. Sur une
    /// journée sans tête de lecture, il n'y a pas de « maintenant » à dire.
    @ViewBuilder private var current: some View {
        let offset = day.now.map { $0.timeIntervalSince(day.dayStart) }
        let moment = offset.flatMap { day.digest.dominantMoment(from: $0 - Self.recent, to: $0) }
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(moment.map { PulseonTheme.color(for: $0.device, in: palette) } ?? palette.hairline,
                                lineWidth: 1.5)
                if let moment, let name = moment.entity {
                    AppBadge(app: name, category: category(of: name), palette: palette, size: 20)
                } else if let moment {
                    Image(systemName: PulseonTheme.symbol(for: moment.device)).font(.system(size: 12))
                        .foregroundStyle(palette.ink)
                }
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(moment.map { $0.entity ?? "Écran sans app nommée" } ?? "Aucun écran depuis une minute")
                    .font(.system(size: 15)).lineLimit(1)
                    .foregroundStyle(moment == nil ? palette.inkSoft : palette.ink)
                if let moment {
                    Text(moment.device.label.uppercased()).font(PulseonTheme.label).tracking(1.6)
                        .foregroundStyle(PulseonTheme.color(for: moment.device, in: palette))
                }
            }
        }
    }

    private var pulse: some View {
        let intensities = day.pulse.intensities
        return ZStack {
            if day.digest.hasMeasuredSource {
                PulseShape(intensities: intensities, closed: true)
                    .fill(LinearGradient(colors: [palette.accentSoft.opacity(0.22), palette.accentSoft.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                PulseShape(intensities: intensities, closed: false)
                    .stroke(palette.ink, style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            }
        }
    }

    private func category(of name: String) -> AppCategory {
        day.categories.first { $0.entities.contains { $0.entity == name } }?.category ?? .other
    }
}

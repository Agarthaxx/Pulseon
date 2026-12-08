import SwiftUI

/// Les écrans du dashboard.
///
/// Vit ici et non côté macOS parce que c'est la même barre que l'app iOS
/// portera — sous une autre forme (un `TabView` y est la convention), mais sur
/// la même liste d'écrans.
public enum PulseonScreen: String, CaseIterable, Identifiable, Sendable {
    case day
    case week
    case timeline

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .day: "Jour"
        case .week: "Semaine"
        case .timeline: "Chronologie"
        }
    }

    public var symbol: String {
        switch self {
        case .day: "circle.dashed"
        case .week: "chart.bar.fill"
        case .timeline: "chart.bar.doc.horizontal"
        }
    }
}

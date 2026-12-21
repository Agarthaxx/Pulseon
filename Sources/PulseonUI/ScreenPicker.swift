import SwiftUI

/// Les écrans du dashboard.
///
/// Vit ici, avec les vues qui le dessinent : c'est une liste d'écrans, pas
/// une affaire de fenêtre.
public enum PulseonScreen: String, CaseIterable, Identifiable, Sendable {
    case day
    case week
    case timeline
    case settings

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .day: "Jour"
        case .week: "Semaine"
        case .timeline: "Chronologie"
        case .settings: "Réglages"
        }
    }
}

import CoreGraphics

/// Le balayage à deux doigts vers la gauche, sur le panneau du bord, qui ouvre
/// la fenêtre.
///
/// **Vers la gauche, parce que c'est l'endroit où va la fenêtre** : le
/// panneau sort du bord droit, et on le tire vers le milieu de l'écran pour
/// qu'il s'y déploie. Un simple frôlement du bord gauche a été écarté : c'est
/// par là que la souris quitte le panneau, il aurait ouvert l'app à chaque
/// sortie.
///
/// Une valeur pure, nourrie d'un événement à la fois : elle se teste sans
/// trackpad.
public struct SwipeToOpen: Sendable {
    public enum Phase: Sendable {
        /// Les doigts se posent : un nouveau geste commence.
        case began
        case changed
        /// Les doigts se lèvent, ou le système annule.
        case ended
        /// L'élan qui continue après les doigts. Ignoré : ouvrir sur un élan,
        /// c'est ouvrir sur un geste qui est déjà fini.
        case momentum
    }

    /// La course des doigts, en points, avant d'ouvrir. Assez pour qu'un
    /// défilement hésitant ne déclenche rien, assez peu pour un geste franc.
    public static let distance: CGFloat = 60

    private var dx: CGFloat = 0
    private var dy: CGFloat = 0
    private var fired = false

    public init() {}

    /// - Parameters:
    ///   - fingerDX: le déplacement des **doigts**, négatif vers la gauche,
    ///     quel que soit le réglage de défilement naturel.
    ///   - fingerDY: le déplacement vertical : un geste surtout vertical est un
    ///     défilement, pas une demande d'ouverture.
    /// - Returns: vrai une seule fois par geste, au moment d'ouvrir.
    public mutating func feed(_ phase: Phase, fingerDX: CGFloat, fingerDY: CGFloat) -> Bool {
        switch phase {
        case .began:
            dx = fingerDX
            dy = fingerDY
            fired = false
        case .changed:
            dx += fingerDX
            dy += fingerDY
        case .ended:
            dx = 0
            dy = 0
            fired = false
            return false
        case .momentum:
            return false
        }
        guard !fired, -dx >= Self.distance, abs(dx) > abs(dy) * 2 else { return false }
        fired = true
        return true
    }
}

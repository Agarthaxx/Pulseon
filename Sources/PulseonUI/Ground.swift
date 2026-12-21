import SwiftUI

/// Le fond des surfaces de Pulseon : la fenêtre, l'écran de lancement, le
/// panneau du bord.
///
/// **En clair, du verre** (2026-12-09). Arthur trouvait le blanc opaque trop
/// contrasté ; quatre fonds ont été rendus sur planche, en vraies fenêtres
/// posées sur son fond d'écran : l'opaque d'alors, le givré du système (presque
/// opaque en clair, donc sans effet), ce verre, et un verre clair presque
/// transparent — écarté parce que les catégories, le titre du pouls et les
/// heures de l'axe y devenaient illisibles devant un ciel sombre. Rien de
/// mesuré ne se cache, pas même derrière un nuage.
///
/// Le voile blanc par-dessus le verre fait le « blanc léger » : sans lui, le
/// fond d'écran décide seul de la couleur de la fenêtre.
///
/// **En sombre, rien ne change** : le noir de l'identité reste opaque. Et sans
/// verre — la preview, dont `ImageRenderer` ne dessine pas le verre, ou un
/// système d'avant macOS 26 — le dégradé d'avant revient.
public struct PulseonGround<S: Shape>: View {
    private let shape: S
    private let palette: PulseonPalette

    @Environment(\.colorScheme) private var scheme
    @Environment(\.pulseonGlass) private var glass

    /// La part de blanc posée sur le verre. 30 % sur la planche ; en dessous,
    /// un fond d'écran sombre grise la fenêtre.
    public static var veil: Double { 0.30 }

    public init(_ shape: S, palette: PulseonPalette) {
        self.shape = shape
        self.palette = palette
    }

    public var body: some View {
        Group {
            if scheme == .light, glass, #available(macOS 26, *) {
                shape
                    .fill(Color.white.opacity(Self.veil))
                    .glassEffect(.regular, in: shape)
            } else {
                shape.fill(palette.groundGradient)
            }
        }
        // Un fond passé comme *vue* s'arrête à la zone sûre, là où le dégradé
        // passé comme *style* la traversait : sans ça, la bande de la barre de
        // titre restait nue et « Semaine » disparaissait sur le fond d'écran.
        .ignoresSafeArea()
    }
}

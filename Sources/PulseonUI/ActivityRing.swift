import PulseonCore
import SwiftUI

/// Une durée en grand, l'unité en petit et en gris.
///
/// C'est le traitement de la maquette (« 3h 42m »), et il demande un
/// `baselineOffset` : partageant la ligne de base des grands chiffres, l'unité
/// tomberait sinon tout en bas et se lirait comme un indice de formule
/// chimique.
public struct DurationReadout: View {
    private let total: TimeInterval
    private let size: CGFloat
    private let palette: PulseonPalette

    public init(total: TimeInterval, size: CGFloat, palette: PulseonPalette) {
        self.total = total
        self.size = size
        self.palette = palette
    }

    public var body: some View {
        // Tronqué, jamais arrondi : afficher 1 h à 59 min 40 annoncerait du
        // temps qui n'a pas eu lieu.
        let seconds = Int(max(0, total))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60

        HStack(alignment: .firstTextBaseline, spacing: 1) {
            if hours > 0 {
                number(hours)
                unit("h")
                if minutes > 0 { number(minutes, padded: true) }
            } else {
                number(minutes)
                unit("m")
            }
        }
    }

    private func number(_ value: Int, padded: Bool = false) -> some View {
        Text(padded ? String(format: "%02d", value) : String(value))
            .font(PulseonTheme.readout(size))
            .foregroundStyle(palette.ink)
            // **Rétrécir plutôt que passer à la ligne.** Le cœur de l'anneau
            // est borné ; sans ça, « 11h41 » se coupait en « 1h41 » et « 1 »
            // dès que la taille du chiffre montait. Trouvé en PNG le
            // 2026-08-24, en essayant une peau au chiffre plus grand — et le
            // défaut guettait déjà la peau actuelle sur un total à deux
            // chiffres d'heures dans une fenêtre étroite.
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func unit(_ symbol: String) -> some View {
        Text(symbol)
            .font(PulseonTheme.unit(size * 0.42))
            .lineLimit(1)
            .baselineOffset(size * 0.06)
            .foregroundStyle(palette.inkSoft)
            .padding(.trailing, 2)
    }
}

/// Une part d'anneau : sa valeur et ses teintes, de la plus claire à la plus
/// sombre. Un dégradé *angulaire* suit la courbe, donc il se voit même sur un
/// cercle entier d'une seule couleur.
struct RingSegment: Identifiable {
    let id: String
    let value: TimeInterval
    let tones: [Color]
}

/// Un anneau d'arcs, sans centre écrit.
///
/// Sert le grand anneau d'un écran comme les petits ronds de la semaine : même
/// découpage (`RingLayout`), mêmes précautions de dessin, à tous les diamètres.
/// Les recopier aurait fait diverger deux dessins censés être le même.
struct Ring: View {
    let segments: [RingSegment]
    let thickness: CGFloat
    /// La piste creuse derrière les arcs, ou nil pour ne pas en poser. La
    /// journée reste ainsi lisible même quand rien n'a été mesuré, au lieu d'un
    /// vide qu'on prendrait pour un bug d'affichage.
    let track: Color?
    let palette: PulseonPalette
    /// Jusqu'où le tour est tracé, de 0 à 1. Vaut 1 par défaut : un anneau sans
    /// animation est un anneau complet, jamais un anneau vide.
    var drawn: Double = 1

    var body: some View {
        ZStack {
            if let track {
                Circle().stroke(track, lineWidth: thickness)
            }

            let arcs = RingLayout.arcs(for: segments.map(\.value))

            // Les arcs sont posés du dernier au premier pour que l'extrémité
            // arrondie de chacun passe **sous** son voisin de gauche : dessinés
            // dans l'ordre, les capuchons se chevaucheraient à l'endroit et
            // chaque jointure porterait une bosse.
            ForEach(Array(zip(segments, arcs)).reversed(), id: \.0.id) { segment, arc in
                // L'arc n'est tracé que jusqu'où la tête d'enroulement est
                // passée. Les arcs déjà dépassés sont entiers, celui en cours
                // est coupé, ceux d'après ne sont pas encore là — ce qui donne
                // un unique trait qui fait le tour, et non cinq arcs qui
                // grandissent chacun de leur côté.
                if let arc, arc.start < drawn {
                    Circle()
                        .trim(from: arc.start, to: min(arc.end, drawn))
                        .stroke(
                            // Le dégradé est calé sur le tour entier, pas sur
                            // l'arc : deux arcs voisins de la même couleur se
                            // raccordent sans marche, et le balayage reste
                            // continu quel que soit le découpage.
                            AngularGradient(
                                gradient: Gradient(colors: segment.tones + [segment.tones[0]]),
                                center: .center
                            ),
                            style: StrokeStyle(
                                lineWidth: thickness,
                                // Arrondi, comme la maquette. Sur un arc unique
                                // qui fait tout le tour, `.round` n'a aucun
                                // effet visible.
                                lineCap: .round
                            )
                        )
                        .rotationEffect(.degrees(-90))
                }
            }
        }
    }
}

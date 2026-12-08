import CoreGraphics
import Testing

@testable import PulseonMacKit

@Suite("Le bord de l'écran")
struct EdgeRevealTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 0, width: 1512, height: 945)

    @Test("La fenêtre colle au bord droit, centrée sur la hauteur utile")
    func resting() {
        let frame = EdgeReveal.frame(size: CGSize(width: 12, height: 160), in: screen, visible: visible)
        #expect(frame.maxX == screen.maxX)
        #expect(frame.midY == visible.midY)
    }

    @Test("Ouverte, elle garde le même centre : la languette ne bouge pas")
    func sameCenter() {
        let rest = EdgeReveal.frame(size: CGSize(width: 12, height: 160), in: screen, visible: visible)
        let open = EdgeReveal.frame(size: CGSize(width: 306, height: 420), in: screen, visible: visible)
        #expect(rest.maxX == open.maxX)
        #expect(rest.midY == open.midY)
    }

    @Test("Un écran décalé garde la fenêtre sur son propre bord")
    func offsetScreen() {
        let right = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        let frame = EdgeReveal.frame(size: CGSize(width: 12, height: 160), in: right, visible: right)
        #expect(frame.maxX == right.maxX)
        #expect(right.contains(CGPoint(x: frame.midX, y: frame.midY)))
    }
}

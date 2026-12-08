import CoreGraphics
import Testing

@testable import PulseonMacKit

@Suite("Le bord de l'écran")
struct EdgeRevealTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test("La bande colle au bord droit, sur le milieu, loin des coins")
    func strip() {
        let frame = EdgeReveal.triggerFrame(in: screen)
        #expect(frame.maxX == screen.maxX)
        #expect(frame.width == 2)
        #expect(frame.minY > 0 && frame.maxY < screen.maxY)
        #expect(frame.midY == screen.midY)
    }

    @Test("Un second écran à gauche ne déplace pas la bande hors du sien")
    func offsetScreen() {
        let right = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        let frame = EdgeReveal.triggerFrame(in: right)
        #expect(frame.maxX == right.maxX)
        #expect(right.contains(CGPoint(x: frame.midX, y: frame.midY)))
    }

    @Test("Le panneau touche le bord, pour que le curseur venu du bord soit dedans")
    func panel() {
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 945)
        let frame = EdgeReveal.panelFrame(size: CGSize(width: 330, height: 440), in: screen, visible: visible)
        #expect(frame.maxX == screen.maxX)
        #expect(frame.midY == visible.midY)
        #expect(frame.contains(CGPoint(x: screen.maxX - 1, y: visible.midY)))
    }
}

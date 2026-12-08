import Foundation
import Testing

@testable import PulseonCore

@Suite("Le moment survolé")
struct DayMomentTests {
    private func digest(mac: [TraceBlock], tv: [TraceBlock] = []) -> DayDigest {
        DayDigest(
            date: DateComponents(year: 2026, month: 12, day: 8),
            lanes: [
                Lane(device: .mac, total: 0, blocks: mac, topEntities: [], isConnected: true),
                Lane(device: .tv, total: 0, blocks: tv, topEntities: [], isConnected: true),
            ],
            summedTotal: 0,
            coveredTotal: 0
        )
    }

    private func block(_ entity: String?, _ start: Double, _ minutes: Double) -> TraceBlock {
        TraceBlock(entity: entity, startOffset: start * 3600, duration: minutes * 60)
    }

    @Test("L'app qui a tenu le plus de la tranche l'emporte")
    func dominant() throws {
        let day = digest(mac: [block("Xcode", 15.5, 10), block("Firefox", 15.5 + 10 / 60, 5)])
        let moment = try #require(day.dominantMoment(from: 15.5 * 3600, to: 15.75 * 3600))
        #expect(moment.entity == "Xcode")
        #expect(moment.device == .mac)
        #expect(moment.duration == 600)
    }

    @Test("Seule la part dans la tranche compte, pas la durée du bloc entier")
    func clipped() throws {
        let day = digest(
            mac: [block("Xcode", 10, 120)],
            tv: [block("YouTube", 15.6, 9)]
        )
        let moment = try #require(day.dominantMoment(from: 15.5 * 3600, to: 15.75 * 3600))
        #expect(moment.entity == "YouTube")
    }

    @Test("Un écran sans app nommée reste sans nom")
    func anonymousTV() throws {
        let day = digest(mac: [], tv: [block(nil, 21, 60)])
        let moment = try #require(day.dominantMoment(from: 21 * 3600, to: 21.25 * 3600))
        #expect(moment.entity == nil)
        #expect(moment.device == .tv)
    }

    @Test("Aucun écran : aucun moment, jamais un zéro")
    func silent() {
        let day = digest(mac: [block("Xcode", 9, 30)])
        #expect(day.dominantMoment(from: 3 * 3600, to: 3.25 * 3600) == nil)
    }

    @Test("À égalité, la première rencontrée, pour un survol stable")
    func tie() throws {
        let day = digest(mac: [block("Xcode", 9, 7.5), block("Firefox", 9.125, 7.5)])
        let moment = try #require(day.dominantMoment(from: 9 * 3600, to: 9.25 * 3600))
        #expect(moment.entity == "Xcode")
    }

    @Test("Les moments d'une app sont fusionnés et ordonnés")
    func spans() {
        let day = digest(mac: [
            block("Xcode", 14, 60), block("Xcode", 9, 30), block("Xcode", 9.25, 30), block("Firefox", 11, 10),
        ])
        #expect(day.spans(of: "Xcode") == [
            DaySpan(start: 9 * 3600, end: 9.75 * 3600),
            DaySpan(start: 14 * 3600, end: 15 * 3600),
        ])
    }
}

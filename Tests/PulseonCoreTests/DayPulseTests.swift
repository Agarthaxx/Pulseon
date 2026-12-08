import Foundation
import Testing

@testable import PulseonCore

@Suite("Le battement de la journée")
struct DayPulseTests {
    private let hour: TimeInterval = 3600
    private let day: TimeInterval = 86_400

    private func lane(
        _ device: Device, _ blocks: [TraceBlock], connected: Bool = true
    ) -> Lane {
        Lane(
            device: device,
            total: blocks.reduce(0) { $0 + $1.duration },
            blocks: blocks,
            topEntities: [],
            isConnected: connected
        )
    }

    private func block(_ startHour: Double, _ hours: Double) -> TraceBlock {
        TraceBlock(entity: nil, startOffset: startHour * hour, duration: hours * hour)
    }

    @Test("une heure pleine remplit ses quatre quarts d'heure")
    func fullHour() throws {
        let pulse = DayPulseBuilder.build(
            lanes: [lane(.mac, [block(9, 1)])], dayLength: day)

        // 09:00 → 10:00, soit les tranches 36 à 39.
        for index in 36..<40 {
            #expect(pulse.intensities[index] == 1)
        }
        #expect(pulse.intensities[35] == 0)
        #expect(pulse.intensities[40] == 0)
    }

    @Test("une demi-tranche donne une demi-intensité")
    func partialBucket() throws {
        // 09:00 → 09:07:30, soit la moitié du premier quart d'heure.
        let pulse = DayPulseBuilder.build(
            lanes: [lane(.mac, [TraceBlock(entity: nil, startOffset: 9 * hour, duration: 450)])],
            dayLength: day
        )
        #expect(pulse.intensities[36] == 0.5)
    }

    @Test("deux écrans en même temps ne dépassent jamais 100 %")
    func simultaneousScreensDoNotStack() throws {
        // C'est la leçon de la journée de 51 heures, appliquée au battement :
        // deux mesures d'un même instant restent un seul instant.
        let pulse = DayPulseBuilder.build(
            lanes: [lane(.mac, [block(21, 1)]), lane(.tv, [block(21, 1)])],
            dayLength: day
        )
        #expect(pulse.intensities[84] == 1)
        #expect(pulse.intensities.allSatisfy { $0 <= 1 })
    }

    @Test("une journée de 23 heures n'a pas 96 tranches")
    func shortDay() throws {
        // Le passage à l'heure d'été. Caler la courbe sur 24 h décalerait
        // toutes les tranches ce jour-là.
        let pulse = DayPulseBuilder.build(lanes: [], dayLength: 23 * hour)
        #expect(pulse.intensities.count == 92)
    }

    @Test("un bloc qui déborde de la journée est borné")
    func clampedToDay() throws {
        let pulse = DayPulseBuilder.build(
            lanes: [lane(.mac, [block(23, 3)])], dayLength: day)
        #expect(pulse.intensities.count == 96)
        #expect(pulse.intensities[95] == 1)
        #expect(pulse.intensities.allSatisfy { $0 <= 1 })
    }
}

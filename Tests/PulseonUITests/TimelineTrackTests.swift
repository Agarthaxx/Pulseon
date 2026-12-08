import Foundation
import PulseonCore
import Testing

@testable import PulseonUI

/// Les lignes de la chronologie : une par app, jamais de nom inventé.
@Suite("Les lignes de la chronologie") struct TimelineTrackTests {
    private func day(mac: [TraceBlock], tv: [TraceBlock] = [], now: Date? = nil) -> DayPresentation {
        let start = Date(timeIntervalSince1970: 1_765_000_000)
        let digest = DayDigest(
            date: DateComponents(year: 2026, month: 12, day: 8),
            lanes: [
                Lane(device: .mac, total: 0, blocks: mac, topEntities: [], isConnected: true),
                Lane(device: .tv, total: 0, blocks: tv, topEntities: [], isConnected: true),
            ],
            summedTotal: 0, coveredTotal: 0
        )
        return DayPresentation(digest: digest, dayStart: start, dayLength: 86_400, now: now)
    }

    @Test func blocsDUneAppFusionnesEtClassesParDuree() throws {
        let tracks = TimelineTrack.tracks(in: day(mac: [
            TraceBlock(entity: "Xcode", startOffset: 9 * 3600, duration: 3600),
            TraceBlock(entity: "Xcode", startOffset: 9.5 * 3600, duration: 3600),
            TraceBlock(entity: "Slack", startOffset: 12 * 3600, duration: 600),
        ]))
        #expect(tracks.map(\.name) == ["Xcode", "Slack"])
        let xcode = try #require(tracks.first)
        #expect(xcode.spans.count == 1)
        #expect(xcode.total == 5400)
    }

    /// La télé sur une entrée HDMI n'a pas d'app : elle garde sa propre ligne,
    /// au nom de l'appareil.
    @Test func ecranSansAppGardeSaLigne() {
        let tracks = TimelineTrack.tracks(in: day(mac: [], tv: [
            TraceBlock(entity: nil, startOffset: 20 * 3600, duration: 3600),
            TraceBlock(entity: "YouTube", startOffset: 22 * 3600, duration: 600),
        ]))
        #expect(tracks.count == 2)
        #expect(tracks.contains { !$0.isNamed && $0.device == .tv && $0.name == Device.tv.label })
    }

    /// L'axe part de l'heure pleine avant le premier écran et va jusqu'à
    /// l'heure pleine après le dernier.
    @Test func fenetreRogneeSurLesHeuresVecues() {
        let presented = day(mac: [TraceBlock(entity: "Mail", startOffset: 8.6 * 3600, duration: 3600)])
        let window = TimelineTrack.window(of: TimelineTrack.tracks(in: presented), in: presented)
        #expect(window == (8 * 3600)...(11 * 3600))
    }

    /// Des passages rapprochés forment un seul morceau, dont la densité dit la
    /// part réellement passée sur l'app ; une vraie pause en ouvre un autre.
    @Test func passagesRapprochesFormentUnMorceau() throws {
        let pieces = TimelineTrack.pieces(of: [
            DaySpan(start: 0, end: 60),
            DaySpan(start: 300, end: 420),
            DaySpan(start: 600, end: 720),
            DaySpan(start: 3600, end: 4200),
        ])
        #expect(pieces.count == 2)
        let first = try #require(pieces.first)
        #expect(first.start == 0)
        #expect(first.end == 720)
        #expect(first.density == 300.0 / 720.0)
    }
}

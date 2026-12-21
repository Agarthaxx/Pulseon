import Foundation
import PulseonCore
import SwiftData
import Testing

@testable import PulseonMacKit

/// Ce que coûtent les lectures de l'app sur **un an** de vraie densité
/// (environ 110 000 sessions), soit quatre fois la base d'aujourd'hui.
///
/// Mesuré le 2026-12-09 sur le Mac d'Arthur (meilleur de plusieurs essais) :
///
/// | Lecture | Mesure | Plafond |
/// |---|---|---|
/// | une journée | 7 ms | 100 ms |
/// | le jour et ses 7 journées de référence | 65 ms | 400 ms |
/// | une semaine, agrégée | 30 ms | 300 ms |
/// | la session ouverte | 4 ms | 50 ms |
/// | l'année, agrégée | 1,3 s | 5 s |
/// | tout l'historique (export) | 1,1 s | 10 s |
///
/// Sur l'année, presque tout est la lecture : SwiftData matérialise environ
/// 10 µs par session ; l'agrégation seule reste vers 0,2 s.
///
/// Chaque plafond est un filet, pas un objectif : il est fixé loin au-dessus de
/// la mesure (relevée dans le compte rendu de la PR) pour ne jamais échouer
/// par hasard sur une machine occupée, mais assez bas pour attraper un
/// changement d'ordre de grandeur — une requête qui recharge tout
/// l'historique, un `Calendar` dans une boucle chaude.
@Suite("Performances sur un an de données", .serialized)
@MainActor
struct StorePerformanceTests {
    private func yearBase() throws -> OnDiskBase { try OnDiskBase.sharedYear().base }

    private var calendar: Calendar { parisCalendar }

    /// Un jour d'automne, après le changement d'heure : l'année est derrière.
    private var lateDay: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 18))!
    }

    /// Le meilleur de cinq essais, en millisecondes : le premier paie les
    /// caches froids, les suivants disent ce que coûte vraiment l'appel.
    private func bestOf(_ runs: Int = 5, _ work: () throws -> Void) rethrows -> Double {
        let clock = ContinuousClock()
        var best = Double.infinity
        for _ in 0..<runs {
            let elapsed = try clock.measure(work)
            best = min(best, milliseconds(elapsed))
        }
        return best
    }

    @Test("Relire une journée — ce que l'app fait chaque minute")
    func readingOneDay() throws {
        let base = try yearBase()
        let next = calendar.date(byAdding: .day, value: 1, to: lateDay)!
        var count = 0
        let ms = try bestOf {
            count = try base.store.sessions(from: lateDay, to: next).count
        }
        #expect(count > 250)
        #expect(ms < 100, "\(ms) ms pour une journée")
    }

    @Test("L'écran du jour complet : la journée et ses sept journées de référence")
    func dayScreenWithComparison() throws {
        let base = try yearBase()
        let builder = DayDigestBuilder(calendar: calendar)
        let ms = try bestOf {
            for offset in 0...7 {
                let start = calendar.date(byAdding: .day, value: -offset, to: lateDay)!
                let end = calendar.date(byAdding: .day, value: 1, to: start)!
                _ = builder.build(
                    day: start, sessions: try base.store.sessions(from: start, to: end), now: end)
            }
        }
        #expect(ms < 400, "\(ms) ms pour le jour et sa comparaison")
    }

    @Test("L'écran de la semaine : lecture et agrégation")
    func weekScreen() throws {
        let base = try yearBase()
        let lastDay = calendar.date(byAdding: .day, value: 6, to: lateDay)!
        let end = calendar.date(byAdding: .day, value: 1, to: lastDay)!
        var days = 0
        let ms = try bestOf {
            let digest = DayDigestBuilder(calendar: calendar).buildPeriod(
                from: lateDay, through: lastDay,
                sessions: try base.store.sessions(from: lateDay, to: end), now: end)
            days = digest.days.count
        }
        #expect(days == 7)
        #expect(ms < 300, "\(ms) ms pour une semaine")
    }

    @Test("Agréger l'année entière, de la lecture au dernier jour")
    func wholeYear() throws {
        let base = try yearBase()
        let lastDay = calendar.date(byAdding: .day, value: 364, to: syntheticYearStart)!
        let end = calendar.date(byAdding: .day, value: 1, to: lastDay)!
        var days = 0
        let ms = try bestOf(3) {
            let digest = DayDigestBuilder(calendar: calendar).buildPeriod(
                from: syntheticYearStart, through: lastDay,
                sessions: try base.store.sessions(from: syntheticYearStart, to: end), now: end)
            days = digest.daysWithActivity
        }
        #expect(days == 365)
        #expect(ms < 5000, "\(ms) ms pour un an")
    }

    @Test("Chercher la session ouverte — à chaque changement d'app")
    func findingTheOpenSession() throws {
        let base = try yearBase()
        let ms = bestOf {
            for _ in 0..<10 { _ = base.store.hasOpenSession(for: .mac) }
        } / 10
        #expect(ms < 50, "\(ms) ms par recherche")
    }

    @Test("Exporter tout l'historique")
    func exportingEverything() throws {
        let base = try yearBase()
        var count = 0
        let ms = try bestOf(3) { count = try base.store.allSessions().count }
        #expect(count > 100_000)
        #expect(ms < 10_000, "\(ms) ms pour tout relire")
    }
}

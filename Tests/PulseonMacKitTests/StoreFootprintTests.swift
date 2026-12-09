import Foundation
import PulseonCore
import SwiftData
import Testing

@testable import PulseonMacKit

/// Ce que la base coûte au disque.
///
/// La règle vient d'un incident mesuré : un champ réécrit à chaque tick coûtait
/// 78 Ko par écriture, environ 450 Mo par jour. La base ne doit être écrite que
/// sur de vrais événements, et ce qu'elle occupe doit rester proportionné.
@Suite("Stockage")
@MainActor
struct StoreFootprintTests {
    private let t0 = Date(timeIntervalSince1970: 1_770_000_000)
    private func at(_ offset: TimeInterval) -> Date { t0.addingTimeInterval(offset) }

    @Test("Réactiver l'app déjà active n'écrit rien")
    func reactivatingTheSameAppWritesNothing() throws {
        let base = try OnDiskBase()
        base.store.openSession(device: .mac, entity: "Xcode", at: at(0))
        let before = base.journalBytes
        #expect(before > 0)

        for second in 1...500 {
            base.store.openSession(device: .mac, entity: "Xcode", at: at(Double(second)))
        }

        #expect(base.journalBytes == before)
    }

    @Test("Revoir une app à l'identité inchangée n'écrit rien")
    func notingAKnownAppWritesNothing() throws {
        let base = try OnDiskBase()
        base.store.noteApp(
            name: "Xcode", bundleID: "com.apple.dt.Xcode",
            declaredCategory: "public.app-category.developer-tools", at: at(0))
        let before = base.journalBytes

        for second in 1...500 {
            base.store.noteApp(
                name: "Xcode", bundleID: "com.apple.dt.Xcode",
                declaredCategory: "public.app-category.developer-tools", at: at(Double(second)))
        }

        #expect(base.journalBytes == before)
    }

    @Test("Fermer une session déjà fermée n'écrit rien")
    func closingNothingWritesNothing() throws {
        let base = try OnDiskBase()
        base.store.openSession(device: .tv, entity: nil, at: at(0))
        base.store.closeOpenSession(device: .tv, at: at(60))
        let before = base.journalBytes

        for second in 1...500 {
            base.store.closeOpenSession(device: .tv, at: at(60 + Double(second)))
        }
        #expect(base.closeDanglingSessions() == 0)

        #expect(base.journalBytes == before)
    }

    @Test("Un vrai changement d'app coûte quelques pages, pas des dizaines de Ko")
    func oneRealEventIsCheap() throws {
        let base = try OnDiskBase()
        base.store.openSession(device: .mac, entity: "App 0", at: at(0))
        let before = base.journalBytes

        let events = 200
        for index in 1...events {
            base.store.openSession(device: .mac, entity: "App \(index % 7)", at: at(Double(index) * 30))
        }

        let perEvent = Double(base.journalBytes - before) / Double(events)
        // Mesuré le 2026-12-09 : 8 Ko, deux pages SQLite. Le plafond laisse
        // de la marge et reste loin des 78 Ko de l'incident du `lastSeen`.
        #expect(perEvent < 24 * 1024, "\(Int(perEvent)) octets écrits par changement d'app")
    }

    @Test("Un an d'historique tient en quelques dizaines de Mo")
    func aYearHasAReasonableFootprint() throws {
        let (base, sessions) = try OnDiskBase.sharedYear()

        let perSession = Double(base.bytesOnDisk) / Double(sessions.count)
        // Mesuré le 2026-12-09 : 134 octets par session, 14,7 Mo pour un an
        // à cette densité. La vraie base : 5,1 Mo pour 28 564 sessions,
        // environ 180 octets chacune avec ses 166 apps.
        #expect(perSession < 400, "\(Int(perSession)) octets par session")
        #expect(base.bytesOnDisk < 50 * 1024 * 1024, "\(base.bytesOnDisk) octets pour un an")
    }
}

private extension OnDiskBase {
    func closeDanglingSessions() -> Int { store.closeDanglingSessions(at: nil) }
}

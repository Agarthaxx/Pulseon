import Foundation
import PulseonCore
import SwiftData
import Testing

@testable import PulseonMacKit

/// La base sur le disque : ce qu'on y écrit en ressort à l'identique, un arrêt
/// brutal ne laisse pas d'heures inventées, et un fichier abîmé n'est jamais
/// écrasé.
@Suite("Fiabilité de la base sur disque")
@MainActor
struct StoreReliabilityTests {
    private let t0 = Date(timeIntervalSince1970: 1_770_000_000)
    private func at(_ offset: TimeInterval) -> Date { t0.addingTimeInterval(offset) }

    @Test("Une session relue après réouverture est celle qu'on a écrite, nom compris")
    func sessionsSurviveReopening() throws {
        let base = try OnDiskBase()
        base.store.openSession(device: .mac, entity: "Xcode", at: at(0))
        base.store.openSession(device: .mac, entity: "Firefox", at: at(600))
        base.store.closeOpenSession(device: .mac, at: at(900))
        base.store.openSession(device: .tv, entity: nil, at: at(100))
        base.store.closeOpenSession(device: .tv, at: at(5000))

        try base.reopen()
        let sessions = try base.store.sessions(from: at(-1), to: at(10_000))

        // Le piège `entityName` : le nom était en mémoire et la colonne restait
        // NULL. Seule une relecture depuis le disque le voit.
        #expect(sessions.map(\.entity) == ["Xcode", nil, "Firefox"])
        #expect(sessions.map(\.device) == [.mac, .tv, .mac])
        #expect(sessions.map(\.start) == [at(0), at(100), at(600)])
        #expect(sessions.map(\.end) == [at(600), at(5000), at(900)])
    }

    @Test("Après un arrêt brutal, la session se ferme au dernier signe de vie, jamais au redémarrage")
    func crashIsRepairedAtTheLastHeartbeat() throws {
        let base = try OnDiskBase()
        let heartbeat = Heartbeat(url: base.directory.appendingPathComponent("heartbeat"))

        base.store.openSession(device: .mac, entity: "Xcode", at: at(0))
        heartbeat.mark(at(1200), force: true)
        // Arrêt brutal : rien n'est fermé, le processus disparaît. Le
        // redémarrage a lieu des heures plus tard.
        try base.reopen()
        #expect(base.store.hasOpenSession(for: .mac))

        #expect(base.store.closeDanglingSessions(at: heartbeat.lastMark()) == 1)
        try base.reopen()

        let session = try #require(try base.store.sessions(from: at(-1), to: at(86_400)).first)
        let end = try #require(session.end)
        #expect(end == at(1200))
    }

    @Test("Sans signe de vie, la session réparée ne dure rien plutôt qu'une durée inventée")
    func crashWithoutHeartbeatInventsNothing() throws {
        let base = try OnDiskBase()
        base.store.openSession(device: .mac, entity: "Xcode", at: at(0))
        try base.reopen()

        base.store.closeDanglingSessions(at: nil)
        try base.reopen()

        let session = try #require(try base.store.sessions(from: at(-1), to: at(86_400)).first)
        #expect(session.end == session.start)
    }

    @Test("Fermer la télé ne touche pas la session du Mac, sur disque aussi")
    func devicesCloseIndependently() throws {
        let base = try OnDiskBase()
        base.store.openSession(device: .mac, entity: "Xcode", at: at(0))
        base.store.openSession(device: .tv, entity: nil, at: at(10))
        base.store.closeOpenSession(device: .tv, at: at(500))
        try base.reopen()

        #expect(base.store.hasOpenSession(for: .mac))
        #expect(!base.store.hasOpenSession(for: .tv))
    }

    @Test("Un fichier de base abîmé n'est jamais écrasé, et la panne est dite")
    func corruptStoreIsLeftUntouched() throws {
        let base = try OnDiskBase()
        let damaged = base.directory.appendingPathComponent("Abimee.store")
        let garbage = Data(repeating: 0xAB, count: 64 * 1024)
        try garbage.write(to: damaged)

        let (container, error) = StoreLocation.makeContainer(at: damaged)

        // La panne est dite : c'est elle que la barre de menu affiche.
        #expect(error != nil)
        // L'agent continue de tourner, sur une base en mémoire.
        let store = SessionStore(context: container.mainContext)
        store.openSession(device: .mac, entity: "Xcode", at: at(0))
        #expect(store.hasOpenSession(for: .mac))
        // Et surtout, le fichier est intact : il reste quelque chose à sauver.
        #expect(try Data(contentsOf: damaged) == garbage)
        _ = container
    }

    @Test("Une base saine s'ouvre sans erreur par le chemin de l'app")
    func healthyStoreOpensWithoutError() throws {
        let base = try OnDiskBase()
        base.store.openSession(device: .mac, entity: "Xcode", at: at(0))
        base.store.closeOpenSession(device: .mac, at: at(60))

        let (container, error) = StoreLocation.makeContainer(at: base.url)
        #expect(error == nil)
        let sessions = try SessionStore(context: container.mainContext)
            .sessions(from: at(-1), to: at(120))
        #expect(sessions.count == 1)
    }

    @Test("Une année entière se relit à l'identique, journée par journée")
    func aYearRoundTripsExactly() throws {
        let (base, written) = try OnDiskBase.sharedYear()
        // Le générateur lui-même : aucune session ne déborde sur le lendemain.
        #expect(written.allSatisfy { parisCalendar.isDate($0.start, inSameDayAs: $0.end!) })

        let end = try #require(parisCalendar.date(byAdding: .year, value: 1, to: syntheticYearStart))
        let read = try base.store.sessions(from: syntheticYearStart, to: end)

        #expect(read.count == written.count)
        let total: (TimeInterval, ActivitySession) -> TimeInterval = { sum, session in
            sum + (session.end ?? session.start).timeIntervalSince(session.start)
        }
        #expect(read.reduce(0, total) == written.reduce(0, total))
        #expect(read.allSatisfy { $0.device == .tv || $0.entity != nil })
    }
}

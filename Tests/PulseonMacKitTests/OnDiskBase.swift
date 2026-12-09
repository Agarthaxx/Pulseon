import Foundation
import PulseonCore
import SwiftData

@testable import PulseonMacKit

/// Une vraie base SQLite, dans un dossier temporaire à elle.
///
/// Les autres tests travaillent en mémoire ; ceux-ci doivent passer par le
/// disque, parce que c'est lui qui est en cause : une colonne qui reste NULL
/// (le piège `entityName`), une session perdue à la réouverture, un fichier
/// qui grossit. Rien de tout ça ne se voit dans un conteneur en mémoire.
///
/// Jamais la vraie base : chaque instance a son propre dossier, supprimé à la
/// fin.
@MainActor
final class OnDiskBase {
    let directory: URL
    let url: URL
    private(set) var container: ModelContainer
    private(set) var store: SessionStore

    /// - Parameter name: le dossier, unique par défaut. Un nom fixe est
    ///   vidé avant usage.
    init(name: String = "pulseon-tests-\(UUID().uuidString)") throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("Pulseon.store")
        container = try Self.open(url)
        store = SessionStore(context: container.mainContext)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    static func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(
            for: StoredSession.self, StoredApp.self,
            configurations: ModelConfiguration(url: url)
        )
    }

    /// Lâche le conteneur et en rouvre un neuf sur le même fichier : ce que
    /// voit l'app au lancement suivant. Ce qui n'était qu'en mémoire est perdu.
    func reopen() throws {
        container = try Self.open(url)
        store = SessionStore(context: container.mainContext)
    }

    /// La base, son journal et sa mémoire partagée : tout ce qui occupe le
    /// disque pour elle.
    var bytesOnDisk: Int {
        ["", "-wal", "-shm"].reduce(0) { total, suffix in
            total + size(of: url.path + suffix)
        }
    }

    /// Le journal seul. SQLite y ajoute chaque page modifiée à chaque
    /// enregistrement : s'il ne grossit pas, rien n'a été écrit.
    var journalBytes: Int { size(of: url.path + "-wal") }

    private func size(of path: String) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return (attributes?[.size] as? NSNumber)?.intValue ?? 0
    }
}

/// Un historique synthétique **à la densité de la vraie base** : environ
/// 300 sessions de Mac par jour, souvent très courtes, sur une quarantaine
/// d'apps, et deux soirées de télé. Les écarts et durées viennent d'un
/// générateur à graine fixe : la même base à chaque lancement.
///
/// Mesuré le 2026-12-09 : 28 396 sessions de Mac et 168 de télé sur 96 jours.
enum SyntheticHistory {
    static let macSessionsPerDay = 300
    static let apps = (0..<40).map { "App \($0)" }

    /// Une session par élément, de `firstDay` sur `days` journées.
    static func sessions(
        from firstDay: Date, days: Int, calendar: Calendar
    ) -> [ActivitySession] {
        var random = SeededRandom(seed: 0x5eed)
        var result: [ActivitySession] = []
        result.reserveCapacity(days * (macSessionsPerDay + 2))

        for index in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: index, to: firstDay) else {
                continue
            }
            // À partir de 8 h, des passages courts séparés de courtes pauses :
            // une dizaine d'heures de Mac, finies avant 22 h. Jamais au-delà de
            // la journée, sinon le générateur écrirait deux sessions du même
            // appareil au même instant — ce que le collecteur ne fait pas.
            var cursor = day.addingTimeInterval(8 * 3600)
            for _ in 0..<macSessionsPerDay {
                // Une majorité de passages de moins de deux minutes, comme
                // Ghostty dans la vraie base, et quelques longues traites.
                let length = random.next(below: 100) < 85
                    ? Double(5 + random.next(below: 115))
                    : Double(120 + random.next(below: 780))
                let gap = Double(random.next(below: 60))
                let end = cursor.addingTimeInterval(length)
                result.append(
                    ActivitySession(
                        device: .mac,
                        entity: apps[random.next(below: apps.count)],
                        start: cursor,
                        end: end
                    )
                )
                cursor = end.addingTimeInterval(gap)
            }
            // La télé : une soirée, en deux morceaux.
            let evening = day.addingTimeInterval(20.5 * 3600)
            result.append(ActivitySession(
                device: .tv, entity: nil, start: evening, end: evening.addingTimeInterval(5400)))
            result.append(ActivitySession(
                device: .tv, entity: "YouTube",
                start: evening.addingTimeInterval(5500), end: evening.addingTimeInterval(7800)))
        }
        return result
    }
}

/// Un générateur congruentiel : rien de cryptographique, seulement
/// reproductible, pour que la même base sorte à chaque lancement.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next(below bound: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(bound))
    }
}

extension OnDiskBase {
    /// Un an d'historique synthétique, écrit **une seule fois** pour toutes
    /// les suites : le remplir coûte plus cher que tout ce qu'on y mesure.
    /// Partagée, elle est en lecture seule — un test qui écrit prend sa
    /// propre base.
    private static var year: (base: OnDiskBase, written: [ActivitySession])?

    static func sharedYear() throws -> (base: OnDiskBase, written: [ActivitySession]) {
        if let year { return year }
        // Un nom fixe : la base partagée n'est jamais libérée, donc jamais
        // supprimée par `deinit`. Le lancement suivant la remplace au lieu
        // d'en laisser une de plus dans le dossier temporaire.
        let base = try OnDiskBase(name: "pulseon-tests-annee")
        let written = SyntheticHistory.sessions(
            from: syntheticYearStart, days: 365, calendar: parisCalendar)
        try base.insert(written)
        try base.reopen()
        year = (base, written)
        return (base, written)
    }

    /// Écrit un historique d'un coup, en un seul enregistrement : c'est le
    /// coût de la *lecture* qu'on veut mesurer, pas celui de l'insertion.
    func insert(_ sessions: [ActivitySession]) throws {
        let context = container.mainContext
        for session in sessions {
            context.insert(
                StoredSession(
                    device: session.device, entity: session.entity,
                    start: session.start, end: session.end
                )
            )
        }
        try context.save()
    }
}

let parisCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    calendar.firstWeekday = 2
    return calendar
}()

/// Le 1er janvier 2026 à minuit, à Paris : une année entière, ses deux
/// changements d'heure compris.
let syntheticYearStart: Date = parisCalendar.date(
    from: DateComponents(year: 2026, month: 1, day: 1))!

func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000
        + Double(duration.components.attoseconds) / 1e15
}

import Testing

@testable import PulseonUI

/// Ce que la languette signale depuis que la barre de menu est partie.
@Suite("Réglages")
struct SettingsSnapshotTests {
    private func snapshot(
        collecting: Bool = true, failure: String? = nil, readFailure: String? = nil, tv: Bool = false
    ) -> SettingsSnapshot {
        SettingsSnapshot(
            isCollecting: collecting, collectionFailure: failure, readFailure: readFailure,
            tvUnreachable: tv, launchAtLogin: .enabled, storePath: "~/x", build: "b")
    }

    @Test("Tout va bien : la languette reste pleine, le panneau ne dit rien")
    func healthyIsSilent() {
        #expect(!snapshot().needsAttention)
        #expect(snapshot().notice == nil)
    }

    @Test("La télé injoignable n'est pas une panne : le Mac quitte la maison")
    func unreachableTVIsNotAnAlarm() {
        #expect(!snapshot(tv: true).needsAttention)
    }

    @Test("Une collecte suspendue se signale : rien n'est mesuré")
    func pausedIsSignalled() {
        #expect(snapshot(collecting: false).needsAttention)
        #expect(snapshot(collecting: false).notice == "Collecte suspendue")
    }

    @Test("Une écriture ratée passe avant tout le reste")
    func writeFailureComesFirst() {
        let broken = snapshot(collecting: false, failure: "disque plein", readFailure: "base illisible")
        #expect(broken.needsAttention)
        #expect(broken.notice == "Rien n'est enregistré — disque plein")
    }

    @Test("Une lecture ratée se dit, au lieu de passer pour zéro")
    func readFailureIsSaid() {
        #expect(snapshot(readFailure: "base illisible").notice == "Lecture impossible — base illisible")
    }
}

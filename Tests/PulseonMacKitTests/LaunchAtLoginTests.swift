import Foundation
import Testing
@testable import PulseonMacKit

@MainActor
struct LaunchAtLoginTests {
    private let executable = "/Applications/Pulseon.app/Contents/MacOS/Pulseon"

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("launch-\(UUID().uuidString).plist")
    }

    /// Sans `ProcessType`, launchd lance l'app comme un daemon bridé.
    @Test func declaresAnInteractiveProcess() throws {
        let data = Data(LaunchAtLogin.plist(for: executable).utf8)
        let parsed = try #require(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(parsed["ProcessType"] as? String == "Interactive")
        #expect(parsed["KeepAlive"] as? Bool == false)
        #expect(parsed["ProgramArguments"] as? [String] == [executable])
    }

    @Test func rewritesAStaleFile() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try "ancien".write(to: url, atomically: true, encoding: .utf8)

        LaunchAtLogin.refresh(at: url, executable: executable)

        #expect(try String(contentsOf: url, encoding: .utf8) == LaunchAtLogin.plist(for: executable))
    }

    /// Désactivé reste désactivé : rafraîchir ne crée jamais le fichier.
    @Test func neverEnablesOnItsOwn() {
        let url = temporaryURL()
        LaunchAtLogin.refresh(at: url, executable: executable)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

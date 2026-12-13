import Foundation
import Observation

@Observable
@MainActor
public final class SettingsViewModel {
    public var serverUrlString: String = ""
    public var isCheckingHealth: Bool = false
    public var healthStatusMessage: String?
    public var isHealthy: Bool?
    public var backupDocument: LeagueBackupDocument?
    public var showingDeleteAccountConfirmation: Bool = false
    public var showingInviteSheet: Bool = false
    public var showAdvancedServerSettings: Bool = false

    public var appVersionDisplay: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (Build \(build))"
    }

    public init() {}

    public func loadInitialState(from session: Session) {
        serverUrlString = session.serverURLString
    }

    public func refreshBackup(players: [Player], matches: [Match], managers: [FantasyManager]) {
        let json = VaultBackupService.shared.exportBackupJSON(
            players: players,
            matches: matches,
            managers: managers
        )
        backupDocument = LeagueBackupDocument(jsonString: json)
    }

    public func saveServerURL(using session: Session) -> Bool {
        guard session.setServerURL(serverUrlString) else {
            isHealthy = false
            healthStatusMessage = "La URL debe usar HTTPS válido (ej: https://api.ejemplo.com)."
            showAdvancedServerSettings = true
            HapticManager.shared.notification(.error)
            return false
        }
        HapticManager.shared.impact(.medium)
        return true
    }

    public func checkServer(using session: Session) {
        guard session.setServerURL(serverUrlString) else {
            isHealthy = false
            healthStatusMessage = "La URL debe usar HTTPS válido (ej: https://api.ejemplo.com)."
            HapticManager.shared.notification(.error)
            return
        }
        isCheckingHealth = true
        healthStatusMessage = nil
        Task {
            let ok = await session.checkServerHealth()
            isHealthy = ok
            healthStatusMessage = ok ? "Servidor en línea y respondiendo." : "No se pudo conectar con el servidor."
            isCheckingHealth = false
            HapticManager.shared.notification(ok ? .success : .warning)
        }
    }

    public func enableVotingNotifications() {
        Task {
            let granted = await VotingReminderService.shared.requestAuthorization()
            if granted {
                HapticManager.shared.notification(.success)
            }
        }
    }

    public func resetAll(session: Session, leagueStore: LeagueStore) {
        session.resetAll {
            try? leagueStore.wipeAllData()
        }
    }
}

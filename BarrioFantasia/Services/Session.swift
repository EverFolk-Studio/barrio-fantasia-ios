import Foundation
import Observation

@MainActor
public protocol SessionDefaults: AnyObject {
    func string(forKey defaultName: String) -> String?
    func bool(forKey defaultName: String) -> Bool
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
}

extension UserDefaults: SessionDefaults {}

/// Deep module centralizing identity, active player, onboarding, league invite,
/// server URL, biometric lock, and full reset behind a single observable seam.
@Observable
@MainActor
public final class Session {
    public enum Key {
        public static let activePlayerId = "active_player_id"
        public static let hasCompletedOnboarding = "has_completed_onboarding"
        public static let hasJoinedLeague = "has_joined_league"
        public static let leagueInviteCode = "current_league_invite_code"
        public static let serverURL = "barrio_server_url"
        public static let biometricLockEnabled = "biometric_lock_enabled"

        public static let all: [String] = [
            activePlayerId,
            hasCompletedOnboarding,
            hasJoinedLeague,
            leagueInviteCode,
            serverURL,
            biometricLockEnabled
        ]
    }

    public static let defaultPlayerId = "p2"

    public let appleAuth: AppleAuthService
    public let googleAuth: GoogleAuthService
    public let biometricAuth: BiometricAuthService
    public let inviteCodes: InviteCodeService
    public let api: APIService

    private let defaults: SessionDefaults

    public var activePlayerId: String {
        didSet { defaults.set(activePlayerId, forKey: Key.activePlayerId) }
    }

    public var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }

    public var hasJoinedLeague: Bool {
        didSet { defaults.set(hasJoinedLeague, forKey: Key.hasJoinedLeague) }
    }

    public var currentLeagueCode: String {
        didSet { defaults.set(currentLeagueCode, forKey: Key.leagueInviteCode) }
    }

    public var serverURLString: String

    public var isBiometricEnabled: Bool {
        didSet {
            defaults.set(isBiometricEnabled, forKey: Key.biometricLockEnabled)
            biometricAuth.isBiometricEnabled = isBiometricEnabled
        }
    }

    public var isSignedIn: Bool {
        googleAuth.isAuthenticated || appleAuth.isAuthenticated
    }

    public var isUnlocked: Bool {
        biometricAuth.isUnlocked
    }

    public var displayName: String? {
        if googleAuth.isAuthenticated { return googleAuth.userDisplayName }
        if appleAuth.isAuthenticated { return appleAuth.userDisplayName }
        return nil
    }

    public var email: String? {
        if googleAuth.isAuthenticated { return googleAuth.userEmail }
        if appleAuth.isAuthenticated { return appleAuth.userEmail }
        return nil
    }

    public var biometricTypeString: String {
        biometricAuth.biometricTypeString
    }

    public init(
        defaults: SessionDefaults = UserDefaults.standard,
        appleAuth: AppleAuthService = .shared,
        googleAuth: GoogleAuthService = .shared,
        biometricAuth: BiometricAuthService = .shared,
        inviteCodes: InviteCodeService = .shared,
        api: APIService = .shared
    ) {
        self.defaults = defaults
        self.appleAuth = appleAuth
        self.googleAuth = googleAuth
        self.biometricAuth = biometricAuth
        self.inviteCodes = inviteCodes
        self.api = api

        self.activePlayerId = defaults.string(forKey: Key.activePlayerId) ?? Self.defaultPlayerId
        self.hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        self.hasJoinedLeague = defaults.bool(forKey: Key.hasJoinedLeague)
        self.currentLeagueCode = defaults.string(forKey: Key.leagueInviteCode) ?? inviteCodes.currentLeagueCode
        self.serverURLString = api.serverURL?.absoluteString ?? ""
        self.isBiometricEnabled = defaults.bool(forKey: Key.biometricLockEnabled)
    }

    public func completeOnboarding() {
        hasCompletedOnboarding = true
    }

    public func joinLeague(code: String) -> Bool {
        guard inviteCodes.validateAndJoin(code: code) else { return false }
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        currentLeagueCode = cleaned
        hasJoinedLeague = true
        return true
    }

    public func setServerURL(_ urlString: String) -> Bool {
        guard api.setServerURL(urlString) else { return false }
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        serverURLString = trimmed
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Key.serverURL)
        } else {
            defaults.set(trimmed, forKey: Key.serverURL)
        }
        return true
    }

    public func checkServerHealth() async -> Bool {
        await api.checkHealth()
    }

    public func authenticateBiometric() async -> Bool {
        await biometricAuth.authenticate()
    }

    public func lockIfEnabled() {
        biometricAuth.lockIfEnabled()
    }

    public func signOutAll() {
        googleAuth.signOut()
        appleAuth.signOut()
        api.logout()
    }

    public func resetAll(wipeData: () -> Void) {
        signOutAll()
        wipeData()
        biometricAuth.isBiometricEnabled = false
        for key in Key.all {
            defaults.removeObject(forKey: key)
        }
        activePlayerId = Self.defaultPlayerId
        hasCompletedOnboarding = false
        hasJoinedLeague = false
        currentLeagueCode = inviteCodes.currentLeagueCode
        serverURLString = ""
        isBiometricEnabled = false
        // Re-clear keys written by property didSet observers so storage stays wiped.
        for key in Key.all {
            defaults.removeObject(forKey: key)
        }
    }
}

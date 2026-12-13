import Foundation
import Testing
@testable import BarrioFantasia

@MainActor
private final class InMemorySessionDefaults: SessionDefaults {
    var storage: [String: Any] = [:]

    func string(forKey defaultName: String) -> String? {
        storage[defaultName] as? String
    }

    func bool(forKey defaultName: String) -> Bool {
        (storage[defaultName] as? Bool) ?? false
    }

    func set(_ value: Any?, forKey defaultName: String) {
        if let value {
            storage[defaultName] = value
        } else {
            storage.removeValue(forKey: defaultName)
        }
    }

    func removeObject(forKey defaultName: String) {
        storage.removeValue(forKey: defaultName)
    }
}

@Suite("Session Module Tests")
@MainActor
struct SessionTests {
    @Test("Default activePlayerId is p2 and updates persist across Session instances")
    func testActivePlayerPersistence() {
        let store = InMemorySessionDefaults()
        let first = Session(defaults: store)
        #expect(first.activePlayerId == Session.defaultPlayerId)

        first.activePlayerId = "p9"

        let second = Session(defaults: store)
        #expect(second.activePlayerId == "p9")
    }

    @Test("completeOnboarding marks onboarding complete and persists")
    func testCompleteOnboarding() {
        let store = InMemorySessionDefaults()
        let session = Session(defaults: store)
        #expect(session.hasCompletedOnboarding == false)

        session.completeOnboarding()

        #expect(session.hasCompletedOnboarding == true)
        #expect(store.bool(forKey: Session.Key.hasCompletedOnboarding) == true)
    }

    @Test("joinLeague rejects malformed codes and accepts valid high-entropy codes")
    func testJoinLeagueValidation() {
        let store = InMemorySessionDefaults()
        let session = Session(defaults: store)

        #expect(session.joinLeague(code: "bad!") == false)
        #expect(session.hasJoinedLeague == false)

        #expect(session.joinLeague(code: "bf-abcd1234") == true)
        #expect(session.hasJoinedLeague == true)
        #expect(session.currentLeagueCode == "BF-ABCD1234")
    }

    @Test("resetAll executes wipeData, clears all session keys, and resets observable state")
    func testResetAllWipesStorageAndState() {
        let store = InMemorySessionDefaults()
        let session = Session(defaults: store)

        session.activePlayerId = "p7"
        session.completeOnboarding()
        _ = session.joinLeague(code: "BF-WXYZ5678")
        session.isBiometricEnabled = true
        store.set("https://example.com", forKey: Session.Key.serverURL)

        var wiped = false
        session.resetAll {
            wiped = true
        }

        #expect(wiped == true)
        #expect(session.activePlayerId == Session.defaultPlayerId)
        #expect(session.hasCompletedOnboarding == false)
        #expect(session.hasJoinedLeague == false)
        #expect(session.serverURLString == "")
        #expect(session.isBiometricEnabled == false)
        for key in Session.Key.all {
            #expect(store.storage[key] == nil)
        }
    }
}

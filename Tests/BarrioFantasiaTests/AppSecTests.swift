import Testing
import Foundation
import SwiftData
@testable import BarrioFantasia

@Suite("AppSec Verification Tests")
struct AppSecTests {

    @Test("APIService enforces HTTPS URLs and rejects insecure schemes")
    func testAPIServiceURLValidation() {
        let api = APIService.shared
        defer { _ = api.setServerURL("") }

        #expect(api.setServerURL("http://insecure.example.com") == false)
        #expect(api.setServerURL("javascript:alert(1)") == false)
        #expect(api.setServerURL("not-a-url") == false)
        #expect(api.setServerURL("https://api.example.com") == true)
        #expect(api.serverURL?.absoluteString == "https://api.example.com")
        #expect(api.setServerURL("") == true)
        #expect(api.serverURL == nil)
    }

    @Test("GoogleAuthService validates OAuth state and rejects CSRF mismatch")
    @MainActor
    func testGoogleOAuthStateAndPKCE() {
        let state = GoogleAuthService.randomURLSafeString(byteCount: 16)
        let verifier = GoogleAuthService.randomURLSafeString(byteCount: 32)
        let challenge = GoogleAuthService.codeChallenge(for: verifier)
        #expect(!challenge.isEmpty)
        #expect(challenge != verifier)

        let validURL = URL(string: "barriofantasia://oauth2callback?code=auth_123&state=\(state)")!
        #expect(GoogleAuthService.extractValidatedAuthCode(from: validURL, expectedState: state) == "auth_123")

        let csrfURL = URL(string: "barriofantasia://oauth2callback?code=auth_123&state=attacker_state")!
        #expect(GoogleAuthService.extractValidatedAuthCode(from: csrfURL, expectedState: state) == nil)
    }

    @Test("InviteCodeService enforces high-entropy format and rejects malformed input")
    func testInviteCodeValidation() {
        let generated = InviteCodeService.shared.currentLeagueCode
        #expect(generated.hasPrefix("BF-"))

        #expect(InviteCodeService.shared.validateAndJoin(code: "ab") == false)
        #expect(InviteCodeService.shared.validateAndJoin(code: "../etc/passwd") == false)
        #expect(InviteCodeService.shared.validateAndJoin(code: "<script>alert(1)</script>") == false)
        #expect(InviteCodeService.shared.validateAndJoin(code: "BF-87X9K2M4") == true)
    }

    @Test("VotingViewModel blocks duplicate vote submission for same voter and match")
    @MainActor
    func testDuplicateVoteBlocked() throws {
        let schema = Schema([Player.self, Match.self, MatchVote.self, FantasyManager.self, Achievement.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let player = Player(id: "p1", name: "Alex", number: 10)
        let match = Match(id: "m1", title: "Test Match", status: .jugado, playedAt: Date(), signedPlayerIds: ["p1"])
        context.insert(player)
        context.insert(match)
        try context.save()

        let vm1 = VotingViewModel(match: match, allPlayers: [player], voterPlayerId: "voter_1")
        vm1.submitVotes(context: context)
        #expect(vm1.submissionComplete == true)
        #expect(vm1.errorMessage == nil)

        let vm2 = VotingViewModel(match: match, allPlayers: [player], voterPlayerId: "voter_1")
        vm2.submitVotes(context: context)
        #expect(vm2.submissionComplete == false)
        #expect(vm2.errorMessage != nil)
    }

    @Test("BiometricAuthService re-locks when enabled")
    @MainActor
    func testBiometricReLock() {
        let service = BiometricAuthService.shared
        let previous = service.isBiometricEnabled
        defer {
            service.isBiometricEnabled = previous
            service.isUnlocked = true
        }

        service.isBiometricEnabled = true
        service.isUnlocked = true
        service.lockIfEnabled()
        #expect(service.isUnlocked == false)
    }
}

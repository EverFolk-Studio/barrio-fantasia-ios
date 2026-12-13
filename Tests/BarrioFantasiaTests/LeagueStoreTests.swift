import Foundation
import SwiftData
import Testing
@testable import BarrioFantasia

private actor SpyLeagueRemoteAdapter: LeagueRemoteAdapter {
    nonisolated let isConfigured: Bool = true
    var toggledMatchIds: [String] = []
    var submittedVoteMatchIds: [String] = []
    var submittedPayloadsCount: Int = 0

    func toggleMatchSignup(matchId: String) async throws -> Bool {
        toggledMatchIds.append(matchId)
        return true
    }

    func submitVotes(matchId: String, payload: [VoteSyncPayload]) async throws -> Bool {
        submittedVoteMatchIds.append(matchId)
        submittedPayloadsCount += payload.count
        return true
    }
}

@Suite("LeagueStore Module Tests")
@MainActor
struct LeagueStoreTests {
    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            Player.self,
            Match.self,
            MatchVote.self,
            FantasyManager.self,
            Achievement.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    @Test("toggleSignup persists locally and dispatches background remote sync")
    func testToggleSignupAndSync() async throws {
        let container = try makeInMemoryContainer()
        let spy = SpyLeagueRemoteAdapter()
        let store = LeagueStore(context: container.mainContext, remote: spy)

        let match = Match(id: "m-sync-1", title: "Jornada 1")
        container.mainContext.insert(match)

        store.toggleSignup(for: match, playerId: "p2")
        #expect(match.signedPlayerIds.contains("p2"))

        // Wait deterministically for background sync Task to complete
        var syncedIds: [String] = []
        for _ in 0..<25 {
            syncedIds = await spy.toggledMatchIds
            if !syncedIds.isEmpty { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(syncedIds == ["m-sync-1"])
    }

    @Test("submitVotes saves votes, blocks duplicates, and syncs payloads")
    func testSubmitVotesAndDuplicateGuard() async throws {
        let container = try makeInMemoryContainer()
        let spy = SpyLeagueRemoteAdapter()
        let store = LeagueStore(context: container.mainContext, remote: spy)

        let player = Player(id: "p1", name: "Jugador Uno", number: 10)
        container.mainContext.insert(player)
        let drafts = [PlayerVoteDraft(player: player, score: 8.5, isMvp: true, notes: "Partidazo")]

        try store.submitVotes(matchId: "m-vote-1", voterPlayerId: "p2", drafts: drafts)

        #expect(throws: LeagueStoreError.duplicateVote) {
            try store.submitVotes(matchId: "m-vote-1", voterPlayerId: "p2", drafts: drafts)
        }

        var syncedVotes: [String] = []
        for _ in 0..<25 {
            syncedVotes = await spy.submittedVoteMatchIds
            if !syncedVotes.isEmpty { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let payloadCount = await spy.submittedPayloadsCount
        #expect(syncedVotes == ["m-vote-1"])
        #expect(payloadCount == 1)
    }

    @Test("computeStandings falls back to demo when empty and computes real results when played")
    func testComputeStandings() throws {
        let container = try makeInMemoryContainer()
        let store = LeagueStore(context: container.mainContext, remote: NoOpLeagueRemoteAdapter())

        let emptyStandings = store.computeStandings(from: [])
        #expect(emptyStandings.count == 4)

        let playedWin = Match(id: "m1", title: "J1", status: .cerrado, scoreTeamA: 4, scoreTeamB: 2)
        let playedDraw = Match(id: "m2", title: "J2", status: .jugado, scoreTeamA: 1, scoreTeamB: 1)
        let openMatch = Match(id: "m3", title: "J3", status: .convocado, scoreTeamA: 9, scoreTeamB: 0)

        let realStandings = store.computeStandings(from: [playedWin, playedDraw, openMatch])
        #expect(realStandings.count == 2)
        #expect(realStandings[0].id == "team_a")
        #expect(realStandings[0].played == 2)
        #expect(realStandings[0].points == 4)
        #expect(realStandings[0].goalDifference == 2)
        #expect(realStandings[0].form == ["V", "E"])
        #expect(realStandings[1].id == "team_b")
        #expect(realStandings[1].points == 1)
        #expect(realStandings[1].form == ["D", "E"])
    }

    @Test("wipeAllData deletes all SwiftData entities")
    func testWipeAllData() throws {
        let container = try makeInMemoryContainer()
        let store = LeagueStore(context: container.mainContext, remote: NoOpLeagueRemoteAdapter())

        store.seedDemoDataIfNeeded()
        #expect((try container.mainContext.fetchCount(FetchDescriptor<Player>())) > 0)

        try store.wipeAllData()
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Player>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Match>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<MatchVote>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<FantasyManager>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Achievement>()) == 0)
    }
}

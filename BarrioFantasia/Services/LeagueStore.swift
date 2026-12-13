import Foundation
import Observation
import SwiftData

public struct VoteSyncPayload: Codable, Sendable, Equatable {
    public let voterPlayerId: String
    public let targetPlayerId: String
    public let score: Double
    public let isMvp: Bool
    public let comment: String?
}

public protocol LeagueRemoteAdapter: Sendable {
    var isConfigured: Bool { get }
    func toggleMatchSignup(matchId: String) async throws -> Bool
    func submitVotes(matchId: String, payload: [VoteSyncPayload]) async throws -> Bool
}

public struct APILeagueRemoteAdapter: LeagueRemoteAdapter {
    private let api: APIService

    public init(api: APIService = .shared) {
        self.api = api
    }

    public var isConfigured: Bool {
        api.serverURL != nil
    }

    public func toggleMatchSignup(matchId: String) async throws -> Bool {
        try await api.toggleMatchSignup(matchId: matchId)
    }

    public func submitVotes(matchId: String, payload: [VoteSyncPayload]) async throws -> Bool {
        try await api.submitVote(voteId: matchId, payload: payload)
    }
}

public struct NoOpLeagueRemoteAdapter: LeagueRemoteAdapter {
    public let isConfigured: Bool = false

    public init() {}

    public func toggleMatchSignup(matchId: String) async throws -> Bool { true }
    public func submitVotes(matchId: String, payload: [VoteSyncPayload]) async throws -> Bool { true }
}

public enum LeagueStoreError: LocalizedError, Equatable {
    case duplicateVote

    public var errorDescription: String? {
        switch self {
        case .duplicateVote:
            return "Ya has enviado tu votación para este partido."
        }
    }
}

/// Deep module owning SwiftData league persistence, optional background remote sync,
/// dynamic standings computation, and full local data wipe behind one seam.
@Observable
@MainActor
public final class LeagueStore {
    private let context: ModelContext
    private let remote: any LeagueRemoteAdapter

    public init(
        context: ModelContext,
        remote: any LeagueRemoteAdapter = APILeagueRemoteAdapter()
    ) {
        self.context = context
        self.remote = remote
    }

    public func seedDemoDataIfNeeded() {
        DemoDataLoader.loadSampleDataIfNeeded(context: context)
    }

    public func toggleSignup(for match: Match, playerId: String) {
        var updatedIds = match.signedPlayerIds
        if updatedIds.contains(playerId) {
            updatedIds.removeAll(where: { $0 == playerId })
            HapticManager.shared.impact(.light)
        } else {
            updatedIds.append(playerId)
            HapticManager.shared.notification(.success)
        }
        match.signedPlayerIds = updatedIds

        do {
            try context.save()
        } catch {
            assertionFailure("Failed to save signup: \(error)")
        }

        if remote.isConfigured {
            let matchId = match.id
            let remote = self.remote
            Task {
                _ = try? await remote.toggleMatchSignup(matchId: matchId)
            }
        }
    }

    public func submitVotes(
        matchId: String,
        voterPlayerId: String,
        drafts: [PlayerVoteDraft]
    ) throws {
        let existingDescriptor = FetchDescriptor<MatchVote>(
            predicate: #Predicate { $0.matchId == matchId && $0.voterPlayerId == voterPlayerId }
        )
        let existingCount = try context.fetchCount(existingDescriptor)
        if existingCount > 0 {
            throw LeagueStoreError.duplicateVote
        }

        var payloads: [VoteSyncPayload] = []
        payloads.reserveCapacity(drafts.count)

        for draft in drafts {
            let comment = draft.notes.isEmpty ? nil : draft.notes
            let vote = MatchVote(
                matchId: matchId,
                voterPlayerId: voterPlayerId,
                targetPlayerId: draft.player.id,
                score: draft.score,
                isMvp: draft.isMvp,
                comment: comment,
                submittedAt: Date()
            )
            context.insert(vote)
            payloads.append(
                VoteSyncPayload(
                    voterPlayerId: voterPlayerId,
                    targetPlayerId: draft.player.id,
                    score: draft.score,
                    isMvp: draft.isMvp,
                    comment: comment
                )
            )
        }

        try context.save()
        VotingReminderService.shared.cancelVotingReminder(matchId: matchId)

        if remote.isConfigured {
            let remote = self.remote
            Task {
                _ = try? await remote.submitVotes(matchId: matchId, payload: payloads)
            }
        }
    }

    public func computeStandings(from matches: [Match]) -> [StandingsRow] {
        let completed = matches
            .filter { $0.status == .jugado || $0.status == .cerrado }
            .sorted { $0.date < $1.date }

        guard !completed.isEmpty else {
            return Self.demoStandings
        }

        var teamA = StandingsRow(id: "team_a", name: "Equipo A (Local)", form: [])
        var teamB = StandingsRow(id: "team_b", name: "Equipo B (Visitante)", form: [])

        for match in completed {
            let aGoals = match.scoreTeamA
            let bGoals = match.scoreTeamB

            teamA.played += 1
            teamB.played += 1
            teamA.goalsFor += aGoals
            teamA.goalsAgainst += bGoals
            teamB.goalsFor += bGoals
            teamB.goalsAgainst += aGoals

            if aGoals > bGoals {
                teamA.won += 1
                teamA.points += 3
                teamA.form.append("V")
                teamB.lost += 1
                teamB.form.append("D")
            } else if bGoals > aGoals {
                teamB.won += 1
                teamB.points += 3
                teamB.form.append("V")
                teamA.lost += 1
                teamA.form.append("D")
            } else {
                teamA.drawn += 1
                teamB.drawn += 1
                teamA.points += 1
                teamB.points += 1
                teamA.form.append("E")
                teamB.form.append("E")
            }
        }

        teamA.form = Array(teamA.form.suffix(5))
        teamB.form = Array(teamB.form.suffix(5))

        return [teamA, teamB].sorted {
            if $0.points != $1.points { return $0.points > $1.points }
            if $0.goalDifference != $1.goalDifference { return $0.goalDifference > $1.goalDifference }
            return $0.goalsFor > $1.goalsFor
        }
    }

    public func wipeAllData() throws {
        try context.delete(model: Player.self)
        try context.delete(model: Match.self)
        try context.delete(model: MatchVote.self)
        try context.delete(model: FantasyManager.self)
        try context.delete(model: Achievement.self)
        try context.save()
    }

    private static let demoStandings: [StandingsRow] = [
        StandingsRow(id: "t1", name: "Equipo Rojo (Pistoleros)", played: 14, won: 9, drawn: 2, lost: 3, goalsFor: 48, goalsAgainst: 32, points: 29, form: ["V", "V", "E", "V", "D"]),
        StandingsRow(id: "t2", name: "Equipo Blanco (Magos)", played: 14, won: 8, drawn: 3, lost: 3, goalsFor: 44, goalsAgainst: 30, points: 27, form: ["V", "D", "V", "E", "V"]),
        StandingsRow(id: "t3", name: "Equipo Azul (Muralla)", played: 14, won: 6, drawn: 2, lost: 6, goalsFor: 36, goalsAgainst: 38, points: 20, form: ["D", "V", "D", "V", "D"]),
        StandingsRow(id: "t4", name: "Equipo Verde (Tiki-Taka)", played: 14, won: 3, drawn: 1, lost: 10, goalsFor: 28, goalsAgainst: 56, points: 10, form: ["D", "D", "D", "E", "D"])
    ]
}

import Foundation
import SwiftUI
import SwiftData

public struct PlayerVoteDraft: Identifiable {
    public var id: String { player.id }
    public let player: Player
    public var score: Double
    public var isMvp: Bool
    public var notes: String
}

@Observable
@MainActor
public final class VotingViewModel {
    public let match: Match
    public let voterPlayerId: String
    public var drafts: [PlayerVoteDraft] = []
    public var isSubmitting: Bool = false
    public var submissionComplete: Bool = false
    public var errorMessage: String?

    public init(match: Match, allPlayers: [Player], voterPlayerId: String? = nil) {
        self.match = match
        self.voterPlayerId = voterPlayerId ?? (UserDefaults.standard.string(forKey: "active_player_id") ?? "p2")
        let participatingIds = Set(match.signedPlayerIds.isEmpty ? (match.teamAPlayerIds + match.teamBPlayerIds) : match.signedPlayerIds)
        let playersInMatch = allPlayers.filter { participatingIds.contains($0.id) }

        self.drafts = playersInMatch.map { player in
            PlayerVoteDraft(player: player, score: 7.0, isMvp: false, notes: "")
        }
    }

    public func setMvp(playerId: String) {
        for index in drafts.indices {
            drafts[index].isMvp = (drafts[index].player.id == playerId)
        }
        HapticManager.shared.impact(.heavy)
    }

    public func submitVotes(using store: LeagueStore) {
        isSubmitting = true
        errorMessage = nil
        HapticManager.shared.impact(.medium)

        do {
            try store.submitVotes(matchId: match.id, voterPlayerId: voterPlayerId, drafts: drafts)
            isSubmitting = false
            submissionComplete = true
            HapticManager.shared.notification(.success)
        } catch LeagueStoreError.duplicateVote {
            isSubmitting = false
            errorMessage = LeagueStoreError.duplicateVote.localizedDescription
            HapticManager.shared.notification(.warning)
        } catch {
            isSubmitting = false
            errorMessage = "No se pudieron guardar tus votos: \(error.localizedDescription)"
            HapticManager.shared.notification(.error)
        }
    }

    public func submitVotes(context: ModelContext) {
        submitVotes(using: LeagueStore(context: context, remote: NoOpLeagueRemoteAdapter()))
    }
}

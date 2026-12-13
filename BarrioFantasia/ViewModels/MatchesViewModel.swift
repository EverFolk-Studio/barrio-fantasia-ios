import Foundation
import SwiftUI
import SwiftData

public enum MatchFilter: String, CaseIterable, Identifiable {
    case todos = "todos"
    case convocatorias = "convocatorias"
    case votaciones = "votaciones"
    case finalizados = "finalizados"

    public var id: String { rawValue }

    public var localizedTitle: String {
        let isSpanish = (Locale.preferredLanguages.first ?? "en").hasPrefix("es")
        let locale = Locale(identifier: isSpanish ? "es" : "en")
        switch self {
        case .todos: return String(localized: "Todos", locale: locale)
        case .convocatorias: return String(localized: "Convocatorias", locale: locale)
        case .votaciones: return String(localized: "Votaciones", locale: locale)
        case .finalizados: return String(localized: "Finalizados", locale: locale)
        }
    }
}

@Observable
@MainActor
public final class MatchesViewModel {
    public var selectedFilter: MatchFilter = .todos
    public var isRefreshing: Bool = false
    public var showingCreateSheet: Bool = false

    public init() {}

    public func filteredMatches(from matches: [Match]) -> [Match] {
        let sorted = matches.sorted(by: { $0.date > $1.date })
        switch selectedFilter {
        case .todos:
            return sorted
        case .convocatorias:
            return sorted.filter { $0.status == .convocado }
        case .votaciones:
            return sorted.filter { $0.status == .jugado && $0.isVotingOpen }
        case .finalizados:
            return sorted.filter { $0.status == .cerrado }
        }
    }

    public func toggleSignup(for match: Match, playerId: String, using store: LeagueStore) {
        store.toggleSignup(for: match, playerId: playerId)
    }
}

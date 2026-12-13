import Foundation
import SwiftUI
import SwiftData

@Observable
@MainActor
public final class StandingsViewModel {
    public var standings: [StandingsRow] = []

    public init() {}

    public func refresh(from matches: [Match], using store: LeagueStore) {
        self.standings = store.computeStandings(from: matches)
    }
}

import SwiftUI
import SwiftData
import TipKit

@main
struct BarrioFantasiaApp: App {
    @Environment(\.scenePhase) private var scenePhase
    let container: ModelContainer
    @State private var session = Session()
    @State private var leagueStore: LeagueStore
    @State private var pendingInviteCode: String?

    private var effectiveLocale: Locale {
        let preferred = Locale.preferredLanguages.first ?? "en"
        if preferred.hasPrefix("es") {
            return Locale(identifier: "es")
        } else {
            return Locale(identifier: "en")
        }
    }

    init() {
        try? Tips.configure([
            .displayFrequency(.immediate),
            .datastoreLocation(.applicationDefault)
        ])

        do {
            let schema = Schema([
                Player.self,
                Match.self,
                MatchVote.self,
                FantasyManager.self,
                Achievement.self
            ])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            let initializedContainer = try ModelContainer(for: schema, configurations: [config])
            container = initializedContainer
            _leagueStore = State(initialValue: LeagueStore(context: initializedContainer.mainContext))
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                MainTabView()
                    .task {
                        leagueStore.seedDemoDataIfNeeded()
                    }

                if !session.hasCompletedOnboarding {
                    OnboardingFlowView(isPresented: Binding(
                        get: { !session.hasCompletedOnboarding },
                        set: { if !$0 { session.completeOnboarding() } }
                    ))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if session.isBiometricEnabled && !session.isUnlocked {
                    BiometricLockOverlay(biometricAuth: session.biometricAuth)
                }
            }
            .onOpenURL { url in
                guard url.scheme?.lowercased() == "barriofantasia",
                      let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                      let code = components.queryItems?.first(where: { $0.name == "code" })?.value?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .uppercased(),
                      code.range(of: #"^(BF-)?[A-Z0-9]{4,12}$"#, options: .regularExpression) != nil else {
                    return
                }
                pendingInviteCode = code
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
                    session.lockIfEnabled()
                }
            }
            .alert("Unirse a Pandilla", isPresented: Binding(
                get: { pendingInviteCode != nil },
                set: { if !$0 { pendingInviteCode = nil } }
            )) {
                Button("Unirme") {
                    if let code = pendingInviteCode {
                        _ = session.joinLeague(code: code)
                    }
                    pendingInviteCode = nil
                }
                Button("Cancelar", role: .cancel) {
                    pendingInviteCode = nil
                }
            } message: {
                Text("¿Quieres unirte a la pandilla con código \(pendingInviteCode ?? "")?")
            }
            .environment(\.locale, effectiveLocale)
            .environment(session)
            .environment(leagueStore)
        }
        .modelContainer(container)
    }
}

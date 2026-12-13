import SwiftUI
import SwiftData

public struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Session.self) private var session
    @Environment(LeagueStore.self) private var leagueStore
    @Query private var players: [Player]
    @Query private var matches: [Match]
    @Query private var managers: [FantasyManager]

    @State private var viewModel = SettingsViewModel()

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                // Section 1: User Profile & Auth
                Section("Cuenta de Jugador") {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(Color(red: 0.89, green: 0.11, blue: 0.15))

                        VStack(alignment: .leading, spacing: 2) {
                            if session.googleAuth.isAuthenticated {
                                Text(session.googleAuth.userDisplayName)
                                    .font(.headline)
                                    .fontWeight(.bold)
                                if let email = session.googleAuth.userEmail {
                                    Text(email)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text("Conectado con Google")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.green)
                            } else if session.appleAuth.isAuthenticated {
                                Text(session.appleAuth.userDisplayName)
                                    .font(.headline)
                                    .fontWeight(.bold)
                                if let email = session.appleAuth.userEmail {
                                    Text(email)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text("Conectado con Apple")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.green)
                            } else {
                                Text("Perfil Local de Pandilla")
                                    .font(.headline)
                                    .fontWeight(.bold)
                                Text("Sin cuenta vinculada")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    if !players.isEmpty {
                        Picker("Tu Perfil de Jugador", selection: Binding(
                            get: { session.activePlayerId },
                            set: { session.activePlayerId = $0 }
                        )) {
                            ForEach(players.sorted(by: { $0.name < $1.name })) { player in
                                Text("\(player.displayName) (#\(player.number))").tag(player.id)
                            }
                        }
                    }

                    if session.googleAuth.isAuthenticated {
                        Button(role: .destructive) {
                            session.googleAuth.signOut()
                        } label: {
                            Text("Cerrar Sesión de Google")
                        }
                    } else if session.appleAuth.isAuthenticated {
                        Button(role: .destructive) {
                            session.appleAuth.signOut()
                        } label: {
                            Text("Cerrar Sesión de Apple")
                        }
                    } else {
                        Button {
                            Task {
                                _ = await session.googleAuth.signInWithGoogle()
                            }
                        } label: {
                            HStack {
                                Image(systemName: "envelope.badge.shield.half.filled")
                                Text("Vincular Cuenta de Google")
                            }
                        }
                    }

                    Button(role: .destructive) {
                        viewModel.showingDeleteAccountConfirmation = true
                    } label: {
                        Label("Eliminar Cuenta y Datos Locales", systemImage: "trash")
                    }
                }

                // Section 2: League Sharing & Onboarding
                Section("Gestión de la Pandilla") {
                    Button {
                        viewModel.showingInviteSheet = true
                        HapticManager.shared.impact(.light)
                    } label: {
                        HStack {
                            Image(systemName: "qrcode")
                                .foregroundStyle(Color(red: 0.89, green: 0.11, blue: 0.15))
                            Text("Invitar Compañeros (Código y QR)")
                                .fontWeight(.semibold)
                        }
                    }

                    HStack {
                        Text("Código de Pandilla")
                        Spacer()
                        Text(session.currentLeagueCode)
                            .font(.system(.subheadline, design: .monospaced))
                            .fontWeight(.bold)
                            .foregroundStyle(Color(red: 0.89, green: 0.11, blue: 0.15))
                    }
                }

                // Section 3: Security & Biometrics
                Section("Seguridad & Acceso") {
                    Toggle("Bloquear con \(session.biometricTypeString)", isOn: Binding(
                        get: { session.isBiometricEnabled },
                        set: { session.isBiometricEnabled = $0 }
                    ))
                }

                // Section 4: Backup
                Section("Copia de Seguridad de la Liga") {
                    if let doc = viewModel.backupDocument {
                        ShareLink(item: doc, preview: SharePreview("Copia de Seguridad Barrio Fantasía", image: Image(systemName: "arrow.down.doc.fill"))) {
                            Label("Exportar Bóveda de Liga (JSON)", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Label("Preparando copia de seguridad...", systemImage: "arrow.down.doc")
                            .foregroundStyle(.secondary)
                    }

                    Text("Exporta todos los jugadores, actas de partidos y clasificación Fantasy en un archivo JSON sin cifrar. Compártelo solo en canales de confianza.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                // Section 5: Notifications
                Section("Notificaciones de Votación") {
                    Button {
                        viewModel.enableVotingNotifications()
                    } label: {
                        Label("Activar Avisos de 24h Restantes", systemImage: "bell.badge.fill")
                    }
                    Text("Recibe un aviso preventivo 2 horas antes de que venza el plazo de votación para evitar penalizaciones en la Fantasy.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                // Section 6: Advanced Server Settings (Collapsible, for developers only)
                Section {
                    DisclosureGroup("Ajustes Avanzados de Servidor", isExpanded: $viewModel.showAdvancedServerSettings) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Solo necesario si utilizas un servidor propio self-hosted.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            TextField("URL del Servidor", text: $viewModel.serverUrlString)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)

                            Button {
                                viewModel.checkServer(using: session)
                            } label: {
                                HStack {
                                    if viewModel.isCheckingHealth {
                                        ProgressView().padding(.trailing, 6)
                                    }
                                    Text("Comprobar Conexión")
                                }
                            }
                            .disabled(viewModel.isCheckingHealth)

                            if let msg = viewModel.healthStatusMessage, let healthy = viewModel.isHealthy {
                                HStack {
                                    Image(systemName: healthy ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(healthy ? .green : .orange)
                                    Text(msg).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                // Section 7: About
                Section("Acerca de") {
                    HStack {
                        Text("Desarrollador")
                        Spacer()
                        Text("EverFolk Studio")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Versión")
                        Spacer()
                        Text(viewModel.appVersionDisplay)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Modo de Operación")
                        Spacer()
                        Text("Autónomo Offline-First")
                            .foregroundStyle(.secondary)
                    }
                    Link(destination: URL(string: "mailto:contact@everfolkstudio.es")!) {
                        Label("Contacto y DMCA", systemImage: "envelope.fill")
                    }
                    Link(destination: URL(string: "https://github.com/EverFolk-Studio/barrio-fantasia-ios/blob/main/PRIVACY_POLICY.md")!) {
                        Label("Política de Privacidad", systemImage: "hand.raised.fill")
                    }
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        if viewModel.saveServerURL(using: session) {
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                viewModel.loadInitialState(from: session)
            }
            .sheet(isPresented: $viewModel.showingInviteSheet) {
                LeagueInviteSheet()
            }
            .confirmationDialog(
                "¿Eliminar cuenta y datos locales?",
                isPresented: $viewModel.showingDeleteAccountConfirmation,
                titleVisibility: .visible
            ) {
                Button("Eliminar todo", role: .destructive) {
                    viewModel.resetAll(session: session, leagueStore: leagueStore)
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se cerrará tu sesión y se eliminarán las credenciales y preferencias locales de tu dispositivo.")
            }
            .task(id: players.count + matches.count + managers.count) {
                viewModel.refreshBackup(players: players, matches: matches, managers: managers)
            }
        }
    }
}

import Foundation
import AuthenticationServices
import CryptoKit
import SwiftUI

@Observable
@MainActor
public final class GoogleAuthService: NSObject, ASWebAuthenticationPresentationContextProviding {
    public static let shared = GoogleAuthService()

    public var isAuthenticated: Bool = false
    public var userDisplayName: String = "Jugador Google"
    public var userEmail: String?
    public var isLoading: Bool = false
    public var errorMessage: String?

    private override init() {
        super.init()
        // Migrate credentials from UserDefaults if present
        KeychainService.shared.migrateFromUserDefaultsIfNeeded(key: "google_user_email")
        KeychainService.shared.migrateFromUserDefaultsIfNeeded(key: "google_user_name")

        let savedEmail = KeychainService.shared.get(key: "google_user_email")
        if let email = savedEmail, !email.isEmpty {
            self.userEmail = email
            self.isAuthenticated = true
            self.userDisplayName = KeychainService.shared.get(key: "google_user_name") ?? email.components(separatedBy: "@").first ?? "Jugador Google"
        }
    }

    public func signInWithGoogle() async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        guard let clientId = Bundle.main.infoDictionary?["GOOGLE_CLIENT_ID"] as? String,
              !clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Inicio de sesión con Google no configurado en esta compilación."
            return false
        }

        let state = Self.randomURLSafeString(byteCount: 24)
        let codeVerifier = Self.randomURLSafeString(byteCount: 32)
        let codeChallenge = Self.codeChallenge(for: codeVerifier)

        let redirectScheme = "barriofantasia"
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "email profile"),
            URLQueryItem(name: "redirect_uri", value: "\(redirectScheme)://oauth2callback"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]

        guard let authURL = components?.url else {
            errorMessage = "URL de autenticación no válida."
            return false
        }

        let callbackURL: URL? = await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: redirectScheme
            ) { callbackURL, error in
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: callbackURL)
            }

            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            session.start()
        }

        guard let callback = callbackURL,
              let code = Self.extractValidatedAuthCode(from: callback, expectedState: state) else {
            errorMessage = "No se pudo validar el inicio de sesión con Google."
            return false
        }

        guard let token = await exchangeCodeForToken(
            code: code,
            codeVerifier: codeVerifier,
            clientId: clientId,
            redirectURI: "\(redirectScheme)://oauth2callback"
        ) else {
            return false
        }

        return await fetchUserProfileAndComplete(accessToken: token)
    }

    static func randomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func extractValidatedAuthCode(from url: URL, expectedState: String) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let returnedState = components.queryItems?.first(where: { $0.name == "state" })?.value,
              returnedState == expectedState,
              let code = components.queryItems?.first(where: { $0.name == "code" })?.value,
              !code.isEmpty else {
            return nil
        }
        return code
    }

    private func exchangeCodeForToken(
        code: String,
        codeVerifier: String,
        clientId: String,
        redirectURI: String
    ) async -> String? {
        guard let url = URL(string: "https://oauth2.googleapis.com/token") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var bodyComponents = URLComponents()
        bodyComponents.queryItems = [
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code_verifier", value: codeVerifier)
        ]
        request.httpBody = bodyComponents.percentEncodedQuery?.data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                errorMessage = "No se pudo intercambiar el código OAuth con Google."
                return nil
            }
            struct TokenResponse: Decodable {
                let access_token: String
            }
            return try JSONDecoder().decode(TokenResponse.self, from: data).access_token
        } catch {
            errorMessage = "Error de red al completar OAuth con Google."
            return nil
        }
    }

    private func fetchUserProfileAndComplete(accessToken: String) async -> Bool {
        guard let url = URL(string: "https://www.googleapis.com/oauth2/v3/userinfo") else { return false }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                errorMessage = "No se pudo verificar el perfil de Google."
                return false
            }
            struct GoogleUserInfo: Decodable {
                let email: String?
                let name: String?
            }
            let info = try JSONDecoder().decode(GoogleUserInfo.self, from: data)
            guard let email = info.email, !email.isEmpty else {
                errorMessage = "Google no devolvió un correo electrónico válido."
                return false
            }
            let displayName = (info.name?.isEmpty == false ? info.name : nil) ?? email.components(separatedBy: "@").first ?? "Jugador"
            completeGoogleSignIn(email: email, name: displayName)
            return true
        } catch {
            errorMessage = "Error de red al verificar la cuenta de Google."
            return false
        }
    }

    public func completeGoogleSignIn(email: String, name: String) {
        self.userEmail = email
        self.userDisplayName = name
        self.isAuthenticated = true
        KeychainService.shared.save(key: "google_user_email", value: email)
        KeychainService.shared.save(key: "google_user_name", value: name)
        UserDefaults.standard.set(true, forKey: "has_completed_onboarding")
        HapticManager.shared.notification(.success)
    }

    public func signOut() {
        KeychainService.shared.delete(key: "google_user_email")
        KeychainService.shared.delete(key: "google_user_name")
        self.userEmail = nil
        self.userDisplayName = "Jugador Google"
        self.isAuthenticated = false
        HapticManager.shared.impact(.medium)
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else {
            return ASPresentationAnchor()
        }
        return window
    }
}

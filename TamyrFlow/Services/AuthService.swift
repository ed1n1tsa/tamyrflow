import Combine
import Foundation
import Supabase

@MainActor
final class AuthService: ObservableObject {
    let client: SupabaseClient

    @Published private(set) var isBusy = false
    @Published private(set) var isBootstrapping = true
    @Published private(set) var session: Session?
    @Published private(set) var profile: UserProfile?
    @Published var lastError: String?

    private var authListener: Task<Void, Never>?

    #if TAMYRFLOW_BETA
    @Published private(set) var profileState: ProfileLoadState = .loading
    /// True from the moment a recovery code is checked until the new password is saved or the reset is cancelled.
    @Published private(set) var isRecoveringPassword = UserDefaults.standard.bool(forKey: AuthService.recoveryKey)
    private static let recoveryKey = "tamyrflow.auth.recovering"

    var rootScreen: RootScreen {
        RootScreenPolicy.screen(
            isBootstrapping: isBootstrapping,
            hasSession: session != nil,
            isRecovering: isRecoveringPassword,
            profile: profileState,
            profileCompleted: profile?.profileCompleted ?? false
        )
    }

    private func setRecovering(_ value: Bool) {
        isRecoveringPassword = value
        UserDefaults.standard.set(value, forKey: Self.recoveryKey)
    }

    func finishPasswordRecovery() async {
        profileState = .loading
        await refreshProfile()
        setRecovering(false)
    }

    func cancelPasswordRecovery() async {
        if session != nil || client.auth.currentSession != nil {
            try? await client.auth.signOut()
        }
        session = nil
        profile = nil
        profileState = .loading
        lastError = nil
        setRecovering(false)
    }

    func retryProfile() async {
        profileState = .loading
        await refreshProfile()
    }
    #endif

    var isAuthenticated: Bool { session != nil }

    var needsProfileSetup: Bool {
        guard session != nil else { return false }
        guard let profile else { return true }
        return !profile.profileCompleted
    }

    init() {
        client = SupabaseClient(
            supabaseURL: SupabaseConfig.url,
            supabaseKey: SupabaseConfig.anonKey
        )
        authListener = Task { [weak self] in
            await self?.observeAuth()
        }
        Task { await bootstrap() }
    }

    deinit {
        authListener?.cancel()
    }

    private func bootstrap() async {
        isBootstrapping = true
        defer { isBootstrapping = false }
        do {
            session = try await client.auth.session
            await refreshProfile()
        } catch {
            #if TAMYRFLOW_BETA
            // Without internet an expired token cannot be refreshed. The stored session is still the
            // signed-in user; the SDK deletes it when the server rejects it.
            session = client.auth.currentSession
            if session != nil {
                await refreshProfile()
                return
            }
            #endif
            session = nil
            profile = nil
            #if TAMYRFLOW_BETA
            setRecovering(false)
            #endif
        }
    }

    private func observeAuth() async {
        for await change in client.auth.authStateChanges {
            guard !Task.isCancelled else { return }
            switch change.event {
            case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                #if TAMYRFLOW_BETA
                self.session = change.session ?? client.auth.currentSession
                #else
                self.session = change.session
                #endif
                #if TAMYRFLOW_BETA
                if isRecoveringPassword { continue }
                #endif
                if self.session != nil {
                    await refreshProfile()
                } else {
                    self.profile = nil
                }
            case .signedOut:
                self.session = nil
                self.profile = nil
                #if TAMYRFLOW_BETA
                profileState = .loading
                #endif
            default:
                break
            }
        }
    }

    // MARK: - Auth

    @discardableResult
    func signUp(email: String, password: String, locale: String) async throws -> Bool {
        isBusy = true
        lastError = nil
        defer { isBusy = false }

        let response = try await client.auth.signUp(
            email: email,
            password: password,
            data: [
                "locale": .string(locale),
                "display_name": .string(email.split(separator: "@").first.map(String.init) ?? email)
            ]
        )

        if let session = response.session {
            self.session = session
            try? await client.from("profiles")
                .update(["locale": locale])
                .eq("id", value: session.user.id.uuidString)
                .execute()
            await refreshProfile()
            return true
        }
        return false
    }

    func signIn(email: String, password: String) async throws {
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        let session = try await client.auth.signIn(email: email, password: password)
        self.session = session
        await refreshProfile()
    }

    func sendPasswordRecovery(email: String) async throws {
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        try await client.auth.resetPasswordForEmail(email)
    }

    func verifyRecoveryOTP(email: String, token: String) async throws {
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        #if TAMYRFLOW_BETA
        // Set before the request: the auth listener may report the new session first.
        setRecovering(true)
        do {
            let response = try await client.auth.verifyOTP(email: email, token: token, type: .recovery)
            guard let session = response.session else { throw AuthServiceError.notAuthenticated }
            self.session = session
        } catch {
            if client.auth.currentSession == nil { setRecovering(false) }
            throw error
        }
        #else
        let response = try await client.auth.verifyOTP(
            email: email,
            token: token,
            type: .recovery
        )
        if let session = response.session {
            self.session = session
        }
        #endif
    }

    func updatePassword(_ password: String) async throws {
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        _ = try await client.auth.update(user: UserAttributes(password: password))
    }

    func signOut() async {
        try? await client.auth.signOut()
        session = nil
        profile = nil
        #if TAMYRFLOW_BETA
        profileState = .loading
        lastError = nil
        setRecovering(false)
        #endif
    }

    /// Deletes own data + auth user via security-definer RPC.
    func deleteAccount() async throws {
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        try await client.rpc("delete_own_account").execute()
        session = nil
        profile = nil
        #if TAMYRFLOW_BETA
        profileState = .loading
        #endif
        try? await client.auth.signOut()
    }

    // MARK: - Profile

    #if TAMYRFLOW_BETA
    private static let profileKey = "tamyrflow.profile.saved"

    private func saveProfileOnPhone(_ profile: UserProfile) {
        UserDefaults.standard.set(try? JSONEncoder().encode(profile), forKey: Self.profileKey)
    }

    private func profileOnPhone(_ userID: UUID) -> UserProfile? {
        guard let data = UserDefaults.standard.data(forKey: Self.profileKey),
              let saved = try? JSONDecoder().decode(UserProfile.self, from: data), saved.id == userID else { return nil }
        return saved
    }
    #endif

    func refreshProfile() async {
        guard let uid = session?.user.id else {
            profile = nil
            return
        }
        do {
            let response: PostgrestResponse<UserProfile> = try await client.from("profiles")
                .select()
                .eq("id", value: uid.uuidString)
                .single()
                .execute()
            #if TAMYRFLOW_BETA
            guard session?.user.id == uid else { return }
            #endif
            profile = response.value
            #if TAMYRFLOW_BETA
            saveProfileOnPhone(response.value)
            profileState = .loaded
            #endif
        } catch {
            #if TAMYRFLOW_BETA
            guard session?.user.id == uid else { return }
            // Without the saved profile an offline start would open the profile setup.
            if let saved = profile?.id == uid ? profile : profileOnPhone(uid) {
                profile = saved
                profileState = .loaded
                return
            }
            print("[Auth] profile load failed: \(error)")
            profile = nil
            // PGRST116: the query found no row.
            if (error as? PostgrestError)?.code == "PGRST116" {
                profileState = .missing
            } else {
                profileState = .failed
            }
            return
            #else
            // Columns may not be migrated yet — keep nil so setup can still prompt.
            profile = nil
            lastError = error.localizedDescription
            #endif
        }
    }

    func completeProfileSetup(_ draft: ProfileSetupDraft, locale: String) async throws {
        guard let uid = session?.user.id else {
            throw AuthServiceError.notAuthenticated
        }
        isBusy = true
        lastError = nil
        defer { isBusy = false }

        struct Payload: Encodable {
            let display_name: String
            let gender: String
            let age: Int
            let height_cm: Int
            let weight_kg: Double
            let locale: String
            let profile_completed: Bool
            let profile_completed_at: String
        }

        let gender = draft.gender ?? .unspecified
        let payload = Payload(
            display_name: draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            gender: gender.rawValue,
            age: draft.age,
            height_cm: draft.heightCm,
            weight_kg: Double(draft.weightKg),
            locale: locale,
            profile_completed: true,
            profile_completed_at: ISO8601DateFormatter().string(from: Date())
        )

        try await client.from("profiles")
            .update(payload)
            .eq("id", value: uid.uuidString)
            .execute()

        await refreshProfile()
    }

    /// Uploads JPEG/PNG bytes to `avatars/{uid}/avatar.jpg` and returns the public URL.
    func uploadAvatarJPEG(_ data: Data) async throws -> String {
        guard let uid = session?.user.id else {
            throw AuthServiceError.notAuthenticated
        }
        isBusy = true
        lastError = nil
        defer { isBusy = false }

        let path = "\(uid.uuidString.lowercased())/avatar.jpg"
        // Prefer upsert via update after first upload fails, but `upsert: true` covers replace.
        try await client.storage
            .from("avatars")
            .upload(
                path: path,
                file: data,
                options: FileOptions(
                    cacheControl: "3600",
                    contentType: "image/jpeg",
                    upsert: true
                )
            )

        let publicURL = try client.storage
            .from("avatars")
            .getPublicURL(path: path)
        // Cache-bust so UI refreshes after replace.
        return publicURL.absoluteString + "?t=\(Int(Date().timeIntervalSince1970))"
    }

    func updateProfile(
        displayName: String,
        gender: ProfileGender,
        age: Int,
        heightCm: Int,
        weightKg: Int,
        avatarURL: String?,
        locale: String
    ) async throws {
        guard let uid = session?.user.id else {
            throw AuthServiceError.notAuthenticated
        }
        isBusy = true
        lastError = nil
        defer { isBusy = false }

        struct Payload: Encodable {
            let display_name: String
            let gender: String
            let age: Int
            let height_cm: Int
            let weight_kg: Double
            let locale: String
            let avatar_url: String?
        }

        let payload = Payload(
            display_name: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            gender: gender.rawValue,
            age: age,
            height_cm: heightCm,
            weight_kg: Double(weightKg),
            locale: locale,
            avatar_url: avatarURL
        )

        try await client.from("profiles")
            .update(payload)
            .eq("id", value: uid.uuidString)
            .execute()

        await refreshProfile()
    }
}

enum AuthServiceError: LocalizedError {
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "Not authenticated"
        }
    }
}

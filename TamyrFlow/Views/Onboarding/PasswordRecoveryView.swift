#if TAMYRFLOW_BETA
import Auth
import SwiftUI

/// Email, code, new password, done. The app stays closed until the new password is saved.
struct PasswordRecoveryView: View {
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var language: LanguageStore

    let initialEmail: String
    let onFinish: () -> Void
    let onCancel: () -> Void

    @State private var flow = PasswordRecoveryFlow()
    @State private var email = ""
    @State private var code = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var error: String?
    @State private var resendAt: Date?
    @State private var didStart = false
    @State private var confirmCancel = false
    @State private var isFinishing = false
    @FocusState private var focus: Field?

    private enum Field { case email, code, password, confirmation }
    private static let codeLength = 8

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    private var isEmailValid: Bool { trimmedEmail.contains("@") && trimmedEmail.contains(".") }
    private var canSave: Bool { password.count >= 6 && password == confirmation }

    var body: some View {
        let _ = language.revision
        ZStack {
            GeometryReader { geo in
                ZStack {
                    Image("LoginBackground")
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                    AppTheme.onboardingTopScrim.opacity(AppTheme.onboardingTopScrimOpacity)
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    if flow.step != .done {
                        AppBackButton { goBack() }
                            .disabled(auth.isBusy)
                    }
                    Spacer()
                }
                .frame(height: 44)
                .padding(.horizontal, 20)
                .padding(.top, 8)

                FormScroll {
                    VStack(spacing: 18) {
                        content
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                }
            }
        }
        .keyboardDoneButton()
        .confirmationDialog(L10n.Nav.cancelRecoveryTitle, isPresented: $confirmCancel, titleVisibility: .visible) {
            Button(L10n.Nav.cancelRecovery, role: .destructive) { cancel() }
            Button(L10n.Nav.keepEditing, role: .cancel) {}
        }
        .onAppear {
            guard !didStart else { return }
            didStart = true
            email = initialEmail
            if auth.isRecoveringPassword {
                flow = .resumed()
                focus = .password
            } else {
                flow = PasswordRecoveryFlow(email: initialEmail)
                focus = .email
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch flow.step {
        case .email:
            title(L10n.Auth.forgotTitle)
            hint(L10n.Nav.recoveryEmailHint)
            field {
                TextField("", text: $email, prompt: prompt(L10n.Auth.email))
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .email)
                    .submitLabel(.send)
                    .onSubmit { if isEmailValid { send() } }
            }
            errorText
            primary(L10n.Nav.sendCode, enabled: isEmailValid) { send() }
        case .code:
            title(L10n.Auth.forgotTitle)
            hint(String(format: L10n.Auth.forgotHintFormat, flow.email))
            field {
                TextField("", text: $code, prompt: prompt(L10n.Nav.codePlaceholder))
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .multilineTextAlignment(.center)
                    .focused($focus, equals: .code)
                    .onChange(of: code) { _, value in
                        let digits = String(value.filter(\.isNumber).prefix(Self.codeLength))
                        if digits != value { code = digits }
                    }
            }
            errorText
            primary(L10n.Auth.forgotSubmit, enabled: code.count == Self.codeLength) { verify() }
            resendButton
        case .newPassword:
            title(L10n.Auth.newPasswordTitle)
            field {
                SecureField("", text: $password, prompt: prompt(L10n.Auth.newPassword))
                    .textContentType(.newPassword)
                    .focused($focus, equals: .password)
                    .submitLabel(.next)
                    .onSubmit { focus = .confirmation }
            }
            field {
                SecureField("", text: $confirmation, prompt: prompt(L10n.Auth.confirmPassword))
                    .textContentType(.newPassword)
                    .focused($focus, equals: .confirmation)
                    .submitLabel(.done)
                    .onSubmit { if canSave { save() } }
            }
            if !confirmation.isEmpty, password != confirmation {
                hint(L10n.Auth.passwordMismatch)
            } else {
                hint(L10n.Nav.passwordHint)
            }
            errorText
            primary(L10n.Auth.savePassword, enabled: canSave) { save() }
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(ProfileTheme.connected)
                .accessibilityHidden(true)
            title(L10n.Nav.passwordSaved)
            primary(L10n.Nav.continueAction, enabled: !isFinishing) {
                isFinishing = true
                Task {
                    onFinish()
                    await auth.finishPasswordRecovery()
                }
            }
        }
    }

    private var resendButton: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(Int((resendAt?.timeIntervalSince(context.date) ?? 0).rounded(.up)), 0)
            Button {
                send()
            } label: {
                Text(left > 0 ? "\(L10n.Auth.forgotResend) (\(String(format: L10n.Nav.secondsFormat, left)))" : L10n.Auth.forgotResend)
                    .font(AppFont.interBold(14))
                    .foregroundStyle(left > 0 ? Color.white.opacity(0.6) : AppTheme.authLink)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(left > 0 || auth.isBusy)
        }
    }

    @ViewBuilder
    private var errorText: some View {
        if let error {
            Text(error)
                .font(AppFont.interBold(13))
                .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.55))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(24))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(13))
            .foregroundStyle(.white.opacity(0.85))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func prompt(_ text: String) -> Text {
        Text(text).font(AppFont.interBold(15)).foregroundStyle(AppTheme.authFieldPlaceholder)
    }

    private func field<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(AppFont.interBold(16))
            .foregroundStyle(.black)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule(style: .continuous).fill(Color.white))
    }

    private func primary(_ text: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if auth.isBusy { ProgressView().tint(.white) }
                Text(text).font(AppFont.interBold(16)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule().fill(enabled ? AppTheme.authPrimaryButton : AppTheme.authPrimaryButton.opacity(0.45)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled || auth.isBusy)
    }

    // MARK: - Actions

    private func goBack() {
        guard !auth.isBusy else { return }
        focus = nil
        error = nil
        if flow.cancelSignsOut {
            confirmCancel = true
            return
        }
        var next = flow
        if next.back() {
            onCancel()
        } else {
            code = ""
            AppMotion.run { flow = next }
        }
    }

    private func cancel() {
        Task {
            await auth.cancelPasswordRecovery()
            onCancel()
        }
    }

    private func send() {
        guard !auth.isBusy else { return }
        let target = flow.step == .code ? flow.email : trimmedEmail
        error = nil
        Task {
            do {
                try await auth.sendPasswordRecovery(email: target)
                code = ""
                resendAt = Date().addingTimeInterval(60)
                AppMotion.run { flow.codeSent(to: target) }
                focus = .code
            } catch {
                self.error = message(for: error)
            }
        }
    }

    private func verify() {
        error = nil
        Task {
            do {
                try await auth.verifyRecoveryOTP(email: flow.email, token: code)
                AppMotion.run { flow.codeVerified() }
                focus = .password
            } catch {
                self.error = message(for: error)
            }
        }
    }

    private func save() {
        error = nil
        focus = nil
        Task {
            do {
                try await auth.updatePassword(password)
                password = ""
                confirmation = ""
                AppMotion.run { flow.passwordSaved() }
            } catch {
                self.error = message(for: error)
            }
        }
    }

    private func message(for error: Error) -> String {
        print("[Recovery] \(error)")
        if let authError = error as? AuthError {
            switch authError.errorCode {
            case .otpExpired: return L10n.Nav.codeExpired
            case .overEmailSendRateLimit, .overRequestRateLimit: return L10n.Nav.tooManyRequests
            default: break
            }
        }
        if (error as NSError).domain == NSURLErrorDomain { return L10n.Nav.networkError }
        return error.localizedDescription
    }
}
#endif

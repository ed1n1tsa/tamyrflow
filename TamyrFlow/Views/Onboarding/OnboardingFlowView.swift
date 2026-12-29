import SwiftUI

enum OnboardingStep: Equatable {
    case importantInfo
    case welcome
    case login
    case register
    case forgotPassword
}

/// Important Info → Welcome → Login / Register / Forgot password (Supabase Auth).
struct OnboardingFlowView: View {
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var language: LanguageStore

    var onFinished: () -> Void

    @State private var step: OnboardingStep = OnboardingStorage.hasCompleted ? .login : .importantInfo
    @State private var isAccepted = false
    @State private var forgotEmail = ""

    #if TAMYRFLOW_BETA
    @State private var loginEmail = ""
    @State private var cameFromWelcome = !OnboardingStorage.hasCompleted

    var body: some View {
        let _ = language.revision
        ZStack {
            if auth.isRecoveringPassword || step == .forgotPassword {
                PasswordRecoveryView(
                    initialEmail: forgotEmail,
                    onFinish: {
                        finish()
                        step = .login
                    },
                    onCancel: {
                        auth.lastError = nil
                        AppMotion.run { step = .login }
                    }
                )
                .transition(.opacity)
            } else {
                switch step {
                case .importantInfo:
                    ImportantInfoView(
                        isAccepted: $isAccepted,
                        onNext: {
                            guard isAccepted else { return }
                            AppMotion.run { step = .welcome }
                        }
                    )
                    .transition(.opacity)
                case .welcome:
                    WelcomeStartView {
                        AppMotion.run { step = .login }
                    }
                    .overlay(alignment: .bottom) {
                        Button(L10n.Nav.back) { AppMotion.run { step = .importantInfo } }
                            .font(AppFont.interBold(14))
                            .foregroundStyle(.white)
                            .frame(minWidth: 88, minHeight: 44)
                            .padding(.bottom, 12)
                    }
                    .transition(.opacity)
                case .register:
                    RegisterView(
                        onRegistered: finish,
                        onHaveAccount: {
                            auth.lastError = nil
                            AppMotion.run { step = .login }
                        }
                    )
                    .transition(.opacity)
                case .login, .forgotPassword:
                    LoginView(
                        onLoggedIn: finish,
                        onNoAccount: {
                            auth.lastError = nil
                            AppMotion.run { step = .register }
                        },
                        onForgotPassword: { email in
                            auth.lastError = nil
                            forgotEmail = email
                            loginEmail = email
                            AppMotion.run { step = .forgotPassword }
                        },
                        initialEmail: loginEmail,
                        onBack: cameFromWelcome ? { AppMotion.run { step = .welcome } } : nil
                    )
                    .transition(.opacity)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
    #else
    var body: some View {
        let _ = language.revision
        ZStack {
            switch step {
            case .importantInfo:
                ImportantInfoView(
                    isAccepted: $isAccepted,
                    onNext: {
                        guard isAccepted else { return }
                        withAnimation(.easeInOut(duration: 0.28)) {
                            step = .welcome
                        }
                    }
                )
                .transition(.opacity)

            case .welcome:
                WelcomeStartView {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        step = .login
                    }
                }
                .transition(.opacity)

            case .login:
                LoginView(
                    onLoggedIn: finish,
                    onNoAccount: {
                        auth.lastError = nil
                        withAnimation(.easeInOut(duration: 0.28)) {
                            step = .register
                        }
                    },
                    onForgotPassword: { email in
                        auth.lastError = nil
                        forgotEmail = email
                        withAnimation(.easeInOut(duration: 0.28)) {
                            step = .forgotPassword
                        }
                    }
                )
                .transition(.opacity)

            case .register:
                RegisterView(
                    onRegistered: finish,
                    onHaveAccount: {
                        auth.lastError = nil
                        withAnimation(.easeInOut(duration: 0.28)) {
                            step = .login
                        }
                    }
                )
                .transition(.opacity)

            case .forgotPassword:
                ForgotPasswordView(
                    initialEmail: forgotEmail,
                    onDone: finish,
                    onBackToLogin: {
                        auth.lastError = nil
                        withAnimation(.easeInOut(duration: 0.28)) {
                            step = .login
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: step)
        .environmentObject(language)
    }
    #endif

    private func finish() {
        OnboardingStorage.markCompleted()
        onFinished()
    }
}

enum OnboardingStorage {
    static let completedKey = "tamyrflow.onboarding.completed"

    static var hasCompleted: Bool {
        UserDefaults.standard.bool(forKey: completedKey)
    }

    static func markCompleted() {
        UserDefaults.standard.set(true, forKey: completedKey)
    }

#if DEBUG
    static func reset() {
        UserDefaults.standard.removeObject(forKey: completedKey)
    }
#endif
}

//
//  ContentView.swift
//  TamyrFlow
//
//  Created by Macbook on 21.03.2026.
//

import Auth
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var vm: BluetoothViewModel
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.scenePhase) private var scenePhase

    /// Animated splash overlays the auth gate once per cold start of this view tree.
    @State private var showSplash = true

    var body: some View {
        let _ = language.revision
        ZStack {
            appRoot

            if showSplash {
                AnimatedSplashView {
                    withAnimation(.easeOut(duration: 0.35)) {
                        showSplash = false
                    }
                }
                .transition(.opacity)
                .zIndex(100)
            }
        }
        .environment(\.locale, Locale(identifier: language.code.bundleCode))
        .animation(.easeInOut(duration: 0.3), value: showSplash)
        .animation(.easeInOut(duration: 0.2), value: language.revision)
    }

    #if TAMYRFLOW_BETA
    @ViewBuilder
    private var appRoot: some View {
        let screen = auth.rootScreen
        ZStack {
            switch screen {
            case .loading:
                Color("SplashNavy").ignoresSafeArea()
            case .signedOut, .passwordRecovery:
                OnboardingFlowView {
                    OnboardingStorage.markCompleted()
                }
                .transition(.opacity)
            case .profileError:
                ProfileLoadErrorView()
                    .transition(.opacity)
            case .profileSetup:
                ProfileSetupFlowView(
                    onFinished: {},
                    onCancelToAuth: {
                        Task { await auth.signOut() }
                    }
                )
                .transition(.opacity)
            case .app:
                ZStack {
                    TFScreenBackground()
                    BetaRootTabView(auth: auth)
                        .id(auth.session?.user.id)
                        .environmentObject(vm)
                }
                .preferredColorScheme(.dark)
                .tint(AppTheme.accent)
                .task {
                    vm.attachAuth(auth)
                    vm.bleService.bindSignedInUser(auth.session?.user.id.uuidString)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    await vm.performLaunchWatchSyncIfPossible(auth: auth)
                    syncBandPersonalFromProfile()
                }
                .onAppear {
                    vm.attachAuth(auth)
                    vm.bleService.configureSDKIfNeeded()
                    vm.bleService.bindSignedInUser(auth.session?.user.id.uuidString)
                    vm.handleAppSceneActive(scenePhase == .active)
                }
                .onChange(of: scenePhase) { _, phase in
                    vm.handleAppSceneActive(phase == .active)
                }
                .transition(.opacity)
            }
        }
        .onChange(of: auth.isBootstrapping) { _, bootstrapping in
            guard !bootstrapping, !auth.isRecoveringPassword else { return }
            if let userID = auth.session?.user.id.uuidString {
                vm.bleService.bindSignedInUser(userID)
            } else {
                vm.bleService.handleSignedOut()
            }
        }
        .onChange(of: auth.session?.user.id) { old, userID in
            guard !auth.isBootstrapping else { return }
            if old != nil, old != userID {
                AccountCleanup.clearUserState()
            }
            guard !auth.isRecoveringPassword else { return }
            if let userID {
                vm.bleService.bindSignedInUser(userID.uuidString)
            } else {
                vm.bleService.handleSignedOut()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: screen)
    }
    #else
    @ViewBuilder
    private var appRoot: some View {
        ZStack {
            if auth.isBootstrapping {
                // Match splash navy while session restores (no white flash).
                Color("SplashNavy").ignoresSafeArea()
            } else if !auth.isAuthenticated {
                OnboardingFlowView {
                    OnboardingStorage.markCompleted()
                }
                .transition(.opacity)
            } else if auth.needsProfileSetup {
                ProfileSetupFlowView(
                    onFinished: {},
                    onCancelToAuth: {
                        Task { await auth.signOut() }
                    }
                )
                .transition(.opacity)
            } else {
                ZStack {
                    TFScreenBackground()
                    RootTabView()
                        .environmentObject(vm)
                }
                .preferredColorScheme(.dark)
                .tint(AppTheme.accent)
                .task {
                    vm.attachAuth(auth)
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    await vm.performLaunchWatchSyncIfPossible(auth: auth)
                    syncBandPersonalFromProfile()
                }
                .onAppear {
                    vm.attachAuth(auth)
                    vm.bleService.configureSDKIfNeeded()
                    vm.handleAppSceneActive(scenePhase == .active)
                }
                .onChange(of: scenePhase) { _, phase in
                    // Keep central warm on background so bonded watches reconnect silently.
                    vm.handleAppSceneActive(phase == .active)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: auth.isAuthenticated)
        .animation(.easeInOut(duration: 0.3), value: auth.needsProfileSetup)
        .animation(.easeInOut(duration: 0.3), value: auth.isBootstrapping)
    }
    #endif

    private func syncBandPersonalFromProfile() {
        guard let p = auth.profile else { return }
        if let h = p.heightCm { vm.height = "\(h)" }
        if let w = p.weightKg { vm.weight = "\(Int(w.rounded()))" }
        if let a = p.age { vm.age = "\(a)" }
        switch p.gender {
        case .female: vm.sex = 0
        case .male: vm.sex = 1
        default: break
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(BluetoothViewModel())
        .environmentObject(AuthService())
        .environmentObject(LanguageStore())
}

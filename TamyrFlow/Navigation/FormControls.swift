#if TAMYRFLOW_BETA
import SwiftUI

/// Picks a value on a copy. Cancel and swiping down keep the previous value.
struct ValuePickerSheet: View {
    let title: String
    let values: [Int]
    let unit: String
    let onDone: (Int) -> Void
    @State private var draft: Int
    @Environment(\.dismiss) private var dismiss

    init(title: String, values: [Int], value: Int, unit: String, onDone: @escaping (Int) -> Void) {
        self.title = title
        self.values = values
        self.unit = unit
        self.onDone = onDone
        _draft = State(initialValue: value)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(L10n.ProfileSetup.cancel) { dismiss() }
                    .font(AppFont.interBold(15))
                    .foregroundStyle(ProfileTheme.accentSoft)
                    .frame(minHeight: 44)
                Spacer()
                Text(title)
                    .font(AppFont.interBold(17))
                    .foregroundStyle(.white)
                Spacer()
                Button(L10n.ProfileSetup.sheetDone) {
                    onDone(draft)
                    dismiss()
                }
                .font(AppFont.interBold(15))
                .foregroundStyle(ProfileTheme.accentSoft)
                .frame(minHeight: 44)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)

            ProfileWheelPicker(values: values, selection: $draft, unit: unit)
                .padding(16)
        }
        .presentationDetents([.height(360), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(ProfileTheme.page)
        .preferredColorScheme(.dark)
    }
}

/// Scrolls a form when it does not fit and closes the keyboard on scroll.
struct FormScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                content()
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

extension View {
    func unsavedChangesDialog(isPresented: Binding<Bool>, save: (() -> Void)? = nil, discard: @escaping () -> Void) -> some View {
        confirmationDialog(L10n.Nav.unsavedTitle, isPresented: isPresented, titleVisibility: .visible) {
            if let save {
                Button(L10n.Nav.save, action: save)
            }
            Button(L10n.Nav.discard, role: .destructive, action: discard)
            Button(L10n.Nav.keepEditing, role: .cancel) {}
        } message: {
            Text(L10n.Nav.unsavedBody)
        }
    }
}
#endif

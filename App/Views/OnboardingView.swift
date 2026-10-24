import SwiftUI

/// RF-1201: one optional screen that only asks for a name.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @FocusState private var focused: Bool

    private let ink = Palette.deepNight

    var body: some View {
        ZStack {
            SkyView(moment: .home).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 40)
                Text("Rainfall")
                    .font(.system(.largeTitle, design: .rounded).weight(.light))
                Text("Music to focus. Rain to rest.")
                    .font(.title3.weight(.light))
                    .foregroundStyle(ink.color.opacity(0.7))
                    .padding(.top, 6)

                Spacer(minLength: 40)

                Text("What should we call you?")
                    .font(.headline)
                TextField("Your name", text: $name)
                    .font(.title3)
                    .textContentType(.givenName)
                    .submitLabel(.continue)
                    .focused($focused)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 54)
                    .background(Palette.cloud.color.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.top, 12)
                    .onChange(of: name) { _, newValue in
                        if newValue.count > ProfileStore.nameLimit { name = String(newValue.prefix(ProfileStore.nameLimit)) }
                    }
                    .onSubmit(finish)
                Text("Only stored on this iPhone. Nothing else is collected.")
                    .font(.footnote)
                    .foregroundStyle(ink.color.opacity(0.6))
                    .padding(.top, 10)

                Spacer(minLength: 40)

                Button("Continue", action: finish)
                    .buttonStyle(PrimaryButtonStyle())
                Button("Skip") {
                    model.finishOnboarding(name: nil)
                }
                .font(.subheadline)
                .foregroundStyle(ink.color.opacity(0.7))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.top, 8)
                .accessibilityHint("Continues without a name")
            }
            .foregroundStyle(ink.color)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private func finish() {
        focused = false
        model.finishOnboarding(name: name)
    }
}

import SwiftUI

@main
struct RainfallApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var gauge

    var body: some View {
        ZStack {
            switch model.screen {
            case .onboarding:
                OnboardingView().screenTransition()
            case .home:
                HomeView().screenTransition()
            case .session:
                SessionView(gaugeNamespace: gauge).screenTransition()
            case .complete:
                CompleteView(gaugeNamespace: gauge).screenTransition()
            }
        }
        .background(Palette.deepNight.color.ignoresSafeArea())
    }
}

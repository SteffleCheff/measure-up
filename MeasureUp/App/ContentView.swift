import SwiftUI

struct ContentView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        ZStack {
            // Home is not there yet during the onboarding, so it does not listen to the first key played.
            if environment.showsOnboarding {
                OnboardingView { withAnimation(.easeInOut(duration: 0.35)) { environment.finishOnboarding() } }
                    .transition(.opacity)
            } else {
                HomeView()
                    .transition(.opacity)
            }
        }
        // Toolbar icons in ink: brass is kept for playing, the main action of each screen and the right hand.
        .tint(.textPrimary)
    }
}
// Temporary: starts the screenshots of this pull request.

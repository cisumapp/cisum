import SwiftUI

struct OnboardingView: View {
    var body: some View {
        VStack {
            Text("Hello World!")

            Text(String(localized: "Welcome to the future of your music streaming habits."))
        }
    }
}

#Preview {
    OnboardingView()
}

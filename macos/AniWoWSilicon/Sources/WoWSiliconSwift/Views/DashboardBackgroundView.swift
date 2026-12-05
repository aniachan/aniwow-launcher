import SwiftUI

struct DashboardBackgroundView: View {
    
    @State var isAnimating = false

    var body: some View {
        ZStack {
            Color(red: 0.02, green: 0.055, blue: 0.085)
            if let image = aniWowHeroImage() {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .opacity(0.58)
                    .overlay {
                        LinearGradient(
                            colors: [
                                Color(red: 0.02, green: 0.055, blue: 0.085).opacity(0.94),
                                Color(red: 0.03, green: 0.10, blue: 0.14).opacity(0.70),
                                Color(red: 0.01, green: 0.03, blue: 0.05).opacity(0.92)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
            }
            RadialGradient(
                colors: [Color.cyan.opacity(0.18), .clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 540
            )
        }
        .ignoresSafeArea()
    }
}

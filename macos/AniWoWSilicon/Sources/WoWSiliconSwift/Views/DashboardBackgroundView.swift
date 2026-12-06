import SwiftUI

struct DashboardBackgroundView: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(red: 0.025, green: 0.045, blue: 0.065)
                if let image = aniWowLauncherBackdrop() {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .opacity(0.85)
                }
                LinearGradient(
                    colors: [Color.black.opacity(0.05), Color(red: 0.025, green: 0.045, blue: 0.065).opacity(0.72)],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .allowsHitTesting(false)
    }
}

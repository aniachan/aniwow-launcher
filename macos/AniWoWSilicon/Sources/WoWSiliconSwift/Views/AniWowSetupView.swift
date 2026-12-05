import SwiftUI

struct AniWowSetupView: View {
    @ObservedObject var viewModel: MainDashboardViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ANIWOW SETUP")
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(red: 0.96, green: 0.83, blue: 0.49), .white],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    Text("Client, Project Reforged and optional addons")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 12) {
                Button("Download AniWoW Client…", action: viewModel.downloadAniWowClient)
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isAniWowBusy)
                    .controlSize(.large)
                Text("Installs automatically to ~/Applications/AniWoW/Client.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Use Existing Client…", action: viewModel.selectGamePath)
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isAniWowBusy)
                    .controlSize(.large)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(viewModel.aniWowStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(viewModel.aniWowProgress))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                }
                ProgressView(value: viewModel.aniWowProgress, total: 100)
            }

            Divider()

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("GAME ACCOUNT")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.cyan)
                    TextField("Account name", text: $viewModel.aniWowUsername)
                        .textFieldStyle(.roundedBorder)
                    SecureField("Game password", text: $viewModel.aniWowPassword)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Remember password in macOS Keychain", isOn: $viewModel.rememberAniWowLogin)
                    Text("Credentials are passed only to the game launch process and are never written to settings.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 10) {
                    Text("EXTRAS")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.cyan)
                    Toggle("Project Reforged · all components", isOn: $viewModel.projectReforgedEnabled)
                    Text("About 18.65 GiB. Uses WoWSilicon's Apple Silicon D9VK/Metal renderer instead of the Windows-only Project Reforged DXVK DLL.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Divider()
                    Toggle("Deadly Boss Mods", isOn: $viewModel.dbmEnabled)
                    Toggle("Mapster", isOn: $viewModel.mapsterEnabled)
                    Toggle("Bagnon", isOn: $viewModel.bagnonEnabled)
                    Toggle("AtlasLoot", isOn: $viewModel.atlasLootEnabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            HStack {
                Text("After content setup, click Patch on the main screen once, then Play.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Install / Sync Selected Content", action: viewModel.installAniWowContent)
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isAniWowBusy || viewModel.currentVersion?.gameDirectoryURL == nil)
                    .controlSize(.large)
            }
        }
        .padding(28)
        .frame(width: 780, height: 560)
        .background {
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                RadialGradient(
                    colors: [Color.cyan.opacity(0.16), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 520
                )
            }
        }
    }
}

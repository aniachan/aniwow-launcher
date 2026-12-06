import SwiftUI

/// Account entry is a launcher page, not a blocking setup sheet.
struct LauncherLoginView: View {
    @ObservedObject var viewModel: MainDashboardViewModel
    let onContinue: () -> Void
    @FocusState private var focusedField: Field?
    private enum Field { case account, password }

    var body: some View {
        VStack(spacing: 16) {
            if let logo = aniWowBrandLogoImage() {
                Image(nsImage: logo).resizable().scaledToFit().frame(width: 84, height: 84)
                    .accessibilityLabel("AniWoW catgirl crest")
            }
            Text("Log in to AniWoW").font(.system(size: 24, weight: .light))
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 12) {
                TextField("Account name", text: $viewModel.aniWowUsername)
                    .focused($focusedField, equals: .account)
                    .onSubmit { focusedField = .password }
                SecureField("Password", text: $viewModel.aniWowPassword)
                    .focused($focusedField, equals: .password)
                    .onSubmit(continueIfReady)
                Toggle("Remember me", isOn: $viewModel.rememberAniWowLogin)
                    .font(.system(size: 11))
                    .help("Save the password in macOS Keychain")
            }
            .textFieldStyle(LauncherCredentialFieldStyle())
            Button(action: continueIfReady) {
                Text("CONTINUE").font(.system(size: 16, weight: .medium))
                    .frame(maxWidth: .infinity).frame(height: 44)
            }
            .buttonStyle(BattleNetPlayStyle())
            .disabled(!viewModel.aniWowAccountReady)
            Text("Use your AniWoW game account. The game signs in when you press Play.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Link("Create an account", destination: URL(string: "https://wow.nyania.eu:8444/")!)
                .font(.system(size: 12))
        }
        .frame(width: 310)
        .padding(.vertical, 16)
        .onAppear { focusedField = viewModel.aniWowUsername.isEmpty ? .account : .password }
    }

    private func continueIfReady() {
        guard viewModel.aniWowAccountReady else { return }
        onContinue()
    }
}

private struct LauncherCredentialFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .padding(.horizontal, 12).frame(height: 38)
            .background(.black.opacity(0.7))
            .overlay { Rectangle().strokeBorder(.white.opacity(0.20)) }
    }
}

/// Realm extras remain available inside the main window after account entry.
struct LauncherExtrasView: View {
    @ObservedObject var viewModel: MainDashboardViewModel
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("GAME OPTIONS").font(.system(size: 20, weight: .light)).foregroundStyle(.white)
                    Spacer()
                    Button("Back to game", action: onBack).buttonStyle(.plain)
                }
                Divider()
                Toggle("Project Reforged", isOn: $viewModel.projectReforgedEnabled)
                    .font(.system(size: 15, weight: .semibold))
                Text("Enhanced models, environments and effects. Approximately 18.65 GiB.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                HStack(spacing: 24) {
                    Toggle("Deadly Boss Mods", isOn: $viewModel.dbmEnabled)
                    Toggle("Mapster", isOn: $viewModel.mapsterEnabled)
                    Toggle("Bagnon", isOn: $viewModel.bagnonEnabled)
                    Toggle("AtlasLoot", isOn: $viewModel.atlasLootEnabled)
                }
                .font(.system(size: 11))
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("GAME CLIENT").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                        Text(viewModel.aniWowClientPathText).font(.system(size: 11)).lineLimit(2)
                    }
                    Spacer()
                    Button("Locate client…", action: viewModel.selectGamePath)
                        .disabled(viewModel.isAniWowBusy)
                }
                HStack {
                    Text("MAC COMPATIBILITY").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    Text(viewModel.gamePatchStatus.text).font(.system(size: 11))
                    Spacer()
                    Button(viewModel.isGamePatched ? "Remove patch" : "Apply patch") {
                        if viewModel.isGamePatched { viewModel.unpatchGame() } else { viewModel.patchGame() }
                    }
                    .disabled(!viewModel.isGamePatchActionable || viewModel.isGameOperationInProgress)
                }
                if viewModel.isAniWowBusy || viewModel.aniWowProgress > 0 {
                    Text(viewModel.aniWowStatus).font(.system(size: 11)).foregroundStyle(.secondary)
                    ProgressView(value: viewModel.aniWowProgress, total: 100)
                }
                Button(action: viewModel.installAniWowContent) {
                    Text("INSTALL SELECTED EXTRAS").font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 22).frame(height: 40)
                }
                .buttonStyle(BattleNetPlayStyle())
                .disabled(viewModel.isAniWowBusy || !viewModel.hasAniWowClient)
            }
            .padding(22)
        }
        .background(.black.opacity(0.65))
        .overlay { Rectangle().strokeBorder(.white.opacity(0.10)) }
        .clipped()
    }
}

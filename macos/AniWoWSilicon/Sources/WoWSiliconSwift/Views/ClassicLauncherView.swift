import AppKit
import SwiftUI

enum LauncherPage { case login, games, extras }

/// The compact Battle.net desktop composition: game rail, editorial tiles, and launch dock.
struct ClassicLauncherView: View {
    @ObservedObject var viewModel: MainDashboardViewModel
    @ObservedObject var wineMigration: WineMigrationViewModel
    let onOptions: () -> Void
    let onTroubleshooting: () -> Void
    let onAddons: () -> Void
    let onMods: () -> Void
    @State private var showAddProfile = false
    @State private var showForceQuit = false
    @State private var showProfiles = false
    @State private var page: LauncherPage

    init(
        viewModel: MainDashboardViewModel,
        wineMigration: WineMigrationViewModel,
        onOptions: @escaping () -> Void,
        onTroubleshooting: @escaping () -> Void,
        onAddons: @escaping () -> Void,
        onMods: @escaping () -> Void,
        initialPage: LauncherPage? = nil
    ) {
        self.viewModel = viewModel
        self.wineMigration = wineMigration
        self.onOptions = onOptions
        self.onTroubleshooting = onTroubleshooting
        self.onAddons = onAddons
        self.onMods = onMods
        _page = State(initialValue: initialPage ?? (viewModel.aniWowAccountReady ? .games : .login))
    }

    private var onSetup: () -> Void { { page = .extras } }

    private let muted = Color(red: 0.53, green: 0.60, blue: 0.63)
    private var isBusy: Bool {
        viewModel.isGameOperationInProgress || viewModel.isForceQuittingWine
            || viewModel.isCheckingWineProcesses || wineMigration.isMigrationInProgress
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if page == .login {
                LauncherLoginView(viewModel: viewModel) {
                    viewModel.saveAniWowCredentials()
                    page = .games
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    gameRail
                    GeometryReader { geometry in
                        VStack(alignment: .leading, spacing: 0) {
                            toolbar.padding(.bottom, 10)
                            if page == .extras {
                                LauncherExtrasView(viewModel: viewModel, onBack: { page = .games })
                            } else {
                                featureTiles(height: min(230, geometry.size.height * (viewModel.isAniWowBusy || viewModel.aniWowProgress > 0 ? 0.48 : 0.56)))
                                Spacer(minLength: 12)
                                launchDock
                            }
                        }
                    }
                    .padding(.leading, 40)
                    .padding(.trailing, 34)
                    .padding(.top, 9)
                    .padding(.bottom, 26)
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(red: 0.78, green: 0.82, blue: 0.84))
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.13)).frame(height: 1) }
        .sheet(isPresented: $showAddProfile) {
            AddVersionSheet { name, baseID, wantsLauncher in
                showAddProfile = false
                viewModel.addVersion(name: name, baseID: baseID, wantsLauncher: wantsLauncher)
            } onCancel: { showAddProfile = false }
        }
        .alert("Force Quit Wine?", isPresented: $showForceQuit) {
            Button("Cancel", role: .cancel) { }
            Button("Force Quit", role: .destructive, action: viewModel.forceQuitWine)
        } message: {
            Text("This immediately stops all Wine processes, including any running games. Unsaved game progress may be lost.")
        }
    }

    private var topBar: some View {
        HStack(spacing: 25) {
            VStack(spacing: 0) {
                if let logo = aniWowBrandLogoImage() {
                    Image(nsImage: logo).resizable().scaledToFit().frame(width: 50, height: 48)
                        .accessibilityLabel("AniWoW catgirl crest")
                }
                Text("ANIWOW").font(.system(size: 8, weight: .bold, design: .serif)).tracking(1)
                    .foregroundStyle(Color(red: 0.36, green: 0.77, blue: 0.91))
            }
            .frame(width: 96)
            Text("GAMES").foregroundStyle(.white)
                .shadow(color: .white.opacity(0.7), radius: 8)
            Button("ACCOUNT") { page = .login }.foregroundStyle(muted)
            Link("NEWS", destination: URL(string: "https://wow.nyania.eu:8444/")!)
                .foregroundStyle(muted)
            Spacer(minLength: 0)
            Button { page = .login } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text("AniWoW Account").font(.system(size: 11))
                    HStack(spacing: 4) {
                        Circle().fill(viewModel.aniWowAccountReady ? Color.green : muted).frame(width: 5, height: 5)
                        Text(viewModel.aniWowAccountReady ? "Ready" : "Set up account")
                            .font(.system(size: 9)).foregroundStyle(muted)
                    }
                }
            }
            Image(systemName: "person.2.fill")
                .foregroundStyle(Color(red: 0.0, green: 0.63, blue: 0.84))
            Spacer().frame(width: 8)
        }
        .buttonStyle(.plain)
        .font(.system(size: 13, weight: .medium))
        .frame(height: 64)
        .padding(.leading, 78)
        .background {
            LinearGradient(colors: [Color(red: 0.12, green: 0.17, blue: 0.20).opacity(0.92), .black.opacity(0.32)], startPoint: .top, endPoint: .bottom)
                .overlay { LauncherDragRegion() }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
    }

    private var gameRail: some View {
        VStack(spacing: 4) {
            railItem("W", title: "World of\nWarcraft", color: Color(red: 0.86, green: 0.69, blue: 0.29), selected: page == .games, action: { page = .games })
            railItem("shield.lefthalf.filled", title: "Project\nReforged", color: Color(red: 0.57, green: 0.74, blue: 0.29), action: onSetup)
            railItem("shippingbox.fill", title: "Addons", color: Color(red: 0.30, green: 0.65, blue: 0.86), action: onAddons)
                .opacity(viewModel.hasAniWowClient && !viewModel.isAniWowBusy ? 1 : 0.32)
                .disabled(!viewModel.supportsAddons || !viewModel.hasAniWowClient || viewModel.isAniWowBusy)
            railItem("sparkles", title: "Mods", color: Color(red: 0.82, green: 0.52, blue: 0.21), action: onMods)
                .opacity(viewModel.hasAniWowClient && !viewModel.isAniWowBusy ? 1 : 0.32)
                .disabled(!viewModel.supportsMods || !viewModel.hasAniWowClient || viewModel.isAniWowBusy)
            railItem("questionmark.circle", title: "Support", color: Color(red: 0.53, green: 0.65, blue: 0.70), action: onTroubleshooting)
            Spacer(minLength: 4)
            Button(action: onOptions) { Image(systemName: "gearshape.fill").font(.system(size: 18)).frame(height: 30) }
                .help("Launcher settings").accessibilityLabel("Launcher settings")
            Image(systemName: "chevron.down").font(.system(size: 12)).foregroundStyle(muted)
                .padding(.bottom, 10)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .frame(width: 96)
        .background(.black.opacity(0.46))
        .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.07)).frame(width: 1) }
    }

    private func railItem(_ symbol: String, title: String, color: Color, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(.black.opacity(0.55)).frame(width: 32, height: 32)
                        .overlay { Circle().strokeBorder(color.opacity(0.60), lineWidth: 1) }
                    if symbol == "W" {
                        Text("W").font(.system(size: 27, weight: .bold, design: .serif))
                    } else {
                        Image(systemName: symbol).font(.system(size: 22))
                    }
                }
                .foregroundStyle(color).shadow(color: color.opacity(0.22), radius: 5)
                Text(title).font(.system(size: 9)).multilineTextAlignment(.center)
                    .foregroundStyle(selected ? .white : muted)
            }
            .frame(maxWidth: .infinity).frame(height: 68)
            .background(selected ? Color(red: 0.0, green: 0.32, blue: 0.50).opacity(0.20) : .clear)
            .overlay { if selected { Rectangle().strokeBorder(Color(red: 0.16, green: 0.42, blue: 0.56), lineWidth: 1) } }
            .contentShape(Rectangle())
        }
        .help(title.replacingOccurrences(of: "\n", with: " "))
    }

    private var toolbar: some View {
        HStack(spacing: 22) {
            Menu {
                Button("Launcher settings…", action: onOptions)
                Button("Game options & extras…", action: onSetup)
                Button("Change account…") { page = .login }
                Button("Locate existing client…", action: viewModel.selectGamePath)
                Button("Open client folder", action: viewModel.openGameDirectory).disabled(!viewModel.canOpenGameDirectory)
                Divider()
                Button(viewModel.isGamePatched ? "Remove Mac compatibility patch" : "Apply Mac compatibility patch") {
                    if viewModel.isGamePatched { viewModel.unpatchGame() } else { viewModel.patchGame() }
                }
                .disabled(!viewModel.isGamePatchActionable || isBusy)
                if viewModel.currentVersionWantsLauncher {
                    Button(viewModel.currentVersionHasLauncher ? "Open game launcher" : "Install game launcher…") {
                        if viewModel.currentVersionHasLauncher { viewModel.launchThirdPartyLauncher() } else { viewModel.installLauncher() }
                    }
                }
                Divider()
                Button("Troubleshooting…", action: onTroubleshooting)
                Button("Force quit Wine…") { showForceQuit = true }
                    .disabled(viewModel.wineProcessCount == 0 || viewModel.isForceQuittingWine)
            } label: {
                Label("Options", systemImage: "gearshape.fill")
            }
            .menuStyle(.borderlessButton).fixedSize()
            Button(action: onSetup) { Label("Game options", systemImage: "person.crop.rectangle") }
                .buttonStyle(.plain)
            Spacer()
        }
        .font(.system(size: 10)).foregroundStyle(Color(red: 0.51, green: 0.69, blue: 0.79))
        .frame(height: 18)
    }

    private func featureTiles(height: CGFloat) -> some View {
        GeometryReader { geometry in
            let smallWidth = (geometry.size.width - 26) * 0.245
            HStack(spacing: 13) {
                Button(action: onSetup) {
                    ZStack {
                        tileArt(alignment: .trailing)
                        Color.black.opacity(0.48)
                        VStack(spacing: 12) {
                            Text("WORLD OF WARCRAFT").font(.system(size: 11, weight: .medium)).tracking(1)
                            Text("WRATH OF\nTHE LICH KING")
                                .font(.system(size: 27, weight: .light)).tracking(2)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Color(red: 0.91, green: 0.81, blue: 0.65))
                            Text("Manage your adventure · 3.3.5a")
                                .font(.system(size: 11)).foregroundStyle(Color(red: 0.68, green: 0.60, blue: 0.44))
                        }
                    }
                    .overlay(alignment: .top) {
                        HStack {
                            Text("ANIWOW").font(.system(size: 8, weight: .bold)).tracking(2)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 9))
                        }
                        .foregroundStyle(.white.opacity(0.4)).padding(10)
                        .background(.black.opacity(0.45))
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity)
                tileButton(action: onSetup) {
                    ZStack {
                        GeometryReader { tileGeometry in
                            if let image = aniWowLauncherPromoImage() {
                                Image(nsImage: image).resizable().scaledToFill()
                                    .frame(width: tileGeometry.size.width, height: tileGeometry.size.height)
                                    .clipped()
                            }
                        }
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                        VStack(spacing: 5) {
                            Spacer(minLength: 0)
                            Text("PROJECT").font(.system(size: 12, weight: .bold, design: .serif)).tracking(1)
                            Text("REFORGED").font(.system(size: 23, weight: .bold, design: .serif))
                                .foregroundStyle(Color(red: 0.62, green: 0.88, blue: 0.39))
                                .minimumScaleFactor(0.6).lineLimit(1)
                            Text("A NEW LOOK\nFOR AZEROTH").font(.system(size: 13, weight: .semibold)).tracking(1)
                                .multilineTextAlignment(.center)
                            Text("CHOOSE YOUR EXTRAS").font(.system(size: 7, weight: .bold)).tracking(1)
                                .foregroundStyle(Color(red: 0.63, green: 0.69, blue: 0.41))
                        }
                        .padding(12)
                        .shadow(color: .black, radius: 3, y: 1)
                    }
                }.frame(width: smallWidth)
                tileButton(action: onSetup) {
                    VStack(alignment: .leading, spacing: 0) {
                        ZStack {
                            tileArt(alignment: .trailing)
                            LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                            Image(systemName: "flag.checkered.2.crossed")
                                .font(.system(size: 36, weight: .ultraLight)).foregroundStyle(Color(red: 0.56, green: 0.74, blue: 0.79))
                        }
                        .frame(height: height * 0.46).clipped()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your next adventure")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            Text("Set up your account and prepare for Northrend.")
                                .font(.system(size: 10)).foregroundStyle(muted)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 0.07, green: 0.10, blue: 0.13).opacity(0.93))
                    }
                }.frame(width: smallWidth)
            }
            .buttonStyle(LauncherTileStyle())
        }
        .frame(height: height)
    }

    private func tileButton<Content: View>(action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) { content() }
    }

    private func tileArt(alignment: Alignment) -> some View {
        GeometryReader { geometry in
            if let image = aniWowLauncherBackdrop() {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: alignment)
                    .clipped()
            } else { Color.black.opacity(0.5) }
        }
    }

    private var launchDock: some View {
        VStack(alignment: .leading, spacing: 9) {
            if viewModel.isAniWowBusy || viewModel.aniWowProgress > 0 {
                HStack {
                    Text(viewModel.aniWowStatus).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("\(Int(viewModel.aniWowProgress))%").monospacedDigit()
                }
                .font(.system(size: 10)).foregroundStyle(muted)
                ProgressView(value: viewModel.aniWowProgress, total: 100).controlSize(.small)
            }
            Text("REGION / ACCOUNT").font(.system(size: 8)).foregroundStyle(muted)
            HStack(alignment: .bottom, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Button { showProfiles.toggle() } label: {
                        HStack {
                            Text(viewModel.versionDisplayName).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 0.72, green: 0.76, blue: 0.78))
                        .padding(.horizontal, 9).frame(width: 192, height: 26)
                        .background(.black.opacity(0.60))
                        .overlay { Rectangle().strokeBorder(.white.opacity(0.12)) }
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isAniWowBusy)
                    .accessibilityLabel("Select game profile")
                    .popover(isPresented: $showProfiles, arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(viewModel.versions, id: \.id) { version in
                                Button(version.displayName) {
                                    showProfiles = false
                                    viewModel.selectVersion(id: version.id)
                                }
                            }
                            Divider()
                            Button("Add profile…") { showProfiles = false; showAddProfile = true }
                            if !VersionManager.defaultVersions.keys.contains(viewModel.currentVersionID) {
                                Button("Remove current profile…", role: .destructive) {
                                    showProfiles = false
                                    viewModel.removeVersion(id: viewModel.currentVersionID)
                                }
                            }
                        }
                        .buttonStyle(.plain).padding(18).frame(width: 260, alignment: .leading)
                    }
                    Button(action: primaryAction) {
                        Text(primaryTitle).font(.system(size: 21, weight: .regular))
                            .frame(width: 192, height: 54)
                    }
                    .buttonStyle(BattleNetPlayStyle())
                    .disabled(viewModel.isAniWowBusy || (viewModel.hasAniWowClient && !viewModel.isGamePatched && (!viewModel.isGamePatchActionable || isBusy)) || (viewModel.isGamePatched && (!viewModel.canLaunch || isBusy)))
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(statusText).font(.system(size: 10)).foregroundStyle(muted)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 4) {
                        Text("Version \(appVersion)")
                        Text("·")
                        Button("Game options", action: onSetup).buttonStyle(.plain)
                    }
                    .font(.system(size: 9)).foregroundStyle(muted)
                }
                .padding(.bottom, 2)
                Spacer(minLength: 0)
            }
        }
    }

    private var primaryTitle: String {
        if viewModel.isAniWowBusy { return "DOWNLOADING" }
        if !viewModel.hasAniWowClient { return "INSTALL" }
        if !viewModel.isGamePatched { return "PREPARE" }
        return "PLAY"
    }

    private func primaryAction() {
        if !viewModel.hasAniWowClient { viewModel.downloadAniWowClient() }
        else if !viewModel.isGamePatched { viewModel.patchGame() }
        else { viewModel.launchGame() }
    }

    private var statusText: String {
        if !viewModel.hasAniWowClient { return "Install the 3.3.5a client · 17.7 GB" }
        if !viewModel.isGamePatched { return "Apply the Mac compatibility patch to play." }
        return viewModel.canLaunch ? "Ready to play" : viewModel.gamePatchStatus.text
    }
}

private struct LauncherTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .clipped()
            .overlay { Rectangle().strokeBorder(.black.opacity(0.80), lineWidth: 2) }
            .overlay { Rectangle().inset(by: 2).strokeBorder(.white.opacity(0.08), lineWidth: 1) }
            .shadow(color: .black.opacity(0.75), radius: 5, y: 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

struct BattleNetPlayStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(isEnabled ? 0.95 : 0.40))
            .background {
                LinearGradient(colors: [Color(red: 0.0, green: hovering ? 0.68 : 0.59, blue: hovering ? 0.91 : 0.80), Color(red: 0.0, green: 0.37, blue: 0.52)], startPoint: .top, endPoint: .bottom)
            }
            .overlay { Rectangle().strokeBorder(Color(red: 0.08, green: 0.61, blue: 0.77), lineWidth: 1) }
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .onHover { hovering = $0 }
    }
}

/// Empty header space participates in native macOS window dragging.
private struct LauncherDragRegion: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) { }
}

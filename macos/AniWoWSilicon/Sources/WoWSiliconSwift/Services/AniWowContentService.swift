import CryptoKit
import Foundation

struct AniWowProgress: Sendable {
    let percent: Double
    let status: String
}

private struct AniWowManifest: Decodable, Sendable {
    let client: AniWowClientArchive
    let projectReforged: AniWowProjectReforgedManifest
    let addons: [AniWowAddonArchive]
}

private struct AniWowClientArchive: Decodable, Sendable {
    let archiveUrl: String
    let sha256: String
    let bytes: Int64
}

private struct AniWowProjectReforgedManifest: Decodable, Sendable {
    let version: String
    let patchBase: String
    let patches: [AniWowPatchFile]
    let dependencies: [AniWowDependency]
}

private struct AniWowPatchFile: Decodable, Sendable {
    let id: String
    let name: String
    let file: String
    let bytes: Int64
    let sha256: String
}

private struct AniWowDependency: Decodable, Sendable {
    let id: String
    let name: String
    let kind: String
    let url: String
    let bytes: Int64
    let sha256: String
    let destination: String?
}

private struct AniWowAddonArchive: Decodable, Sendable {
    let id: String
    let name: String
    let url: String
    let sha256: String
}

private struct AniWowInstallState: Codable {
    var projectReforgedInstalled = false
    var addonFolders: [String: [String]] = [:]
}

enum AniWowContentError: LocalizedError {
    case manifestMissing
    case downloadFailed(String)
    case verificationFailed(String)
    case extractionFailed(String)
    case clientNotFound
    case powershellMissing
    case patcherFailed(String)
    case destinationUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .manifestMissing:
            return "The bundled AniWoW macOS content manifest is missing."
        case .downloadFailed(let detail):
            return "Download failed: \(detail)"
        case .verificationFailed(let file):
            return "SHA-256 verification failed for \(file)."
        case .extractionFailed(let detail):
            return "Archive extraction failed: \(detail)"
        case .clientNotFound:
            return "The AniWoW client archive did not contain Wow.exe."
        case .powershellMissing:
            return "PowerShell 7 is required for St0ny's Project Reforged executable preset. Install it with `brew install --cask powershell`."
        case .patcherFailed(let detail):
            return "Project Reforged executable patching failed: \(detail)"
        case .destinationUnavailable(let path):
            return "The selected destination is not available: \(path)"
        }
    }
}

final class AniWowContentService: @unchecked Sendable {
    static let shared = AniWowContentService()

    private let fileManager = FileManager.default

    static var managedClientParentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("AniWoW", isDirectory: true)
    }

    static var managedClientURL: URL {
        managedClientParentURL.appendingPathComponent("Client", isDirectory: true)
    }

    func loadManifest() throws -> Data {
        guard let url = Bundle.module.url(
            forResource: "aniwow.macos",
            withExtension: "json",
            subdirectory: "AniWow"
        ) ?? Bundle.module.url(forResource: "aniwow.macos", withExtension: "json") else {
            throw AniWowContentError.manifestMissing
        }
        return try Data(contentsOf: url)
    }

    func downloadClient(
        into parentDirectory: URL,
        progress: @escaping @Sendable (AniWowProgress) -> Void
    ) async throws -> URL {
        AniWowInstallLog.write("Preparing managed client directory", parentDirectory.path)
        try fileManager.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
        let manifest = try decodeManifest()
        let existing = parentDirectory.appendingPathComponent("Client", isDirectory: true)
        if fileManager.fileExists(atPath: existing.appendingPathComponent("Wow.exe").path) {
            progress(.init(percent: 100, status: "AniWoW client already installed."))
            return existing
        }

        let values = try parentDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values.volumeAvailableCapacityForImportantUsage,
           available < manifest.client.bytes + 4_000_000_000 {
            throw AniWowContentError.destinationUnavailable(
                "At least \(formatBytes(manifest.client.bytes + 4_000_000_000)) free space is required."
            )
        }

        let archive = parentDirectory.appendingPathComponent("aniwow-client.zip")
        AniWowInstallLog.write("Starting client archive download", archive.path)
        try await Task.detached(priority: .userInitiated) { [self] in
            try downloadVerified(
                url: manifest.client.archiveUrl,
                destination: archive,
                expectedBytes: manifest.client.bytes,
                expectedSha256: manifest.client.sha256,
                progress: { fraction, status in
                    progress(.init(percent: fraction * 90, status: status))
                }
            )
        }.value

        let staging = parentDirectory.appendingPathComponent(".aniwow-client-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }
        AniWowInstallLog.write("Extracting client archive", staging.path)
        try extractZip(archive, to: staging)
        guard let clientRoot = findClientRoot(in: staging) else {
            throw AniWowContentError.clientNotFound
        }

        if fileManager.fileExists(atPath: existing.path) {
            throw AniWowContentError.destinationUnavailable(existing.path)
        }
        try fileManager.moveItem(at: clientRoot, to: existing)
        try? fileManager.removeItem(at: archive)
        AniWowInstallLog.write("Client moved into managed directory", existing.path)
        progress(.init(percent: 100, status: "AniWoW client downloaded and verified."))
        return existing
    }

    func installProjectReforged(
        clientDirectory: URL,
        progress: @escaping @Sendable (AniWowProgress) -> Void
    ) async throws {
        let manifest = try decodeManifest()
        try await Task.detached(priority: .userInitiated) { [self] in
            let dataDirectory = clientDirectory.appendingPathComponent("Data", isDirectory: true)
            guard fileManager.fileExists(atPath: dataDirectory.path) else {
                throw AniWowContentError.destinationUnavailable(dataDirectory.path)
            }

            let totalBytes = manifest.projectReforged.patches.reduce(Int64(0)) { $0 + $1.bytes }
            var completedBytes = Int64(0)
            for patch in manifest.projectReforged.patches {
                try Task.checkCancellation()
                let completedAtStart = completedBytes
                let encoded = patch.file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? patch.file
                let url = manifest.projectReforged.patchBase + "/" + encoded
                let destination = dataDirectory.appendingPathComponent(patch.file)
                try downloadVerified(
                    url: url,
                    destination: destination,
                    expectedBytes: patch.bytes,
                    expectedSha256: patch.sha256,
                    progress: { fraction, status in
                        let current = Double(completedAtStart) + Double(patch.bytes) * fraction
                        progress(.init(
                            percent: current * 88 / Double(max(totalBytes, 1)),
                            status: "\(patch.name): \(status)"
                        ))
                    }
                )
                completedBytes += patch.bytes
            }

            let dependencyRoot = fileManager.temporaryDirectory
                .appendingPathComponent("AniWoW-ProjectReforged-\(UUID().uuidString)", isDirectory: true)
            defer { try? fileManager.removeItem(at: dependencyRoot) }
            try fileManager.createDirectory(at: dependencyRoot, withIntermediateDirectories: true)

            for (index, dependency) in manifest.projectReforged.dependencies.enumerated() {
                try Task.checkCancellation()
                if dependency.id == "dxvk" {
                    continue
                }
                progress(.init(
                    percent: 89 + Double(index) * 8 / Double(max(manifest.projectReforged.dependencies.count, 1)),
                    status: "Installing \(dependency.name)..."
                ))
                let download = dependencyRoot.appendingPathComponent(dependencyFileName(dependency))
                if let destination = dependency.destination {
                    try downloadVerified(
                        url: dependency.url,
                        destination: clientDirectory.appendingPathComponent(destination),
                        expectedBytes: dependency.bytes,
                        expectedSha256: dependency.sha256,
                        progress: { _, _ in }
                    )
                    continue
                }

                try downloadVerified(
                    url: dependency.url,
                    destination: download,
                    expectedBytes: dependency.bytes,
                    expectedSha256: dependency.sha256,
                    progress: { _, _ in }
                )

                switch dependency.id {
                case "luxvelum":
                    try extractZip(download, to: clientDirectory)
                case "light-shaders":
                    try extractZip(download, to: dataDirectory)
                case "patcher":
                    let patcherRoot = clientDirectory
                        .appendingPathComponent(".portalkeeper/project-reforged/patcher", isDirectory: true)
                    if fileManager.fileExists(atPath: patcherRoot.path) {
                        try fileManager.removeItem(at: patcherRoot)
                    }
                    try extractZip(download, to: patcherRoot)
                default:
                    break
                }
            }

            progress(.init(percent: 98, status: "Applying the Project Reforged executable preset..."))
            try runReforgedPatcher(clientDirectory: clientDirectory)
            saveInstallState(clientDirectory: clientDirectory) { state in
                state.projectReforgedInstalled = true
            }
            progress(.init(percent: 100, status: "Project Reforged is installed."))
        }.value
    }

    func syncAddons(
        clientDirectory: URL,
        enabledIDs: Set<String>,
        progress: @escaping @Sendable (AniWowProgress) -> Void
    ) async throws {
        let manifest = try decodeManifest()
        try await Task.detached(priority: .userInitiated) { [self] in
            let addonsRoot = clientDirectory.appendingPathComponent("Interface/AddOns", isDirectory: true)
            try fileManager.createDirectory(at: addonsRoot, withIntermediateDirectories: true)
            var state = loadInstallState(clientDirectory: clientDirectory)

            for (index, addon) in manifest.addons.enumerated() {
                try Task.checkCancellation()
                let selected = enabledIDs.contains(addon.id)
                if !selected {
                    let folders = state.addonFolders.removeValue(forKey: addon.id) ?? []
                    try removeManagedAddonFolders(
                        folders,
                        addonsRoot: addonsRoot,
                        clientDirectory: clientDirectory,
                        addonID: addon.id
                    )
                    continue
                }

                let alreadyInstalled = (state.addonFolders[addon.id] ?? []).contains {
                    fileManager.fileExists(atPath: addonsRoot.appendingPathComponent($0).path)
                }
                if alreadyInstalled {
                    continue
                }

                progress(.init(
                    percent: Double(index) * 100 / Double(max(manifest.addons.count, 1)),
                    status: "Installing \(addon.name)..."
                ))
                let archive = fileManager.temporaryDirectory
                    .appendingPathComponent("AniWoW-\(addon.id)-\(UUID().uuidString).zip")
                let extracted = fileManager.temporaryDirectory
                    .appendingPathComponent("AniWoW-\(addon.id)-\(UUID().uuidString)", isDirectory: true)
                defer {
                    try? fileManager.removeItem(at: archive)
                    try? fileManager.removeItem(at: extracted)
                }
                try downloadVerified(
                    url: addon.url,
                    destination: archive,
                    expectedBytes: 0,
                    expectedSha256: addon.sha256,
                    progress: { _, _ in }
                )
                try extractZip(archive, to: extracted)
                let addonDirectories = findAddonDirectories(in: extracted)
                guard !addonDirectories.isEmpty else {
                    throw AniWowContentError.extractionFailed("\(addon.name) contains no addon folders.")
                }

                var installedFolders: [String] = []
                for directory in addonDirectories {
                    let toc = try fileManager.contentsOfDirectory(
                        at: directory,
                        includingPropertiesForKeys: nil
                    ).first { $0.pathExtension.caseInsensitiveCompare("toc") == .orderedSame }
                    let folder = toc?.deletingPathExtension().lastPathComponent
                        ?? directory.lastPathComponent
                    let destination = addonsRoot.appendingPathComponent(folder, isDirectory: true)
                    if fileManager.fileExists(atPath: destination.path) {
                        try backupAndRemoveAddon(
                            destination,
                            clientDirectory: clientDirectory,
                            addonID: addon.id
                        )
                    }
                    try fileManager.copyItem(at: directory, to: destination)
                    installedFolders.append(folder)
                }
                state.addonFolders[addon.id] = installedFolders
            }

            saveInstallState(clientDirectory: clientDirectory, state: state)
            progress(.init(percent: 100, status: "Selected addons are ready."))
        }.value
    }

    private func decodeManifest() throws -> AniWowManifest {
        try JSONDecoder().decode(AniWowManifest.self, from: loadManifest())
    }

    func downloadVerified(
        url: String,
        destination: URL,
        expectedBytes: Int64,
        expectedSha256: String,
        progress: @escaping @Sendable (Double, String) -> Void
    ) throws {
        Self.trace("ANIWOW_DOWNLOAD_STEP 1")
        if fileManager.fileExists(atPath: destination.path),
           try sha256(destination) == expectedSha256.lowercased() {
            progress(1, "Verified")
            return
        }

        Self.trace("ANIWOW_DOWNLOAD_STEP 2")
        try fileManager.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let partial = destination.appendingPathExtension("part")
        if expectedBytes > 0,
           let size = try? partial.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           Int64(size) > expectedBytes {
            try fileManager.removeItem(at: partial)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        let progressFile = destination.appendingPathExtension("progress")
        try? fileManager.removeItem(at: progressFile)
        Self.trace("ANIWOW_DOWNLOAD_STEP 3")
        process.arguments = [
            "--location", "--fail", "--retry", "3", "--retry-delay", "2",
            "--continue-at", "-", "--progress-bar", "--stderr", progressFile.path,
            "--output", partial.path, url
        ]
        // Process must own independent handles. Reusing FileHandle.nullDevice for
        // stdout and stderr can trap in Foundation while launching curl.
        process.standardOutput = try FileHandle(
            forWritingTo: URL(fileURLWithPath: "/dev/null")
        )
        process.standardError = try FileHandle(
            forWritingTo: URL(fileURLWithPath: "/dev/null")
        )
        try process.run()
        Self.trace("ANIWOW_DOWNLOAD_STEP 4")

        while process.isRunning {
            Self.trace("ANIWOW_DOWNLOAD_STEP L1")
            Thread.sleep(forTimeInterval: 0.25)
            Self.trace("ANIWOW_DOWNLOAD_STEP L2")
            if let text = readProgressTail(progressFile),
               let percentage = parsePercentage(text) {
                progress(min(percentage / 100, 0.99), "\(Int(percentage))%")
            }
            Self.trace("ANIWOW_DOWNLOAD_STEP L3")
        }
        Self.trace("ANIWOW_DOWNLOAD_STEP 5")
        process.waitUntilExit()
        Self.trace("ANIWOW_DOWNLOAD_STEP 6")
        if let text = readProgressTail(progressFile),
           let percentage = parsePercentage(text) {
            progress(min(percentage / 100, 0.99), "\(Int(percentage))%")
        }
        try? fileManager.removeItem(at: progressFile)
        guard process.terminationStatus == 0 else {
            throw AniWowContentError.downloadFailed(
                "curl exited with status \(process.terminationStatus)."
            )
        }

        Self.trace("ANIWOW_DOWNLOAD_STEP 7")
        if expectedBytes > 0 {
            let size = try fileManager.attributesOfItem(atPath: partial.path)[.size] as? NSNumber
            guard size?.int64Value == expectedBytes else {
                throw AniWowContentError.downloadFailed("Downloaded size does not match for \(destination.lastPathComponent).")
            }
        }
        Self.trace("ANIWOW_DOWNLOAD_STEP 8")
        guard try sha256(partial) == expectedSha256.lowercased() else {
            throw AniWowContentError.verificationFailed(destination.lastPathComponent)
        }
        Self.trace("ANIWOW_DOWNLOAD_STEP 9")
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: partial, to: destination)
        Self.trace("ANIWOW_DOWNLOAD_STEP 10")
        progress(1, "Verified")
    }

    private static func trace(_ message: String) {
        try? FileHandle.standardError.write(contentsOf: Data("\(message)\n".utf8))
    }

    private func extractZip(_ archive: URL, to destination: URL) throws {
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, destination.path]
        let errorPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe
        try process.run()
        process.waitUntilExit()
        let error = String(
            decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            throw AniWowContentError.extractionFailed(
                error.isEmpty ? "ditto exited with status \(process.terminationStatus)." : error
            )
        }
    }

    private func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 4 * 1024 * 1024) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func parsePercentage(_ text: String) -> Double? {
        guard let range = text.range(of: #"(\d+(?:\.\d+)?)%"#, options: .regularExpression) else {
            return nil
        }
        return Double(text[range].dropLast())
    }

    private func readProgressTail(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return nil }
        let start = max(0, end - 4096)
        try? handle.seek(toOffset: start)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private func findClientRoot(in root: URL) -> URL? {
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for case let url as URL in enumerator
            where url.lastPathComponent.caseInsensitiveCompare("Wow.exe") == .orderedSame {
            return url.deletingLastPathComponent()
        }
        return nil
    }

    private func findAddonDirectories(in root: URL) -> [URL] {
        var result: [URL] = []
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return result }
        for case let url as URL in enumerator {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            guard isDirectory else { continue }
            let hasTOC = (try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil))?
                .contains { $0.pathExtension.caseInsensitiveCompare("toc") == .orderedSame } == true
            if hasTOC {
                result.append(url)
                enumerator.skipDescendants()
            }
        }
        return result
    }

    private func runReforgedPatcher(clientDirectory: URL) throws {
        let pwsh = [
            "/opt/homebrew/bin/pwsh",
            "/usr/local/bin/pwsh",
            "/usr/bin/pwsh"
        ].first { fileManager.isExecutableFile(atPath: $0) }
        guard let pwsh else { throw AniWowContentError.powershellMissing }

        let patcherRoot = clientDirectory
            .appendingPathComponent(".portalkeeper/project-reforged/patcher", isDirectory: true)
        guard let enumerator = fileManager.enumerator(at: patcherRoot, includingPropertiesForKeys: nil),
              let script = enumerator.compactMap({ $0 as? URL })
                .first(where: { $0.lastPathComponent == "apply_patches.ps1" }) else {
            throw AniWowContentError.patcherFailed("apply_patches.ps1 was not found.")
        }
        let wow = clientDirectory.appendingPathComponent("Wow.exe")
        guard fileManager.fileExists(atPath: wow.path) else {
            throw AniWowContentError.clientNotFound
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: pwsh)
        process.currentDirectoryURL = script.deletingLastPathComponent()
        process.arguments = [
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script.path,
            "-Language", "en", "-Select", "reforged", "-Unattended",
            "-Path", wow.path
        ]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        let text = String(
            decoding: output.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        )
        let log = clientDirectory
            .appendingPathComponent(".portalkeeper/project-reforged/patcher-macos.log")
        try? text.write(to: log, atomically: true, encoding: .utf8)
        guard process.terminationStatus == 0 else {
            throw AniWowContentError.patcherFailed(
                "PowerShell exited with status \(process.terminationStatus). See \(log.path)."
            )
        }
    }

    private func dependencyFileName(_ dependency: AniWowDependency) -> String {
        URL(string: dependency.url)?.lastPathComponent ?? dependency.id + ".zip"
    }

    private func removeManagedAddonFolders(
        _ folders: [String],
        addonsRoot: URL,
        clientDirectory: URL,
        addonID: String
    ) throws {
        for folder in folders {
            let source = addonsRoot.appendingPathComponent(folder, isDirectory: true)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try backupAndRemoveAddon(source, clientDirectory: clientDirectory, addonID: addonID)
        }
    }

    private func backupAndRemoveAddon(
        _ source: URL,
        clientDirectory: URL,
        addonID: String
    ) throws {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backup = clientDirectory
            .appendingPathComponent(".portalkeeper/backups/aniwow-macos/\(stamp)/\(addonID)", isDirectory: true)
        try fileManager.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.moveItem(at: source, to: backup.appendingPathComponent(source.lastPathComponent))
    }

    private func installStateURL(clientDirectory: URL) -> URL {
        clientDirectory.appendingPathComponent(".portalkeeper/aniwow-macos-state.json")
    }

    private func loadInstallState(clientDirectory: URL) -> AniWowInstallState {
        let url = installStateURL(clientDirectory: clientDirectory)
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(AniWowInstallState.self, from: data) else {
            return AniWowInstallState()
        }
        return state
    }

    private func saveInstallState(
        clientDirectory: URL,
        mutate: (inout AniWowInstallState) -> Void
    ) {
        var state = loadInstallState(clientDirectory: clientDirectory)
        mutate(&state)
        saveInstallState(clientDirectory: clientDirectory, state: state)
    }

    private func saveInstallState(clientDirectory: URL, state: AniWowInstallState) {
        let url = installStateURL(clientDirectory: clientDirectory)
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

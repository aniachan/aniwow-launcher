import AppKit
import Foundation

let windowWidth: CGFloat = 1000
let windowHeight: CGFloat = 560
let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.8.0"

// SwiftPM's generated Bundle.module traps when its build-time path is gone.
// Resolve both the packaged Resources directory and a CLI build without trapping.
private final class AniWowBundleAnchor {}

func aniWowResourceBundle(in bundle: Bundle = .main) -> Bundle? {
    let name = "WoWSilicon-swift_WoWSiliconSwift.bundle"
    var candidates = [
        bundle.resourceURL?.appendingPathComponent(name),
        bundle.bundleURL.appendingPathComponent(name),
        bundle.executableURL?.deletingLastPathComponent().appendingPathComponent(name)
    ]
    if bundle == .main {
        candidates.append(Bundle(for: AniWowBundleAnchor.self).bundleURL.deletingLastPathComponent().appendingPathComponent(name))
    }
    return candidates.compactMap { $0.flatMap(Bundle.init(url:)) }.first
}

private let resourceBundle = aniWowResourceBundle()

func turtleIconImage() -> NSImage? {
    if let url = Bundle.main.url(forResource: "aniwow", withExtension: "icns"),
       let image = NSImage(contentsOf: url) {
        return image
    }
    if let url = Bundle.main.url(forResource: "aniwow-icon", withExtension: "png", subdirectory: "Icons"),
       let image = NSImage(contentsOf: url) {
        return image
    }
    if let url = Bundle.main.url(forResource: "aniwow-icon", withExtension: "png"),
       let image = NSImage(contentsOf: url) {
        return image
    }
    if let url = resourceBundle?.url(forResource: "aniwow-icon", withExtension: "png", subdirectory: "Icons"),
       let image = NSImage(contentsOf: url) {
        return image
    }
    if let url = resourceBundle?.url(forResource: "aniwow-icon", withExtension: "png"),
       let image = NSImage(contentsOf: url) {
        return image
    }
    if let image = NSImage(named: "aniwow-icon") ?? NSImage(named: "aniwow") {
        return image
    }
    if #available(macOS 11.0, *) {
        if let systemImage = NSImage(systemSymbolName: "tortoise.fill", accessibilityDescription: nil) {
            return systemImage
        }
    }
    return nil
}

func iconImage(for _: String) -> NSImage? {
    turtleIconImage()
}

func aniWowHeroImage() -> NSImage? {
    let urls = [
        Bundle.main.url(forResource: "aniwow-hero", withExtension: "png", subdirectory: "Icons"),
        Bundle.main.url(forResource: "aniwow-hero", withExtension: "png"),
        resourceBundle?.url(forResource: "aniwow-hero", withExtension: "png", subdirectory: "Icons"),
        resourceBundle?.url(forResource: "aniwow-hero", withExtension: "png")
    ]
    for url in urls {
        if let url, let image = NSImage(contentsOf: url) {
            return image
        }
    }
    return nil
}

func aniWowLauncherBackdrop() -> NSImage? {
    guard let url = resourceBundle?.url(forResource: "launcher-backdrop", withExtension: "png", subdirectory: "Icons") else { return nil }
    return NSImage(contentsOf: url)
}

func aniWowLauncherPromoImage() -> NSImage? {
    guard let url = resourceBundle?.url(forResource: "launcher-reforged", withExtension: "png", subdirectory: "Icons") else { return nil }
    return NSImage(contentsOf: url)
}

func aniWowBrandLogoImage() -> NSImage? {
    guard let url = resourceBundle?.url(forResource: "aniwow-crest", withExtension: "png", subdirectory: "Icons") else { return turtleIconImage() }
    return NSImage(contentsOf: url)
}

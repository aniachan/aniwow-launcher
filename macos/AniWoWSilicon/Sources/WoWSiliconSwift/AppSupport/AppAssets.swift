import AppKit
import Foundation

let windowWidth: CGFloat = 960
let windowHeight: CGFloat = 660
let minimumWindowWidth: CGFloat = 820
let minimumWindowHeight: CGFloat = 580
let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.7.0"

private let resourceBundle: Bundle? = {
    let bundleName = "WoWSilicon-swift_WoWSiliconSwift"
    if let url = Bundle.main.url(forResource: bundleName, withExtension: "bundle") {
        return Bundle(url: url)
    }
    return nil
}()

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

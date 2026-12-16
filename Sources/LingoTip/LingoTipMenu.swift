import AppKit
import ApplicationServices

final class LingoTipMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    override init() {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "LingoTip")
        item.button?.toolTip = "LingoTip · Control+T"

        let menu = NSMenu()
        let accessibility = NSMenuItem(title: "Allow Accessibility…", action: #selector(requestAccessibility), keyEquivalent: "")
        accessibility.target = self
        menu.addItem(accessibility)

        for (title, language) in [("English and Russian Language Packs…", "en"), ("French and Russian Language Packs…", "fr")] {
            let languagePacks = NSMenuItem(title: title, action: #selector(openLanguagePacks), keyEquivalent: "")
            languagePacks.target = self
            languagePacks.representedObject = language
            menu.addItem(languagePacks)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit LingoTip", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        requestAccessibility()
    }

    @objc private func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @objc private func openLanguagePacks(_ sender: NSMenuItem) {
        guard let language = sender.representedObject as? String else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--translation-probe", language]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }
}

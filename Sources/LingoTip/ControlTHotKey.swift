import AppKit
import Carbon.HIToolbox

func runControlTHotKey(
    activationPolicy: NSApplication.ActivationPolicy,
    actionDescription: String,
    showMenu: Bool = false,
    onPress: @escaping () -> Void
) -> Int32 {
    let application = NSApplication.shared
    application.setActivationPolicy(activationPolicy)

    let action = HotKeyAction(onPress)
    let eventTarget = GetApplicationEventTarget()
    var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    var eventHandler: EventHandlerRef?
    let context = Unmanaged.passUnretained(action).toOpaque()
    let installStatus = InstallEventHandler(eventTarget, handleControlT, 1, &event, context, &eventHandler)
    guard installStatus == noErr, let eventHandler else {
        return hotKeyFailure("Could not install the hotkey handler (OSStatus \(installStatus)).", showAlert: showMenu)
    }

    let hotKeyID = EventHotKeyID(signature: 0x4C54_4950, id: 1) // LTIP
    var hotKey: EventHotKeyRef?
    let registerStatus = RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(controlKey), hotKeyID, eventTarget, 0, &hotKey)
    guard registerStatus == noErr, let hotKey else {
        RemoveEventHandler(eventHandler)
        return hotKeyFailure("Could not register Control+T (OSStatus \(registerStatus)).", showAlert: showMenu)
    }

    let menu = showMenu ? LingoTipMenu() : nil
    if menu == nil {
        writeProbeLine("Control+T — \(actionDescription). Press Ctrl+C in Terminal to quit.")
    }
    withExtendedLifetime((action, menu)) {
        application.run()
        UnregisterEventHotKey(hotKey)
        RemoveEventHandler(eventHandler)
    }
    return EXIT_SUCCESS
}

private func hotKeyFailure(_ message: String, showAlert: Bool) -> Int32 {
    writeProbeLine(message, to: .standardError)
    if showAlert {
        let alert = NSAlert()
        alert.messageText = "LingoTip could not start"
        alert.informativeText = message
        alert.runModal()
    }
    return EXIT_FAILURE
}

private final class HotKeyAction {
    let perform: () -> Void

    init(_ perform: @escaping () -> Void) {
        self.perform = perform
    }
}

private let handleControlT: EventHandlerUPP = { _, _, context in
    guard let context else { return OSStatus(eventNotHandledErr) }
    Unmanaged<HotKeyAction>.fromOpaque(context).takeUnretainedValue().perform()
    return noErr
}

func writeProbeLine(_ line: String, to stream: FileHandle = .standardOutput) {
    stream.write(Data("\(line)\n".utf8))
}

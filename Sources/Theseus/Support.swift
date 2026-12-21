import AppKit
import Carbon.HIToolbox
import Foundation

// MARK: - Global hotkey (works while other apps are frontmost; no Accessibility permission needed)

final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let pressed: () -> Void
    private let released: () -> Void

    /// Default: Control-Option-Space. `pressed` runs when the keys go down, `released` when they come up.
    init(keyCode: Int = kVK_Space, modifiers: Int = controlKey | optionKey,
         pressed: @escaping () -> Void, released: @escaping () -> Void) {
        self.pressed = pressed
        self.released = released
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return noErr }
            let me = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            let up = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            DispatchQueue.main.async { up ? me.released() : me.pressed() }
            return noErr
        }, specs.count, &specs, userData, &handlerRef)
        let id = EventHotKeyID(signature: OSType(0x5448_5345), id: 1) // 'THSE'
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}

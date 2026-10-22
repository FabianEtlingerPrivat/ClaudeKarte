import Carbon.HIToolbox
import KarteCore

/// Globales Kürzel über Carbon `RegisterEventHotKey`. Braucht kein Bedienungshilfen-Recht und
/// sieht keine anderen Tasten: macOS meldet nur genau dieses Kürzel.
@MainActor
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: @MainActor () -> Void
    private static let signature: OSType = 0x4B415254 // 'KART'

    /// Ergebnis der Anmeldung; nicht `noErr`, wenn macOS das Kürzel nicht vergibt (z. B. schon belegt).
    private(set) var status: OSStatus = noErr

    init(spec: HotKeySpec, action: @escaping @MainActor () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let rc = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard rc == noErr, id.signature == GlobalHotKey.signature else { return OSStatus(eventNotHandledErr) }
            // Carbon liefert Kürzel-Ereignisse auf dem Hauptthread.
            MainActor.assumeIsolated {
                Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &type, me, &handlerRef)
        guard status == noErr else { return }
        status = RegisterEventHotKey(spec.keyCode, spec.carbonModifiers, EventHotKeyID(signature: Self.signature, id: 1),
                                     GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    var isActive: Bool { status == noErr && hotKeyRef != nil }

    // Carbon hält einen nicht zählenden Zeiger auf dieses Objekt: vor dem Freigeben abmelden.
    isolated deinit {
        unregister()
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
    }
}

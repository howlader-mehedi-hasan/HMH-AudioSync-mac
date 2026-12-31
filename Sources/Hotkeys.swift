import Carbon

// Register only the assigned combinations. No keyboard monitoring or accessibility access.
@MainActor final class MixerHotkeys {
    private var handler: EventHandlerRef?
    private var keys=[Int:EventHotKeyRef]()
    private static weak var owner: Controller?
    private static let codes=[kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,
                              kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9]
    func start(_ app:Controller) {
        Self.owner=app
        var event=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status=InstallEventHandler(GetApplicationEventTarget(),{ _,event,_ in
            var key=EventHotKeyID(signature:0,id:0)
            guard let event, GetEventParameter(event,EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,
                    nil,&key)==noErr, key.signature==0x484D4841 else { return OSStatus(eventNotHandledErr) }
            let slot=Int(key.id)
            Task { @MainActor in MixerHotkeys.owner?.runShortcut(slot) }
            return noErr
        },1,&event,nil,&handler)
        if status != noErr { handler=nil }
        app.shortcutsChanged={ [weak self,weak app] in
            if let app { self?.refresh(app) }
        }
        refresh(app)
    }
    private func refresh(_ app:Controller) {
        let slots=Set(app.library.shortcuts.keys)
        for slot in Set(keys.keys).subtracting(slots) {
            if let key=keys.removeValue(forKey:slot) { UnregisterEventHotKey(key) }
        }
        for slot in slots where handler != nil && keys[slot] == nil && (1...9).contains(slot) {
            var ref: EventHotKeyRef?
            let key=EventHotKeyID(signature:0x484D4841,id:UInt32(slot))
            if RegisterEventHotKey(UInt32(Self.codes[slot-1]),UInt32(controlKey|optionKey|cmdKey),
                                   key,GetApplicationEventTarget(),0,&ref)==noErr { keys[slot]=ref }
        }
        app.unavailableSlots=slots.subtracting(keys.keys)
    }
    func stop() {
        for ref in keys.values { UnregisterEventHotKey(ref) }
        keys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler=nil
        Self.owner=nil
    }
}

import AppKit
import SwiftUI

// The status item and the two SwiftUI presenters share the same menu and actions.
enum MixerCommand: String, CaseIterable {
    case window = "Open Mixer Window"
    case monitor = "Input Monitor"
    case login = "Open at Login"
    case sound = "Mac Sound Settings…"
    case bluetooth = "Bluetooth Settings…"
    case audio = "System Audio Permission…"
    case microphone = "Microphone Permission…"
    case guide = "বাংলা ব্যবহার নির্দেশিকা"
    case printGuide = "Open printable guide"
    case quit = "Quit HMH AudioSync"

    var startsSection: Bool { self == .sound || self == .guide || self == .quit }
}

@main @MainActor final class AudioSyncApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var item: NSStatusItem!
    private var window: NSWindow!
    private let tray=NSPopover()
    private let hotkeys=MixerHotkeys()
    private var app: Controller!
    static func main() {
        let instance=NSApplication.shared
        let delegate=AudioSyncApp()
        instance.setActivationPolicy(.accessory)
        instance.delegate=delegate
        withExtendedLifetime(delegate) { instance.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id=Bundle.main.bundleIdentifier,
           let other=NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where: { $0.processIdentifier != getpid() }) {
            other.activate(options:[])
            NSApp.terminate(nil)
            return
        }
        app=Controller()
        hotkeys.start(app)
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"waveform.circle",accessibilityDescription:"HMH AudioSync")
        app.monitorStatusChanged={ [weak self] on in
            self?.item.button?.image=NSImage(systemSymbolName:on ? "mic.circle.fill":"waveform.circle",
                accessibilityDescription:on ? "HMH AudioSync · Input Monitor on":"HMH AudioSync")
        }
        item.button?.toolTip="HMH AudioSync · Click for mixer · Right-click for settings"
        item.button?.target=self
        item.button?.action=#selector(toggle)
        item.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        let edit=NSMenu(title:"Edit")
        for (title,action,key) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle:title,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        let menu=NSMenu()
        let actions=NSMenu(title:"HMH AudioSync")
        actions.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        actions.addItem(withTitle:"Quit HMH AudioSync",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        menu.addItem(withTitle:"HMH AudioSync",action:nil,keyEquivalent:"").submenu=actions
        menu.addItem(withTitle:"Edit",action:nil,keyEquivalent:"").submenu=edit
        NSApp.mainMenu=menu
        let command: (MixerCommand) -> Void = { [weak self] command in
            self?.performCommand(command)
        }
        let host=NSHostingView(rootView:MixerView(app:app,command:command))
        host.sizingOptions=[]
        let dropdown=NSHostingController(rootView:MixerView(app:app,command:command,expand:{ [weak self] in
            self?.show(fullScreen:true)
        }))
        dropdown.sizingOptions=[]
        tray.contentViewController=dropdown
        tray.behavior = .transient
        tray.animates=false
        let h=min(652,(NSScreen.main?.visibleFrame.height ?? 760)-70)
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:440,height:h),
                        styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        window.delegate=self
        window.title="HMH AudioSync"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent=true
        window.isReleasedWhenClosed=false
        window.contentView=host
        window.contentMinSize=NSSize(width:400,height:455)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.center()
        window.setFrameAutosaveName("AudioSyncMixer")
        show()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication,hasVisibleWindows flag: Bool) -> Bool {
        if window != nil { show() }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { hotkeys.stop(); app?.stop(); app?.sharePhones(false) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    private func performCommand(_ command: MixerCommand) {
        switch command {
        case .window: show()
        case .monitor:
            if app.monitorEnabled { app.stopMonitor() }
            else if app.chosenInput != nil && !app.checkedOutputs.isEmpty && app.editable && app.solo == nil {
                app.setMonitor(true)
            } else {
                app.tab="Outputs"
                if !tray.isShown { show() }
            }
        case .login:
            app.setLogin(!app.loginRequested)
            if app.loginStatus == .requiresApproval || app.loginError != nil {
                app.tab="Mac"
                if !tray.isShown { show() }
            }
        case .sound: openSettings("com.apple.Sound-Settings.extension")
        case .bluetooth: openSettings("com.apple.BluetoothSettings")
        case .audio: openSettings("com.apple.preference.security?Privacy_ScreenCapture")
        case .microphone: openSettings("com.apple.preference.security?Privacy_Microphone")
        case .guide:
            app.guideStep=0
            app.tab="Guide"
            if !tray.isShown { show() }
        case .printGuide:
            if let guide=Bundle.main.url(forResource:"Guide-BN",withExtension:"html") {
                NSWorkspace.shared.open(guide)
            }
        case .quit: NSApp.terminate(nil)
        }
    }
    @objc private func selectCommand(_ sender: NSMenuItem) {
        if let command=MixerCommand(rawValue:sender.title) { performCommand(command) }
    }
    private func showSettings(at button: NSStatusBarButton) {
        tray.performClose(nil)
        app.refreshLogin()
        let menu=NSMenu(title:"HMH AudioSync")
        for command in MixerCommand.allCases {
            if command.startsSection { menu.addItem(.separator()) }
            let entry=menu.addItem(withTitle:command.rawValue,action:#selector(selectCommand(_:)),
                                   keyEquivalent:command == .quit ? "q":"")
            entry.target=self
            if command == .monitor { entry.state=app.monitorEnabled ? .on:.off }
            if command == .login {
                entry.state=app.loginStatus == .requiresApproval ? .mixed : (app.loginRequested ? .on:.off)
            }
        }
        let edge=button.isFlipped ? button.bounds.maxY : button.bounds.minY
        menu.popUp(positioning:nil,at:NSPoint(x:button.bounds.minX,y:edge),in:button)
    }
    @objc private func toggle() {
        guard let button=item.button else { show(); return }
        if let event=NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showSettings(at:button)
            return
        }
        if tray.isShown { tray.performClose(nil); return }
        if !window.styleMask.contains(.fullScreen) { window.orderOut(nil) }
        app.refreshLogin()
        if app.tab=="Guide" { app.tab="Outputs" }
        let available=button.window?.screen?.visibleFrame.height ?? 760
        tray.contentSize=NSSize(width:344,height:min(452,max(320,available-54)))
        tray.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        tray.contentViewController?.view.window?.makeKey()
    }
    private func show(fullScreen: Bool = false) {
        tray.performClose(nil)
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        if fullScreen && !window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }
}

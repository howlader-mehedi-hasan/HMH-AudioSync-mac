import AppKit
import SwiftUI

@main @MainActor final class AudioSyncApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var item: NSStatusItem!
    private var window: NSWindow!
    private let tray=NSPopover()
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
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"waveform.circle",accessibilityDescription:"HMH AudioSync")
        item.button?.toolTip="HMH AudioSync"
        item.button?.target=self
        item.button?.action=#selector(toggle)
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
        let help: () -> Void = {
            if let guide=Bundle.main.url(forResource:"Guide-BN",withExtension:"html") {
                NSWorkspace.shared.open(guide)
            }
        }
        let host=NSHostingView(rootView:MixerView(app:app,help:help))
        host.sizingOptions=[]
        let dropdown=NSHostingController(rootView:MixerView(app:app,help:help,openWindow:{ [weak self] in self?.show() }))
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
        window.contentMaxSize=NSSize(width:620,height:1200)
        window.center()
        window.setFrameAutosaveName("AudioSyncMixer")
        show()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication,hasVisibleWindows flag: Bool) -> Bool {
        if window != nil { show() }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { app?.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    @objc private func toggle() {
        if tray.isShown { tray.performClose(nil); return }
        guard let button=item.button else { show(); return }
        window.orderOut(nil)
        if app.tab=="Guide" { app.tab="Outputs" }
        let available=button.window?.screen?.visibleFrame.height ?? 760
        tray.contentSize=NSSize(width:448,height:min(690,max(390,available-54)))
        tray.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        tray.contentViewController?.view.window?.makeKey()
    }
    private func show() {
        tray.performClose(nil)
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
}

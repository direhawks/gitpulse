import SwiftUI
import AppKit
import CoreText

@main
struct GitPulse {
    @MainActor static func main() {
        #if SNAPSHOT
        let font:URL? = URL(fileURLWithPath:CommandLine.arguments[1]).deletingLastPathComponent().appendingPathComponent("Poppins-Bold.ttf")
        #else
        let font = Bundle.main.url(forResource:"Poppins-Bold",withExtension:"ttf")
        #endif
        if let url = font {
            CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
        }
        #if SNAPSHOT
        precondition(NSFont(name:"Poppins-Bold",size:20) != nil)
        _ = NSApplication.shared
        try! snapshot()
        #else
        if CommandLine.arguments.contains("--smoke-test") {
            precondition(font != nil && NSFont(name:"Poppins-Bold",size:20) != nil)
            precondition(Bundle.main.bundleIdentifier == "dk.direhawks.GitPulse")
            precondition(Bundle.main.url(forResource:"AppIcon",withExtension:"icns") != nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.accessory)
            let model = Model()
            model.client = "0123456789abcdefghij"
            precondition(model.valid)
            model.client = ""
            precondition(!model.valid)
            for user in ["","test","test-with-runners"] {
                if user == "test-with-runners" {
                    model.groups = [RunnerGroup(repo:"example/test",members:(1...12).map { Runner(id:$0,name:"Runner-\($0)",status:"online",busy:$0 == 1) })]
                }
                model.account = user
                let view = NSHostingView(rootView: Panel(m:model))
                let size = view.fittingSize
                precondition(size.width >= 480 && size.height > 100 && size.height < 850)
                print("Panel OK",size)
            }
            if Bundle.main.object(forInfoDictionaryKey:"GitPulseLeaf") != nil {
                try! Vault.call("probe")
                print("Signed XPC keychain round trip OK")
            }
            print("Bundle OK")
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
        #endif
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: 32)
    private let pop = NSPopover()
    private let model = Model()
    private var outsideMonitor:Any?
    private func dismiss() {
        guard pop.isShown, !model.loggingIn, pop.contentViewController?.view.window?.attachedSheet == nil else { return }
        pop.close()
    }
    func applicationDidResignActive(_ notification:Notification) { dismiss() }
    func applicationWillTerminate(_ notification:Notification) {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
    }
    func popoverDidClose(_ notification:Notification) { model.visible = false }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let edit = NSMenu(title:"Rediger")
        let root = menu.addItem(withTitle:"Rediger",action:nil,keyEquivalent:"")
        root.submenu = edit
        edit.addItem(withTitle:"Klip",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"Kopiér",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"Sæt ind",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"Vælg alt",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        NSApp.mainMenu = menu
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
        item.button?.target = self
        item.button?.action = #selector(toggle)
        pop.delegate = self
        pop.behavior = .transient
        model.pin = { [weak self] waiting in
            self?.pop.behavior = waiting ? .applicationDefined : .transient
        }
        pop.contentViewController = NSHostingController(rootView: Panel(m:model))
        model.indicator = { [weak self] color in self?.update(color) }
        update(.labelColor)
        model.restore()
    }
    @objc func toggle() {
        guard let button = item.button else { return }
        if pop.isShown { pop.performClose(nil); return }
        NSApp.activate(ignoringOtherApps:true)
        pop.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        pop.contentViewController?.view.window?.makeKey()
        model.visible = true
        model.refresh()
    }
    func update(_ color:NSColor) {
        let image = NSImage(size:NSSize(width:26,height:20),flipped:true) { _ in
            color.setStroke()
            let line = NSBezierPath()
            line.lineWidth = 2
            line.lineJoinStyle = .round
            line.move(to:NSPoint(x:5,y:12))
            for p in [NSPoint(x:10,y:12),NSPoint(x:13,y:4),NSPoint(x:17,y:16),NSPoint(x:19,y:12),NSPoint(x:21,y:12)] { line.line(to:p) }
            line.move(to:NSPoint(x:7,y:7))
            line.curve(to:NSPoint(x:10,y:12),controlPoint1:NSPoint(x:7,y:10),controlPoint2:NSPoint(x:8,y:11))
            for p in [NSPoint(x:3,y:12),NSPoint(x:7,y:5),NSPoint(x:23,y:12)] {
                line.appendOval(in:NSRect(x:p.x-2,y:p.y-2,width:4,height:4))
            }
            line.stroke()
            return true
        }
        image.isTemplate = color == .labelColor
        item.button?.image = image
        item.button?.toolTip = "GitPulse · " + model.repo
    }
}

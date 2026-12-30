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
            let status = AppDelegate()
            status.verifyStatusItemGeometry()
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
    private let item = NSStatusBar.system.statusItem(withLength: 18)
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
        let edit = NSMenu(title:"Edit")
        let root = menu.addItem(withTitle:"Edit",action:nil,keyEquivalent:"")
        root.submenu = edit
        edit.addItem(withTitle:"Cut",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"Copy",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"Paste",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"Select All",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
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
    func verifyStatusItemGeometry() {
        defer { NSStatusBar.system.removeStatusItem(item) }
        update(.labelColor)
        precondition(item.length == 18)
        precondition(item.button?.image?.size == NSSize(width:18,height:18))
        precondition(item.button?.imageScaling == .scaleNone)
    }
    func update(_ color:NSColor) {
        let image = NSImage(size:NSSize(width:18,height:18),flipped:true) { _ in
            color.setStroke()
            let ring = NSBezierPath(ovalIn:NSRect(x:2,y:2,width:14,height:14))
            ring.lineWidth = 1.9
            ring.stroke()
            let line = NSBezierPath()
            line.lineWidth = 1.6
            line.lineJoinStyle = .round
            line.lineCapStyle = .round
            line.move(to:NSPoint(x:4.6,y:9))
            for p in [NSPoint(x:6.6,y:9),NSPoint(x:8,y:6),NSPoint(x:10,y:12),
                      NSPoint(x:11.4,y:9),NSPoint(x:13.5,y:9)] { line.line(to:p) }
            line.stroke()
            return true
        }
        image.isTemplate = color == .labelColor
        item.button?.imageScaling = .scaleNone
        item.button?.image = image
        item.button?.toolTip = "GitPulse · " + model.repo
    }
}

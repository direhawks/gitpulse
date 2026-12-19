import SwiftUI
import AppKit

@main
struct GitPulse {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--smoke-test") {
            precondition(Bundle.main.bundleIdentifier == "dk.direhawks.GitPulse")
            precondition(Bundle.main.url(forResource:"AppIcon",withExtension:"icns") != nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.accessory)
            let model = Model()
            for user in ["","test"] {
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
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: 32)
    private let pop = NSPopover()
    private let model = Model()
    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(toggle)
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

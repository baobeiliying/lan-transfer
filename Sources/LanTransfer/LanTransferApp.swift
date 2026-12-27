import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !AppModel.shared.canQuitNow() else { return .terminateNow }
        // 窗口缩在程序坞里时先放出来，不然看不到问的那句话
        let window = WindowCloseGuard.mainWindow
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        return .terminateCancel
    }
}

@main
struct LanTransferApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("局域快传", id: "main") {
            ContentView().environmentObject(model)
        }
        .defaultSize(width: 800, height: 680)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于局域快传") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .version: "", // 只显示“版本 1.2”，不带内部编号
                        .credits: NSAttributedString(
                            string: "同一个 WiFi 里，把文件传到平板。",
                            attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor]),
                    ])
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("添加文件…") { model.pickFiles() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .undoRedo) {
                Button(model.undoTitle) { model.undo() }.keyboardShortcut("z").disabled(!model.canUndo)
                Button(model.redoTitle) { model.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
            }
            CommandGroup(replacing: .pasteboard) {
                Button("拷贝地址") { model.copyAddress() }.keyboardShortcut("c").disabled(model.address == nil)
                Button("粘贴文件") { model.paste() }.keyboardShortcut("v")
                Divider()
                Button("移除所选文件") { if let s = model.selection { model.remove(s) } }
                    .keyboardShortcut(.delete, modifiers: []).disabled(model.selection == nil)
            }
            CommandGroup(replacing: .help) { HelpMenuItem() }
        }

        Window("使用说明", id: "help") { HelpView() }
            .windowResizability(.contentSize)
            .commandsRemoved()
    }
}

/// 关窗口等于退出：交给 applicationShouldTerminate 统一判断要不要先问一句。
struct WindowCloseGuard: NSViewRepresentable {
    static weak var mainWindow: NSWindow?
    private static let proxy = Proxy()

    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) { Self.attach(view.window) }

    private static func attach(_ window: NSWindow?) {
        guard let window, window.delegate !== proxy else { return }
        mainWindow = window
        proxy.original = window.delegate
        window.delegate = proxy
    }

    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            WindowCloseGuard.attach(window)
        }
    }

    /// 只接管“要不要关”，其余的照旧交给系统原来的处理
    private final class Proxy: NSObject, NSWindowDelegate {
        weak var original: NSWindowDelegate?

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return false
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }
    }
}

import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct LanTransferApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("局域快传", id: "main") {
            ContentView().environmentObject(model)
        }
        .defaultSize(width: 800, height: 580)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("添加文件…") { model.pickFiles() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .pasteboard) {
                Button("拷贝地址") { model.copyAddress() }.keyboardShortcut("c").disabled(model.address == nil)
                Button("粘贴文件") { model.paste() }.keyboardShortcut("v")
                Divider()
                Button("移除所选文件") { if let s = model.selection { model.remove(s) } }
                    .keyboardShortcut(.delete, modifiers: []).disabled(model.selection == nil)
            }
            CommandGroup(replacing: .undoRedo) {}
            CommandGroup(replacing: .help) {}
        }
    }
}

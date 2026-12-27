import SwiftUI

struct HelpMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("局域快传使用说明") { openWindow(id: "help") }.keyboardShortcut("?")
    }
}

struct HelpView: View {
    var body: some View {
        Form {
            Section("怎么用") {
                step(1, "添加文件", "把文件拖进窗口；或点右上角的 ＋；或在访达里按 ⌘C，回来按 ⌘V。原文件不会动。")
                step(2, "打开开关", "窗口里会出现二维码和地址。")
                step(3, "平板扫码下载", "平板连上同一个 WiFi，扫码，点“下载”，下载完点开安装。")
                step(4, "关掉开关", "没有密码，同一个网络里的人都能下载，用完记得关。")
            }
            Section("遇到问题") {
                question("平板打不开网页", "看平板和 Mac 是不是同一个 WiFi，访客网络不行。Mac 换过 WiFi 的话，要重新扫码。")
                question("提示“未知来源”或“可能有害”", "安装包不是从应用商店来的都会这样提示。确认是自己放进去的文件，选“允许”或“保留”。")
                question("提示签名不一致，装不上", "平板上已有的旧版和这个安装包不是同一个签名。先别急着卸载旧版，里面的设置和绑定可能会丢。")
                question("下载中断了", "在平板上重新点一次“下载”。")
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 650)
    }

    private func step(_ n: Int, _ title: String, _ detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) { Text(title).fontWeight(.medium); Text(detail).foregroundStyle(Color.note) }
        } icon: { Image(systemName: "\(n).circle.fill").foregroundStyle(.tint) }
        .accessibilityElement(children: .combine)
    }

    private func question(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(title).fontWeight(.medium); Text(detail).foregroundStyle(Color.note) }
            .accessibilityElement(children: .combine)
    }
}

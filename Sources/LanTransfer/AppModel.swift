import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var files: [SharedFile] = []
    @Published private(set) var isOn = false
    @Published private(set) var starting = false
    @Published private(set) var addresses: [LocalAddress] = []
    @Published private(set) var live = FileServer.Snapshot()
    @Published private(set) var adding = 0
    @Published private(set) var notice: String?
    @Published private(set) var qr: CGImage?
    @Published var chosenIP = "" { didSet { refresh() } }
    @Published var selection: SharedFile.ID?
    @Published var problem: String?
    @Published var confirmStop = false

    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private let server = FileServer()
    private let folder: URL
    private var timer: Timer?
    private var qrText = ""
    private var awake: NSObjectProtocol?
    private var noticeCount = 0

    init() {
        let env = ProcessInfo.processInfo.environment
        let base = env["LANTRANSFER_HOME"].map { URL(fileURLWithPath: $0) } // 自动测试用
            ?? URL.applicationSupportDirectory.appending(path: "LanTransfer")
        folder = base.appending(path: "files")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            problem = "没法建立存放文件的文件夹：\(error.localizedDescription)"
        }
        removeLeftovers()
        reload()
        refresh()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common) // 拖动窗口、打开菜单时也照样更新
        timer = t
        if env["LANTRANSFER_AUTOSTART"] != nil { turnOn() }
    }

    // MARK: 状态

    var address: String? {
        guard isOn, let port = live.port, let ip = currentIP else { return nil }
        return "\(ip):\(port)"
    }

    var currentIP: String? {
        addresses.first { $0.ip == chosenIP }?.ip ?? addresses.first?.ip
    }

    var busy: Bool { live.transfers.contains { $0.state == .active } }
    var canTurnOn: Bool { !files.isEmpty && !addresses.isEmpty && !starting }

    var statusText: String {
        if addresses.isEmpty { return "这台 Mac 没有连网络，先连上 WiFi" }
        if !isOn { return starting ? "正在打开…" : files.isEmpty ? "先添加文件" : "已关闭" }
        if busy { return "正在下载" }
        if !live.transfers.isEmpty, live.transfers.allSatisfy({ $0.state == .done }) { return "下载完成，不用了就关掉" }
        if !live.devices.isEmpty { return "平板已连上（\(live.devices.joined(separator: "、"))）" }
        return "已开启，等平板连接"
    }

    private func refresh() {
        let nowAddresses = LocalNetwork.addresses()
        if nowAddresses != addresses { addresses = nowAddresses }
        let snap = server.snapshot()
        if snap != live { live = snap }
        if isOn, snap.port == nil {
            setOff()
            problem = "传输意外停止了，请重新打开开关。"
        }
        let text = address.map { "http://\($0)" } ?? ""
        if text != qrText {
            qrText = text
            qr = text.isEmpty ? nil : Self.makeQR(text)
        }
    }

    // MARK: 开关

    func setSharing(_ on: Bool) {
        if on { turnOn() } else if busy { confirmStop = true } else { turnOff() }
    }

    private func turnOn() {
        guard !isOn, !starting else { return }
        starting = true
        server.start { result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.starting = false
                    switch result {
                    case .success:
                        self.isOn = true
                        // 开着的时候不让 Mac 自动睡眠，也不让系统给后台软件降速
                        self.awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "正在给平板传文件")
                    case .failure(let e):
                        self.problem = "打不开传输：\(e.localizedDescription)"
                    }
                    self.refresh()
                }
            }
        }
    }

    func turnOff() {
        server.stop()
        setOff()
        refresh()
    }

    private func setOff() {
        isOn = false
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    // MARK: 文件

    func pickFiles() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.prompt = "添加"
        p.message = "选择要传到平板的文件"
        if p.runModal() == .OK { add(p.urls) }
    }

    func paste() {
        let found = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if found.isEmpty { say("没有复制文件。先在访达里选中文件，按 ⌘C") } else { add(found) }
    }

    func add(_ urls: [URL]) {
        let usable = urls.filter { u in
            u.isFileURL && (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true
        }
        if usable.count < urls.count { problem = "不能添加整个文件夹，请选里面的文件。" }
        guard !usable.isEmpty else { return }
        let folder = folder
        adding += 1
        Task {
            let result = await Task.detached { Self.copy(usable, into: folder) }.value
            adding -= 1
            reload()
            if let e = result.error { problem = e } else if result.replaced > 0 { say("同名文件已换成新的") }
        }
    }

    /// 复制一份再用，原文件不动。先复制成临时文件，完整了再换上。
    nonisolated private static func copy(_ urls: [URL], into folder: URL) -> (replaced: Int, error: String?) {
        let fm = FileManager.default
        var replaced = 0
        for u in urls {
            let temp = folder.appending(path: ".part-" + UUID().uuidString)
            let target = folder.appending(path: u.lastPathComponent)
            do {
                try fm.copyItem(at: u, to: temp)
                try fm.setAttributes([.modificationDate: Date(), .posixPermissions: 0o644], ofItemAtPath: temp.path)
                if fm.fileExists(atPath: target.path) {
                    _ = try fm.replaceItemAt(target, withItemAt: temp)
                    replaced += 1
                } else {
                    try fm.moveItem(at: temp, to: target)
                }
            } catch {
                try? fm.removeItem(at: temp)
                return (replaced, "“\(u.lastPathComponent)”没有添加成功：\(error.localizedDescription)")
            }
        }
        return (replaced, nil)
    }

    func remove(_ name: SharedFile.ID) {
        do { try FileManager.default.removeItem(at: folder.appending(path: name)) } catch {
            problem = "移除不了：\(error.localizedDescription)"
        }
        reload()
    }

    private func removeLeftovers() {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for u in all where u.lastPathComponent.hasPrefix(".part-") { try? FileManager.default.removeItem(at: u) }
    }

    private func reload() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        files = all.compactMap { u -> SharedFile? in
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true else { return nil }
            return SharedFile(name: u.lastPathComponent, size: Int64(v.fileSize ?? 0), modified: v.contentModificationDate ?? .now, url: u)
        }.sorted { $0.modified > $1.modified }
        server.setFiles(files)
    }

    // MARK: 其他

    func copyAddress() {
        guard let address else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("http://\(address)", forType: .string)
        say("地址已拷贝")
    }

    func say(_ text: String) {
        noticeCount += 1
        let mine = noticeCount
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if noticeCount == mine { notice = nil }
        }
    }

    private static func makeQR(_ text: String) -> CGImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let image = f.outputImage else { return nil }
        return CIContext().createCGImage(image, from: image.extent)
    }
}

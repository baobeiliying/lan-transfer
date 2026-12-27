import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var dropping = false

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .frame(minWidth: 250)
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 250, ideal: 260, max: 360)
        } detail: {
            Group {
                if model.files.isEmpty && !model.isOn { EmptyState() } else { SharingView() }
            }
            .navigationTitle("局域快传")
            .toolbar { UnifiedToolbarAnchor() }
            .toolbarBackground(.hidden, for: .windowToolbar)
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        }
        .frame(minWidth: 760, minHeight: 520)
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { dropping = $0 }
        .overlay { if dropping { DropHint() } }
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Text(notice).padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.regularMaterial, in: .capsule).shadow(radius: 6, y: 2)
                    .padding(.bottom, 40).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: dropping)
        .animation(.easeOut(duration: 0.2), value: model.notice)
        .alert("局域快传", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("好") {}
        } message: { Text(model.problem ?? "") }
        .confirmationDialog("平板还在下载，确定要停止吗？", isPresented: $model.confirmStop) {
            Button("停止传输", role: .destructive) { model.turnOff() }
            Button("继续传", role: .cancel) {}
        } message: { Text("停止后，没下完的文件要在平板上重新下载。") }
    }

    private var footer: some View {
        HStack {
            Text("关掉窗口，传输也会一起停止")
            Spacer()
            Text("版本 \(model.version)")
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(.background)
    }
}

private extension View {
    /// 不要系统在标题栏下面垫的那层底色，左栏从上到下一个颜色
    @ViewBuilder func plainTopEdge() -> some View {
        if #available(macOS 26, *) { scrollEdgeEffectHidden(true, for: .top) } else { self }
    }
}

/// 工具栏里要有东西，系统才会用大标题栏、让左栏一直通到窗口顶部；这里放一个看不见的。
private struct UnifiedToolbarAnchor: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26, *) {
            ToolbarItem(placement: .primaryAction) { anchor }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .primaryAction) { anchor }
        }
    }
    private var anchor: some View { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
}

// MARK: 左边：文件

private struct Sidebar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(selection: $model.selection) {
            Section("要传的文件") {
                ForEach(model.files) { FileRow(file: $0) }
                if model.adding > 0 {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("正在添加…") }.foregroundStyle(.secondary)
                } else if model.files.isEmpty {
                    Text("还没有文件").foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden) // 列表不垫底色，左栏从上到下一个颜色
        .plainTopEdge()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { model.pickFiles() } label: {
                Label("添加文件…", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).padding(.horizontal, 18).padding(.vertical, 14)
        }
    }
}

private struct FileRow: View {
    @EnvironmentObject private var model: AppModel
    let file: SharedFile
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            DocumentIcon(text: file.ext)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).lineLimit(2).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
                Text(file.sizeText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button { model.remove(file.id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                .buttonStyle(.plain).opacity(hovering ? 1 : 0)
                .help("移除，不影响原文件").accessibilityLabel("移除 \(file.name)")
        }
        .padding(.vertical, 4)
        .onHover { hovering = $0 }
        .help(file.name)
        .contextMenu { Button("移除") { model.remove(file.id) } }
    }
}

private struct DocumentIcon: View {
    let text: String
    var body: some View {
        Image(systemName: "doc")
            .resizable().scaledToFit().fontWeight(.light)
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 36)
            .overlay { Text(text).font(.system(size: 8, weight: .bold)).foregroundStyle(.tint).offset(y: 5) }
            .accessibilityHidden(true)
    }
}

// MARK: 右边：还没有文件

private struct EmptyState: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 120, height: 120).accessibilityHidden(true)
            Text("把 APK 拖到这里").font(.title.weight(.semibold))
            Text("平板和 Mac 连同一个 WiFi，扫码就能下载").foregroundStyle(.secondary)
            Button("选择文件…") { model.pickFiles() }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 12)
            HStack(alignment: .top, spacing: 28) {
                step(1, "添加文件"); step(2, "打开开关"); step(3, "平板扫码下载")
            }
            .padding(.top, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text("\(n)").font(.callout.weight(.semibold)).frame(width: 24, height: 24).background(.quaternary, in: .circle)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: 右边：开关、二维码、下载情况

private struct SharingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { model.isOn }, set: { model.setSharing($0) })) {
                    Text("允许平板下载")
                    Text(model.statusText)
                }
                .toggleStyle(.switch).controlSize(.large)
                .disabled(!model.isOn && !model.canTurnOn)
            }
            Section { connection }
            if !model.live.transfers.isEmpty {
                Section("下载情况") { ForEach(model.live.transfers) { TransferRow(item: $0) } }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var connection: some View {
        if let address = model.address, let qr = model.qr {
            HStack(spacing: 22) {
                Image(decorative: qr, scale: 1).interpolation(.none).resizable()
                    .frame(width: 164, height: 164).padding(10)
                    .background(.white, in: .rect(cornerRadius: 12))
                    .accessibilityElement().accessibilityLabel("下载地址二维码")
                VStack(alignment: .leading, spacing: 4) {
                    Text("用平板扫码").font(.title3.weight(.semibold))
                    Text("或在平板浏览器里输入这个地址").foregroundStyle(.secondary)
                    HStack {
                        Text(address).font(.system(.title3, design: .monospaced).weight(.semibold)).textSelection(.enabled)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 4)
                        Button("拷贝") { model.copyAddress() }
                    }
                    .padding(.vertical, 8)
                    if model.addresses.count > 1 {
                        Picker("网络", selection: Binding(get: { model.currentIP ?? "" }, set: { model.chosenIP = $0 })) {
                            ForEach(model.addresses) { Text("\($0.label)  \($0.ip)").tag($0.ip) }
                        }
                    }
                    Text("平板要和这台 Mac 连同一个网络").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 8)
        } else {
            VStack(spacing: 6) {
                Image(systemName: model.addresses.isEmpty ? "wifi.slash" : "qrcode")
                    .font(.system(size: 44, weight: .light)).foregroundStyle(.tertiary).padding(.bottom, 6)
                Text(model.addresses.isEmpty ? "没有连上网络" : "打开后，这里显示二维码").font(.headline)
                Text(model.addresses.isEmpty ? "连上 WiFi 后，这里会自动恢复" : "关着的时候，平板访问不到这台 Mac").foregroundStyle(.secondary)
                if !model.isOn, !model.addresses.isEmpty {
                    Button("开启") { model.setSharing(true) }
                        .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 10).disabled(!model.canTurnOn)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200)
        }
    }
}

private struct TransferRow: View {
    let item: TransferInfo

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon.0).font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, icon.1)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(result).monospacedDigit().foregroundStyle(item.state == .active ? .primary : .secondary)
                }
                Text(item.state == .broken ? "在平板上重新点下载就行 · \(item.ip)" : "平板 \(item.ip)").font(.caption).foregroundStyle(.secondary)
                if item.state == .active { ProgressView(value: item.fraction) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var icon: (String, Color) {
        switch item.state {
        case .active: ("arrow.down.circle.fill", .accentColor)
        case .done: ("checkmark.circle.fill", .green)
        case .broken: ("exclamationmark.circle.fill", .orange)
        }
    }

    private var result: String {
        switch item.state {
        case .active: "\(Int((item.fraction * 100).rounded()))%"
        case .done: "下载完成"
        case .broken: "中断了"
        }
    }
}

private struct DropHint: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background.opacity(0.96)).ignoresSafeArea()
            RoundedRectangle(cornerRadius: 16).strokeBorder(.tint, style: .init(lineWidth: 2, dash: [8, 6])).padding(14)
            Text("松手就放进来").font(.title2.weight(.semibold))
        }
        .allowsHitTesting(false)
    }
}

#!/usr/bin/env python3
"""在真的 Mac 上打开打包好的软件，走一遍全部流程并截图。只给自动编译用。"""
import hashlib, os, shutil, socket, subprocess, sys, time, urllib.error, urllib.parse, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "dist/局域快传.app"
OUT = ROOT / "dist/shots"; OUT.mkdir(parents=True, exist_ok=True)
HOME = Path("/tmp/lt-home"); FILES = HOME / "files"
APK = "A8_test_V1.0_fix.apk"; ODD = "测试 文件#1 100%&<b>.apk"
fails = []

def check(name, ok, extra=""):
    print(("通过  " if ok else "失败  ") + name, extra, flush=True)
    if not ok: fails.append(name)

def sh(*a, **k): return subprocess.run(a, capture_output=True, text=True, **k)
def osa(s):
    r = sh("osascript", "-e", s)
    if r.returncode: print("   osascript:", r.stderr.strip())
    return r.stdout.strip() if r.returncode == 0 else None
def running(): return sh("pgrep", "-x", "LanTransfer").returncode == 0
def wait(f, s=12):
    end = time.time() + s
    while time.time() < end:
        try:
            if f(): return True
        except Exception: pass
        time.sleep(.25)
    return False

def launch(auto=False):
    a = ["open", "-n", "--env", f"LANTRANSFER_HOME={HOME}"]
    if auto: a += ["--env", "LANTRANSFER_AUTOSTART=1"]
    a.append(str(APP))
    r = sh(*a); print("   open:", r.returncode, r.stderr.strip())
    wait(running); time.sleep(2.5)
    osa('tell application "System Events" to set frontmost of process "LanTransfer" to true'); time.sleep(.6)

def quit_app():
    sh("pkill", "-x", "LanTransfer"); wait(lambda: not running(), 5)

def window_id():
    code = '''import CoreGraphics
for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]] {
  if (w[kCGWindowOwnerName as String] as? String ?? "").contains("局域快传") || (w[kCGWindowOwnerName as String] as? String) == "LanTransfer",
     (w[kCGWindowLayer as String] as? Int) == 0 { print(w[kCGWindowNumber as String]!); break }
}'''
    p = Path("/tmp/wid.swift")
    if not Path("/tmp/wid").exists():
        p.write_text(code); print(sh("swiftc", str(p), "-o", "/tmp/wid").stderr[-500:])
    return sh("/tmp/wid").stdout.strip()

def shot(name):
    w = window_id()
    r = sh("screencapture", "-x", *(["-o", "-l", w] if w else []), str(OUT / f"{name}.png"))
    print("   截图", name, "窗口", w or "没找到，截全屏", r.stderr.strip())

def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.connect(("192.0.2.1", 9)); return s.getsockname()[0]
IP = lan_ip(); print("本机地址", IP)
def base(p=8000): return f"http://{IP}:{p}"
def get(path, headers={}, p=8000, method="GET"):
    try:
        with urllib.request.urlopen(urllib.request.Request(base(p) + path, headers=headers, method=method), timeout=20) as r:
            return r.status, dict(r.headers), r.read()
    except urllib.error.HTTPError as e: return e.code, dict(e.headers), e.read()
def up(p=8000):
    try: return get("/rev", p=p)[0] == 200
    except Exception: return False
sha = lambda b: hashlib.sha1(b).hexdigest()

shutil.rmtree(HOME, ignore_errors=True); FILES.mkdir(parents=True)
data = os.urandom(48_600_000)
src = Path("/tmp/lt-src"); shutil.rmtree(src, ignore_errors=True); src.mkdir()

# 1 刚打开
launch(); check("能打开", running()); shot("1_刚打开"); check("默认是关着的", not up())

# 2 粘贴添加
(src / "pasted.apk").write_bytes(b"p" * 5000)
osa(f'set the clipboard to (POSIX file "{src}/pasted.apk")')
osa('tell application "System Events" to keystroke "v" using command down')
check("Command+V 粘贴添加", wait(lambda: (FILES / "pasted.apk").read_bytes() == b"p" * 5000, 6))
check("原文件还在", (src / "pasted.apk").exists())
quit_app(); (FILES / "pasted.apk").unlink(missing_ok=True)

# 3 放好文件，关着
(FILES / APK).write_bytes(data); launch(); shot("2_放入文件")
Path("/tmp/ax.swift").write_text('''import AppKit
import ApplicationServices
let args = CommandLine.arguments
guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "局域快传" || $0.executableURL?.lastPathComponent == "LanTransfer" }) else { print("软件没在运行"); exit(1) }
func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; AXUIElementCopyAttributeValue(e, n as CFString, &v); return v }
func words(_ e: AXUIElement) -> String { ["AXTitle", "AXDescription", "AXValue", "AXIdentifier"].compactMap { attr(e, $0).map { "\\($0)" } }.joined(separator: "|") }
func frame(_ e: AXUIElement) -> CGRect { var p = CGPoint.zero, s = CGSize.zero
  if let v = attr(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
  if let v = attr(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
  return CGRect(origin: p, size: s) }
var all: [(AXUIElement, String, String)] = []
func walk(_ e: AXUIElement, _ depth: Int) { if depth > 40 { return }
  all.append((e, attr(e, "AXRole") as? String ?? "", words(e)))
  for c in attr(e, "AXChildren") as? [AXUIElement] ?? [] { walk(c, depth + 1) } }
let root = AXUIElementCreateApplication(app.processIdentifier)
for _ in 0..<8 { all = []; for w in attr(root, "AXWindows") as? [AXUIElement] ?? [] { walk(w, 0) }
  if args[1] == "dump" || all.contains(where: { $0.1 == args[1] && (args.count < 3 || $0.2.contains(args[2])) }) { break }; usleep(400000) }
if args[1] == "dump" { for a in all { print(a.1, a.2, frame(a.0)) }; exit(0) }
guard let hit = all.first(where: { $0.1 == args[1] && (args.count < 3 || $0.2.contains(args[2])) }) else { print("没找到，共", all.count, "个控件", AXIsProcessTrusted()); exit(1) }
let f = frame(hit.0), at = CGPoint(x: f.midX, y: f.midY)
for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap); usleep(120000) }
print("点了", hit.2, f)''')
print(sh("swiftc", "/tmp/ax.swift", "-o", "/tmp/ax").stderr[-600:])
def press(role, words=()):
    """找到控件，用鼠标点一下"""
    return sh("/tmp/ax", role, *words).stdout.strip()
print(sh("/tmp/ax", "dump").stdout[:3500])
print("  ", press("AXButton", ["开启"])); check("点“开启”能打开", wait(up, 6)); time.sleep(.8)
print("  ", press("AXCheckBox")); check("点开关能关闭", wait(lambda: not up(), 6)); time.sleep(.8)
print("  ", press("AXCheckBox")); check("再点开关能打开", wait(up, 6)); time.sleep(.8)
c = subprocess.Popen(["curl", "-s", "--limit-rate", "3M", "-o", "/tmp/part0", base() + "/d/" + APK]); time.sleep(3)
print("  ", press("AXCheckBox")); time.sleep(1.5); check("下载中关闭会先问一句", up()); sh("screencapture", "-x", str(OUT / "9_下载中关闭.png"))
print("  ", press("AXButton", ["停止传输"])); check("确认后停止", wait(lambda: not up(), 5) and c.wait() != 0)
quit_app(); check("退出后就访问不到", not up())

# 3b 从桌面拖文件进来
desk = Path.home() / "Desktop/drag.apk"; desk.write_bytes(b"d" * 9000); (FILES / APK).unlink(); time.sleep(2)
launch(); osa('tell application "System Events" to tell process "LanTransfer" to set position of window 1 to {60, 60}'); time.sleep(1)
pos = osa('tell application "Finder" to get desktop position of file "drag.apk" of desktop'); print("   桌面图标位置", pos)
if pos:
    x, y = [int(v) for v in pos.split(",")]
    Path("/tmp/drag.swift").write_text('''import CoreGraphics
import Foundation
let a = CommandLine.arguments.dropFirst().map { Double($0)! }
func send(_ t: CGEventType, _ x: Double, _ y: Double) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)!.post(tap: .cghidEventTap); usleep(25000) }
send(.mouseMoved, a[0], a[1]); usleep(300000); send(.leftMouseDown, a[0], a[1]); usleep(500000)
for i in 1...60 { let f = Double(i) / 60; send(.leftMouseDragged, a[0] + (a[2] - a[0]) * f, a[1] + (a[3] - a[1]) * f) }
if a.count > 4 { usleep(UInt32(a[4] * 1e6)) }
send(.leftMouseDragged, a[2] + 2, a[3] + 2); usleep(400000); send(.leftMouseUp, a[2] + 2, a[3] + 2); usleep(500000)''')
    print(sh("swiftc", "/tmp/drag.swift", "-o", "/tmp/drag").stderr[-300:])
    for where, tx, ty in (("右边", 600, 350), ("左边栏", 180, 400)):
        (FILES / "drag.apk").unlink(missing_ok=True)
        d = subprocess.Popen(["/tmp/drag", str(x), str(y), str(tx), str(ty), "3"]); time.sleep(4.2)
        sh("screencapture", "-x", str(OUT / f"10_拖到{where}.png")); d.wait()
        check(f"从桌面拖到{where}", wait(lambda: (FILES / "drag.apk").read_bytes() == b"d" * 9000, 6)); time.sleep(1)
        quit_app(); (FILES / "drag.apk").unlink(missing_ok=True); launch()
        osa('tell application "System Events" to tell process "LanTransfer" to set position of window 1 to {60, 60}'); time.sleep(1)
else: check("拿到桌面图标位置", False)
quit_app(); desk.unlink(); (FILES / APK).write_bytes(data)

# 3c 移除、撤销、重做
key = lambda k, mods="command down": osa(f'tell application "System Events" to keystroke "{k}" using {{{mods}}}')
launch(); there = lambda: (FILES / APK).exists()
print("  ", press("AXStaticText", [APK])); time.sleep(.5)
osa('tell application "System Events" to key code 51'); check("按删除键移除文件", wait(lambda: not there(), 4)); shot("11_移除后")
key("z"); check("Command+Z 撤销", wait(there, 4) and (FILES / APK).stat().st_size == len(data))
key("z", "command down, shift down"); check("重做", wait(lambda: not there(), 4))
key("z"); check("再撤销", wait(there, 4))

# 3d 右上角的 ＋，在选文件窗口里真的选一个
(src / "picked.apk").write_bytes(b"k" * 6000)
print("  ", press("AXButton", ["添加文件"])); time.sleep(2); sh("screencapture", "-x", str(OUT / "12_选文件窗口.png"))
key("g", "command down, shift down"); time.sleep(1.2)
osa(f'tell application "System Events" to keystroke "{src}/picked.apk"'); time.sleep(1)
osa('tell application "System Events" to key code 36'); time.sleep(1.5); osa('tell application "System Events" to key code 36')
check("点 ＋ 选文件添加", wait(lambda: (FILES / "picked.apk").read_bytes() == b"k" * 6000, 6)); (FILES / "picked.apk").unlink(missing_ok=True)

# 3e 拖文件夹会说明原因；关于；帮助
osa(f'set the clipboard to (POSIX file "{src}")'); key("v"); time.sleep(1.2)
check("添加文件夹时弹窗写明原因", "不能添加整个文件夹" in sh("/tmp/ax", "dump").stdout); sh("screencapture", "-x", str(OUT / "13_弹窗.png"))
osa('tell application "System Events" to key code 36'); time.sleep(1)
def menu(top, item): return osa(f'tell application "System Events" to tell process "LanTransfer" to click menu item "{item}" of menu "{top}" of menu bar 1')
def menu_n(n, item): return osa(f'tell application "System Events" to tell process "LanTransfer" to click menu item "{item}" of menu 1 of menu bar item {n} of menu bar 1')
menu_n(2, "关于局域快传"); time.sleep(1.5); d = sh("/tmp/ax", "dump").stdout
check("版本号在“关于”里", "1.2" in d, [l for l in d.splitlines() if "1.2" in l][:2]); sh("screencapture", "-x", str(OUT / "14_关于.png")); key("w"); time.sleep(.8)
check("关掉“关于”，软件还在", running())
last = osa('tell application "System Events" to tell process "LanTransfer" to count menu bar items of menu bar 1')
menu_n(last, "局域快传使用说明"); time.sleep(1.8); check("使用说明能打开", "平板打不开网页" in sh("/tmp/ax", "dump").stdout); sh("screencapture", "-x", str(OUT / "15_使用说明.png")); key("w"); time.sleep(.8)
check("关掉使用说明，软件还在", running())
check("窗口里不再显示版本号", "版本" not in sh("/tmp/ax", "dump").stdout)
quit_app()

# 3f 网络变化：临时加一个地址再去掉
launch(auto=True); wait(up)
card = sh("sh", "-c", "route -n get default | awk '/interface:/{print $2}'").stdout.strip()
sh("sudo", "ifconfig", card, "alias", "192.168.77.5", "255.255.255.0"); time.sleep(2)
two = sh("/tmp/ax", "dump").stdout; check("多了一个网络，出现选择框", "AXPopUpButton" in two); shot("16_两个网络")
sh("sudo", "ifconfig", card, "-alias", "192.168.77.5"); time.sleep(2)
check("网络没了，选择框自动消失", "AXPopUpButton" not in sh("/tmp/ax", "dump").stdout and up()); quit_app()

# 4 打开后下载
(FILES / ODD).write_bytes(b"x" * 7000); launch(auto=True)
check("端口 8000 可以访问", wait(up)); time.sleep(1); shot("3_已开启")
st, h, page = get("/"); page = page.decode()
check("平板网页", st == 200 and APK in page and "测试 文件#1" in page and "<b>.apk" not in page)
enc = lambda n: "/d/" + urllib.parse.quote(n)
t0 = time.time(); st, h, b = get(enc(APK)); dt = time.time() - t0
check("下载内容一致", st == 200 and sha(b) == sha(data), f"{len(b) / 1e6 / dt:.0f} MB/s")
check("安装包类型和文件名", h.get("Content-Type") == "application/vnd.android.package-archive" and APK in h.get("Content-Disposition", ""), h.get("Content-Disposition"))
st, h, b = get(enc(ODD)); check("中文和特殊符号文件名", st == 200 and b == b"x" * 7000, h.get("Content-Disposition"))
st, h, b = get(enc(APK), {"Range": "bytes=18000000-"}); check("断点续传", st == 206 and b == data[18000000:], h.get("Content-Range"))
st, h, b = get(enc(APK), {"Range": "bytes=100-199"}); check("分段下载", st == 206 and b == data[100:200])
st, h, b = get(enc(APK), {"Range": "bytes=-50"}); check("取末尾一段", st == 206 and b == data[-50:])
check("超出范围", get(enc(APK), {"Range": "bytes=99999999-"})[0] == 416)
st, h, b = get(enc(APK), {"Range": "bytes=5-", "If-Range": '"old"'}); check("文件换过就从头下", st == 200 and len(b) == len(data))
st, h, b = get(enc(APK), method="HEAD"); check("只问大小", st == 200 and b == b"" and h.get("Content-Length") == str(len(data)))
check("不能读到别的文件", all(get(p)[0] == 404 for p in ["/d/..%2F..%2F..%2Fetc%2Fpasswd", "/d/%2Fetc%2Fpasswd", "/etc/passwd", "/d/.part-x", "/d/"]))
ps = [subprocess.Popen(["curl", "-s", "-o", f"/tmp/par{i}", base() + enc(APK)]) for i in range(4)]; [p.wait() for p in ps]
check("四台同时下载", all(sha(Path(f"/tmp/par{i}").read_bytes()) == sha(data) for i in range(4)))
time.sleep(1); shot("4_下载完成")

# 5 下载到一半
quit_app(); launch(auto=True)
check("马上重开，端口不变", wait(up))
c = subprocess.Popen(["curl", "-s", "--limit-rate", "4M", "-o", "/tmp/part", base() + enc(APK)])
time.sleep(7); shot("5_正在传"); c.kill(); c.wait(); time.sleep(6); shot("6_中断")
r = sh("curl", "-s", "-C", "-", "-o", "/tmp/part", base() + enc(APK)); check("中断后接着下", sha(Path("/tmp/part").read_bytes()) == sha(data)); time.sleep(1.2); shot("7_续传完成")

# 6 深色
quit_app(); osa('tell application "System Events" to tell appearance preferences to set dark mode to true'); launch(auto=True); wait(up)
c = subprocess.Popen(["curl", "-s", "--limit-rate", "4M", "-o", "/tmp/part2", base() + enc(APK)]); time.sleep(6); shot("8_深色模式")

# 7 下载中关窗口、退出：先问一句
time.sleep(.5); key("w"); time.sleep(1.5)
check("下载中关窗口会先问", running() and up() and "确定要退出" in sh("/tmp/ax", "dump").stdout); sh("screencapture", "-x", str(OUT / "17_下载中关窗口.png"))
print("  ", press("AXButton", ["继续传"])); time.sleep(1); check("选继续传就接着下", running() and up() and c.poll() is None)
key("q"); time.sleep(1.5); check("下载中按 Command+Q 也先问", running() and up())
print("  ", press("AXButton", ["停止并退出"])); check("确认后退出，传输停止", wait(lambda: not running(), 6) and not up()); c.wait()
check("没下完的确实断了", Path("/tmp/part2").stat().st_size < len(data)); quit_app()
osa('tell application "System Events" to tell appearance preferences to set dark mode to false')
launch(auto=True); check("重新打开正常", wait(up)); key("w"); check("没在下载时关窗口直接退出", wait(lambda: not running(), 6) and not up()); quit_app()

# 8 端口被占
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("0.0.0.0", 8000)); s.listen()
launch(auto=True); check("8000 被占时换成 8001", wait(lambda: up(8001))); s.close(); quit_app()

print("\n失败项：", fails or "无"); sys.exit(1 if fails else 0)

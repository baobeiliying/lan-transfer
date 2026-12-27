import Foundation

/// 平板浏览器里看到的网页。脚本用老写法，照顾旧平板。
enum TabletPage {
    static func html(files: [SharedFile], revision: Int) -> String {
        let list: String
        if files.isEmpty {
            list = "<div class=\"empty\">Mac 上还没有放文件。放进去后，这里会自动出现。</div>"
        } else {
            list = "<ul>" + files.map { f in
                "<li><div class=\"n\">\(escape(f.name))</div><div class=\"s\">\(escape(f.sizeText))</div>"
                    + "<a class=\"b\" href=\"/d/\(encode(f.name))\">下载</a></li>"
            }.joined(separator: "\n") + "</ul>"
                + "<p class=\"tip\"><b>提示“可能有害”或“未知来源”？</b> 安装包不是从应用商店来的，都会这样提示。确认是自己放进去的文件，选“保留”“允许”就行。</p>"
        }
        return template.replacingOccurrences(of: "%LIST%", with: list)
            .replacingOccurrences(of: "%REV%", with: String(revision))
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "%", with: "&#37;")
    }

    static func encode(_ s: String) -> String {
        let ok = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: ok) ?? s
    }

    private static let template = """
    <!DOCTYPE html>
    <html lang="zh-CN">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>局域快传</title>
    <style>
    *{box-sizing:border-box}
    body{margin:0;background:#f5f5f7;color:#1d1d1f;font:17px/1.5 "PingFang SC","Noto Sans CJK SC","Noto Sans SC",sans-serif}
    main{max-width:680px;margin:0 auto;padding:28px 18px 48px}
    h1{font-size:24px;margin:0 0 4px}
    p{margin:0;color:#5f5f66}
    ul{list-style:none;margin:22px 0;padding:0}
    li{background:#fff;border-radius:16px;padding:16px;margin-bottom:12px}
    .n{font-weight:600;word-break:break-all}
    .s{color:#5f5f66;font-size:15px;margin-bottom:12px}
    a.b{display:block;text-align:center;background:#0066d6;color:#fff;text-decoration:none;font-weight:600;font-size:18px;padding:13px;border-radius:12px}
    a.b:active{background:#0052ad}
    .tip{border-top:1px solid #dcdce0;padding-top:16px;font-size:15px}
    .tip b{color:#1d1d1f}
    .empty{background:#fff;border-radius:16px;padding:32px 16px;text-align:center;margin:22px 0;color:#5f5f66}
    #off{display:none;background:#fff1d6;color:#6b4708;border-radius:12px;padding:12px 14px;margin-top:16px}
    </style>
    </head>
    <body>
    <main>
    <h1>从 Mac 下载</h1>
    <p>点按钮下载，下载完再点开文件安装。</p>
    <div id="off">和 Mac 断开了。可能是 Mac 上关掉了开关，也可能是换了 WiFi。</div>
    %LIST%
    </main>
    <script>
    var rev="%REV%",miss=0;
    function check(){
      var x=new XMLHttpRequest();
      x.open("GET","/rev?"+(+new Date()),true);x.timeout=4000;
      x.onload=function(){miss=0;document.getElementById("off").style.display="none";if(x.status===200&&x.responseText!==rev)location.reload();};
      x.onerror=x.ontimeout=function(){if(++miss>1)document.getElementById("off").style.display="block";};
      x.send();
    }
    setInterval(check,3000);
    </script>
    </body>
    </html>
    """
}

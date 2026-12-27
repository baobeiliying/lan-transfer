import Foundation
import SystemConfiguration

struct LocalAddress: Identifiable, Hashable {
    let ip: String
    let label: String
    let rank: Int
    var id: String { ip }
}

/// 读取这台 Mac 当前的局域网地址。每次都现查，所以换 WiFi 后马上就是新的。
enum LocalNetwork {
    static func addresses() -> [LocalAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }

        let kinds = interfaceKinds()
        var found: [LocalAddress] = []
        var cursor = head
        while let item = cursor {
            cursor = item.pointee.ifa_next
            let flags = Int32(item.pointee.ifa_flags)
            // 代理软件的虚拟网卡是点对点的，跳过
            guard flags & IFF_UP != 0, flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  let sa = item.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let raw = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            guard isPrivate(raw) else { continue }
            let ip = [24, 16, 8, 0].map { String((raw >> UInt32($0)) & 255) }.joined(separator: ".")
            let device = String(cString: item.pointee.ifa_name)
            let (label, rank) = describe(device: device, kind: kinds[device])
            found.append(LocalAddress(ip: ip, label: label, rank: rank))
        }
        return found.sorted { ($0.rank, $0.ip) < ($1.rank, $1.ip) }
    }

    static func isPrivate(_ a: UInt32) -> Bool {
        a >> 24 == 10 || a >> 20 == 0xAC1 || a >> 16 == 0xC0A8
    }

    private static func describe(device: String, kind: String?) -> (String, Int) {
        if kind == (kSCNetworkInterfaceTypeIEEE80211 as String) { return ("Wi-Fi", 0) }
        if kind == (kSCNetworkInterfaceTypeEthernet as String) { return ("网线", 1) }
        return (device, 5)
    }

    private static func interfaceKinds() -> [String: String] {
        var out: [String: String] = [:]
        for case let i as SCNetworkInterface in (SCNetworkInterfaceCopyAll() as NSArray) {
            if let name = SCNetworkInterfaceGetBSDName(i), let type = SCNetworkInterfaceGetInterfaceType(i) {
                out[name as String] = type as String
            }
        }
        return out
    }
}

import Foundation

/// Lists this device's IPv4 addresses so the user can type one into the car's browser.
enum NetworkInfo {
    struct Address: Identifiable, Hashable {
        var id: String { interface + ip }
        let interface: String
        let ip: String

        var label: String {
            if interface.hasPrefix("bridge") { return "インターネット共有" }
            if interface == "en0" { return "Wi‑Fi" }
            if interface.hasPrefix("en") { return "USB/有線" }
            return interface
        }
    }

    static func ipv4Addresses() -> [Address] {
        var result: [Address] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard let addr = ptr.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET),
                  (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: ptr.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result.append(Address(interface: name, ip: String(cString: host)))
            }
        }
        // Hotspot first: that's the usual way a car display reaches the phone.
        return result.sorted { ($0.interface.hasPrefix("bridge") ? 0 : 1) < ($1.interface.hasPrefix("bridge") ? 0 : 1) }
    }
}

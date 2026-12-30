import Darwin
import Foundation
import GridDeskCore

/// Traffic counters and addresses of the network connections.
enum NetworkSampler {
    /// Bytes received and sent since the Mac started, over Wi-Fi, cable and tethering. Tunnels (VPN) are left out:
    /// their traffic also passes through one of the real connections and would count twice.
    static func totals() -> (received: UInt64, sent: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return (0, 0) }
        length += 4096 // connections may appear between the two calls
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return (0, 0) }
        var received: UInt64 = 0, sent: UInt64 = 0
        buffer.withUnsafeBytes { bytes in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil {
                        let interface = String(cString: name)
                        if interface.hasPrefix("en") || interface.hasPrefix("pdp_ip") {
                            received += message.ifm_data.ifi_ibytes
                            sent += message.ifm_data.ifi_obytes
                        }
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (received, sent)
    }

    /// The Mac's address in the local network, e.g. "10.0.0.12".
    static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [String: String] = [:]
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let interface = entry?.pointee, let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  interface.ifa_flags & UInt32(IFF_UP | IFF_LOOPBACK) == UInt32(IFF_UP) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found[String(cString: interface.ifa_name)] = String(cString: text)
        }
        return found.filter { $0.key.hasPrefix("en") && !$0.value.hasPrefix("169.254.") }.min { $0.key < $1.key }?.value
    }

    /// Apps using the network right now with bytes per second. Takes about a second.
    static func topApps(_ limit: Int) -> [(path: String, received: Double, sent: Double)] {
        guard let csv = Sampler.output("/usr/bin/nettop", ["-P", "-x", "-L", "2", "-s", "1", "-d", "-J", "bytes_in,bytes_out"]) else { return [] }
        var received: [String: Double] = [:], sent: [String: Double] = [:]
        for (pid, bytes) in Meters.nettopDeltas(csv) where bytes.received + bytes.sent > 0 {
            guard let program = Sampler.path(of: pid) else { continue }
            let app = Meters.appPath(ofExecutable: program) ?? program
            received[app, default: 0] += bytes.received
            sent[app, default: 0] += bytes.sent
        }
        return received.keys.map { ($0, received[$0] ?? 0, sent[$0] ?? 0) }.sorted { $0.1 + $0.2 > $1.1 + $1.2 }.prefix(limit)
            .map { (path: $0.0, received: $0.1, sent: $0.2) }
    }
}

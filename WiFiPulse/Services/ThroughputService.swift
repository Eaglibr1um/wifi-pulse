import Darwin
import Foundation

/// 64-bit interface byte counters.
struct InterfaceCounters: Sendable, Equatable {
    var received: UInt64
    var sent: UInt64
}

enum InterfaceStats {
    /// Reads counters with `sysctl(NET_RT_IFLIST2)`, which reports `if_data64`.
    /// (The 32-bit counters from `getifaddrs` wrap every 4 GB.)
    static func counters(for interfaceName: String) -> InterfaceCounters? {
        let index = if_nametoindex(interfaceName)
        guard index != 0 else { return nil }

        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(index)]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }

        return buffer.withUnsafeBytes { raw -> InterfaceCounters? in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, header.ifm_index == UInt16(index),
                   offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    return InterfaceCounters(received: message.ifm_data.ifi_ibytes, sent: message.ifm_data.ifi_obytes)
                }
                offset += Int(header.ifm_msglen)
            }
            return nil
        }
    }
}

/// Turns successive counter readings into rates.
struct ThroughputMeter {
    private var last: (counters: InterfaceCounters, instant: ContinuousClock.Instant)?

    mutating func reset() { last = nil }

    /// Returns bytes/s since the previous reading, or `nil` for the first (baseline) reading.
    mutating func sample(_ counters: InterfaceCounters, at instant: ContinuousClock.Instant) -> (down: Double, up: Double)? {
        defer { last = (counters, instant) }
        guard let last else { return nil }
        let elapsed = (instant - last.instant) / .seconds(1)
        let down = CounterMath.delta(previous: last.counters.received, current: counters.received)
        let up = CounterMath.delta(previous: last.counters.sent, current: counters.sent)
        return (CounterMath.rate(bytes: down, over: elapsed), CounterMath.rate(bytes: up, over: elapsed))
    }
}

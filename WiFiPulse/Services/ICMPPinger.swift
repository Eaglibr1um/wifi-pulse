import Darwin
import Foundation
import Synchronization

/// In-process ICMP echo ("ping"). Uses an unprivileged, *connected* ICMP datagram socket, so the
/// reply arrives on an outgoing flow: it works inside the App Sandbox with only the
/// `network.client` entitlement, and no external `ping` process is launched.
///
/// Security notes: the reply is only ever read as bytes to match a sequence number and measure
/// time. Nothing from the network is interpreted, stored or executed.
enum ICMPPinger {
    /// Sends one echo request and waits up to `timeout` for the matching reply.
    /// Returns the round trip in milliseconds, or `nil` on timeout or error. IPv4 only.
    static func ping(_ host: String, timeout: Duration = .seconds(1)) async -> Double? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: pingBlocking(host, timeout: timeout)) }
        }
    }

    /// Blocking work runs on its own queue, never on the cooperative thread pool. Concurrent, so
    /// the router and internet probes run in parallel and a slow DNS lookup can't delay the other.
    private static let queue = DispatchQueue(label: "WiFiPulse.icmp", qos: .utility, attributes: .concurrent)
    private static let identifier = UInt16(truncatingIfNeeded: getpid())
    private static let sequence = Mutex<UInt16>(0)

    private static func pingBlocking(_ host: String, timeout: Duration) -> Double? {
        guard var address = resolveIPv4(host) else { return nil }

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else { return nil }

        let seq = sequence.withLock { $0 &+= 1; return $0 }
        let packet = echoRequest(identifier: identifier, sequence: seq)
        let start = ContinuousClock.now
        let sent = packet.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
        guard sent == packet.count else { return nil }

        let deadline = start + timeout
        var buffer = [UInt8](repeating: 0, count: 1500)
        while ContinuousClock.now < deadline {
            let remaining = deadline - ContinuousClock.now
            let ms = Int32(max(1, remaining.components.seconds * 1000 + remaining.components.attoseconds / 1_000_000_000_000_000))
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&pfd, 1, ms) > 0 else { return nil }
            let n = recv(fd, &buffer, buffer.count, 0)
            guard n > 0 else { return nil }
            if isEchoReply(buffer[0..<n], identifier: identifier, sequence: seq) {
                return (ContinuousClock.now - start) / .milliseconds(1)
            }
            // Something else (e.g. a stale reply): keep waiting until the deadline.
        }
        return nil
    }

    /// ICMP echo request: type 8, code 0, checksum, identifier, sequence, 8 bytes of payload.
    static func echoRequest(identifier: UInt16, sequence: UInt16) -> [UInt8] {
        var packet: [UInt8] = [8, 0, 0, 0,
                               UInt8(identifier >> 8), UInt8(identifier & 0xFF),
                               UInt8(sequence >> 8), UInt8(sequence & 0xFF)]
        packet += Array("WiFiPuls".utf8)
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8)
        packet[3] = UInt8(sum & 0xFF)
        return packet
    }

    /// Internet checksum (RFC 1071).
    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < bytes.count {
            sum += UInt32(bytes[i]) << 8 | UInt32(bytes[i + 1])
            i += 2
        }
        if i < bytes.count { sum += UInt32(bytes[i]) << 8 }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return ~UInt16(sum)
    }

    /// Validates a reply strictly: bounds-checked, type 0 (echo reply), our identifier and sequence
    /// number, so another app pinging the same host can't produce a false reading.
    /// macOS delivers the IP header in front of the ICMP message on these sockets.
    static func isEchoReply(_ data: ArraySlice<UInt8>, identifier: UInt16, sequence: UInt16) -> Bool {
        let bytes = Array(data)
        guard bytes.count >= 20 + 8, bytes[0] >> 4 == 4 else { return false }
        let ipHeader = Int(bytes[0] & 0x0F) * 4
        guard ipHeader >= 20, bytes.count >= ipHeader + 8 else { return false }
        let icmp = bytes[ipHeader...]
        let type = icmp[icmp.startIndex]
        let id = UInt16(icmp[icmp.startIndex + 4]) << 8 | UInt16(icmp[icmp.startIndex + 5])
        let seq = UInt16(icmp[icmp.startIndex + 6]) << 8 | UInt16(icmp[icmp.startIndex + 7])
        return type == 0 && id == identifier && seq == sequence
    }

    private static func resolveIPv4(_ host: String) -> sockaddr_in? {
        var hints = addrinfo(ai_flags: 0, ai_family: AF_INET, ai_socktype: SOCK_DGRAM, ai_protocol: 0,
                             ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let info = result else { return nil }
        defer { freeaddrinfo(result) }
        guard let addr = info.pointee.ai_addr, info.pointee.ai_family == AF_INET else { return nil }
        return addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
    }
}

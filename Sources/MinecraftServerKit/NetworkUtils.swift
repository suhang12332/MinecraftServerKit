//
//  NetworkUtils.swift
//  MinecraftServerKit
//
//  © 2025 Swift Craft Launcher Team. All rights reserved.
//

// Provides Minecraft server address resolution and connectivity checks.
import Foundation
import dnssd
import os

private struct SendableDNSServiceRef: @unchecked Sendable {
    let value: DNSServiceRef
}

private let srvRecordQueryReply: DNSServiceQueryRecordReply = {
    _, _, _, errorCode, _, _, _, dataLength, data, _, context in
    guard let context else { return }
    let query = Unmanaged<SRVRecordQuery>.fromOpaque(context).takeUnretainedValue()
    guard errorCode == kDNSServiceErr_NoError else {
        query.finish(nil)
        return
    }
    query.finish(parseSRVRecord(data, length: dataLength))
}

private func parseSRVRecord(
    _ data: UnsafeRawPointer?,
    length: UInt16,
) -> (address: String, port: Int)? {
    guard let data, length >= 7 else { return nil }

    let bytes = UnsafeRawBufferPointer(start: data, count: Int(length))
    let port = Int(bytes[4]) << 8 | Int(bytes[5])
    guard port > 0 else { return nil }

    var labels: [String] = []
    var offset = 6
    var hasTerminator = false
    while offset < bytes.count {
        let labelLength = Int(bytes[offset])
        offset += 1
        if labelLength == 0 {
            hasTerminator = true
            break
        }
        guard labelLength <= 63, offset + labelLength <= bytes.count,
              let label = String(bytes: bytes[offset ..< offset + labelLength], encoding: .utf8)
        else { return nil }
        labels.append(label)
        offset += labelLength
    }

    let target = labels.joined(separator: ".")
    guard hasTerminator, !target.isEmpty else { return nil }
    return (address: target, port: port)
}

private final class SRVRecordQuery: @unchecked Sendable {
    private let continuation: CheckedContinuation<(address: String, port: Int)?, Never>
    let queue = DispatchQueue(label: "MinecraftServerKit.SRVRecordQuery")

    private let lock = NSLock()
    private var serviceRef: DNSServiceRef?
    private var retainedContext: Unmanaged<SRVRecordQuery>?
    private var isFinished = false

    init(continuation: CheckedContinuation<(address: String, port: Int)?, Never>) {
        self.continuation = continuation
    }

    func makeContext() -> UnsafeMutableRawPointer {
        let context = Unmanaged.passRetained(self)
        lock.lock()
        retainedContext = context
        lock.unlock()
        return context.toOpaque()
    }

    func setServiceRef(_ serviceRef: DNSServiceRef) {
        lock.lock()
        self.serviceRef = serviceRef
        lock.unlock()
    }

    func finish(_ result: (address: String, port: Int)?) {
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            return
        }
        isFinished = true
        let serviceRef = self.serviceRef.map(SendableDNSServiceRef.init(value:))
        self.serviceRef = nil
        let retainedContext = self.retainedContext
        self.retainedContext = nil
        lock.unlock()

        guard let serviceRef else {
            retainedContext?.release()
            continuation.resume(returning: result)
            return
        }

        queue.async {
            DNSServiceRefDeallocate(serviceRef.value)
            retainedContext?.release()
            self.continuation.resume(returning: result)
        }
    }
}

/// The status of a server connection check.
public enum ServerConnectionStatus: Sendable {
    case unknown
    case checking
    case success(serverInfo: MinecraftServerInfo?)
    case timeout
    case failed
}

/// A resolved server address containing both the connection target and the original user input.
public struct ResolvedServerAddress: Sendable {
    public let address: String
    public let port: Int
    public let originalAddress: String
    public let originalPort: Int

    public init(
        address: String,
        port: Int,
        originalAddress: String,
        originalPort: Int,
    ) {
        self.address = address
        self.port = port
        self.originalAddress = originalAddress
        self.originalPort = originalPort
    }
}

/// Provides network utilities for Minecraft server address resolution and connectivity checks.
public enum NetworkUtils {
    /// The default Minecraft Java Edition server port.
    public static let defaultPort = 25565

    private static let logger = Logger(subsystem: "MinecraftServerKit", category: "NetworkUtils")

    /// Resolves a server address, preferring an explicit port over SRV record lookup.
    /// - Parameters:
    ///   - input: The user-provided address string, optionally including a port.
    ///   - explicitPort: The port specified by the caller.
    /// - Returns: The resolved address and port information.
    public static func resolveServerAddress(_ input: String, explicitPort: Int) async -> ResolvedServerAddress {
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        var originalAddress = trimmed
        var originalPort = defaultPort

        if let colonIndex = trimmed.lastIndex(of: ":") {
            let afterColon = String(trimmed[trimmed.index(after: colonIndex)...])
            if let port = Int(afterColon), port > 0, port <= 65535 {
                let address = String(trimmed[..<colonIndex])
                originalAddress = address
                originalPort = port
                return ResolvedServerAddress(
                    address: address,
                    port: port,
                    originalAddress: originalAddress,
                    originalPort: originalPort,
                )
            }
        }

        if explicitPort > 0, explicitPort <= 65535, explicitPort != defaultPort {
            return ResolvedServerAddress(
                address: trimmed,
                port: explicitPort,
                originalAddress: trimmed,
                originalPort: explicitPort,
            )
        }

        if let srvResult = await querySRVRecord(for: trimmed) {
            return ResolvedServerAddress(
                address: srvResult.address,
                port: srvResult.port,
                originalAddress: trimmed,
                originalPort: defaultPort,
            )
        }

        return ResolvedServerAddress(
            address: trimmed,
            port: defaultPort,
            originalAddress: trimmed,
            originalPort: defaultPort,
        )
    }

    /// Queries the Minecraft SRV record for the specified domain.
    /// - Parameter domain: The domain to query.
    /// - Returns: The target address and port from the SRV record, or `nil` if not found.
    private static func querySRVRecord(for domain: String) async -> (address: String, port: Int)? {
        let srvName = "_minecraft._tcp.\(domain)"
        return await withCheckedContinuation { (continuation: CheckedContinuation<(address: String, port: Int)?, Never>) in
            let query = SRVRecordQuery(continuation: continuation)
            var serviceRef: DNSServiceRef?
            let error = DNSServiceQueryRecord(
                &serviceRef,
                0,
                0,
                srvName,
                UInt16(kDNSServiceType_SRV),
                UInt16(kDNSServiceClass_IN),
                srvRecordQueryReply,
                query.makeContext(),
            )

            guard error == kDNSServiceErr_NoError, let serviceRef else {
                logger.debug("Failed to start DNS-SD SRV query: \(error)")
                query.finish(nil)
                return
            }

            query.setServiceRef(serviceRef)
            guard DNSServiceSetDispatchQueue(serviceRef, query.queue) == kDNSServiceErr_NoError else {
                logger.debug("Failed to schedule DNS-SD SRV query")
                query.finish(nil)
                return
            }

            query.queue.asyncAfter(deadline: .now() + 15) {
                query.finish(nil)
            }
        }
    }

    /// Checks a Minecraft server's connection status using the Server List Ping protocol.
    /// - Parameters:
    ///   - address: The server address.
    ///   - port: The server port. Defaults to 25565.
    ///   - timeout: The connection timeout in seconds. Defaults to 5.
    /// - Returns: The connection status, which includes server info on success.
    public static func checkServerConnectionStatus(
        address: String,
        port: Int = NetworkUtils.defaultPort,
        timeout: TimeInterval = 5.0,
    ) async -> ServerConnectionStatus {
        let resolved = await resolveServerAddress(address, explicitPort: port)

        if let serverInfo = await MinecraftServerPing.ping(
            connectAddress: resolved.address,
            connectPort: resolved.port,
            originalAddress: resolved.originalAddress,
            originalPort: resolved.originalPort,
            timeout: timeout,
        ) {
            return .success(serverInfo: serverInfo)
        } else {
            return .timeout
        }
    }
}

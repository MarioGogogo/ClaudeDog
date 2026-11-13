import Foundation
import Network

/// 本地轻量无鉴权 SOCKS5 转发网关：
/// 当上游住宅代理需要 Username/Password 鉴权时，在本地监听 `127.0.0.1:localPort`，
/// 自动向上游完成 RFC 1928 / RFC 1929 账密握手后透明转发数据流。
final class LocalRelayServer {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.claudedog.localrelay", qos: .userInitiated)
    private(set) var listeningPort: Int = 0

    /// 当拦截解析到本地客户端发起的 SOCKS5 CONNECT 目标地址 (如 "claude.ai:443") 时回调
    var onTargetConnected: ((String) -> Void)?

    func start(
        upstreamHost: String,
        upstreamPort: Int,
        username: String,
        password: String
    ) throws -> Int {
        stop()

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        let nwListener = try NWListener(using: params, on: .any)
        let semaphore = DispatchSemaphore(value: 0)
        var boundPort: Int = 0
        var startError: Error?

        nwListener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if let port = nwListener.port?.rawValue {
                    boundPort = Int(port)
                }
                semaphore.signal()
            case .failed(let error):
                startError = error
                semaphore.signal()
            default:
                break
            }
        }

        nwListener.newConnectionHandler = { [weak self] clientConn in
            self?.handleClient(
                clientConn: clientConn,
                upstreamHost: upstreamHost,
                upstreamPort: upstreamPort,
                username: username,
                password: password
            )
        }

        nwListener.start(queue: queue)
        _ = semaphore.wait(timeout: .now() + 2.0)

        if let error = startError {
            nwListener.cancel()
            throw error
        }

        self.listener = nwListener
        self.listeningPort = boundPort
        return boundPort
    }

    func stop() {
        listener?.cancel()
        listener = nil
        listeningPort = 0
    }

    private func handleClient(
        clientConn: NWConnection,
        upstreamHost: String,
        upstreamPort: Int,
        username: String,
        password: String
    ) {
        clientConn.start(queue: queue)

        guard let endpointPort = NWEndpoint.Port(rawValue: UInt16(clamping: upstreamPort)) else {
            clientConn.cancel()
            return
        }
        let upstreamConn = NWConnection(
            host: NWEndpoint.Host(upstreamHost),
            port: endpointPort,
            using: .tcp
        )
        upstreamConn.start(queue: queue)

        // 1. 读取本地客户端的 SOCKS5 greeting
        clientConn.receive(minimumIncompleteLength: 2, maximumLength: 262) { [weak self] data, _, _, err in
            guard let self, err == nil, let clientGreeting = data, clientGreeting.count >= 2 else {
                clientConn.cancel()
                upstreamConn.cancel()
                return
            }

            // 2. 向上游发送 SOCKS5 greeting（支持免密 0x00 与账密 0x02）
            let upstreamGreeting = username.isEmpty ? Data([0x05, 0x01, 0x00]) : Data([0x05, 0x02, 0x00, 0x02])
            upstreamConn.send(content: upstreamGreeting, completion: .contentProcessed { sendErr in
                guard sendErr == nil else {
                    clientConn.cancel()
                    upstreamConn.cancel()
                    return
                }

                upstreamConn.receive(minimumIncompleteLength: 2, maximumLength: 2) { resp, _, _, recvErr in
                    guard recvErr == nil, let resp, resp.count == 2, resp[0] == 0x05 else {
                        clientConn.cancel()
                        upstreamConn.cancel()
                        return
                    }

                    if resp[1] == 0x02 {
                        // RFC 1929 Username/Password 鉴权包
                        let uBytes = Array(username.utf8)
                        let pBytes = Array(password.utf8)
                        var authPacket = Data([0x01, UInt8(clamping: uBytes.count)])
                        authPacket.append(contentsOf: uBytes)
                        authPacket.append(UInt8(clamping: pBytes.count))
                        authPacket.append(contentsOf: pBytes)

                        upstreamConn.send(content: authPacket, completion: .contentProcessed { _ in
                            upstreamConn.receive(minimumIncompleteLength: 2, maximumLength: 2) { authResp, _, _, authErr in
                                guard authErr == nil, let authResp, authResp.count == 2, authResp[1] == 0x00 else {
                                    clientConn.cancel()
                                    upstreamConn.cancel()
                                    return
                                }
                                // 回复本地客户端无需鉴权即可继续
                                clientConn.send(content: Data([0x05, 0x00]), completion: .contentProcessed { _ in
                                    self.pipeBidirectional(a: clientConn, b: upstreamConn)
                                })
                            }
                        })
                    } else if resp[1] == 0x00 {
                        clientConn.send(content: Data([0x05, 0x00]), completion: .contentProcessed { _ in
                            self.pipeBidirectional(a: clientConn, b: upstreamConn)
                        })
                    } else {
                        clientConn.cancel()
                        upstreamConn.cancel()
                    }
                }
            })
        }
    }

    private func pipeBidirectional(a: NWConnection, b: NWConnection) {
        pump(from: a, to: b, parseSocksConnect: true)
        pump(from: b, to: a, parseSocksConnect: false)
    }

    private func pump(from src: NWConnection, to dst: NWConnection, parseSocksConnect: Bool) {
        src.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, isComplete, error in
            if let data, !data.isEmpty {
                if parseSocksConnect, let target = Self.extractSocks5ConnectTarget(from: data) {
                    self?.onTargetConnected?(target)
                }
                dst.send(content: data, completion: .contentProcessed { sendErr in
                    if sendErr != nil {
                        src.cancel()
                        dst.cancel()
                        return
                    }
                    if !isComplete && error == nil {
                        self?.pump(from: src, to: dst, parseSocksConnect: false)
                    }
                })
            }
            if isComplete || error != nil {
                src.cancel()
                dst.cancel()
            }
        }
    }

    /// 从 SOCKS5 CONNECT 请求包中提取目标域名与端口 (如 "claude.ai:443")
    private static func extractSocks5ConnectTarget(from data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count >= 10, bytes[0] == 0x05, bytes[1] == 0x01 else {
            return nil
        }
        let atyp = bytes[3]
        if atyp == 0x03 {
            // 域名类型
            let domainLen = Int(bytes[4])
            guard bytes.count >= 5 + domainLen + 2 else { return nil }
            let domainBytes = Array(bytes[5..<(5 + domainLen)])
            guard let domain = String(bytes: domainBytes, encoding: .utf8) else { return nil }
            let port = (Int(bytes[5 + domainLen]) << 8) | Int(bytes[6 + domainLen])
            return "\(domain):\(port)"
        } else if atyp == 0x01 {
            // IPv4 类型
            guard bytes.count >= 10 else { return nil }
            let ip = "\(bytes[4]).\(bytes[5]).\(bytes[6]).\(bytes[7])"
            let port = (Int(bytes[8]) << 8) | Int(bytes[9])
            return "\(ip):\(port)"
        }
        return nil
    }
}

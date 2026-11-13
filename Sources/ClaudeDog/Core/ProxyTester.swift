import Foundation
import CFNetwork

/// 单次代理通道实测结果
struct ProbeResult: Equatable {
    let ip: String
    let regionCode: String
    let regionDisplayName: String
    let ispOrOrg: String
    let latencyMs: Int
    let tunSnapshot: TunInterfaceSnapshot
    let timestamp: Date
    var probeEndpoint: String = "cloudflare.com/cdn-cgi/trace"
}

enum ProbeError: LocalizedError {
    case tunInterfaceMissing(String)
    case systemProxyCleared(String)
    case networkFailure(String)
    case invalidResponse(String)
    case ipMismatch(expected: String, actual: String, region: String)

    var errorDescription: String? {
        switch self {
        case .tunInterfaceMissing(let detail):
            return "TUN 虚拟网卡异常: \(detail)"
        case .systemProxyCleared(let detail):
            return "系统代理异常: \(detail)"
        case .networkFailure(let message):
            return "代理通道连接失败或超时: \(message)"
        case .invalidResponse(let detail):
            return "出口探针返回异常: \(detail)"
        case .ipMismatch(let expected, let actual, let region):
            return "出口 IP 漂移！实测 \(actual) (\(region)) ≠ 指定 \(expected)"
        }
    }
}

/// 定向代理探测引擎：使用独立 ephemeral URLSession 轮询中立公共探针校验出口 IP，100% 零接触 claude.ai 域名，绝不触发 Cloudflare WAF 风控
final class ProxyTester {
    private static var probeRotationIndex: Int = 0
    private static let rotationLock = NSLock()

    private static func nextRotationIndex(count: Int) -> Int {
        rotationLock.lock()
        defer { rotationLock.unlock() }
        let current = probeRotationIndex % max(1, count)
        probeRotationIndex = (probeRotationIndex + 1) % max(1, count)
        return current
    }

    /// 国家代码转中文名称映射
    private static let countryMap: [String: String] = [
        "US": "美国", "GB": "英国", "UK": "英国", "JP": "日本", "SG": "新加坡",
        "KR": "韩国", "TW": "台湾", "HK": "香港", "DE": "德国", "FR": "法国",
        "CA": "加拿大", "AU": "澳大利亚", "NL": "荷兰", "CN": "中国大陆", "MY": "马来西亚",
        "IN": "印度", "CH": "瑞士", "SE": "瑞典"
    ]

    static func localizedRegion(for code: String) -> String {
        let upper = code.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return countryMap[upper] ?? (upper.isEmpty ? "未知地区" : upper)
    }

    /// 构造独立无痕 URLSession（支持强制走本地 SOCKS5 / HTTP 代理，或直通当前 TUN 路由）
    private static func makeIsolatedSession(
        config: GuardConfig,
        effectiveProxyPort: Int,
        timeout: TimeInterval
    ) -> URLSession {
        let sessionConfig = URLSessionConfiguration.ephemeral
        let effectiveTimeout = max(6.0, config.probeTimeoutSeconds)
        sessionConfig.timeoutIntervalForRequest = effectiveTimeout
        sessionConfig.timeoutIntervalForResource = effectiveTimeout * 2.5
        sessionConfig.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        sessionConfig.urlCache = nil
        sessionConfig.httpShouldSetCookies = false
        sessionConfig.waitsForConnectivity = false

        if config.probeMode == .localProxy {
            let host = config.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
            let port = effectiveProxyPort
            switch config.proxyProtocol {
            case .socks5:
                sessionConfig.connectionProxyDictionary = [
                    kCFNetworkProxiesSOCKSEnable as String: 1,
                    kCFNetworkProxiesSOCKSProxy as String: host,
                    kCFNetworkProxiesSOCKSPort as String: port
                ]
            case .http:
                sessionConfig.connectionProxyDictionary = [
                    kCFNetworkProxiesHTTPEnable as String: 1,
                    kCFNetworkProxiesHTTPProxy as String: host,
                    kCFNetworkProxiesHTTPPort as String: port,
                    "HTTPSEnable": 1,
                    "HTTPSProxy": host,
                    "HTTPSPort": port
                ]
            }
        }

        return URLSession(configuration: sessionConfig)
    }

    /// 执行一次完整探测：1) 检查 utun (如开启) -> 2) 请求 Cloudflare Trace / IP 探针 -> 3) 比对预设住宅 IP
    static func performProbe(
        config: GuardConfig,
        effectiveProxyPort: Int,
        simulatedDriftIP: String? = nil
    ) async throws -> ProbeResult {
        // 1. 检查 TUN 网卡状态与 macOS 系统代理开关状态
        let tunSnap = NetworkWatcher.scanTunInterfaces(expectedSubnetPrefix: config.expectedTunSubnetPrefix)
        if config.requireTunInterface && !tunSnap.isActive {
            throw ProbeError.tunInterfaceMissing(tunSnap.summaryText)
        }
        let sysProxy = NetworkWatcher.checkSystemProxyStatus()
        if !sysProxy.isEnabled {
            throw ProbeError.systemProxyCleared(sysProxy.summary)
        }

        // 如果处于“演练模拟 IP 漂移”模式，直接返回模拟的漂移 IP 以验证熔断器
        if let simulatedIP = simulatedDriftIP, !simulatedIP.isEmpty {
            let expected = config.expectedIP.trimmingCharacters(in: .whitespacesAndNewlines)
            if !expected.isEmpty && simulatedIP != expected {
                throw ProbeError.ipMismatch(expected: expected, actual: simulatedIP, region: "异常跳变节点")
            }
        }

        let startTime = DispatchTime.now()
        let session = makeIsolatedSession(
            config: config,
            effectiveProxyPort: effectiveProxyPort,
            timeout: config.probeTimeoutSeconds
        )
        defer { session.finishTasksAndInvalidate() }

        // 2. 轮询中立公共边缘探针（严禁请求 claude.ai / anthropic.com，彻底杜绝同 Zone 速率统计与 WAF 关注）
        var detectedIP = ""
        var detectedLocCode = ""
        var usedEndpoint = "www.cloudflare.com/cdn-cgi/trace"
        let detectedISP = "Residential / Proxy Channel"

        let traceEndpoints = [
            "https://1.1.1.1/cdn-cgi/trace",
            "https://www.cloudflare.com/cdn-cgi/trace",
            "https://one.one.one.one/cdn-cgi/trace"
        ]
        let primaryEndpoint = traceEndpoints[nextRotationIndex(count: traceEndpoints.count)]

        if let url = URL(string: primaryEndpoint) {
            var request = URLRequest(url: url, timeoutInterval: max(6.0, config.probeTimeoutSeconds))
            request.setValue("curl/8.7.1", forHTTPHeaderField: "User-Agent")
            do {
                let (data, response) = try await session.data(for: request)
                if let httpResp = response as? HTTPURLResponse,
                   (200...299).contains(httpResp.statusCode),
                   let text = String(data: data, encoding: .utf8),
                   text.contains("ip=") {
                    for line in text.split(separator: "\n") {
                        if line.hasPrefix("ip=") {
                            detectedIP = String(line.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                        } else if line.hasPrefix("loc=") {
                            detectedLocCode = String(line.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                    if !detectedIP.isEmpty {
                        usedEndpoint = primaryEndpoint.replacingOccurrences(of: "https://", with: "")
                    }
                }
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    throw CancellationError()
                }
            }
        }

        if detectedIP.isEmpty {
            // 备用静态 IP 探针 (api.ipify.org) —— 使用独立超时预算
            do {
                var backupReq = URLRequest(
                    url: URL(string: "https://api.ipify.org?format=json")!,
                    timeoutInterval: max(6.0, config.probeTimeoutSeconds)
                )
                backupReq.setValue("ClaudeDog-Guard/1.0", forHTTPHeaderField: "User-Agent")
                let (data, _) = try await session.data(for: backupReq)
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let ip = json["ip"] as? String {
                    detectedIP = ip.trimmingCharacters(in: .whitespacesAndNewlines)
                    usedEndpoint = "api.ipify.org"
                }
            } catch let fallbackErr {
                if Task.isCancelled || fallbackErr is CancellationError || (fallbackErr as? URLError)?.code == .cancelled {
                    throw CancellationError()
                }
                throw ProbeError.networkFailure(fallbackErr.localizedDescription)
            }
        }

        guard !detectedIP.isEmpty else {
            throw ProbeError.invalidResponse("未能解析出有效出口 IP")
        }

        let elapsedNano = DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds
        let latencyMs = max(1, Int(elapsedNano / 1_000_000))

        let regionName = detectedLocCode.isEmpty
            ? config.expectedRegion
            : localizedRegion(for: detectedLocCode)

        // 3. 严格比对指定住宅出口 IP
        let expectedTrimmed = config.expectedIP.trimmingCharacters(in: .whitespacesAndNewlines)
        if !expectedTrimmed.isEmpty && detectedIP != expectedTrimmed {
            throw ProbeError.ipMismatch(
                expected: expectedTrimmed,
                actual: detectedIP,
                region: regionName
            )
        }

        return ProbeResult(
            ip: detectedIP,
            regionCode: detectedLocCode,
            regionDisplayName: regionName,
            ispOrOrg: detectedISP,
            latencyMs: latencyMs,
            tunSnapshot: tunSnap,
            timestamp: Date(),
            probeEndpoint: usedEndpoint
        )
    }
}

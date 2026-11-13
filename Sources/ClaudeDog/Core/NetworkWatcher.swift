import Foundation
import Network
import CFNetwork
import Darwin

/// TUN 虚拟网卡检测快照
struct TunInterfaceSnapshot: Equatable {
    let isActive: Bool
    let matchedInterfaces: [String] // 例如 ["utun4 (198.18.0.1)"]
    let summaryText: String
}

/// 负责监控 macOS utun 虚拟网卡状态 (getifaddrs)、系统代理开关 (CFNetworkCopySystemProxySettings) 与网络路径变化 (NWPathMonitor)
final class NetworkWatcher {
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.claudedog.networkwatcher", qos: .userInteractive)
    private var pollTimer: DispatchSourceTimer?

    var onTunLost: ((String) -> Void)?
    var onSystemProxyLost: ((String) -> Void)?
    var onNetworkPathChanged: (() -> Void)?

    /// 实时读取 macOS 系统代理设置（检测 v2ray 是「自动配置系统代理」还是「清除系统代理」）
    static func checkSystemProxyStatus() -> (isEnabled: Bool, summary: String) {
        guard let cfDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            return (false, "系统代理已清除")
        }
        let httpEnabled = (cfDict[kCFNetworkProxiesHTTPEnable as String] as? Int ?? 0) == 1
        let socksEnabled = (cfDict[kCFNetworkProxiesSOCKSEnable as String] as? Int ?? 0) == 1
        let httpsEnabled = (cfDict["HTTPSEnable"] as? Int ?? 0) == 1

        if httpEnabled || socksEnabled || httpsEnabled {
            let host = (cfDict[kCFNetworkProxiesHTTPProxy as String] as? String)
                ?? (cfDict[kCFNetworkProxiesSOCKSProxy as String] as? String)
                ?? "127.0.0.1"
            let port = (cfDict[kCFNetworkProxiesHTTPPort as String] as? Int)
                ?? (cfDict[kCFNetworkProxiesSOCKSPort as String] as? Int)
                ?? 0
            return (true, "\(host):\(port)")
        }
        return (false, "系统代理已变成「清除系统代理」状态")
    }

    /// 立即扫描当前系统所有活跃的 utun 虚拟网卡
    static func scanTunInterfaces(expectedSubnetPrefix: String = "") -> TunInterfaceSnapshot {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return TunInterfaceSnapshot(isActive: false, matchedInterfaces: [], summaryText: "无法读取系统网卡")
        }
        defer { freeifaddrs(ifaddrPtr) }

        var utunList: [(name: String, ip: String)] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let ifa = cursor?.pointee {
            let flags = Int32(ifa.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0

            if isUp && isRunning, let addr = ifa.ifa_addr {
                let name = String(cString: ifa.ifa_name)
                if name.hasPrefix("utun") && addr.pointee.sa_family == UInt8(AF_INET) {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(
                        addr,
                        socklen_t(addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    ) == 0 {
                        let ip = String(cString: hostname)
                        if !ip.isEmpty && !ip.hasPrefix("127.") {
                            utunList.append((name: name, ip: ip))
                        }
                    }
                }
            }
            cursor = ifa.ifa_next
        }

        let prefix = expectedSubnetPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [(name: String, ip: String)]
        if prefix.isEmpty {
            // 优先展示常见代理 TUN 网段 (198.18.x.x / 172.19.x.x / 10.x.x.x / 28.x.x.x) 或任意有 IPv4 的 utun
            filtered = utunList
        } else {
            filtered = utunList.filter { $0.ip.hasPrefix(prefix) }
        }

        let formatted = filtered.map { "\($0.name) (\($0.ip))" }
        if formatted.isEmpty {
            let fallbackHint = prefix.isEmpty ? "未检测到活跃 IPv4 utun 网卡" : "未检测到匹配 \(prefix)* 的 utun 网卡"
            return TunInterfaceSnapshot(isActive: false, matchedInterfaces: [], summaryText: fallbackHint)
        } else {
            return TunInterfaceSnapshot(
                isActive: true,
                matchedInterfaces: formatted,
                summaryText: formatted.joined(separator: ", ")
            )
        }
    }

    /// 启动秒级 utun + 系统代理状态轮询 + NWPathMonitor 监听
    func startMonitoring(requireTun: Bool, requireSystemProxy: Bool = true, expectedSubnetPrefix: String) {
        stopMonitoring()
        let wasSysProxyEnabledAtStart = Self.checkSystemProxyStatus().isEnabled

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            guard let self else { return }
            if requireTun {
                let snap = Self.scanTunInterfaces(expectedSubnetPrefix: expectedSubnetPrefix)
                if !snap.isActive {
                    self.onTunLost?(snap.summaryText)
                    return
                }
            }
            if requireSystemProxy || wasSysProxyEnabledAtStart {
                let sysProxy = Self.checkSystemProxyStatus()
                if !sysProxy.isEnabled {
                    self.onSystemProxyLost?(sysProxy.summary)
                    return
                }
            }
            self.onNetworkPathChanged?()
        }
        monitor.start(queue: monitorQueue)
        self.pathMonitor = monitor

        // 每 1.0 秒轮询一次 getifaddrs 与系统代理字典，确保 TUN 消失或「清除系统代理」时 1 秒内零延迟捕获
        let timer = DispatchSource.makeTimerSource(queue: monitorQueue)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if requireTun {
                let snap = Self.scanTunInterfaces(expectedSubnetPrefix: expectedSubnetPrefix)
                if !snap.isActive {
                    self.onTunLost?(snap.summaryText)
                    return
                }
            }
            if requireSystemProxy || wasSysProxyEnabledAtStart {
                let sysProxy = Self.checkSystemProxyStatus()
                if !sysProxy.isEnabled {
                    self.onSystemProxyLost?(sysProxy.summary)
                }
            }
        }
        timer.resume()
        self.pollTimer = timer
    }

    func stopMonitoring() {
        pollTimer?.cancel()
        pollTimer = nil
        pathMonitor?.cancel()
        pathMonitor = nil
    }
}

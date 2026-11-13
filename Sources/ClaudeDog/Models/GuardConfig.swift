import Foundation

/// 代理探测与路由模式
enum ProbeRouteMode: String, Codable, CaseIterable, Identifiable {
    case localProxy = "localProxy"      // 走指定本地代理端口 (SOCKS5 / HTTP) 定向探测
    case tunDirect = "tunDirect"        // 走系统 TUN 虚拟网卡路由探测 (配合 v2ray TUN 分流)

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .localProxy: return "定向代理端口 (SOCKS5/HTTP)"
        case .tunDirect: return "TUN 虚拟网卡直通"
        }
    }
}

/// 本地代理协议类型
enum ProxyProtocolType: String, Codable, CaseIterable, Identifiable {
    case socks5 = "SOCKS5"
    case http = "HTTP"

    var id: String { rawValue }
}

/// 启动目标隔离方式
enum LaunchTargetMode: String, Codable, CaseIterable, Identifiable {
    case claudeDesktopAndBrowser = "both"
    case claudeDesktopOnly = "desktop"
    case isolatedBrowserOnly = "browser"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeDesktopAndBrowser: return "守护 Claude 桌面端 + 可选隔离浏览器"
        case .claudeDesktopOnly: return "仅守护/启动 Claude.app 桌面端"
        case .isolatedBrowserOnly: return "启动独立隔离 Chrome 窗口 (claude.ai)"
        }
    }
}

/// 核心通道守卫配置
struct GuardConfig: Codable, Equatable {
    /// 指定目标住宅出口 IP (例如 "143.110.200.110")
    var expectedIP: String
    /// 指定出口归属地显示名称 (例如 "美国")
    var expectedRegion: String
    /// 是否默认打码显示 IP
    var maskIPInUI: Bool

    /// 探测路由模式
    var probeMode: ProbeRouteMode
    /// 本地代理协议 (SOCKS5 / HTTP)
    var proxyProtocol: ProxyProtocolType
    /// 本地 v2ray / 上游代理监听地址
    var proxyHost: String
    /// 本地 v2ray / 上游代理监听端口
    var proxyPort: Int
    /// 是否启用上游代理账密鉴权 (通过内置 LocalRelayServer 转发)
    var useProxyAuth: Bool
    /// 上游代理用户名
    var proxyUsername: String

    /// 是否强制要求 utun 虚拟网卡在线 (v2ray TUN 模式锁死)
    var requireTunInterface: Bool
    /// TUN 网卡预期网段前缀 (可选，如 "198.18." 或 "172.19."，留空则匹配任意有 IPv4 的活跃 utun)
    var expectedTunSubnetPrefix: String

    /// 高频心跳检测间隔（秒，建议 3~5 秒）
    var heartbeatIntervalSeconds: Double
    /// 单次探针超时时间（秒，建议 2.0 秒）
    var probeTimeoutSeconds: Double
    /// 允许偶发超时重试次数（1 表示零容忍，第 1 次失败即熔断；2 表示连续 2 次失败熔断）
    var maxConsecutiveFailures: Int

    /// 未进入通道前，是否自动拦截用户手动打开 Claude.app
    var blockClaudeWhenInactive: Bool
    /// 熔断时是否同时强杀终端 claude CLI 进程
    var killClaudeCLIOnTrip: Bool
    /// 点击确认进入时的启动目标行为
    var launchTargetMode: LaunchTargetMode
    /// 隔离浏览器打开的目标网址
    var targetURL: String
    /// 是否使用青春亮色主题（默认开启 true，可一键切换暗色主题）
    var useLightTheme: Bool? = true

    var isLightTheme: Bool {
        get { useLightTheme ?? true }
        set { useLightTheme = newValue }
    }

    static let `default` = GuardConfig(
        expectedIP: "143.198.100.110",
        expectedRegion: "美国",
        maskIPInUI: true,
        probeMode: .localProxy,
        proxyProtocol: .socks5,
        proxyHost: "127.0.0.1",
        proxyPort: 10808,
        useProxyAuth: false,
        proxyUsername: "",
        requireTunInterface: false,
        expectedTunSubnetPrefix: "",
        heartbeatIntervalSeconds: 6.0,
        probeTimeoutSeconds: 6.0,
        maxConsecutiveFailures: 2,
        blockClaudeWhenInactive: true,
        killClaudeCLIOnTrip: true,
        launchTargetMode: .claudeDesktopAndBrowser,
        targetURL: "https://claude.ai",
        useLightTheme: true
    )

    private static let storageKey = "com.claudedog.guardconfig.v1"
    private static let lightThemeMigratedKey = "com.claudedog.lighttheme.migrated.v2"

    static func load() -> GuardConfig {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              var decoded = try? JSONDecoder().decode(GuardConfig.self, from: data) else {
            UserDefaults.standard.set(true, forKey: lightThemeMigratedKey)
            return .default
        }
        // 自动升级旧版过短的 2.5s 超时配置（住宅代理链路通常需要 2.3~3.5s 握手，2.5s 会导致误超时断连）
        if decoded.probeTimeoutSeconds < 6.0 {
            decoded.probeTimeoutSeconds = 6.5
        }
        if decoded.heartbeatIntervalSeconds < 5.0 {
            decoded.heartbeatIntervalSeconds = 6.0
        }
        if decoded.maxConsecutiveFailures < 2 {
            decoded.maxConsecutiveFailures = 2
        }
        // 首次升级到支持亮色主题版本时，默认开启亮色主题
        if !UserDefaults.standard.bool(forKey: lightThemeMigratedKey) {
            decoded.useLightTheme = true
            UserDefaults.standard.set(true, forKey: lightThemeMigratedKey)
            decoded.save()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

/// IP 掩码格式化辅助工具 (如 "143.198.100.110" -> "143.***.***.110")
enum IPMasker {
    static func format(_ ip: String, masked: Bool) -> String {
        let trimmed = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "未配置" }
        guard masked else { return trimmed }

        let parts = trimmed.split(separator: ".")
        if parts.count == 4 {
            return "\(parts[0]).***.***.\(parts[3])"
        }
        // IPv6 或其他格式打码中间部分
        if trimmed.count > 8 {
            let prefix = trimmed.prefix(4)
            let suffix = trimmed.suffix(4)
            return "\(prefix):***:\(suffix)"
        }
        return "***.***.***.***"
    }
}

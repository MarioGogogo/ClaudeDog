import Foundation

/// 实时出口请求日志条目
struct OutboundLogEntry: Identifiable, Equatable {
    enum Category: String, Equatable {
        case claudeProcess = "应用请求"
        case guardProbe = "守卫探针"
        case alert = "安全告警"
    }

    let id = UUID()
    let timestamp: Date
    let category: Category
    let sourceProcess: String      // 如 "Claude[94306]" / "claude-cli" / "GuardProbe"
    let targetAddress: String      // 如 "160.79.104.10:443 (Anthropic)" / "claude.ai:443"
    let viaExitSummary: String     // 如 "→ 198.170.191.208 (utun9)"
    let isSafe: Bool

    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: timestamp)
    }
}

/// 实时扫描 Claude 桌面端 / Helper / CLI 进程的所有活跃出口连接 (lsof) 并记录目标地址
final class OutboundTrafficMonitor {
    private var scanTimer: DispatchSourceTimer?
    private let scanQueue = DispatchQueue(label: "com.claudedog.trafficmonitor", qos: .utility)
    private var seenSocketKeys: Set<String> = []

    var onNewEntries: (([OutboundLogEntry]) -> Void)?

    /// 启动实时进程出口连接监测（每 1.5 秒抓取一次受保护桌面端相关进程的所有对外 TCP 连接）
    func start(
        monitoredApps: @escaping () -> [MonitoredApp] = { MonitoredApp.allCases },
        expectedExitIP: @escaping () -> String,
        activeRouteLabel: @escaping () -> String
    ) {
        stop()
        seenSocketKeys.removeAll()

        let timer = DispatchSource.makeTimerSource(queue: scanQueue)
        timer.schedule(deadline: .now() + 0.2, repeating: 1.5)
        timer.setEventHandler { [weak self] in
            self?.scanMonitoredSockets(
                apps: monitoredApps(),
                expectedExitIP: expectedExitIP(),
                activeRouteLabel: activeRouteLabel()
            )
        }
        timer.resume()
        self.scanTimer = timer
    }

    func stop() {
        scanTimer?.cancel()
        scanTimer = nil
        seenSocketKeys.removeAll()
    }

    private func scanMonitoredSockets(apps: [MonitoredApp], expectedExitIP: String, activeRouteLabel: String) {
        let cmdNames = Array(Set(apps.flatMap(\.lsofCommandNames)))
        guard !cmdNames.isEmpty else { return }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        // 使用 -a (逻辑与) 严格只查询受保护客户端进程的活跃 TCP 连接，+c 0 避免截断长进程名
        var args = ["+c", "0", "-a", "-iTCP", "-sTCP:ESTABLISHED,SYN_SENT", "-n", "-P"]
        for name in cmdNames {
            args.append(contentsOf: ["-c", name])
        }
        proc.arguments = args

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
        } catch {
            return
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8), !output.isEmpty else {
            return
        }

        var currentActiveKeys: Set<String> = []
        var discoveredEntries: [OutboundLogEntry] = []

        for rawLine in output.split(separator: "\n").dropFirst() {
            let line = String(rawLine)
            let columns = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard columns.count >= 9 else { continue }

            let cmd = columns[0].replacingOccurrences(of: "\\x20", with: " ")
            let lowerCmd = cmd.lowercased()
            // 严格只保留受保护的客户端进程，排除 ClaudeDog 及 xray 等其他进程
            let isMonitoredCmd = !lowerCmd.contains("claudedog") && apps.contains { app in
                app.lsofCommandNames.contains {
                    let target = $0.lowercased()
                    return lowerCmd.hasPrefix(target) || target.hasPrefix(lowerCmd)
                }
            }
            guard isMonitoredCmd else {
                continue
            }

            let pid = columns[1]

            // 查找形如 "172.18.0.1:56123->160.79.104.10:443" 的连接字段
            guard let nameCol = columns.first(where: { $0.contains("->") }) else { continue }
            let parts = nameCol.components(separatedBy: "->")
            guard parts.count == 2 else { continue }

            let localEndpoint = parts[0]
            let remoteEndpoint = parts[1]

            let socketKey = "\(pid)|\(localEndpoint)->\(remoteEndpoint)"
            currentActiveKeys.insert(socketKey)

            if !seenSocketKeys.contains(socketKey) {
                seenSocketKeys.insert(socketKey)
                let annotatedTarget = Self.annotateDestination(remoteEndpoint)
                let exitText = expectedExitIP.isEmpty ? activeRouteLabel : expectedExitIP
                let entry = OutboundLogEntry(
                    timestamp: Date(),
                    category: .claudeProcess,
                    sourceProcess: "\(cmd)[\(pid)]",
                    targetAddress: annotatedTarget,
                    viaExitSummary: "→ \(exitText)",
                    isSafe: true
                )
                discoveredEntries.append(entry)
            }
        }

        // 清理已关闭的连接 key，以便后续新发起请求能再次记录
        seenSocketKeys = seenSocketKeys.intersection(currentActiveKeys)

        if !discoveredEntries.isEmpty {
            onNewEntries?(discoveredEntries)
        }
    }

    /// 为常见目标 IP 段补充简明标签
    static func annotateDestination(_ endpoint: String) -> String {
        if endpoint.hasPrefix("160.79.104.") {
            return "\(endpoint) [Anthropic]"
        } else if endpoint.hasPrefix("104.18.") || endpoint.hasPrefix("172.64.") || endpoint.hasPrefix("104.16.") {
            return "\(endpoint) [claude.ai]"
        } else if endpoint.hasPrefix("198.18.") || endpoint.hasPrefix("172.18.") || endpoint.hasPrefix("28.") {
            return "\(endpoint) [TUN隧道]"
        } else if endpoint.hasPrefix("127.0.0.1:") {
            return "\(endpoint) [本地代理]"
        } else if endpoint.hasPrefix("35.") || endpoint.hasPrefix("34.") || endpoint.hasPrefix("142.250.") {
            return "\(endpoint) [Google]"
        }
        return endpoint
    }
}

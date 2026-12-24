import AppKit
import Foundation
import SwiftUI

/// 通道守卫核心状态机
enum ChannelGuardState: Equatable {
    case idle                           // 未进入 / 已断开
    case checking                       // 正在校验通道
    case ready(ProbeResult)             // 检查通过，等待点击“确认进入”
    case active(ProbeResult)            // 已进入，高频心跳 + TUN 守卫运行中
    case tripped(KillSwitchReport)      // 熔断告警，已执行 SIGKILL 强杀
}

@MainActor
final class AppState: ObservableObject {
    @Published var config: GuardConfig {
        didSet {
            config.save()
        }
    }

    @Published var state: ChannelGuardState = .idle
    @Published var lastProbeResult: ProbeResult?
    @Published var tunSnapshot: TunInterfaceSnapshot = TunInterfaceSnapshot(
        isActive: false,
        matchedInterfaces: [],
        summaryText: "待扫描"
    )
    @Published var statusBannerMessage: String = "请先检测专用住宅通道，校验通过后再进入。"
    @Published var isShowingSettings: Bool = false
    @Published var consecutiveFailureCount: Int = 0
    @Published var effectiveRelayPort: Int = 0
    @Published var outboundLogs: [OutboundLogEntry] = []
    @Published var isLogDrawerExpanded: Bool = false
    @Published var showLaunchAppPicker: Bool = false
    @Published var showOnlyClaudeRequestsInLog: Bool = false

    private let networkWatcher = NetworkWatcher()
    private let killSwitchEngine = KillSwitchEngine()
    private let environmentLauncher = EnvironmentLauncher()
    private let localRelayServer = LocalRelayServer()
    private let trafficMonitor = OutboundTrafficMonitor()
    private var heartbeatTask: Task<Void, Never>?

    init() {
        let loaded = GuardConfig.load()
        self.config = loaded
        self.tunSnapshot = NetworkWatcher.scanTunInterfaces(expectedSubnetPrefix: loaded.expectedTunSubnetPrefix)
        setupInterceptorsAndWatchers()
    }

    /// 当前实际用于探测和启动隔离浏览器的本地端口（如启用账密转发则为 Relay 端口）
    var currentEffectiveProxyPort: Int {
        if config.useProxyAuth && effectiveRelayPort > 0 {
            return effectiveRelayPort
        }
        return config.proxyPort
    }

    /// 格式化最近实测时间戳 (如 "01:55:52")
    var formattedLastCheckTime: String {
        guard let ts = lastProbeResult?.timestamp else {
            return "--:--:--"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: ts)
    }

    /// 设置未进入时的 Claude 启动拦截器与网络变化回调
    private func setupInterceptorsAndWatchers() {
        killSwitchEngine.onBlockedUnauthorizedLaunch = { [weak self] warning in
            Task { @MainActor in
                self?.statusBannerMessage = warning
                self?.postSystemNotification(title: "ClaudeDog 启动拦截", body: warning)
            }
        }

        killSwitchEngine.startLaunchInterceptor(
            monitoredApps: { [weak self] in
                self?.config.activeMonitoredApps ?? MonitoredApp.allCases
            },
            shouldBlock: { [weak self] in
                guard let self else { return false }
                guard self.config.blockClaudeWhenInactive else { return false }
                if case .active = self.state {
                    return false
                }
                return true
            }
        )

        networkWatcher.onTunLost = { [weak self] detail in
            Task { @MainActor in
                guard let self else { return }
                switch self.state {
                case .active, .ready:
                    self.triggerKillSwitch(reason: "v2ray TUN 虚拟网卡断开 (\(detail))")
                default:
                    break
                }
            }
        }

        networkWatcher.onSystemProxyLost = { [weak self] detail in
            Task { @MainActor in
                guard let self else { return }
                switch self.state {
                case .active, .ready:
                    self.triggerKillSwitch(reason: "v2ray \(detail)")
                default:
                    break
                }
            }
        }

        networkWatcher.onNetworkPathChanged = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.tunSnapshot = NetworkWatcher.scanTunInterfaces(
                    expectedSubnetPrefix: self.config.expectedTunSubnetPrefix
                )
                // 在 Ready 或 Active 状态下网络路径切换，立即触发一次紧急心跳核验
                switch self.state {
                case .active, .ready:
                    await self.performHeartbeatOnce(simulatedDriftIP: nil)
                default:
                    break
                }
            }
        }

        trafficMonitor.onNewEntries = { [weak self] entries in
            Task { @MainActor in
                guard let self else { return }
                self.appendLogEntries(entries)
            }
        }

        localRelayServer.onTargetConnected = { [weak self] targetHostPort in
            Task { @MainActor in
                guard let self else { return }
                let exitIP = self.lastProbeResult?.ip ?? self.config.expectedIP
                let entry = OutboundLogEntry(
                    timestamp: Date(),
                    category: .claudeProcess,
                    sourceProcess: "SOCKS5 代理",
                    targetAddress: targetHostPort,
                    viaExitSummary: "→ 出口 \(exitIP)",
                    isSafe: true
                )
                self.appendLogEntries([entry])
            }
        }
    }

    func appendLogEntries(_ newItems: [OutboundLogEntry]) {
        outboundLogs.insert(contentsOf: newItems.reversed(), at: 0)
        if outboundLogs.count > 250 {
            outboundLogs.removeLast(outboundLogs.count - 250)
        }
    }

    func clearOutboundLogs() {
        outboundLogs.removeAll()
    }

    /// 准备本地转发网关（仅当开启上游 SOCKS5 账密鉴权时启用，避免多余转发层导致 socket 提前 RST）
    private func ensureRelayIfNeeded() throws {
        if config.useProxyAuth && config.probeMode == .localProxy && config.proxyProtocol == .socks5 {
            let password = KeychainHelper.loadProxyPassword()
            let port = try localRelayServer.start(
                upstreamHost: config.proxyHost,
                upstreamPort: config.proxyPort,
                username: config.proxyUsername,
                password: password
            )
            self.effectiveRelayPort = port
        } else {
            localRelayServer.stop()
            self.effectiveRelayPort = 0
        }
    }

    /// 1. 点击“检测通道”或重新校验
    func checkChannelAndEnter(autoEnterOnSuccess: Bool = true) {
        heartbeatTask?.cancel()
        state = .checking
        statusBannerMessage = "正在校验住宅通道与出口纯净度..."

        Task {
            do {
                try ensureRelayIfNeeded()
                let result = try await ProxyTester.performProbe(
                    config: config,
                    effectiveProxyPort: currentEffectiveProxyPort
                )
                self.lastProbeResult = result
                self.tunSnapshot = result.tunSnapshot
                self.consecutiveFailureCount = 0

                if autoEnterOnSuccess {
                    enterActiveChannel(with: result)
                } else {
                    self.state = .ready(result)
                    self.statusBannerMessage = "检查通过 · 实时监测已启动，点击下方确认进入"
                    // 在「检查通过(.ready)」阶段也立即启动网卡监听与高频心跳，切节点立即告警
                    networkWatcher.startMonitoring(
                        requireTun: config.requireTunInterface,
                        expectedSubnetPrefix: config.expectedTunSubnetPrefix
                    )
                    startHeartbeatLoop()
                }
            } catch let probeErr as ProbeError {
                switch probeErr {
                case .ipMismatch(_, let actual, let region):
                    self.lastProbeResult = ProbeResult(
                        ip: actual,
                        regionCode: "",
                        regionDisplayName: region,
                        ispOrOrg: "Drifted Exit",
                        latencyMs: 0,
                        tunSnapshot: self.tunSnapshot,
                        timestamp: Date()
                    )
                    triggerKillSwitch(reason: probeErr.localizedDescription)
                case .tunInterfaceMissing, .systemProxyCleared:
                    triggerKillSwitch(reason: probeErr.localizedDescription)
                default:
                    self.statusBannerMessage = probeErr.localizedDescription
                    self.state = .idle
                }
            } catch is CancellationError {
                return
            } catch {
                let errMsg = error.localizedDescription
                self.statusBannerMessage = errMsg
                self.state = .idle
            }
        }
    }

    /// 2. 确认进入安全通道：启动高频心跳 + 网卡守卫 + 拉起隔离环境 + 展开底部出口请求监测日志
    func enterActiveChannel(with result: ProbeResult) {
        self.lastProbeResult = result
        self.state = .active(result)
        self.consecutiveFailureCount = 0
        self.isLogDrawerExpanded = true

        if config.launchTargetMode != .isolatedBrowserOnly && config.activeMonitoredApps.count > 1 {
            self.showLaunchAppPicker = true
            self.statusBannerMessage = "通道已锁定 · 请选择要打开的桌面端（其余可随时手动打开）"
        } else {
            let launchInfo = environmentLauncher.launchProtectedEnvironment(
                config: config,
                effectiveProxyPort: currentEffectiveProxyPort
            )
            self.statusBannerMessage = "检查通过 · 登录网页可能需要验证 (\(launchInfo))"
        }

        // 启动秒级 utun 监测
        networkWatcher.startMonitoring(
            requireTun: config.requireTunInterface,
            expectedSubnetPrefix: config.expectedTunSubnetPrefix
        )

        // 启动受保护桌面端实时出口请求扫描 (lsof)
        trafficMonitor.start(
            monitoredApps: { [weak self] in
                self?.config.activeMonitoredApps ?? MonitoredApp.allCases
            },
            expectedExitIP: { [weak self] in
                self?.lastProbeResult?.ip ?? self?.config.expectedIP ?? ""
            },
            activeRouteLabel: { [weak self] in
                guard let self else { return "" }
                return self.config.probeMode == .localProxy
                    ? "\(self.config.proxyHost):\(self.currentEffectiveProxyPort)"
                    : (self.tunSnapshot.matchedInterfaces.first ?? "TUN")
            }
        )

        // 启动 3~5 秒高频出口 IP 心跳守卫
        startHeartbeatLoop()
    }

    /// 3. 点击“断开通道”：主动切断所有 Claude 桌面端、隔离浏览器与 CLI 终端任务，防止切节点或断网时直连泄漏
    func disconnectChannel() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        networkWatcher.stopMonitoring()
        trafficMonitor.stop()
        localRelayServer.stop()
        effectiveRelayPort = 0
        consecutiveFailureCount = 0

        let report = KillSwitchEngine.killImmediately(
            apps: config.activeMonitoredApps,
            includeCLI: true,
            reason: "用户主动点击断开通道"
        )
        environmentLauncher.terminateIsolatedBrowserImmediately()

        state = .idle
        statusBannerMessage = "已断开通道并关闭受保护桌面端与终端任务 (\(report.killedProcesses.joined(separator: ", ")))"
        appendLogEntries([
            OutboundLogEntry(
                timestamp: Date(),
                category: .alert,
                sourceProcess: "主动断开",
                targetAddress: "已终止: \(report.killedProcesses.joined(separator: ", "))",
                viaExitSummary: "通道已关闭",
                isSafe: false
            )
        ])
    }

    /// 按用户点击拉起指定的受保护桌面端
    func launchSelectedApp(_ app: MonitoredApp) {
        let info = environmentLauncher.launchSingleApp(
            app,
            config: config,
            effectiveProxyPort: currentEffectiveProxyPort
        )
        statusBannerMessage = "通道守护中 · \(info)"
    }

    /// 4. 触发毫秒级熔断强杀 (Kill-Switch)
    func triggerKillSwitch(reason: String) {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        networkWatcher.stopMonitoring()
        trafficMonitor.stop()

        // 零延迟 SIGKILL 强杀受保护桌面端全家桶进程 + 关闭隔离浏览器
        let report = KillSwitchEngine.killImmediately(
            apps: config.activeMonitoredApps,
            includeCLI: config.killClaudeCLIOnTrip,
            reason: reason
        )
        environmentLauncher.terminateIsolatedBrowserImmediately()

        self.state = .tripped(report)
        self.statusBannerMessage = "已触发熔断强杀：\(reason)"
        appendLogEntries([
            OutboundLogEntry(
                timestamp: Date(),
                category: .alert,
                sourceProcess: "🚨 紧急熔断",
                targetAddress: reason,
                viaExitSummary: "已强杀 \(report.killedProcesses.joined(separator: ", "))",
                isSafe: false
            )
        ])
        NSSound.beep()
        postSystemNotification(
            title: "🚨 住宅通道异常 · 已紧急熔断",
            body: "\(reason)\n已强制终止: \(report.killedProcesses.joined(separator: ", "))"
        )
    }

    /// 5. 演练测试：模拟上游住宅 IP 漂移或断流，直观验证 0.1 秒强杀与熔断警告
    func simulateIPDriftDrill() {
        Task {
            await performHeartbeatOnce(simulatedDriftIP: "103.214.168.99")
        }
    }

    /// 6. 快捷探测当前代理真实出口并一键填入“指定出口 IP”（方便首次配置）
    func detectAndAdoptCurrentExitIP() {
        Task {
            var tempConfig = config
            tempConfig.expectedIP = "" // 暂时放空以获取真实出口 IP
            tempConfig.requireTunInterface = false
            do {
                try ensureRelayIfNeeded()
                let result = try await ProxyTester.performProbe(
                    config: tempConfig,
                    effectiveProxyPort: currentEffectiveProxyPort
                )
                self.config.expectedIP = result.ip
                self.config.expectedRegion = result.regionDisplayName
                self.lastProbeResult = result
                self.tunSnapshot = result.tunSnapshot
                self.statusBannerMessage = "已自动填入当前实测出口：\(result.ip) · \(result.regionDisplayName)"
            } catch {
                self.statusBannerMessage = "自动探测失败：\(error.localizedDescription)"
            }
        }
    }

    /// 显式打开防泄漏隔离浏览器窗口
    func openIsolatedBrowserWindow() {
        if let msg = environmentLauncher.launchIsolatedBrowser(
            config: config,
            effectiveProxyPort: currentEffectiveProxyPort
        ) {
            statusBannerMessage = msg
        }
    }

    private func startHeartbeatLoop() {
        heartbeatTask?.cancel()
        let baseInterval = max(2.5, config.heartbeatIntervalSeconds)

        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                // 加入随机微抖动 (±0.7s)，避免固定频率机械请求特征
                let jitter = Double.random(in: -0.5...0.8)
                let sleepSecs = max(2.0, baseInterval + jitter)
                try? await Task.sleep(nanoseconds: UInt64(sleepSecs * 1_000_000_000))
                guard !Task.isCancelled, let self else { break }
                await self.performHeartbeatOnce(simulatedDriftIP: nil)
            }
        }
    }

    private func performHeartbeatOnce(simulatedDriftIP: String?) async {
        do {
            let result = try await ProxyTester.performProbe(
                config: config,
                effectiveProxyPort: currentEffectiveProxyPort,
                simulatedDriftIP: simulatedDriftIP
            )
            self.lastProbeResult = result
            self.tunSnapshot = result.tunSnapshot
            self.consecutiveFailureCount = 0
            switch self.state {
            case .active:
                self.state = .active(result)
            case .ready:
                self.state = .ready(result)
            default:
                break
            }
        } catch is CancellationError {
            return
        } catch let probeErr as ProbeError {
            if Task.isCancelled { return }
            // 如果是 IP 漂移或 TUN 消失，零容忍立即熔断！
            switch probeErr {
            case .ipMismatch(_, let actual, let region):
                self.lastProbeResult = ProbeResult(
                    ip: actual,
                    regionCode: "",
                    regionDisplayName: region,
                    ispOrOrg: "Drifted Exit",
                    latencyMs: 0,
                    tunSnapshot: self.tunSnapshot,
                    timestamp: Date()
                )
                triggerKillSwitch(reason: probeErr.localizedDescription)
            case .tunInterfaceMissing, .systemProxyCleared:
                triggerKillSwitch(reason: probeErr.localizedDescription)
            case .networkFailure, .invalidResponse:
                consecutiveFailureCount += 1
                if consecutiveFailureCount >= max(1, config.maxConsecutiveFailures) {
                    triggerKillSwitch(reason: probeErr.localizedDescription)
                }
            }
        } catch {
            if Task.isCancelled { return }
            consecutiveFailureCount += 1
            if consecutiveFailureCount >= max(1, config.maxConsecutiveFailures) {
                triggerKillSwitch(reason: error.localizedDescription)
            }
        }
    }

    /// 播放独立于系统通知静音开关的高辨识度警报提示音（通过主音频声道连续响起警报音）
    private func playEmergencyAlertSound() {
        NSSound.beep()
        NSSound(named: NSSound.Name("Sosumi"))?.play()

        // 使用 afplay 走主媒体声道连响 3 声急促提示音（即使系统通知提示音被静音也能清晰听到）
        DispatchQueue.global(qos: .userInteractive).async {
            let sounds = [
                "/System/Library/Sounds/Sosumi.aiff",
                "/System/Library/Sounds/Ping.aiff",
                "/System/Library/Sounds/Sosumi.aiff"
            ]
            for soundPath in sounds where FileManager.default.fileExists(atPath: soundPath) {
                let player = Process()
                player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
                player.arguments = ["-v", "2.0", soundPath]
                try? player.run()
                player.waitUntilExit()
            }
        }
    }

    private func postSystemNotification(title: String, body: String) {
        playEmergencyAlertSound()
        NSApp.activate(ignoringOtherApps: true)

        let appleScript = """
        display notification "\(body.replacingOccurrences(of: "\"", with: "'"))" with title "\(title.replacingOccurrences(of: "\"", with: "'"))" sound name "Sosumi"
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", appleScript]
        try? proc.run()
    }
}

import SwiftUI

/// 顶部专属柴犬守卫 Logo 视图 —— 结合通道状态呼吸光效，支持亮/暗双主题
struct PortalDoorIconView: View {
    let state: ChannelGuardState
    let isLight: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var strokeColors: [Color] {
        switch state {
        case .idle:
            return isLight
                ? [Color(red: 0.28, green: 0.56, blue: 0.98), Color(red: 0.54, green: 0.36, blue: 0.96)]
                : [Color(red: 0.32, green: 0.54, blue: 0.92), Color(red: 0.52, green: 0.42, blue: 0.85)]
        case .checking:
            return [Color(red: 1.00, green: 0.56, blue: 0.18), Color(red: 0.98, green: 0.32, blue: 0.52)]
        case .ready, .active:
            return [Color(red: 0.06, green: 0.78, blue: 0.56), Color(red: 0.14, green: 0.62, blue: 0.96)]
        case .tripped:
            return [Color(red: 0.98, green: 0.20, blue: 0.34), Color(red: 1.00, green: 0.42, blue: 0.26)]
        }
    }

    var body: some View {
        // 用时间计算视觉效果，避免重复动画事务影响窗口布局。
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4)
            let intensity = reduceMotion ? 0 : (1 - cos(phase * .pi / 2)) / 2
            logo(intensity: intensity)
        }
        .frame(width: 92, height: 92)
    }

    private func logo(intensity: Double) -> some View {
        ZStack {
            // 背景双层活力呼吸柔光晕
            Circle()
                .fill(
                    LinearGradient(
                        colors: strokeColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .opacity(isLight ? 0.14 + 0.18 * intensity : 0.10 + 0.16 * intensity)
                )
                .frame(width: 92, height: 92)
                .blur(radius: 16)

            // 专属柴犬守卫 Logo
            AppLogoProvider.logoImage(size: 82)
                .scaleEffect(0.98 + 0.05 * intensity)
                .shadow(
                    color: (strokeColors.first ?? .blue).opacity(isLight ? 0.25 : 0.38),
                    radius: 10,
                    x: 0,
                    y: 4
                )
        }
    }
}

/// 主看板视图（默认青春多巴胺亮色主题，支持一键切换经典暗夜主题）
struct MainDashboardView: View {
    @ObservedObject var appState: AppState
    @State private var logPanelHeight: CGFloat = 240
    @State private var dragStartHeight: CGFloat? = nil

    private static let versionLabel: String? = {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
            return nil
        }
        return "v\(version) · 构建 \(build)"
    }()

    private var isLight: Bool {
        appState.config.isLightTheme
    }

    // MARK: - 动态主题调色盘 (青春多巴胺亮色 vs 经典暗色)
    private var bgGradientColors: [Color] {
        if isLight {
            return [
                Color(red: 0.91, green: 0.94, blue: 1.00), // 元气晴空冰蓝
                Color(red: 0.98, green: 0.93, blue: 0.98), // 樱花蜜桃粉白
                Color(red: 0.90, green: 0.98, blue: 0.96)  // 薄荷苏打青绿
            ]
        } else {
            return [
                Color(red: 0.12, green: 0.13, blue: 0.20),
                Color(red: 0.09, green: 0.10, blue: 0.16)
            ]
        }
    }

    private var innerBoxBg: Color {
        isLight
            ? Color.white.opacity(0.86)
            : Color(red: 0.08, green: 0.09, blue: 0.14).opacity(0.88)
    }

    private var borderGlow: Color {
        isLight
            ? Color(red: 0.44, green: 0.42, blue: 0.92).opacity(0.18)
            : Color.white.opacity(0.10)
    }

    private var cardShadowColor: Color {
        isLight
            ? Color(red: 0.36, green: 0.34, blue: 0.82).opacity(0.10)
            : Color.black.opacity(0.25)
    }

    private var primaryText: Color {
        isLight ? Color(red: 0.11, green: 0.13, blue: 0.25) : .white
    }

    private var secondaryText: Color {
        isLight ? Color(red: 0.35, green: 0.39, blue: 0.55) : Color.white.opacity(0.70)
    }

    private var mutedText: Color {
        isLight ? Color(red: 0.48, green: 0.52, blue: 0.66) : Color.white.opacity(0.48)
    }

    private var pillBg: Color {
        isLight
            ? Color.white.opacity(0.78)
            : Color.white.opacity(0.07)
    }

    private var emeraldText: Color {
        isLight
            ? Color(red: 0.03, green: 0.68, blue: 0.45)
            : Color(red: 0.28, green: 0.85, blue: 0.58)
    }

    private var dangerText: Color {
        isLight
            ? Color(red: 0.92, green: 0.18, blue: 0.34)
            : Color(red: 1.0, green: 0.38, blue: 0.40)
    }

    private var accentBadgeBg: Color {
        isLight
            ? Color(red: 0.38, green: 0.36, blue: 0.95).opacity(0.10)
            : Color.white.opacity(0.06)
    }

    private var accentBadgeText: Color {
        isLight
            ? Color(red: 0.34, green: 0.30, blue: 0.88)
            : Color.white.opacity(0.75)
    }

    private var mainTitleText: String {
        switch appState.state {
        case .idle:
            return "未进入"
        case .checking:
            return "检测中..."
        case .ready:
            return "检查通过"
        case .active:
            return "已进入"
        case .tripped:
            return "已熔断强杀"
        }
    }

    private var subtitleText: String {
        switch appState.state {
        case .tripped(let report):
            return "检测到异常已强杀 Claude 进程 (\(report.killedProcesses.joined(separator: ", ")))"
        default:
            return "固定使用住宅通道，离开时点击退出。"
        }
    }

    private var formattedExpectedExit: String {
        let ip = IPMasker.format(appState.config.expectedIP, masked: appState.config.maskIPInUI)
        return "\(ip) · \(appState.config.expectedRegion)"
    }

    private var formattedActualExit: String {
        guard let probe = appState.lastProbeResult else {
            return "等待实测校验..."
        }
        let ip = IPMasker.format(probe.ip, masked: appState.config.maskIPInUI)
        return "\(ip) · \(probe.regionDisplayName)"
    }

    private var statusHeadlineColor: Color {
        switch appState.state {
        case .active, .ready:
            return emeraldText
        case .checking:
            return isLight
                ? Color(red: 0.92, green: 0.46, blue: 0.10)
                : Color(red: 0.96, green: 0.76, blue: 0.38)
        case .tripped:
            return dangerText
        case .idle:
            let alertKeywords = ["断开", "关闭", "拦截", "强杀", "漂移", "失败", "异常", "超时", "错误", "阻断"]
            if alertKeywords.contains(where: { appState.statusBannerMessage.contains($0) }) {
                return dangerText
            }
            return secondaryText
        }
    }

    private var subStatusTimestampLine: String {
        switch appState.state {
        case .active(let probe):
            return "最近实测 \(appState.formattedLastCheckTime) (\(probe.latencyMs)ms) · 通道持续监测中"
        case .ready(let probe):
            return "最近实测 \(appState.formattedLastCheckTime) (\(probe.latencyMs)ms) · 实时监测中，点击下方确认进入"
        case .checking:
            return "正在通过独立无痕探针校验出口纯净度..."
        case .tripped(let report):
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss"
            return "熔断时间 \(formatter.string(from: report.timestamp)) · 通道已锁定拦截"
        case .idle:
            if appState.lastProbeResult != nil {
                return "上次实测 \(appState.formattedLastCheckTime) · 当前未开启持续守护"
            }
            return "支持 SOCKS5/HTTP 定向探测与 v2ray TUN 网卡硬锁死"
        }
    }

    private var dashboardBackground: some View {
        ZStack {
            LinearGradient(
                colors: bgGradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if isLight {
                // 左上电光蓝紫柔光球
                Circle()
                    .fill(Color(red: 0.44, green: 0.48, blue: 1.0).opacity(0.22))
                    .frame(width: 250, height: 250)
                    .blur(radius: 55)
                    .offset(x: -135, y: -115)

                // 右侧珊瑚蜜桃粉柔光球
                Circle()
                    .fill(Color(red: 1.0, green: 0.48, blue: 0.70).opacity(0.18))
                    .frame(width: 230, height: 230)
                    .blur(radius: 55)
                    .offset(x: 145, y: 45)

                // 底部薄荷青绿柔光球
                Circle()
                    .fill(Color(red: 0.20, green: 0.88, blue: 0.74).opacity(0.16))
                    .frame(width: 220, height: 220)
                    .blur(radius: 50)
                    .offset(x: -40, y: 240)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: isLight)
        .ignoresSafeArea()
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部快捷工具栏（TUN 状态指示 / 亮暗主题一键切换 / 配置参数）
            topToolbar
                .padding(.horizontal, 20)
                .padding(.top, 14)

            // 顶部大门图标 + 主标题 + 副标题（固定顶部间距，不随窗口拉高下掉）
            VStack(spacing: 8) {
                PortalDoorIconView(state: appState.state, isLight: isLight)

                Text(mainTitleText)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(primaryText)
                    .tracking(1.0)

                Text(subtitleText)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(secondaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 24)
            }
            .padding(.top, 10)
            .padding(.bottom, 18)

            // 核心数据看板
            centralDataCard
                .padding(.horizontal, 26)

            // 双按钮操作区
            dualActionButtons
                .padding(.horizontal, 26)
                .padding(.top, 20)

            // 底部两行小字说明
            VStack(spacing: 5) {
                Text("此处仅检测 Claude 专用通道，普通浏览器使用自己的出口。")
                Text("断开通道将立即关闭 Claude 窗口、进程与终端任务，防止切节点或断网时泄漏 IP。")
            }
            .font(.system(size: 11.5, weight: .regular))
            .foregroundColor(mutedText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, appState.isLogDrawerExpanded ? 10 : 14)

            // 底部可展开的「实时出口请求地址日志」抽屉窗口
            outboundLogDrawer
                .padding(.horizontal, 20)
                .padding(.bottom, 14)

            if let versionLabel = Self.versionLabel {
                Spacer(minLength: 0)

                Text(versionLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(secondaryText)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
        }
        .frame(width: 450)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { dashboardBackground }
        .coordinateSpace(name: "dashboardSpace")
        .sheet(isPresented: $appState.isShowingSettings) {
            SettingsSheetView(appState: appState)
        }
        .sheet(isPresented: $appState.showLaunchAppPicker) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.green.opacity(isLight ? 0.16 : 0.22))
                            .frame(width: 40, height: 40)
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundColor(.green)
                            .font(.system(size: 20))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("安全通道已就绪")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(primaryText)
                        Text("请选择现在要打开的桌面端（其余应用可随时手动打开）")
                            .font(.caption)
                            .foregroundColor(secondaryText)
                    }
                    Spacer()
                }

                VStack(spacing: 10) {
                    ForEach(appState.config.activeMonitoredApps) { targetApp in
                        let isInstalled = FileManager.default.fileExists(atPath: targetApp.appBundlePath)
                        Button {
                            appState.launchSelectedApp(targetApp)
                            appState.showLaunchAppPicker = false
                        } label: {
                            HStack(spacing: 12) {
                                if isInstalled {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: targetApp.appBundlePath))
                                        .resizable()
                                        .interpolation(.high)
                                        .frame(width: 32, height: 32)
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                } else {
                                    Image(systemName: "app.dashed")
                                        .font(.system(size: 24))
                                        .foregroundColor(mutedText)
                                        .frame(width: 32, height: 32)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(targetApp.displayName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(primaryText)
                                    Text(isInstalled ? targetApp.appBundlePath : "未检测到本地安装")
                                        .font(.system(size: 10))
                                        .foregroundColor(mutedText)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text(isInstalled ? "打开 →" : "未安装")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(isInstalled ? .white : mutedText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(isInstalled
                                                  ? LinearGradient(
                                                      colors: [Color(red: 0.35, green: 0.45, blue: 0.98), Color(red: 0.48, green: 0.38, blue: 0.96)],
                                                      startPoint: .leading,
                                                      endPoint: .trailing
                                                  )
                                                  : LinearGradient(colors: [Color.secondary.opacity(0.2)], startPoint: .leading, endPoint: .trailing))
                                    )
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(innerBoxBg)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(borderGlow, lineWidth: 1)
                            )
                            .shadow(color: cardShadowColor, radius: 4, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                        .disabled(!isInstalled)
                    }
                }

                Button {
                    appState.showLaunchAppPicker = false
                } label: {
                    Text("暂不打开，稍后手动启动")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(innerBoxBg.opacity(0.7))
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(borderGlow, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(20)
            .frame(width: 400)
            .background(
                LinearGradient(
                    colors: bgGradientColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }

    private var filteredLogs: [OutboundLogEntry] {
        // 默认严格只展示 Claude 客户端请求与安全告警
        appState.outboundLogs.filter { $0.category != .guardProbe }
    }

    // MARK: - 底部实时出口请求地址监测日志窗口
    private var outboundLogDrawer: some View {
        VStack(spacing: 0) {
            // 抽屉标题栏
            HStack(spacing: 7) {
                Circle()
                    .fill(
                        {
                            if case .active = appState.state { return emeraldText }
                            if case .tripped = appState.state { return dangerText }
                            return isLight
                                ? Color(red: 0.44, green: 0.38, blue: 0.94).opacity(0.65)
                                : mutedText.opacity(0.6)
                        }()
                    )
                    .frame(width: 7, height: 7)

                Text("Claude 客户端出口请求监测 (\(filteredLogs.count))")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(primaryText.opacity(0.88))

                Spacer()

                if appState.isLogDrawerExpanded {
                    Button {
                        appState.clearOutboundLogs()
                    } label: {
                        Text("清空")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(accentBadgeBg)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    appState.isLogDrawerExpanded.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Text(appState.isLogDrawerExpanded ? "收起" : "展开日志")
                            .font(.system(size: 10.5, weight: .semibold))
                        Image(systemName: appState.isLogDrawerExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundColor(isLight ? accentBadgeText : secondaryText)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                isLight
                    ? LinearGradient(
                        colors: [
                            Color(red: 0.42, green: 0.40, blue: 0.96).opacity(0.08),
                            Color(red: 0.95, green: 0.42, blue: 0.68).opacity(0.06)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    : LinearGradient(
                        colors: [Color.white.opacity(0.05), Color.white.opacity(0.05)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
            )

            if appState.isLogDrawerExpanded {
                Divider()
                    .background(borderGlow)

                if filteredLogs.isEmpty {
                    VStack(spacing: 6) {
                        Text("正在监听 Claude 桌面端 / CLI / 隔离浏览器的出口请求...")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(secondaryText)
                        Text("当产生网络请求时，将在此实时显示目标地址与实际出口 IP")
                            .font(.system(size: 10.5))
                            .foregroundColor(mutedText)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: logPanelHeight)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(filteredLogs) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(item.formattedTime)
                                        .foregroundColor(mutedText)
                                        .fixedSize(horizontal: true, vertical: false)

                                    Text(item.sourceProcess)
                                        .foregroundColor(badgeColor(for: item))
                                        .fontWeight(.semibold)
                                        .frame(width: 78, alignment: .leading)
                                        .lineLimit(1)

                                    Text(item.targetAddress)
                                        .foregroundColor(primaryText.opacity(0.92))
                                        .lineLimit(1)
                                        .truncationMode(.middle)

                                    Spacer(minLength: 4)

                                    Text(item.viaExitSummary)
                                        .foregroundColor(item.isSafe ? emeraldText : dangerText)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .font(.system(size: 10.5, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(
                                            item.isSafe
                                                ? (isLight ? Color(red: 0.42, green: 0.46, blue: 0.92).opacity(0.06) : Color.white.opacity(0.025))
                                                : dangerText.opacity(0.12)
                                        )
                                )
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 4)
                    }
                    .frame(height: logPanelHeight)
                }

                // 底部日志框专属拖拽拉伸手柄（仅调整日志框可视高度）
                VStack(spacing: 2) {
                    Capsule()
                        .fill(secondaryText.opacity(0.40))
                        .frame(width: 42, height: 4)
                    Text("按住此处向下拖动可拉大日志观察范围")
                        .font(.system(size: 9.5))
                        .foregroundColor(mutedText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(isLight ? Color(red: 0.45, green: 0.50, blue: 0.90).opacity(0.04) : Color.white.opacity(0.03))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named("dashboardSpace"))
                        .onChanged { value in
                            if dragStartHeight == nil {
                                dragStartHeight = logPanelHeight
                            }
                            if let base = dragStartHeight {
                                let delta = value.location.y - value.startLocation.y
                                let nextHeight = min(650, max(160, base + delta))
                                if abs(nextHeight - logPanelHeight) >= 2 {
                                    logPanelHeight = nextHeight
                                }
                            }
                        }
                        .onEnded { _ in
                            dragStartHeight = nil
                        }
                )
            }
        }
        .background(innerBoxBg)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(borderGlow, lineWidth: 1)
        )
        .shadow(color: cardShadowColor, radius: 10, x: 0, y: 4)
    }

    private func badgeColor(for entry: OutboundLogEntry) -> Color {
        switch entry.category {
        case .claudeProcess:
            return isLight
                ? Color(red: 0.34, green: 0.30, blue: 0.92)
                : Color(red: 0.45, green: 0.78, blue: 1.0)
        case .guardProbe:
            return secondaryText
        case .alert:
            return dangerText
        }
    }

    // MARK: - 顶部轻量状态与主题/设置栏
    private var topToolbar: some View {
        HStack(spacing: 8) {
            // TUN 网卡与代理端口状态胶囊
            HStack(spacing: 5) {
                Circle()
                    .fill(appState.tunSnapshot.isActive ? emeraldText : (isLight ? Color(red: 0.45, green: 0.42, blue: 0.95) : mutedText))
                    .frame(width: 6, height: 6)
                Text(
                    appState.config.probeMode == .localProxy
                        ? "\(appState.config.proxyProtocol.rawValue) \(appState.config.proxyHost):\(String(appState.currentEffectiveProxyPort))"
                        : (appState.tunSnapshot.isActive ? appState.tunSnapshot.summaryText : "TUN 未激活")
                )
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(secondaryText)
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(pillBg)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(borderGlow, lineWidth: 1)
            )

            Spacer()

            // 在已进入状态下提供“模拟 IP 漂移熔断”测试按钮 & 打开隔离浏览器按钮
            if case .active = appState.state {
                Button {
                    appState.openIsolatedBrowserWindow()
                } label: {
                    Label("隔离网页", systemImage: "safari")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isLight ? accentBadgeText : primaryText.opacity(0.82))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(pillBg)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(borderGlow, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("拉起带防 DNS 泄漏参数的独立 Chrome 隔离窗口")

                Button {
                    appState.simulateIPDriftDrill()
                } label: {
                    Label("模拟漂移", systemImage: "bolt.trianglebadge.exclamationmark.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isLight ? Color(red: 0.88, green: 0.24, blue: 0.34) : Color(red: 1.0, green: 0.62, blue: 0.42))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color(red: 1.0, green: 0.30, blue: 0.40).opacity(isLight ? 0.12 : 0.16))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("演练测试：模拟住宅 IP 突然跳变，立即触发 0.1s SIGKILL 强杀 Claude")
            }

            // 亮色 / 暗色主题一键切换胶囊按钮
            Button {
                appState.config.isLightTheme.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isLight ? "sun.max.fill" : "moon.stars.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(
                            isLight
                                ? Color(red: 0.98, green: 0.50, blue: 0.12)
                                : Color(red: 0.72, green: 0.66, blue: 1.0)
                        )
                    Text(isLight ? "亮色" : "暗色")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(isLight ? primaryText.opacity(0.85) : secondaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(pillBg)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(borderGlow, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("点击切换青春亮色主题 / 经典暗色主题")

            Button {
                appState.isShowingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isLight ? accentBadgeText : secondaryText)
                    .frame(width: 28, height: 28)
                    .background(pillBg)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(borderGlow, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("配置指定住宅出口 IP、本地 v2ray 端口与熔断策略")
        }
    }

    // MARK: - 中央核心数据看板
    private var centralDataCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 第一行：指定出口 + 小眼睛掩码开关
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    Text("指定出口")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(accentBadgeText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(accentBadgeBg)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    Text(formattedExpectedExit)
                        .foregroundColor(primaryText)
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                }

                Spacer()

                Button {
                    appState.config.maskIPInUI.toggle()
                } label: {
                    Image(systemName: appState.config.maskIPInUI ? "eye.fill" : "eye.slash.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(isLight ? accentBadgeText : secondaryText)
                        .padding(5)
                        .background(accentBadgeBg)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(appState.config.maskIPInUI ? "点击显示完整 IP" : "点击隐藏中间 IP 段")
            }

            // 第二行：专用实测
            HStack(spacing: 8) {
                Text("专用实测")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(
                        {
                            if case .active = appState.state { return emeraldText }
                            if case .ready = appState.state { return emeraldText }
                            if case .tripped = appState.state { return dangerText }
                            return accentBadgeText
                        }()
                    )
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        {
                            if case .active = appState.state { return emeraldText.opacity(0.12) }
                            if case .ready = appState.state { return emeraldText.opacity(0.12) }
                            if case .tripped = appState.state { return dangerText.opacity(0.12) }
                            return accentBadgeBg
                        }()
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text(formattedActualExit)
                    .foregroundColor(
                        {
                            if case .tripped = appState.state { return dangerText }
                            return primaryText
                        }()
                    )
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                Spacer()
            }

            Divider()
                .background(borderGlow)
                .padding(.vertical, 2)

            // 第三行：检查通过绿字 / 熔断红字
            Text(appState.statusBannerMessage)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(statusHeadlineColor)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            // 第四行：最近实测时间 + 持续监测状态
            Text(subStatusTimestampLine)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundColor(mutedText)
        }
        .font(.system(size: 13.5, weight: .medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(innerBoxBg)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isLight
                        ? LinearGradient(
                            colors: [
                                Color(red: 0.42, green: 0.38, blue: 0.96).opacity(0.28),
                                Color(red: 0.96, green: 0.42, blue: 0.68).opacity(0.22),
                                Color(red: 0.16, green: 0.82, blue: 0.66).opacity(0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        : LinearGradient(
                            colors: [borderGlow, borderGlow],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                    lineWidth: 1.2
                )
        )
        .shadow(color: cardShadowColor, radius: 14, x: 0, y: 6)
    }

    // MARK: - 双按钮操作区
    private var dualActionButtons: some View {
        HStack(spacing: 14) {
            // 左主按钮
            Button {
                switch appState.state {
                case .idle, .tripped:
                    appState.checkChannelAndEnter(autoEnterOnSuccess: false)
                case .ready(let result):
                    appState.enterActiveChannel(with: result)
                case .active:
                    appState.checkChannelAndEnter(autoEnterOnSuccess: true)
                case .checking:
                    break
                }
            } label: {
                HStack(spacing: 6) {
                    if case .checking = appState.state {
                        ProgressView()
                            .controlSize(.small)
                            .tint(leftButtonForeground)
                    }
                    Text(leftButtonTitle)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(leftButtonBackground)
                .foregroundColor(leftButtonForeground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            isLight
                                ? Color(red: 0.42, green: 0.38, blue: 0.94).opacity(0.25)
                                : borderGlow,
                            lineWidth: 1.1
                        )
                )
                .shadow(
                    color: isLight ? Color(red: 0.38, green: 0.36, blue: 0.88).opacity(0.08) : .clear,
                    radius: 6,
                    x: 0,
                    y: 3
                )
            }
            .buttonStyle(.plain)
            .disabled(appState.state == .checking)

            // 右次按钮（断开通道 / 检测并进入）
            Button {
                switch appState.state {
                case .active, .ready, .checking:
                    appState.disconnectChannel()
                case .idle, .tripped:
                    appState.checkChannelAndEnter(autoEnterOnSuccess: true)
                }
            } label: {
                Text(rightButtonTitle)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(rightButtonBackground)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(
                        color: rightButtonShadowColor,
                        radius: 8,
                        x: 0,
                        y: 4
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var rightButtonShadowColor: Color {
        guard isLight else { return .clear }
        switch appState.state {
        case .active, .ready:
            return Color(red: 0.95, green: 0.28, blue: 0.45).opacity(0.30)
        default:
            return Color(red: 0.44, green: 0.32, blue: 0.96).opacity(0.30)
        }
    }

    private var leftButtonTitle: String {
        switch appState.state {
        case .idle:
            return "检测通道"
        case .checking:
            return "校验中..."
        case .ready:
            return "确认进入"
        case .active:
            return "已确认进入"
        case .tripped:
            return "重新检测通道"
        }
    }

    private var rightButtonTitle: String {
        switch appState.state {
        case .active, .ready, .checking:
            return "断开通道"
        case .idle, .tripped:
            return "检测并进入"
        }
    }

    private var leftButtonBackground: Color {
        if isLight {
            switch appState.state {
            case .active:
                return Color(red: 0.85, green: 0.97, blue: 0.92)
            case .ready:
                return Color(red: 0.08, green: 0.76, blue: 0.52)
            case .idle, .tripped, .checking:
                return Color.white.opacity(0.92)
            }
        } else {
            switch appState.state {
            case .active:
                return Color.white.opacity(0.10)
            case .ready:
                return Color(red: 0.24, green: 0.65, blue: 0.48)
            case .idle, .tripped, .checking:
                return Color.white.opacity(0.14)
            }
        }
    }

    private var leftButtonForeground: Color {
        if isLight {
            switch appState.state {
            case .active:
                return Color(red: 0.05, green: 0.58, blue: 0.40)
            case .ready:
                return .white
            default:
                return Color(red: 0.32, green: 0.28, blue: 0.86)
            }
        } else {
            switch appState.state {
            case .active:
                return Color.white.opacity(0.55)
            default:
                return Color.white.opacity(0.95)
            }
        }
    }

    private var rightButtonBackground: LinearGradient {
        if isLight {
            switch appState.state {
            case .active, .ready:
                // 青春亮色下「断开通道」采用元气珊瑚玫红渐变
                return LinearGradient(
                    colors: [
                        Color(red: 0.98, green: 0.34, blue: 0.50),
                        Color(red: 0.92, green: 0.24, blue: 0.42)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            default:
                // 青春亮色下「检测并进入」采用多巴胺电光紫蓝 -> 霓虹粉紫渐变
                return LinearGradient(
                    colors: [
                        Color(red: 0.34, green: 0.36, blue: 0.98),
                        Color(red: 0.56, green: 0.32, blue: 0.96),
                        Color(red: 0.86, green: 0.32, blue: 0.72)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        } else {
            switch appState.state {
            case .active, .ready:
                return LinearGradient(
                    colors: [Color(red: 0.25, green: 0.28, blue: 0.42), Color(red: 0.25, green: 0.28, blue: 0.42)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            default:
                return LinearGradient(
                    colors: [Color(red: 0.22, green: 0.26, blue: 0.38), Color(red: 0.22, green: 0.26, blue: 0.38)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }
}

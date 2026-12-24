import AppKit
import SwiftUI

/// 代理配置、熔断策略与 v2ray 防泄漏规则生成弹窗
struct SettingsSheetView: View {
    @ObservedObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var proxyPassword: String = KeychainHelper.loadProxyPassword()
    @State private var copiedV2RayToast: Bool = false

    private var isLight: Bool {
        appState.config.isLightTheme
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏 + 主题切换 + 完成按钮
            HStack(spacing: 12) {
                AppLogoProvider.logoImage(size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("通道守卫与双重锁死配置")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("配置住宅出口 IP、本地 v2ray 端口及毫秒级 SIGKILL 熔断规则")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Spacer()

                // 主题模式快速切换
                Picker(
                    "界面主题",
                    selection: Binding(
                        get: { appState.config.isLightTheme },
                        set: { appState.config.isLightTheme = $0 }
                    )
                ) {
                    Text("☀️ 青春亮色").tag(true)
                    Text("🌙 经典暗色").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)

                Button("完成") {
                    KeychainHelper.saveProxyPassword(proxyPassword)
                    appState.config.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. 指定住宅出口配置
                    GroupBox(label: Label("1. 目标住宅出口锁定 (Hard-Lock)", systemImage: "lock.shield")) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("指定住宅 IP:")
                                    .frame(width: 95, alignment: .leading)
                                TextField("例如 143.198.100.110", text: $appState.config.expectedIP)
                                    .textFieldStyle(.roundedBorder)
                                Button("填入当前实测 IP") {
                                    appState.detectAndAdoptCurrentExitIP()
                                }
                                .help("通过当前代理端口探测真实出口 IP 并自动填入")
                            }

                            HStack {
                                Text("归属地标签:")
                                    .frame(width: 95, alignment: .leading)
                                TextField("例如 美国 / 英国 / 日本", text: $appState.config.expectedRegion)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 160)
                                Spacer()
                                Toggle("界面默认打码 IP", isOn: $appState.config.maskIPInUI)
                            }
                        }
                        .padding(8)
                    }

                    // 2. 代理探测通道与 TUN 锁死
                    GroupBox(label: Label("2. 本地 v2ray 端口与 TUN 网卡监测", systemImage: "network")) {
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("探测路由模式:", selection: $appState.config.probeMode) {
                                ForEach(ProbeRouteMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }

                            if appState.config.probeMode == .localProxy {
                                HStack {
                                    Picker("协议:", selection: $appState.config.proxyProtocol) {
                                        ForEach(ProxyProtocolType.allCases) { proto in
                                            Text(proto.rawValue).tag(proto)
                                        }
                                    }
                                    .frame(width: 150)

                                    Text("地址:")
                                    TextField("127.0.0.1", text: $appState.config.proxyHost)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 120)

                                    Text("端口:")
                                    TextField("10808", value: $appState.config.proxyPort, format: .number.grouping(.never))
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 75)
                                }

                                Toggle("上游 SOCKS5 需要账密鉴权（启用内置 LocalRelay 本地免密转发）", isOn: $appState.config.useProxyAuth)
                                if appState.config.useProxyAuth {
                                    HStack {
                                        TextField("代理用户名", text: $appState.config.proxyUsername)
                                            .textFieldStyle(.roundedBorder)
                                        SecureField("代理密码 (加密存入 Keychain)", text: $proxyPassword)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                }
                            }

                            Divider()

                            Toggle(isOn: $appState.config.requireTunInterface) {
                                HStack(spacing: 2) {
                                    Text("强制要求 v2ray TUN 虚拟网卡 (utunX) 在线（网卡消失零延迟强杀）")
                                    Text("（强烈建议勾选✅）")
                                        .foregroundColor(.red)
                                        .fontWeight(.semibold)
                                }
                            }

                            HStack {
                                Text("TUN 网段前缀:")
                                    .frame(width: 95, alignment: .leading)
                                TextField("可选，如 198.18. 或 172.19.（留空匹配任意活跃 utun）", text: $appState.config.expectedTunSubnetPrefix)
                                    .textFieldStyle(.roundedBorder)
                            }

                            HStack {
                                Text("当前系统 utun:")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(appState.tunSnapshot.summaryText)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(appState.tunSnapshot.isActive ? .green : .orange)
                                Spacer()
                                Button("刷新网卡") {
                                    appState.tunSnapshot = NetworkWatcher.scanTunInterfaces(
                                        expectedSubnetPrefix: appState.config.expectedTunSubnetPrefix
                                    )
                                }
                                .controlSize(.small)
                            }
                        }
                        .padding(8)
                    }

                    // 3. 进程强杀与隔离启动策略
                    GroupBox(label: Label("3. 毫秒级熔断强杀 (Kill-Switch) & 隔离环境", systemImage: "bolt.shield")) {
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("进入通道动作:", selection: $appState.config.launchTargetMode) {
                                ForEach(LaunchTargetMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }

                            HStack {
                                Text("心跳间隔(秒):")
                                TextField("4.0", value: $appState.config.heartbeatIntervalSeconds, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 60)

                                Text("单次超时(秒):")
                                TextField("2.5", value: $appState.config.probeTimeoutSeconds, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 60)

                                Text("容忍超时次数:")
                                TextField("1", value: $appState.config.maxConsecutiveFailures, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 50)
                            }

                            Toggle("未进入通道前，自动拦截用户手动打开受保护桌面端", isOn: $appState.config.blockClaudeWhenInactive)
                            Toggle("触发熔断时，同时强杀终端 `claude` Code CLI 进程", isOn: $appState.config.killClaudeCLIOnTrip)

                            Divider().padding(.vertical, 2)
                            Text("监听与保护目标桌面端：")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            HStack(spacing: 14) {
                                ForEach(MonitoredApp.allCases) { targetApp in
                                    Toggle(targetApp.displayName, isOn: Binding(
                                        get: { appState.config.activeMonitoredApps.contains(targetApp) },
                                        set: { isOn in
                                            var current = appState.config.activeMonitoredApps
                                            if isOn {
                                                if !current.contains(targetApp) {
                                                    current.append(targetApp)
                                                }
                                            } else if current.count > 1 {
                                                current.removeAll { $0 == targetApp }
                                            }
                                            appState.config.activeMonitoredApps = current
                                        }
                                    ))
                                }
                            }
                        }
                        .padding(8)
                    }

                    // 4. v2ray 防 Fallback 泄漏配置生成
                    GroupBox(label: Label("4. v2ray / Xray 进程与域名硬隔离配置模板", systemImage: "doc.text.magnifyingglass")) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("将以下路由规则加入 v2ray，禁止 claude-residential 走 fallback 或负载均衡：")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button(copiedV2RayToast ? "已复制 ✓" : "一键复制 JSON") {
                                    let json = V2RayRuleGenerator.generateV2RayConfig(config: appState.config)
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(json, forType: .string)
                                    copiedV2RayToast = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                        copiedV2RayToast = false
                                    }
                                }
                                .controlSize(.small)
                            }

                            ScrollView(.horizontal, showsIndicators: true) {
                                Text(V2RayRuleGenerator.generateV2RayConfig(config: appState.config))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(isLight ? Color(red: 0.16, green: 0.18, blue: 0.34) : .white.opacity(0.9))
                                    .padding(8)
                            }
                            .frame(height: 120)
                            .background(
                                isLight
                                    ? Color(red: 0.93, green: 0.95, blue: 1.00)
                                    : Color.black.opacity(0.25)
                            )
                            .cornerRadius(6)
                        }
                        .padding(8)
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 560, height: 600)
        .preferredColorScheme(isLight ? .light : .dark)
    }
}

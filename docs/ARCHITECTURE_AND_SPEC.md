# ClaudeDog 系统架构与核心技术规范 (Architecture & Specification)

## 1. 项目定位与核心目标

**ClaudeDog** 是专为保护贵重 Claude 专用住宅/静态出口 IP 设计的原生桌面通道守卫与反泄漏应用。

### 核心痛点与解决思路
1. **防 IP 污染与账号封控**：Claude (Anthropic) 对网络出口 IP 纯净度、归属地一致性要求极高。若梯子掉线回退为大陆直连、或代理节点自动负载均衡跳变至数据中心机房 IP，极易触发 Claude 账号封禁或风控真人验证。
2. **防 DNS/流量本地泄漏**：部分应用或插件不完全走系统代理，甚至使用本地运营商 DNS 抢答。
3. **零容忍熔断机制 (Kill-Switch)**：检测到任何非目标出口特征或通道异常，0.1 秒内强制杀死所有 Claude 进程，杜绝请求直连发出的可能性。
4. **探针隐形保护**：绝不直接高频请求 `claude.ai`，避免被 Cloudflare WAF 识别为高频爬虫或恶意 Bot。

---

## 2. 状态机模型 (Channel Guard State Machine)

```mermaid
stateDiagram-v2
    [*] --> Idle: 应用启动
    Idle --> Checking: 点击「检测通道」/「检测并进入」
    Checking --> Ready: 探针通过 & autoEnter=false (启动后台监控)
    Checking --> Active: 探针通过 & autoEnter=true (拉起客户端+展开日志)
    Checking --> Idle: 校验失败(非漂移类网络错误)
    Checking --> Tripped: 校验发现 IP 漂移 / TUN 丢失 / 系统代理清除
    
    Ready --> Active: 点击「确认进入」
    Ready --> Tripped: 切节点 IP 漂移 / 代理清除 / TUN 掉线
    Ready --> Idle: 点击「断开通道」(强杀 Claude 进程 + 标红提示)
    
    Active --> Active: 周期性随机心跳 (6.0s ± 0.7s)
    Active --> Tripped: 切节点 IP 漂移 / 代理清除 / TUN 掉线
    Active --> Idle: 点击「断开通道」(强杀 Claude 进程 + 标红提示)
    
    Tripped --> Checking: 点击「重新检测通道」
```

### 状态定义说明
1. **`Idle`（未进入 / 断开）**
   - 停止心跳检测与 TUN 监控。
   - 启动拦截器持续生效（用户手动双击启动 `Claude.app` 将被拦截秒杀）。
   - 若因主动点击「断开通道」、启动拦截、连接超时或探测异常回到 `Idle`，状态提示文案与底部断开日志均以**醒目高饱和红色字体**展示。
2. **`Checking`（校验中）**
   - 启动/核验本地 Relay 中继网关。
   - 请求多出口探针获取实测出口 IP。
3. **`Ready`（检查通过 · 待进入）**
   - 单次检测通过，显示翡翠绿字。
   - **立即启动后台心跳监测与 TUN/系统代理监控**，切节点立刻报警。
4. **`Active`（已进入 · 持续守护中）**
   - 拉起 Claude 客户端或独立隔离浏览器。
   - 展开底部出口请求实时流量日志抽屉。
   - 维持高频出口心跳校验（带时间微抖动）。
5. **`Tripped`（已触发紧急熔断）**
   - 停止定时器与监控。
   - 零延迟发送 `SIGKILL` 强杀所有 Claude 相关桌面端、CLI、Helper 与浏览器进程。
   - 响高辨识度警报音 + 系统通知 + 窗口自动弹到最前端标红提示。

---

## 3. UI/UX 视觉与交互设计规范 (Design System)

### 3.1 双主题色彩体系（默认青春亮色 + 经典暗色一键切换）
- **默认主题**：`useLightTheme = true`（青春多巴胺亮色主题），配置持久化于 `UserDefaults`（Windows 版对应本地 JSON 配置），首次升级自动迁移至亮色模式。
- **三处切换入口**：
  1. 主界面右上角工具栏 `☀️ 亮色` / `🌙 暗色` 胶囊按钮。
  2. 设置弹窗顶部标题栏分段控制器（`☀️ 青春亮色` / `🌙 经典暗色`）。
  3. 系统菜单栏常驻菜单 (`MenuBarExtra`) 快捷切换项。
- **调色盘对照表 (Color Tokens)**：

| 视觉元素 | 青春亮色主题 (Light - 默认) | 经典暗色主题 (Dark) |
|---|---|---|
| **窗口背景渐变** | 晴空冰蓝 `#E8F0FF` → 樱花蜜桃粉 `#FAE8FA` → 薄荷青绿 `#E6FAF5` + 三层柔光弥散光斑 | 深空蓝黑 `#1F2133` → 暗夜黑 `#171A29` |
| **卡片容器背景** | 高透毛玻璃白 `rgba(255,255,255,0.86)` + 幻彩渐变描边 | 深色半透明 `rgba(20,23,36,0.88)` + 微白描边 |
| **主标题文字** | 深邃海军蓝 `#1C2140` | 纯白 `#FFFFFF` |
| **安全/通过文字** | 翡翠薄荷绿 `#08AD73` | 荧光绿 `#47D994` |
| **警告/已断开/熔断文字** | **醒目绯红 `#EB2E57`**（涵盖已断开、拦截、强杀、超时、漂移） | **高亮珊瑚红 `#FF6166`** |
| **主行动按钮渐变** | 电光紫蓝 `#575CFA` → 霓虹紫 `#8F52F5` → 莓果粉 `#DB52B8` | 深灰蓝 `#384261` |
| **断开通道按钮渐变** | 元气珊瑚粉 `#FA5780` → 玫红 `#EB3D6B` | 暗青灰 `#40476B` |

### 3.2 品牌视觉与专属图标 (`Logo.png`)
- **全局统一 Logo**：采用专属设计的「柴犬持盾守卫 + 拦截非法网页直连」3D 图标 (`Logo.png`)。
- **四处展示位置**：
  1. **系统应用图标 (`AppIcon.icns` / `applicationIconImage`)**：程序坞 (Dock)、Finder 与应用切换器展示高清多尺寸图标。
  2. **主面板顶部英雄区 (`PortalDoorIconView`)**：82×82 高清柴犬守卫图标，叠加随通道状态变色的双层呼吸光晕。
  3. **设置弹窗标题栏**：38×38 品牌图标前缀。
  4. **状态栏菜单弹窗**：22×22 品牌图标前缀。

### 3.3 底部可拖拽实时流量日志抽屉
- **纯净过滤**：默认严格过滤掉守卫自身探针心跳 (`guardProbe`)，仅展示 **Claude 客户端外联请求 (`claudeProcess`)** 与 **安全/断开/熔断告警 (`alert`)**。
- **独立拉伸手柄**：按住抽屉底部胶囊手柄上下拖拽可动态调整日志区高度 (`160pt ~ 650pt`)，主面板采用 `.top` 对齐确保顶部图标与标题绝不随窗口拉高而下移。

---

## 4. 核心子系统与源码模块实现

### 4.1 探针与多出口检测引擎 (`ProxyTester.swift`)
- **多中立边缘探针轮询 (Round-Robin)**：
  - `https://1.1.1.1/cdn-cgi/trace`
  - `https://www.cloudflare.com/cdn-cgi/trace`
  - `https://one.one.one.one/cdn-cgi/trace`
  - 备用：`https://api.ipify.org?format=json`
- **风控规避准则**：
  - 100% 零请求 `claude.ai` 和 `anthropic.com`，彻底避免增加目标域名的 WAF 速率计数与降低住宅 IP 评分。
  - 请求带标准 User-Agent (`curl/8.7.1`)，使用零缓存临时会话 (`urlCache = nil`)，探测完毕立即销毁释放内存。
  - 心跳定时器加入 `[-0.5s, +0.8s]` 随机时间微抖动（Jitter），杜绝机器固定频次特征。
- **高延迟与超时容忍**：
  - 住宅代理通常存在 2.3s ~ 3.5s 物理握手延迟，单次超时预算设为 `6.5s`，连续失败容忍度为 2 次，避免正常波动引起误判误杀。
  - **但一旦实测 IP 发生改变（不等于预设住宅出口 IP），零容忍第 1 次立即熔断！**

### 4.2 虚拟网卡与系统代理守卫 (`NetworkWatcher.swift`)
1. **TUN 虚拟网卡监控**：
   - 通过系统级 API 扫描当前所有包含 IPv4 地址的 `utun*` 虚拟接口。
   - 每 1.0 秒轮询一次，并结合系统网络路径变化通知（`NWPathMonitor`）。
2. **macOS 系统代理开关监控**：
   - 通过 `CFNetworkCopySystemProxySettings()` 获取当前网络服务代理字典。
   - 1 秒内检测 v2ray 是否从「自动配置系统代理」切为「清除系统代理」，一旦系统代理失效立即熔断。

### 4.3 毫秒级强杀与启动拦截 (`KillSwitchEngine.swift`)
1. **毫秒级 SIGKILL**：
   - 遍历系统进程，匹配 `bundleIdentifier` 包含 `com.anthropic.claudefordesktop` 或进程名以 `Claude` 开头的进程，直接调用 Darwin `kill(pid, SIGKILL)`。
   - 执行 `pkill -9 -f Claude.app/Contents` 兜底清理残留的 Renderer / GPU / MCP 子进程。
   - 执行 `pkill -9 -x claude` 强杀终端 Claude Code CLI 任务。
2. **启动拦截器**：
   - 监听系统应用启动通知（`NSWorkspace.didLaunchApplicationNotification`）。
   - 在 `Idle` 状态下如果用户误点或系统启动项带起 `Claude.app`，在应用展示主界面前直接 `SIGKILL` 终止，并弹出红色警告。

### 4.4 实时出口流量与请求监测 (`OutboundTrafficMonitor.swift`)
- **连接抓取**：
  - 每 1.5 秒通过 `/usr/sbin/lsof -a -iTCP -sTCP:ESTABLISHED,SYN_SENT -n -P -c Claude -c claude` 扫描所有 Claude 客户端发出的外联 TCP 状态。
  - 严格限制只记录 Claude 客户端（排除 xray、claudedog 等自身或其他进程），最多保留最近 250 条日志，防止长时间挂机内存增长。
- **智能标签解析**：
  - `160.79.104.x` -> `[Anthropic]`
  - `104.16/18.x`, `172.64.x` -> `[claude.ai]`
  - `198.18.x`, `172.18.x` -> `[TUN隧道]`
  - `127.0.0.1:x` -> `[本地代理]`

### 4.5 隔离 Chromium 运行沙箱 (`EnvironmentLauncher.swift`)
- 自动检测并拉起 Chrome / Edge / Brave / Chromium。
- 注入严格隔离参数：
  - `--proxy-server=socks5://127.0.0.1:PORT`：强制走专用代理。
  - `--host-resolver-rules="MAP * ~NOTFOUND , EXCLUDE 127.0.0.1"`：**强制远程 DNS 解析**，禁用本地系统 DNS 抢答。
  - `--user-data-dir=~/Library/Application Support/ClaudeDog/IsolatedChromeProfile`：独立无痕 Profile，隔离本地其它 Cookie 与缓存。

### 4.6 SOCKS5 账密自动握手中继 (`LocalRelayServer.swift`)
- 针对需要用户名/密码鉴权的上游住宅代理，在本地启动无鉴权轻量转发端口，自动向上游完成 RFC 1928 / RFC 1929 账密认证后透明转发双向字节流。
- 监听并嗅探 SOCKS5 `CONNECT` 帧中的目标域名与端口。

---

## 5. 关键文件与构建打包索引

| 模块类别 | 文件路径 | 核心职责 |
|---|---|---|
| 一键打包脚本 | `package_app.sh` | Release 编译、生成 `.icns` 图标、组装并签名 `ClaudeDog.app` |
| 品牌图标资源 | `Logo.png` / `Sources/ClaudeDog/Resources/Logo.png` | 专属柴犬守卫高清图标源文件 |
| 应用入口 | `Sources/ClaudeDog/App/ClaudeDogApp.swift` | 窗口配置、Dock 图标绑定、菜单栏常驻图标 (MenuBarExtra) |
| 状态总控 | `Sources/ClaudeDog/App/AppState.swift` | 状态机逻辑、定时心跳调度、系统通知与警报触发 |
| 探针引擎 | `Sources/ClaudeDog/Core/ProxyTester.swift` | 多中立出口探测、IP 比对、超时与失败统计 |
| 网卡监控 | `Sources/ClaudeDog/Core/NetworkWatcher.swift` | utun 网卡检测、系统代理开关监控 |
| 流量监听 | `Sources/ClaudeDog/Core/OutboundTrafficMonitor.swift` | Claude 活跃进程 TCP 目标端口嗅探与日志流 |
| 熔断强杀 | `Sources/ClaudeDog/Core/KillSwitchEngine.swift` | 毫秒级 SIGKILL、进程启动拦截 |
| 环境拉起 | `Sources/ClaudeDog/Core/EnvironmentLauncher.swift` | 防 DNS 泄漏隔离 Chromium 浏览器与桌面端启动 |
| 本地中继 | `Sources/ClaudeDog/Core/LocalRelayServer.swift` | SOCKS5 账密免密本地转换与 CONNECT 域名嗅探 |
| 数据模型 | `Sources/ClaudeDog/Models/GuardConfig.swift` | 亮/暗主题与代理配置持久化、IP 掩码工具 |
| 用户界面 | `Sources/ClaudeDog/Views/MainDashboardView.swift` | 青春亮色/暗色双主题面板、Logo 呼吸灯、标红警告、日志抽屉 |
| 设置弹窗 | `Sources/ClaudeDog/Views/SettingsSheetView.swift` | 主题分段切换、参数配置面板与 v2ray 规则导出 |

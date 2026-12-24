import Foundation

/// 一键生成防 Fallback 泄漏的 v2ray / Xray 及 sing-box 硬锁死路由规则
enum V2RayRuleGenerator {

    static func generateV2RayConfig(config: GuardConfig) -> String {
        let host = config.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = config.proxyPort
        let expectedIP = config.expectedIP.trimmingCharacters(in: .whitespacesAndNewlines)

        let processList = config.activeMonitoredApps
            .flatMap(\.processNamesForV2Ray)
            .map { "                  \"\($0)\"" }
            .joined(separator: ",\n")

        let appDomains = config.activeMonitoredApps
            .flatMap(\.domainsForV2Ray)
        let allDomains = (["geosite:anthropic"] + appDomains + [
            "domain:cloudflare.com",
            "domain:one.one.one.one",
            "domain:api.ipify.org"
        ]).map { "                  \"\($0)\"" }
          .joined(separator: ",\n")

        return """
        {
          "_comment": "ClaudeDog 双重锁死配置 — 严禁将 claude-residential 放入 balancer 或 urltest",
          "routing": {
            "domainStrategy": "AsIs",
            "rules": [
              {
                "type": "field",
                "process": [
        \(processList)
                ],
                "outboundTag": "claude-residential"
              },
              {
                "type": "field",
                "domain": [
        \(allDomains)
                ],
                "outboundTag": "claude-residential"
              }
            ]
          },
          "outbounds": [
            {
              "tag": "claude-residential",
              "protocol": "\(config.proxyProtocol == .socks5 ? "socks" : "http")",
              "settings": {
                "servers": [
                  {
                    "address": "\(expectedIP.isEmpty ? host : expectedIP)",
                    "port": \(port)
                  }
                ]
              }
            },
            {
              "tag": "block",
              "protocol": "blackhole"
            }
          ]
        }
        """
    }
}

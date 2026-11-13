import Foundation

/// 一键生成防 Fallback 泄漏的 v2ray / Xray 及 sing-box 硬锁死路由规则
enum V2RayRuleGenerator {

    static func generateV2RayConfig(config: GuardConfig) -> String {
        let host = config.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = config.proxyPort
        let expectedIP = config.expectedIP.trimmingCharacters(in: .whitespacesAndNewlines)

        return """
        {
          "_comment": "ClaudeDog 双重锁死配置 — 严禁将 claude-residential 放入 balancer 或 urltest",
          "routing": {
            "domainStrategy": "AsIs",
            "rules": [
              {
                "type": "field",
                "process": [
                  "Claude",
                  "Claude Helper",
                  "Claude Helper (Renderer)",
                  "Claude Helper (GPU)",
                  "Claude Helper (Plugin)",
                  "claude"
                ],
                "outboundTag": "claude-residential"
              },
              {
                "type": "field",
                "domain": [
                  "geosite:anthropic",
                  "domain:claude.ai",
                  "domain:anthropic.com",
                  "domain:cloudflare.com",
                  "domain:one.one.one.one",
                  "domain:api.ipify.org"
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

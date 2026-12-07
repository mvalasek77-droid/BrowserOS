import Foundation
import CFNetwork

/// Reads the system proxy configuration. A global HTTP proxy or PAC file is how a
/// malicious configuration profile silently routes all traffic through an attacker.
struct ProxyVPNCheck: SecurityCheck {
    let name = "Proxy & VPN"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            return [Finding(id: "network.proxy", category: .network, title: "Proxy settings unavailable",
                            detail: "iOS did not return proxy settings.", severity: .info)]
        }
        var findings: [Finding] = []

        #if DEBUG
        VPNProbeLog.report(settings: settings)
        #endif

        let httpEnabled = (settings[kCFNetworkProxiesHTTPEnable as String] as? NSNumber)?.boolValue ?? false
        let httpHost = settings[kCFNetworkProxiesHTTPProxy as String] as? String
        let httpPort = (settings[kCFNetworkProxiesHTTPPort as String] as? NSNumber)?.intValue
        let pacEnabled = (settings[kCFNetworkProxiesProxyAutoConfigEnable as String] as? NSNumber)?.boolValue ?? false
        let pacURL = settings[kCFNetworkProxiesProxyAutoConfigURLString as String] as? String

        if httpEnabled, let host = httpHost, !host.isEmpty {
            let endpoint = httpPort.map { "\(host):\($0)" } ?? host
            findings.append(Finding(
                id: "network.proxy.http", category: .network,
                title: "All web traffic goes through a proxy",
                detail: "An HTTP proxy is configured at \(endpoint). Every website you open passes through it.",
                severity: .warning,
                recommendation: "If you didn't set this up (Settings > Wi-Fi > ⓘ > Configure Proxy) and it isn't a work device, remove it and check Settings > General > VPN & Device Management for unknown profiles.",
                aiContext: "Proxies installed by malicious profiles feed traffic into automated credential- and token-harvesting pipelines."))
        }
        if pacEnabled, let pac = pacURL, !pac.isEmpty {
            findings.append(Finding(
                id: "network.proxy.pac", category: .network,
                title: "Automatic proxy script in use",
                detail: "Traffic routing is controlled by a script at \(pac). Whoever controls it can redirect chosen sites.",
                severity: .warning,
                recommendation: "Remove it in Settings > Wi-Fi > ⓘ > Configure Proxy unless your organization set it up."))
        }

        let scoped = (settings["__SCOPED__"] as? [String: Any])?.keys.map { $0 } ?? []
        let tunnelPrefixes = ["utun", "tun", "tap", "ppp", "ipsec"]
        let tunnels = scoped.filter { name in tunnelPrefixes.contains { name.hasPrefix($0) } }
        if !tunnels.isEmpty {
            findings.append(Finding(
                id: "network.vpn", category: .network,
                title: "VPN tunnel is active",
                detail: "Traffic is routed through a VPN interface (\(tunnels.sorted().joined(separator: ", "))). That protects you on hostile Wi-Fi, if the VPN provider is one you chose.",
                severity: .info,
                recommendation: "Make sure you recognize the VPN in Settings > VPN. A VPN you didn't install can see all your traffic."))
        }

        if findings.isEmpty {
            findings.append(Finding(id: "network.proxy", category: .network,
                                    title: "No traffic redirection configured",
                                    detail: "No proxy or proxy script is set, and no VPN tunnel is active.",
                                    severity: .pass))
        }
        return findings
    }
}

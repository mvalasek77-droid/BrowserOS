# BR-003 · Xcode's device connection appears as a VPN

**Observed December 14, 2026** on iPhone 17 Pro Max, iOS 27.3, AI Threat Scan 1.0.0 (4) at `401e088`. Open for an unplugged TestFlight check.

## What happened

While the iPhone was connected to Xcode by USB, the app listed a VPN tunnel on scans that the tester ran with ExpressVPN turned off. The tester also completed the ExpressVPN and cellular checks. The app saved six full reports and two network reports. None recorded a VPN answer or reclassified a DNS warning.

| Observation | Evidence |
| --- | --- |
| VPN off on Wi-Fi | The reports listed one tunnel, `utun7`. |
| Additional tunnel | The last two full reports listed both `utun4` and `utun7`. |
| Developer connection | The IPv6 address on `utun7` in the Debug diagnostics matched CoreDevice's `connectionProperties.tunnelIPAddress` exactly. |
| Separate VPN interface | In the initial Debug run, the system proxy scope included `utun4`. This interface also had the address pattern seen in the ExpressVPN test fixture. The developer tunnel was absent from the proxy scope. |

## Impact

`VPNInterfaceDetector` accepts an active tunnel with a routable IPv6 address. The developer interface meets that condition. As a result, the app can label a developer connection as a VPN, and `VPNTrust` could apply a remembered answer when a consumer VPN is off. No such adjustment occurred during this run.

Interface numbers can change. Excluding a particular interface number or all IPv6-only tunnels would also discard legitimate VPNs. No detection rules changed in this build.

## Retest

1. Install build 4 from TestFlight. Disconnect USB and end any wireless Xcode session.
2. With ExpressVPN off, run a full Wi-Fi scan. Inspect the Proxy & VPN result for an active tunnel.
3. Turn ExpressVPN on and repeat. Confirm the app shows the VPN.
4. Turn it off and run a fresh full scan. Check that the VPN finding disappears and no remembered VPN answer applies.

Record the outcome before App Store submission. Keep device addresses and unredacted logs out of the repository.

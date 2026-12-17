import Foundation
import LocalAuthentication

/// Settings that decide how much damage an attacker can do once they try.
struct DeviceHygieneCheck: SecurityCheck {
    let name = "Device protection"
    let category = FindingCategory.device

    /// Major iOS release considered current. Bump this when Apple ships a new major version.
    static let currentMajorOS = 26

    func run() async -> [Finding] {
        var findings: [Finding] = []

        let context = LAContext()
        var error: NSError?
        let hasPasscode = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        if hasPasscode {
            let bio: String
            switch context.biometryType {
            case .faceID: bio = "Face ID"
            case .touchID: bio = "Touch ID"
            case .opticID: bio = "Optic ID"
            default: bio = "a passcode"
            }
            findings.append(Finding(id: "device.passcode", category: .device, title: "Device is locked with \(bio)",
                                    detail: "Data on the phone is encrypted when it's locked.", severity: .pass))
        } else if error?.code != LAError.Code.passcodeNotSet.rawValue {
            findings.append(Finding(id: "device.passcode", category: .device, title: "Passcode status unknown",
                                    detail: "iOS didn't report whether a passcode is set\(error.map { ": \($0.localizedDescription)" } ?? ".")",
                                    severity: .info))
        } else {
            findings.append(Finding(
                id: "device.passcode", category: .device, title: "No passcode set",
                detail: "Without a passcode the phone's data isn't protected by encryption and anyone holding it can use it.",
                severity: .critical,
                recommendation: "Settings > Face ID & Passcode > Turn Passcode On."))
        }

        let v = ProcessInfo.processInfo.operatingSystemVersion
        let version = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        if v.majorVersion < Self.currentMajorOS - 1 {
            findings.append(Finding(
                id: "device.os", category: .device, title: "iOS is out of date (\(version))",
                detail: "Older iOS versions have publicly known flaws that exploit kits use without any tap from you.",
                severity: .warning,
                recommendation: "Settings > General > Software Update. Turn on Automatic Updates and Security Responses.",
                aiContext: "AI-assisted exploit development has shortened the time between a patch and working attacks against unpatched phones."))
        } else if v.majorVersion < Self.currentMajorOS {
            findings.append(Finding(id: "device.os", category: .device, title: "iOS \(version)",
                                    detail: "A newer major iOS version is available.", severity: .info,
                                    recommendation: "Settings > General > Software Update."))
        } else {
            findings.append(Finding(id: "device.os", category: .device, title: "iOS \(version)",
                                    detail: "Running a current major version. Keep Automatic Updates on to get security fixes quickly.",
                                    severity: .pass))
        }

        // Lockdown Mode is Apple's defense against mercenary spyware. iOS doesn't offer an API
        // for it; this global preference is how apps commonly read it, so treat "off" softly.
        if UserDefaults.standard.bool(forKey: "LDMGlobalEnabled") {
            findings.append(Finding(id: "device.lockdown", category: .device, title: "Lockdown Mode is on",
                                    detail: "Apple's strongest protection against targeted spyware is active.", severity: .pass))
        } else {
            findings.append(Finding(
                id: "device.lockdown", category: .device, title: "Lockdown Mode is off",
                detail: "Most people don't need it. If you could be personally targeted (journalist, activist, executive, public figure or someone being stalked), Lockdown Mode blocks the techniques most advanced spyware relies on.",
                severity: .info,
                recommendation: "Settings > Privacy & Security > Lockdown Mode.",
                aiContext: "No app can detect the most advanced spyware from inside iOS's sandbox; Lockdown Mode prevents much of it instead."))
        }

        if UserDefaults.standard.dictionary(forKey: "com.apple.configuration.managed") != nil {
            findings.append(Finding(
                id: "device.managed", category: .device, title: "Managed by an organization",
                detail: "An organization manages this app on your iPhone through device management. Organizations can also route or inspect traffic.",
                severity: .info,
                recommendation: "Expected on a work or school phone. On a personal phone, check Settings > General > VPN & Device Management."))
        }

        // iOS gives apps no API to list installed profiles or trusted root certificates,
        // so this is a guided manual check rather than a detection.
        findings.append(Finding(
            id: "device.profiles", category: .device,
            title: "Check installed profiles and certificates",
            detail: "Malicious configuration profiles are the most common way to intercept an iPhone's traffic, and iOS doesn't let apps list them.",
            severity: .info,
            recommendation: "Open Settings > General > VPN & Device Management and remove anything you don't recognize. Then Settings > General > About > Certificate Trust Settings and turn off unknown roots.",
            aiContext: "Scam scripts (often AI-written) talk victims into installing a \"security\" or \"support\" profile that routes traffic to the attacker."))

        return findings
    }
}

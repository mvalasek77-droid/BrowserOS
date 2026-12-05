import Foundation
import Darwin
import MachO

/// Looks for signs the phone itself is compromised: jailbreak artifacts, code-injection
/// frameworks loaded into this app, a Frida server, or a debugger attached.
struct DeviceIntegrityCheck: SecurityCheck {
    let name = "Device integrity"
    let category = FindingCategory.device

    static let jailbreakPaths = [
        "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app",
        "/Applications/palera1nLoader.app", "/var/jb", "/var/binpack",
        "/Library/MobileSubstrate/MobileSubstrate.dylib", "/usr/lib/libsubstitute.dylib",
        "/usr/lib/ellekit", "/bin/bash", "/usr/sbin/sshd", "/usr/bin/ssh", "/etc/apt",
        "/private/var/lib/apt", "/private/var/lib/cydia", "/usr/libexec/cydia",
    ]

    static let injectionMarkers = [
        "frida", "fridagadget", "cynject", "libcycript", "mobilesubstrate", "substrate", "substitute",
        "libhooker", "ellekit", "sslkillswitch", "tweakinject", "substrateloader", "objection", "shadow.dylib",
    ]

    func run() async -> [Finding] {
        var findings: [Finding] = []

        #if targetEnvironment(simulator)
        findings.append(Finding(id: "device.simulator", category: .device, title: "Running in the Simulator",
                                detail: "Device integrity checks only mean something on a real iPhone.", severity: .info))
        #else
        let artifacts = Self.jailbreakArtifacts()
        if !artifacts.isEmpty {
            findings.append(Finding(
                id: "device.jailbreak", category: .device,
                title: "Device appears to be jailbroken",
                detail: "Found: \(artifacts.prefix(4).joined(separator: ", ")). A jailbreak removes the iOS sandbox, so any app or attacker with access can read other apps' data and intercept everything.",
                severity: .critical,
                recommendation: "If you didn't jailbreak this phone yourself, back up your photos, then restore it in Finder/iTunes (Recovery Mode) and change your Apple ID password.",
                aiContext: "Stalkerware and spyware implants rely on a broken sandbox to stream messages and audio off the phone."))
        }
        #endif

        let injected = Self.injectedLibraries()
        if !injected.isEmpty {
            findings.append(Finding(
                id: "device.injection", category: .device,
                title: "Code is being injected into apps",
                detail: "Hooking libraries are loaded into this app: \(injected.prefix(3).joined(separator: ", ")). These are used to bypass security and read app data at runtime.",
                severity: .critical,
                recommendation: "Restore the device to factory settings unless you are a developer using these tools on purpose.",
                aiContext: "Instrumentation frameworks like Frida are what automated mobile-exploitation tooling drives."))
        }

        if Self.fridaServerListening() {
            findings.append(Finding(
                id: "device.frida", category: .device,
                title: "Frida instrumentation server is running",
                detail: "Something on this phone is listening on Frida's default port (27042). Frida lets a remote computer inspect and control apps.",
                severity: .critical,
                recommendation: "Restore the device unless you put it there yourself."))
        }

        if Self.debuggerAttached() {
            #if DEBUG
            let severity = Severity.info
            let note = " (Expected while running from Xcode.)"
            #else
            let severity = Severity.warning
            let note = ""
            #endif
            findings.append(Finding(id: "device.debugger", category: .device, title: "A debugger is attached",
                                    detail: "Another process is tracing this app.\(note)", severity: severity))
        }

        if findings.isEmpty {
            findings.append(Finding(id: "device.integrity", category: .device,
                                    title: "No signs of jailbreak or tampering",
                                    detail: "No jailbreak files, no injected hooking libraries, no Frida server.",
                                    severity: .pass))
        }
        return findings
    }

    static func jailbreakArtifacts() -> [String] {
        var found = jailbreakPaths.filter { FileManager.default.fileExists(atPath: $0) }
        // A sandboxed app must not be able to write outside its container.
        let probe = "/private/aishield_\(UUID().uuidString).txt"
        if (try? "x".write(toFile: probe, atomically: false, encoding: .utf8)) != nil {
            try? FileManager.default.removeItem(atPath: probe)
            found.append("writable system partition")
        }
        return found
    }

    static func injectedLibraries() -> [String] {
        var out: [String] = []
        for i in 0..<_dyld_image_count() {
            guard let cName = _dyld_get_image_name(i) else { continue }
            let path = String(cString: cName)
            let file = (path as NSString).lastPathComponent.lowercased()
            if injectionMarkers.contains(where: { file.contains($0) }) { out.append((path as NSString).lastPathComponent) }
        }
        return out
    }

    static func fridaServerListening() -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(27042).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    static func debuggerAttached() -> Bool {
        var info = kinfo_proc()
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var size = MemoryLayout<kinfo_proc>.stride
        let rc = sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0)
        return rc == 0 && (info.kp_proc.p_flag & P_TRACED) != 0
    }
}

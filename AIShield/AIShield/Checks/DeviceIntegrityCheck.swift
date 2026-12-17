import Foundation
import Darwin
import MachO
import UIKit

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
        // Rootless jailbreaks (Dopamine, palera1n rootless) live under /var/jb and preboot.
        "/var/jb/usr/bin/su", "/var/jb/Applications/Sileo.app", "/var/jb/usr/lib/libellekit.dylib",
        "/private/preboot/jb", "/var/LIB", "/var/containers/Bundle/Application/.jbroot",
        "/usr/lib/TweakInject", "/Library/dpkg", "/var/lib/undecimus", "/.installed_unc0ver",
        "/.bootstrapped_electra", "/var/checkra1n.dmg", "/var/mobile/Library/Preferences/com.saurik.Cydia.plist",
        "/usr/libexec/sftp-server", "/usr/bin/frida-server", "/usr/sbin/frida-server",
    ]

    /// On stock iOS these are real directories; rootful jailbreaks replace them with symlinks.
    static let symlinkedOnJailbreak = [
        "/Applications", "/Library/Ringtones", "/Library/Wallpaper", "/usr/arm-apple-darwin9",
        "/usr/include", "/usr/libexec", "/usr/share",
    ]

    /// Local ports used by SSH servers and Frida, which a stock iPhone never listens on.
    static let suspiciousPorts: [(port: UInt16, service: String)] = [
        (22, "SSH server"), (2222, "SSH server"), (27042, "Frida server"), (27043, "Frida server"),
    ]

    static let jailbreakSchemes = ["cydia", "sileo", "zbra", "filza", "undecimus"]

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
        let schemes = await MainActor.run {
            Self.jailbreakSchemes.filter { UIApplication.shared.canOpenURL(URL(string: "\($0)://")!) }
        }
        let artifacts = Self.jailbreakArtifacts() + schemes.map { "\($0):// app installed" }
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

        #if !targetEnvironment(simulator)
        let listening = Self.suspiciousPorts.filter { Self.isListening(port: $0.port) }
        if !listening.isEmpty {
            let list = listening.map { "\($0.service) on port \($0.port)" }.joined(separator: ", ")
            findings.append(Finding(
                id: "device.frida", category: .device,
                title: "Remote-control services are running on this phone",
                detail: "Found \(list). A stock iPhone never runs these; they let another computer log in to the phone or inspect and control apps.",
                severity: .critical,
                recommendation: "Restore the device unless you set these up yourself."))
        }

        if let env = Self.injectionEnvironment() {
            findings.append(Finding(
                id: "device.injection.env", category: .device,
                title: "Libraries are being force-loaded into apps",
                detail: "The \(env) setting is present, which makes iOS load extra code into apps. It is used by hooking and spyware tools.",
                severity: .critical,
                recommendation: "Restore the device unless you are a developer doing this on purpose."))
        }

        if let tamper = Self.appTampering() {
            findings.append(Finding(
                id: "device.apptamper", category: .device,
                title: "This copy of AI Threat Scan has been modified",
                detail: tamper + " A modified security app can't be trusted to report honestly.",
                severity: .warning,
                recommendation: "Delete AI Threat Scan and reinstall it from the App Store."))
        }
        #endif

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
                                    detail: "Checked \(Self.jailbreakPaths.count) jailbreak locations (rootful and rootless), system folder links, sandbox write and process-spawn restrictions, jailbreak app schemes, \(_dyld_image_count()) loaded libraries, injection settings, SSH and Frida ports, and this app's own signature.",
                                    severity: .pass))
        }
        return findings
    }

    static func jailbreakArtifacts() -> [String] {
        var found = jailbreakPaths.filter { path in
            // access() catches files fileExists can be hooked to hide; either one counts.
            FileManager.default.fileExists(atPath: path) || access(path, F_OK) == 0
        }
        for path in symlinkedOnJailbreak {
            var info = stat()
            if lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFLNK { found.append("\(path) is a symlink") }
        }
        if canSpawnProcesses() { found.append("sandbox allows starting processes") }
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

    /// The sandbox forbids fork(). It's unavailable to Swift, so look it up at runtime; if it
    /// succeeds the child exits immediately.
    static func canSpawnProcesses() -> Bool {
        typealias ForkFn = @convention(c) () -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "fork") else { return false } // RTLD_DEFAULT
        let pid = unsafeBitCast(symbol, to: ForkFn.self)()
        if pid == 0 { _exit(0) }
        if pid > 0 {
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            return true
        }
        return false
    }

    static func injectionEnvironment() -> String? {
        let env = ProcessInfo.processInfo.environment
        return ["DYLD_INSERT_LIBRARIES", "_MSSafeMode", "_SafeMode"].first { env[$0] != nil }
    }

    /// Detects a re-signed or cracked copy of this app. App Store and TestFlight installs are
    /// encrypted and carry no provisioning profile. Development and ad hoc builds carry a
    /// profile from our own team. A profile from any other team, or a decrypted binary with
    /// no profile, means someone modified and re-signed the app.
    static func appTampering() -> String? {
        #if DEBUG
        return nil
        #else
        if ProcessInfo.processInfo.isiOSAppOnMac { return nil }
        if let profileTeam = embeddedProfileTeamID() {
            let expected = (Bundle.main.object(forInfoDictionaryKey: "AIShieldTeamID") as? String) ?? ""
            if !expected.isEmpty, !expected.hasPrefix("$("), profileTeam != expected {
                return "It was re-signed by a different developer (team \(profileTeam))."
            }
            return nil
        }
        return mainBinaryIsDecrypted() ? "Its code has been decrypted, which only happens to cracked copies." : nil
        #endif
    }

    /// TeamIdentifier from embedded.mobileprovision (a signed plist), if the app has one.
    static func embeddedProfileTeamID() -> String? {
        guard let path = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
              let data = FileManager.default.contents(atPath: path),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.upperBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return (plist["TeamIdentifier"] as? [String])?.first
    }

    /// Reads LC_ENCRYPTION_INFO_64 from the main executable's Mach-O header.
    static func mainBinaryIsDecrypted() -> Bool {
        guard let header = _dyld_get_image_header(0) else { return false }
        return header.withMemoryRebound(to: mach_header_64.self, capacity: 1) { h -> Bool in
            guard h.pointee.magic == UInt32(MH_MAGIC_64) else { return false }
            var cursor = UnsafeRawPointer(h).advanced(by: MemoryLayout<mach_header_64>.size)
            for _ in 0..<h.pointee.ncmds {
                let command = cursor.assumingMemoryBound(to: load_command.self).pointee
                if command.cmd == UInt32(LC_ENCRYPTION_INFO_64) {
                    return cursor.assumingMemoryBound(to: encryption_info_command_64.self).pointee.cryptid == 0
                }
                cursor = cursor.advanced(by: Int(command.cmdsize))
            }
            return false
        }
    }

    static func isListening(port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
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

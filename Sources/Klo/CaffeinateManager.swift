import AppKit
import IOKit

// The four caffeinate assertion flags the user can toggle
enum CaffeineFlag: String, CaseIterable {
    case display = "d"
    case idle    = "i"
    case disk    = "m"
    case system  = "s"

    var argument: String { "-\(rawValue)" }
    var defaultsKey: String { "klo.flag.\(rawValue)" }

    var title: String {
        switch self {
        case .display: return "Display"
        case .idle:    return "Idle"
        case .disk:    return "Disk"
        case .system:  return "System (AC only)"
        }
    }
}

@MainActor
final class CaffeinateManager {
    static let durations: [(label: String, seconds: TimeInterval)] = [
        ("1 hour",  3600),
        ("2 hours", 7200),
        ("3 hours", 10800),
        ("5 hours", 18000),
        ("8 hours", 28800),
    ]

    private(set) var userEnabled: Bool
    private(set) var idleThreshold: TimeInterval
    private(set) var activeFlags: Set<CaffeineFlag>

    var onStateChanged: (() -> Void)?

    private var process: Process?
    private var pollTimer: Timer?

    var isCaffeinating: Bool { process?.isRunning == true }

    init() {
        let defaults = UserDefaults.standard

        userEnabled = defaults.object(forKey: "klo.userEnabled") as? Bool ?? true

        let saved = defaults.double(forKey: "klo.idleThresholdSeconds")
        idleThreshold = saved > 0 ? saved : 18000

        // Load per-flag toggles — all default to true on first launch
        var flags = Set<CaffeineFlag>()
        for flag in CaffeineFlag.allCases {
            let stored = defaults.object(forKey: flag.defaultsKey) as? Bool ?? true
            if stored { flags.insert(flag) }
        }
        activeFlags = flags

        // Kill any orphaned caffeinate from a previous crash
        let savedPID = defaults.integer(forKey: "klo.caffeinate.pid")
        if savedPID > 0 {
            kill(pid_t(savedPID), SIGTERM)
            defaults.removeObject(forKey: "klo.caffeinate.pid")
        }

        if userEnabled {
            startPollTimer()
            tick()
        }
    }

    func toggle() {
        userEnabled = !userEnabled
        UserDefaults.standard.set(userEnabled, forKey: "klo.userEnabled")
        if userEnabled {
            startPollTimer()
            tick()
        } else {
            pollTimer?.invalidate()
            pollTimer = nil
            stopCaffeinate()
        }
        onStateChanged?()
    }

    func setDuration(_ seconds: TimeInterval) {
        idleThreshold = seconds
        UserDefaults.standard.set(seconds, forKey: "klo.idleThresholdSeconds")
        if userEnabled { tick() }
        onStateChanged?()
    }

    func toggle(flag: CaffeineFlag) {
        if activeFlags.contains(flag) {
            activeFlags.remove(flag)
        } else {
            activeFlags.insert(flag)
        }
        UserDefaults.standard.set(activeFlags.contains(flag), forKey: flag.defaultsKey)

        // Restart caffeinate so the new flag set takes effect immediately
        if isCaffeinating {
            stopCaffeinate()
            startCaffeinate()
        }
        onStateChanged?()
    }

    func isActive(_ flag: CaffeineFlag) -> Bool { activeFlags.contains(flag) }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        stopCaffeinate()
    }

    func currentIdleTime() -> TimeInterval { getSystemIdleTime() }

    private func startPollTimer() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func tick() {
        guard userEnabled else { return }
        let idle = getSystemIdleTime()
        if idle < idleThreshold {
            startCaffeinate()
        } else {
            stopCaffeinate()
        }
        onStateChanged?()
    }

    private func startCaffeinate() {
        guard !isCaffeinating else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        // Build argument list from active flags; fall back to -i if nothing selected
        let args = activeFlags.isEmpty ? ["-i"] : CaffeineFlag.allCases.filter { activeFlags.contains($0) }.map(\.argument)
        p.arguments = args
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if self?.process === proc {
                        self?.process = nil
                        UserDefaults.standard.removeObject(forKey: "klo.caffeinate.pid")
                        self?.onStateChanged?()
                    }
                }
            }
        }
        do {
            try p.run()
            process = p
            UserDefaults.standard.set(p.processIdentifier, forKey: "klo.caffeinate.pid")
        } catch {
            process = nil
        }
    }

    private func stopCaffeinate() {
        guard let p = process else { return }
        p.terminationHandler = nil
        p.terminate()
        process = nil
        UserDefaults.standard.removeObject(forKey: "klo.caffeinate.pid")
    }

    private func getSystemIdleTime() -> TimeInterval {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &iterator) == KERN_SUCCESS else {
            return 0
        }
        defer { IOObjectRelease(iterator) }
        let entry = IOIteratorNext(iterator)
        defer { IOObjectRelease(entry) }
        var unmanagedDict: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &unmanagedDict, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = unmanagedDict?.takeRetainedValue() as? [String: Any],
              let idleNs = dict["HIDIdleTime"] as? NSNumber
        else { return 0 }
        return TimeInterval(idleNs.int64Value) / 1_000_000_000.0
    }
}

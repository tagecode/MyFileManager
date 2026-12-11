import Darwin
import Foundation

/// Optional launch timing for the M0 gate: `APP_LAUNCH_METRICS=1` prints the
/// time from process start to the first window being on screen.
enum LaunchMetrics {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["APP_LAUNCH_METRICS"] == "1"
    }

    private static var reported = false

    static func reportOnce() {
        guard isEnabled, !reported else { return }
        reported = true
        guard let start = processStartTime() else {
            FileHandle.standardError.write(Data("[launch] unavailable\n".utf8))
            return
        }
        let elapsed = Date().timeIntervalSince(start)
        FileHandle.standardError.write(Data("[launch] process_to_ready_ms=\(Int(elapsed * 1000))\n".utf8))
    }

    private static func processStartTime() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let time = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000)
    }
}

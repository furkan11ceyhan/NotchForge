import Foundation
import AppKit
import Darwin
import NotchForgeCore

public enum ResponsibleProcessResolver {
    private static let resolveResponsiblePID: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(
            UnsafeMutableRawPointer(bitPattern: -2), // RTLD_DEFAULT
            "responsibility_get_pid_responsible_for_pid"
        ) else {
            return nil
        }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    public static func responsibleOwner(of pid: pid_t) -> pid_t {
        guard pid > 0, let resolveResponsiblePID else { return pid }
        let owner = resolveResponsiblePID(pid)
        return owner > 0 ? owner : pid
    }

    public static func regularAppOwnerPID(of pid: pid_t) -> pid_t? {
        guard pid > 0 else { return nil }
        return AudioGainMath.resolveRegularAppOwnerPID(
            pid: pid,
            responsiblePID: responsibleOwner(of: pid),
            isRegularApp: { candidate in
                NSRunningApplication(processIdentifier: candidate)?.activationPolicy == .regular
            },
            parentPID: { parent(of: $0) }
        )
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return pid_t(info.pbi_ppid)
    }
}

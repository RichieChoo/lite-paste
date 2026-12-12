import Foundation
import Darwin

/// One exclusive, kernel-managed lease. Never unlink a live lock file.
@MainActor
public final class SingleInstanceLease {
    private let descriptor: Int32?
    public var isOwner: Bool { descriptor != nil }

    public init(fileURL: URL) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = Darwin.open(fileURL.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard fchmod(fd, mode_t(0o600)) == 0 else {
            let error = errno; Darwin.close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
        }
        if applyFileLock(fd, LOCK_EX | LOCK_NB) == 0 {
            descriptor = fd
        } else {
            let error = errno; Darwin.close(fd)
            guard error == EWOULDBLOCK || error == EAGAIN else {
                throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
            }
            descriptor = nil
        }
    }
    deinit {
        if let descriptor { applyFileLock(descriptor, LOCK_UN); Darwin.close(descriptor) }
    }
}

// A typed reference disambiguates the POSIX function from Darwin's flock struct.
private func applyFileLock(_ descriptor: Int32, _ operation: Int32) -> Int32 {
    let call: (Int32, Int32) -> Int32 = flock
    return call(descriptor, operation)
}

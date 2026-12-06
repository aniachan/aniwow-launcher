import Darwin
import Foundation

/// The curl child inherits this lock on stdin, so it remains held if its launcher exits.
final class AniWowDownloadLease {
    let handle: FileHandle

    init(destination: URL) throws {
        let lockURL = destination.appendingPathExtension("download.lock")
        let descriptor = Darwin.open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            Darwin.close(descriptor)
            throw AniWowContentError.downloadFailed("This archive is already being downloaded by another launcher window. Let that download finish before starting it again.")
        }
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}

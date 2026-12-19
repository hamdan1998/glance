import Foundation
import Darwin

public enum TCPSocketError: LocalizedError, Sendable {
    case socketCreationFailed(Int32)
    case connectFailed(Int32)
    case connectTimeout
    case closed
    case readFailed(Int32)
    case writeFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .socketCreationFailed(let err):
            return "Failed to create TCP socket (errno \(err))"
        case .connectFailed(let err):
            return "Failed to connect TCP socket (errno \(err))"
        case .connectTimeout:
            return "TCP connection timed out"
        case .closed:
            return "Connection closed"
        case .readFailed(let err):
            return "Socket read failed (errno \(err))"
        case .writeFailed(let err):
            return "Socket write failed (errno \(err))"
        }
    }
}

/// Thread-safe POSIX TCP socket tuned for low-latency local ADB tunnels (`TCP_NODELAY`, `SO_NOSIGPIPE`).
public final class TCPSocket: @unchecked Sendable {
    private let fdLock = NSLock()
    private let writeLock = NSLock()
    private var fd: Int32 = -1

    public init() {}

    deinit {
        close()
    }

    public var isOpen: Bool {
        fdLock.lock()
        defer { fdLock.unlock() }
        return fd >= 0
    }

    public func connect(host: String = "127.0.0.1", port: UInt16, timeoutMs: Int32 = 3000) throws {
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else {
            throw TCPSocketError.socketCreationFailed(errno)
        }

        // Prevent SIGPIPE from killing the process if the phone disconnects mid-write
        var one: Int32 = 1
        Darwin.setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        Darwin.setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))

        // 2 MB receive buffer absorbs 120 Hz video bursts without TCP zero-window stalls
        var rcvBuf: Int32 = 2 * 1024 * 1024
        Darwin.setsockopt(sock, SOL_SOCKET, SO_RCVBUF, &rcvBuf, socklen_t(MemoryLayout<Int32>.size))

        // Non-blocking connect with poll timeout
        let originalFlags = Darwin.fcntl(sock, F_GETFL, 0)
        _ = Darwin.fcntl(sock, F_SETFL, originalFlags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr(host))

        let connectRes = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(sock, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if connectRes != 0 {
            let err = errno
            if err != EINPROGRESS {
                Darwin.close(sock)
                throw TCPSocketError.connectFailed(err)
            }

            var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
            let pollRes = Darwin.poll(&pfd, 1, timeoutMs)
            if pollRes == 0 {
                Darwin.close(sock)
                throw TCPSocketError.connectTimeout
            } else if pollRes < 0 {
                let pollErr = errno
                Darwin.close(sock)
                throw TCPSocketError.connectFailed(pollErr)
            }

            var soError: Int32 = 0
            var soLen = socklen_t(MemoryLayout<Int32>.size)
            Darwin.getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &soLen)
            if soError != 0 {
                Darwin.close(sock)
                throw TCPSocketError.connectFailed(soError)
            }
        }

        // Restore blocking mode for deterministic readExact/writeAll
        _ = Darwin.fcntl(sock, F_SETFL, originalFlags & ~O_NONBLOCK)

        fdLock.lock()
        self.fd = sock
        fdLock.unlock()
    }

    public func readExact(count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        var buffer = Data(count: count)
        var totalRead = 0

        try buffer.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                throw TCPSocketError.closed
            }
            while totalRead < count {
                fdLock.lock()
                let currentFD = fd
                fdLock.unlock()
                guard currentFD >= 0 else { throw TCPSocketError.closed }

                let n = Darwin.recv(currentFD, base + totalRead, count - totalRead, 0)
                if n > 0 {
                    totalRead += n
                } else if n == 0 {
                    throw TCPSocketError.closed
                } else {
                    let err = errno
                    if err == EINTR { continue }
                    throw TCPSocketError.readFailed(err)
                }
            }
        }

        return buffer
    }

    public func writeAll(_ data: Data) throws {
        guard !data.isEmpty else { return }
        writeLock.lock()
        defer { writeLock.unlock() }

        var totalWritten = 0
        try data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return
            }
            while totalWritten < data.count {
                fdLock.lock()
                let currentFD = fd
                fdLock.unlock()
                guard currentFD >= 0 else { throw TCPSocketError.closed }

                let n = Darwin.send(currentFD, base + totalWritten, data.count - totalWritten, 0)
                if n > 0 {
                    totalWritten += n
                } else if n == 0 {
                    throw TCPSocketError.closed
                } else {
                    let err = errno
                    if err == EINTR { continue }
                    throw TCPSocketError.writeFailed(err)
                }
            }
        }
    }

    public func close() {
        fdLock.lock()
        let currentFD = fd
        fd = -1
        fdLock.unlock()

        if currentFD >= 0 {
            Darwin.shutdown(currentFD, SHUT_RDWR)
            Darwin.close(currentFD)
        }
    }
}

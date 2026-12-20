import Foundation

public struct ToolPaths: Sendable {
    public let adbURL: URL
    public let scrcpyServerURL: URL
    public let indicatorJarURL: URL?

    public init(adbURL: URL, scrcpyServerURL: URL, indicatorJarURL: URL? = nil) {
        self.adbURL = adbURL
        self.scrcpyServerURL = scrcpyServerURL
        self.indicatorJarURL = indicatorJarURL
    }
}

public enum ToolLocatorError: LocalizedError, Sendable {
    case missingADB(searched: [String])
    case missingScrcpyServer(searched: [String])

    public var errorDescription: String? {
        switch self {
        case .missingADB(let searched):
            return "Could not locate the `adb` binary. Searched: \(searched.joined(separator: ", "))"
        case .missingScrcpyServer(let searched):
            return "Could not locate `scrcpy-server`. Searched: \(searched.joined(separator: ", "))"
        }
    }
}

public enum ToolLocator {
    public static func locate() throws -> ToolPaths {
        let fm = FileManager.default
        let candidateDirs = buildCandidateDirectories()

        var adbCandidates: [String] = []
        var foundADB: URL?
        for dir in candidateDirs {
            let candidate = dir.appendingPathComponent("adb")
            adbCandidates.append(candidate.path)
            if fm.isExecutableFile(atPath: candidate.path) {
                foundADB = candidate
                break
            }
        }
        guard let adbURL = foundADB else {
            throw ToolLocatorError.missingADB(searched: adbCandidates)
        }

        var serverCandidates: [String] = []
        var foundServer: URL?
        for dir in candidateDirs {
            for name in ["scrcpy-server", "scrcpy-server.jar", "scrcpy-server-v5.1"] {
                let candidate = dir.appendingPathComponent(name)
                serverCandidates.append(candidate.path)
                if fm.fileExists(atPath: candidate.path) {
                    foundServer = candidate
                    break
                }
            }
            if foundServer != nil { break }
        }
        guard let scrcpyServerURL = foundServer else {
            throw ToolLocatorError.missingScrcpyServer(searched: serverCandidates)
        }

        var foundIndicatorJar: URL?
        for dir in candidateDirs {
            let candidate = dir.appendingPathComponent("glance-indicator.jar")
            if fm.fileExists(atPath: candidate.path) {
                foundIndicatorJar = candidate
                break
            }
        }

        return ToolPaths(adbURL: adbURL, scrcpyServerURL: scrcpyServerURL, indicatorJarURL: foundIndicatorJar)
    }

    private static func buildCandidateDirectories() -> [URL] {
        var dirs: [URL] = []

        // 1. Inside bundled macOS .app (Contents/Resources/bin)
        if let resourceURL = Bundle.main.resourceURL {
            dirs.append(resourceURL.appendingPathComponent("bin", isDirectory: true))
            dirs.append(resourceURL)
        }

        // 2. Relative to executable path (supports `swift run` and `.build/release/`)
        if let execURL = Bundle.main.executableURL {
            let execDir = execURL.deletingLastPathComponent()
            dirs.append(execDir.appendingPathComponent("Resources/bin", isDirectory: true))
            // Walk up to 4 levels to find project root's Resources/bin
            var current = execDir
            for _ in 0..<4 {
                current = current.deletingLastPathComponent()
                dirs.append(current.appendingPathComponent("Resources/bin", isDirectory: true))
            }
        }

        // 3. Current working directory
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        dirs.append(cwd.appendingPathComponent("Resources/bin", isDirectory: true))

        // 4. Standard macOS install locations
        let home = FileManager.default.homeDirectoryForCurrentUser
        dirs.append(URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true))
        dirs.append(URL(fileURLWithPath: "/opt/homebrew/share/scrcpy", isDirectory: true))
        dirs.append(URL(fileURLWithPath: "/usr/local/bin", isDirectory: true))
        dirs.append(URL(fileURLWithPath: "/usr/local/share/scrcpy", isDirectory: true))
        dirs.append(home.appendingPathComponent("Library/Android/sdk/platform-tools", isDirectory: true))

        // Deduplicate while preserving priority order
        var seen = Set<String>()
        return dirs.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }
}

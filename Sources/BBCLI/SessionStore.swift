//
//  SessionStore.swift
//  BBCLI
//
//  Remembers just enough between runs that an MFA-gated account doesn't
//  challenge on every launch.
//
//  The CLI used to throw away three things each run, and each one on its
//  own is enough to force a fresh MFA prompt:
//
//    * The DEVICE ID. `KiaUSAAPIClient` reads `configuration.deviceId` in
//      its initializer and falls back to a brand-new UUID. With nothing
//      persisted, every launch looked like a device the account had never
//      seen — and a new device is exactly what an MFA challenge is for.
//
//      The id still has to come from `registerDevice()` on the first run,
//      NOT from a UUID minted here: the two European clients override it
//      to POST `notifications/register` and adopt a SERVER-issued id,
//      which they then send as `ccsp-device-id` on every request. What
//      this store adds is persisting that id and handing it back through
//      the configuration on later runs — plus, for Kia US specifically,
//      rebuilding the client with it, since that client copies
//      `configuration.deviceId` into a `let` at init and so ignores an id
//      registered afterwards.
//    * The REMEMBER-ME TOKEN. `verifyMFACode` hands one back and the CLI
//      passed it straight to `completeMFALogin` and dropped it, so the
//      next run had nothing to present.
//    * The AUTH TOKEN. Kia sessions last 23 hours; re-logging in on every
//      launch was throwing away most of that.
//
//  What is stored, and what is NOT: the device id, the remember-me token
//  and the auth token — all of which are live credentials for the
//  account. The password and PIN are deliberately never written. The file
//  is created 0600 inside a 0700 directory, and lives under the user's
//  home rather than the repo so it cannot be committed by accident.
//
//  `bbcli --forget` clears it.
//

import BetterBlueKit
import Foundation
#if os(Windows)
import WinSDK
#endif

/// What one account's saved session holds.
struct CLISession: Codable {
    /// Stable per-account device identity. Generated once, then reused —
    /// this is the field that stops the MFA loop.
    var deviceId: String?
    /// The long-lived credential the backend issues after a successful
    /// MFA verification, and rotates from time to time.
    var rememberMeToken: String?
    /// The short-lived session. Reused while it's still valid so a run
    /// inside the window skips login entirely.
    var authToken: AuthToken?
}

enum SessionStore {

    // MARK: - Location

    private static var baseDirectory: URL {
        let env = ProcessInfo.processInfo.environment
        if let override = env["BBCLI_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        if !home.path.isEmpty && home.path != "/" {
            return home
        }
        if let envHome = env["USERPROFILE"] ?? env["HOME"], !envHome.isEmpty {
            return URL(fileURLWithPath: envHome, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory
    }

    private static var directory: URL {
        baseDirectory.appendingPathComponent(".bbcli", isDirectory: true)
    }

    private static var file: URL {
        directory.appendingPathComponent("sessions.json")
    }

    /// One entry per account. Username is lowercased because the backends
    /// treat it case-insensitively and we don't want two entries — and two
    /// device identities — for the same login typed differently.
    static func key(brand: Brand, region: Region, username: String) -> String {
        "\(brand.rawValue):\(region.rawValue):\(username.lowercased())"
    }

    // MARK: - Reading

    static func load(brand: Brand, region: Region, username: String) -> CLISession {
        all()[key(brand: brand, region: region, username: username)] ?? CLISession()
    }

    private static func all() -> [String: CLISession] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: CLISession].self, from: data)) ?? [:]
    }

    // MARK: - Writing

    static func save(
        _ session: CLISession,
        brand: Brand,
        region: Region,
        username: String
    ) {
        var sessions = all()
        sessions[key(brand: brand, region: region, username: username)] = session
        write(sessions)
    }

    static func clear(brand: Brand, region: Region, username: String) {
        var sessions = all()
        sessions.removeValue(forKey: key(brand: brand, region: region, username: username))
        write(sessions)
    }

    static func clearAll() {
        try? FileManager.default.removeItem(at: file)
    }

    /// Writes the store with owner-only permissions.
    ///
    /// Permissions are set in `attributes:` at creation rather than
    /// chmod'ed afterwards — a token written world-readable and narrowed a
    /// moment later was still world-readable for that moment.
    private static func write(_ sessions: [String: CLISession]) {
        let manager = FileManager.default

        do {
            if !manager.fileExists(atPath: directory.path) {
                #if os(Windows)
                let dirAttributes: [FileAttributeKey: Any]? = nil
                #else
                let dirAttributes: [FileAttributeKey: Any]? = [.posixPermissions: 0o700]
                #endif
                try manager.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: dirAttributes
                )
            }

            let data = try JSONEncoder().encode(sessions)

            // Write to a sibling temp file (created with mode 0o600 on POSIX
            // platforms so credentials are never momentarily world-readable)
            // and atomically replace `sessions.json` (`MoveFileExW` on Windows,
            // `FileManager.replaceItemAt` on POSIX/Apple/Android).
            let tempFile = directory.appendingPathComponent(".sessions.\(UUID().uuidString).tmp")
            #if os(Windows)
            let fileAttributes: [FileAttributeKey: Any]? = nil
            #else
            let fileAttributes: [FileAttributeKey: Any]? = [.posixPermissions: 0o600]
            #endif
            guard manager.createFile(
                atPath: tempFile.path,
                contents: data,
                attributes: fileAttributes
            ) else {
                throw NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileWriteUnknownError,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to create temporary session file"]
                )
            }

            do {
                #if os(Windows)
                let moved = tempFile.path.withCString(encodedAs: UTF16.self) { src in
                    file.path.withCString(encodedAs: UTF16.self) { dst in
                        MoveFileExW(src, dst, DWORD(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
                    }
                }
                if !moved {
                    let err = GetLastError()
                    throw NSError(
                        domain: "Win32Error",
                        code: Int(err),
                        userInfo: [NSLocalizedDescriptionKey: "MoveFileExW failed with error \(err)"]
                    )
                }
                #else
                if manager.fileExists(atPath: file.path) {
                    _ = try manager.replaceItemAt(file, withItemAt: tempFile)
                } else {
                    try manager.moveItem(at: tempFile, to: file)
                }
                #endif
            } catch {
                try? manager.removeItem(at: tempFile)
                throw error
            }
        } catch {
            // Never fatal: a CLI that can't cache its session should still
            // work, just with an MFA prompt each run.
            printError("Could not save session (you'll be asked for MFA again next run): \(error)")
        }
    }

    /// Where the store lives, for the `--forget` message and `--help`.
    static var displayPath: String {
        file.path.replacingOccurrences(of: baseDirectory.path, with: "~")
    }
}

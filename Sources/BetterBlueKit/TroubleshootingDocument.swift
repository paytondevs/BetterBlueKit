//
//  TroubleshootingDocument.swift
//  BetterBlueKit
//
//  Single-source-of-truth accessor for the bundled troubleshooting
//  markdown. The actual content lives in `Troubleshooting.md` next to
//  this file; the repo-root `Troubleshooting.md` is a symlink to the
//  same file so GitHub renders the canonical copy.
//

import Foundation

/// Accessor for the bundled troubleshooting markdown document.
///
/// Usage:
/// ```swift
/// Text(try! AttributedString(markdown: TroubleshootingDocument.markdown))
/// ```
///
/// Splitting into sections:
/// ```swift
/// for section in TroubleshootingDocument.sections {
///     // section.title, section.body
/// }
/// ```
private final class TroubleshootingBundleFinder {}

public enum TroubleshootingDocument {
    /// Embedded fallback copy of `Resources/Troubleshooting.md` used when the
    /// library runs without an unpacked sidecar `.resources` directory (such as
    /// standalone single-binary executables on Windows/Linux or Android JNI
    /// shared libraries packaged inside an APK).
    internal static let embeddedMarkdown: String = """
    # BetterBlue Troubleshooting

    If none of the below fixes your issue, [open a GitHub issue](https://github.com/schmidtwmark/BetterBlue/issues).

    ## Resolving Login Issues

    - Verify the credentials work in the official MyHyundai or Kia app.
    - Make sure the region matches where your vehicle is registered.
    - Hyundai commands need your 4-digit BlueLink PIN.
    - Kia may prompt for an MFA code — tap the red error banner to retry.
    - An active BlueLink or Kia Connect subscription is required.

    ## Apple Watch Syncing

    - Add accounts on the iPhone first — the Watch reads iCloud data, it can't sign in.
    - Both devices must be signed into the same iCloud account.
    - Initial sync can take a few minutes. Keep the phone nearby.
    - Tap **Sync Info** on the Watch's empty state for a diagnostic dump.

    ## Widget Issues

    - Widgets refresh on an interval you set in Settings; iOS caps how often they can update.
    - Configure the widget (long-press → Edit Widget) to pick the vehicle and preset.
    - Enable Live Activities in Settings if you want them during long-running commands.
    - After adding or removing a vehicle, re-add the widget to pick it up.

    ## Supported Regions

    | Brand / Region | Status |
    |----------------|--------|
    | Hyundai — USA | ✅ |
    | Hyundai — Canada | ✅ |
    | Hyundai — Europe | ✅ |
    | Hyundai — Australia | ❌ |
    | Kia — USA | ✅ |
    | Kia — Canada | ❌ |
    | Kia — Europe | ✅ |
    | Kia — Australia | ❌ |
    | Genesis — USA | ✅ beta |
    | Genesis — Canada | ✅ beta |
    | Genesis — Europe | ❌ |
    | China / India | ❌ |

    Unsupported regions are open for contributions on [BetterBlueKit](https://github.com/schmidtwmark/BetterBlueKit).
    """

    /// Loads `Resources/Troubleshooting.md` from a located resource bundle
    /// without invoking `Bundle.module`'s `fatalError` when sidecar `.resources`
    /// directories are absent.
    internal static func loadBundledMarkdown() -> String? {
        let bundleNames = [
            "BetterBlueKit_BetterBlueKit.bundle",
            "BetterBlueKit_BetterBlueKit.resources"
        ]

        let finderBundle = Bundle(for: TroubleshootingBundleFinder.self)
        var searchDirectories: [URL] = [
            Bundle.main.bundleURL,
            finderBundle.bundleURL,
            finderBundle.bundleURL.deletingLastPathComponent()
        ]
        if let resourceURL = Bundle.main.resourceURL {
            searchDirectories.append(resourceURL)
        }
        if let executableDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            searchDirectories.append(executableDir)
        }

        for directory in searchDirectories {
            for name in bundleNames {
                let candidateURL = directory.appendingPathComponent(name)
                if let bundle = Bundle(url: candidateURL),
                   let url = bundle.url(forResource: "Troubleshooting", withExtension: "md"),
                   let data = try? Data(contentsOf: url),
                   let text = String(data: data, encoding: .utf8) {
                    return text.replacingOccurrences(of: "\r\n", with: "\n")
                }
            }
        }

        if let url = finderBundle.url(forResource: "Troubleshooting", withExtension: "md"),
           let data = try? Data(contentsOf: url),
           let text = String(data: data, encoding: .utf8) {
            return text.replacingOccurrences(of: "\r\n", with: "\n")
        }

        return nil
    }

    /// The raw markdown content.
    public static let markdown: String = {
        loadBundledMarkdown() ?? embeddedMarkdown
    }()

    /// A parsed section of the document.
    public struct Section: Identifiable, Sendable {
        public let title: String
        /// Markdown body of the section with the `##` heading stripped.
        public let body: String

        public var id: String { title }
    }

    /// Top-level H2 sections, in document order. Skips the H1 intro.
    public static let sections: [Section] = {
        let lines = markdown.components(separatedBy: .newlines)
        var sections: [Section] = []
        var currentTitle: String?
        var currentBody: [String] = []

        for line in lines {
            if line.hasPrefix("## ") {
                if let title = currentTitle {
                    sections.append(Section(
                        title: title,
                        body: currentBody.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    ))
                }
                currentTitle = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                currentBody = []
            } else if currentTitle != nil {
                currentBody.append(line)
            }
        }

        if let title = currentTitle {
            sections.append(Section(
                title: title,
                body: currentBody.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }

        return sections
    }()
}

import AppKit
import Foundation
import SQLite3

// The privacy scan. It reads, it never changes anything, and it never leaves
// this Mac. It runs only when asked (BIBLE I-a): no timers, no background work.
//
// Three questions:
//   1. Which apps hold sensitive macOS permissions?
//   2. What is set to run on its own in the background?
//   3. How much are the AI coding tools allowed to do without asking?
//
// Settings files for AI tools can hold secrets (tokens, env values). The scan
// only ever reports names and modes from them, never values.

// MARK: - Model

enum PrivacySeverity: Int, Sendable, Comparable {
    case info = 0
    case review = 1
    case warning = 2

    static func < (lhs: PrivacySeverity, rhs: PrivacySeverity) -> Bool { lhs.rawValue < rhs.rawValue }

    var label: String {
        switch self {
        case .info:    return "Noted"
        case .review:  return "Worth reviewing"
        case .warning: return "Needs a look"
        }
    }
}

enum PrivacyCategory: String, Sendable, CaseIterable, Identifiable {
    case aiTools = "AI Tools"
    case permissions = "App Permissions"
    case background = "Runs in the Background"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .aiTools:     return "sparkles"
        case .permissions: return "hand.raised"
        case .background:  return "clock.arrow.circlepath"
        }
    }
}

struct PrivacyFinding: Identifiable, Sendable {
    let id: String
    let category: PrivacyCategory
    let severity: PrivacySeverity
    let title: String
    let detail: String
    /// A file or app to reveal in Finder, when there is one.
    let path: String?

    init(category: PrivacyCategory, severity: PrivacySeverity, title: String, detail: String, path: String? = nil) {
        self.id = "\(category.rawValue)|\(title)|\(path ?? "")"
        self.category = category
        self.severity = severity
        self.title = title
        self.detail = detail
        self.path = path
    }
}

struct PrivacyReport: Sendable {
    let findings: [PrivacyFinding]
    let scannedAt: Date
    /// False when macOS would not let Disko read the permissions database,
    /// which means Disko needs Full Disk Access to answer question 1.
    let permissionsReadable: Bool

    func count(_ severity: PrivacySeverity) -> Int {
        findings.filter { $0.severity == severity }.count
    }

    func findings(in category: PrivacyCategory, attentionOnly: Bool) -> [PrivacyFinding] {
        findings
            .filter { $0.category == category && (!attentionOnly || $0.severity > .info) }
            .sorted {
                if $0.severity != $1.severity { return $0.severity > $1.severity }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
    }
}

// MARK: - Monitor

@MainActor
final class PrivacyMonitor: ObservableObject {
    @Published private(set) var report: PrivacyReport?
    @Published private(set) var isScanning = false

    func scan() {
        guard !isScanning else { return }
        isScanning = true

        Task.detached(priority: .utility) {
            let report = PrivacyScanner.scan()
            await MainActor.run {
                self.report = report
                self.isScanning = false
            }
        }
    }
}

// MARK: - Scanner

enum PrivacyScanner {
    /// How long a grant or a background item counts as "new".
    static let recentWindow: TimeInterval = 14 * 24 * 60 * 60

    static func scan() -> PrivacyReport {
        let now = Date()
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        let permissions = PermissionScan.run(home: home, now: now)
        var findings = permissions.findings
        findings += BackgroundScan.run(home: home, now: now)
        findings += AIToolScan.run(home: home, grants: permissions.grants)

        return PrivacyReport(findings: findings, scannedAt: now, permissionsReadable: permissions.readable)
    }

    static func printReport() {
        let report = scan()
        if !report.permissionsReadable {
            print("App permissions: not readable (Disko needs Full Disk Access)\n")
        }
        for category in PrivacyCategory.allCases {
            let findings = report.findings(in: category, attentionOnly: false)
            print("== \(category.rawValue) (\(findings.count))")
            for finding in findings {
                print("[\(finding.severity.label)] \(finding.title)\n    \(finding.detail)")
            }
            print("")
        }
        print("\(report.count(.warning)) need a look, \(report.count(.review)) worth reviewing, \(report.count(.info)) noted")
    }

    static func shortPath(_ path: String, home: String) -> String {
        path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

// MARK: - 1. App permissions

/// One app and everything macOS has allowed it.
struct PermissionGrant: Sendable {
    let client: String
    let appName: String
    let appPath: String?
    let installed: Bool
    let permissions: [String]
    let powerful: [String]
    let lastChanged: Date?
}

private enum PermissionScan {
    struct Result {
        let findings: [PrivacyFinding]
        let grants: [PermissionGrant]
        let readable: Bool
    }

    /// The permissions worth showing, and whether each one is powerful enough
    /// that an app holding it can see or control most of the Mac.
    static let services: [String: (name: String, powerful: Bool)] = [
        "kTCCServiceSystemPolicyAllFiles":         ("Full Disk Access", true),
        "kTCCServiceScreenCapture":                ("Screen Recording", true),
        "kTCCServiceAccessibility":                ("Accessibility", true),
        "kTCCServiceListenEvent":                  ("Input Monitoring", true),
        "kTCCServicePostEvent":                    ("Keyboard and Mouse Control", true),
        "kTCCServiceEndpointSecurityClient":       ("Endpoint Security", true),
        "kTCCServiceDeveloperTool":                ("Developer Tools", true),
        "kTCCServiceAppleEvents":                  ("Automation", false),
        "kTCCServiceCamera":                       ("Camera", false),
        "kTCCServiceMicrophone":                   ("Microphone", false),
        "kTCCServiceSystemPolicyDesktopFolder":    ("Desktop Folder", false),
        "kTCCServiceSystemPolicyDocumentsFolder":  ("Documents Folder", false),
        "kTCCServiceSystemPolicyDownloadsFolder":  ("Downloads Folder", false),
        "kTCCServiceSystemPolicyNetworkVolumes":   ("Network Volumes", false),
        "kTCCServiceSystemPolicyRemovableVolumes": ("Removable Volumes", false),
        "kTCCServiceSystemPolicyAppData":          ("Other Apps' Data", false),
        "kTCCServiceAddressBook":                  ("Contacts", false),
        "kTCCServiceCalendar":                     ("Calendar", false),
        "kTCCServiceReminders":                    ("Reminders", false),
        "kTCCServicePhotos":                       ("Photos", false),
        "kTCCServiceBluetoothAlways":              ("Bluetooth", false),
        "kTCCServiceSpeechRecognition":            ("Speech Recognition", false)
    ]

    struct Row {
        let service: String
        let client: String
        let isPath: Bool
        let modified: Date
    }

    static func run(home: String, now: Date) -> Result {
        let userRows = readRows(at: home + "/Library/Application Support/com.apple.TCC/TCC.db")
        let systemRows = readRows(at: "/Library/Application Support/com.apple.TCC/TCC.db")
        let readable = userRows != nil
        let rows = (userRows ?? []) + (systemRows ?? [])

        var byClient: [String: [Row]] = [:]
        for row in rows where services[row.service] != nil {
            byClient[row.client, default: []].append(row)
        }

        var grants: [PermissionGrant] = []
        for (client, clientRows) in byClient {
            let isPath = clientRows.contains { $0.isPath }
            let resolved = resolve(client: client, isPath: isPath)

            var names: [String] = []
            var powerful: [String] = []
            for row in clientRows {
                guard let service = services[row.service], !names.contains(service.name) else { continue }
                names.append(service.name)
                if service.powerful { powerful.append(service.name) }
            }

            grants.append(PermissionGrant(
                client: client,
                appName: resolved.name,
                appPath: resolved.path,
                installed: resolved.path != nil,
                permissions: names.sorted(),
                powerful: powerful.sorted(),
                lastChanged: clientRows.map(\.modified).max()
            ))
        }

        // Permissions left behind by apps that are gone (old test builds, mostly)
        // are one finding, not dozens, unless the permission is a powerful one.
        let leftovers = grants.filter { !$0.installed && $0.powerful.isEmpty }
        var findings: [PrivacyFinding] = []
        if !leftovers.isEmpty {
            let names = leftovers.map(\.appName).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            findings.append(PrivacyFinding(
                category: .permissions, severity: .review,
                title: "\(leftovers.count) app\(leftovers.count == 1 ? "" : "s") no longer on this Mac still hold\(leftovers.count == 1 ? "s" : "") permissions",
                detail: "Camera, microphone, or folder access granted to: " + names.joined(separator: ", ")
                    + " · To clear one, run tccutil reset All followed by its name in Terminal"
            ))
        }

        findings += grants.filter { $0.installed || !$0.powerful.isEmpty }.map { grant -> PrivacyFinding in
            let isRecent = grant.lastChanged.map { now.timeIntervalSince($0) < PrivacyScanner.recentWindow } ?? false
            var notes: [String] = [grant.permissions.joined(separator: ", ")]
            if let changed = grant.lastChanged {
                notes.append((isRecent ? "Changed recently, " : "Last changed ") + PrivacyScanner.dayText(changed))
            }

            let severity: PrivacySeverity
            if !grant.installed {
                severity = .warning
                notes.append("Disko could not find this app on the Mac, but it still holds the permission")
            } else if !grant.powerful.isEmpty {
                severity = .review
            } else {
                severity = .info
            }

            return PrivacyFinding(
                category: .permissions,
                severity: severity,
                title: grant.appName,
                detail: notes.joined(separator: " · "),
                path: grant.appPath
            )
        }

        return Result(findings: findings, grants: grants, readable: readable)
    }

    /// Allowed (2) and limited (3) grants. Returns nil when the database
    /// cannot be read, which without Full Disk Access is the normal case.
    static func readRows(at path: String) -> [Row]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }

        var statement: OpaquePointer?
        let sql = "SELECT service, client, client_type, last_modified FROM access WHERE auth_value IN (2, 3)"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }

        var rows: [Row] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let service = sqlite3_column_text(statement, 0),
                  let client = sqlite3_column_text(statement, 1) else { continue }
            rows.append(Row(
                service: String(cString: service),
                client: String(cString: client),
                isPath: sqlite3_column_int(statement, 2) == 1,
                modified: Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(statement, 3)))
            ))
        }
        return rows
    }

    static func resolve(client: String, isPath: Bool) -> (name: String, path: String?) {
        if isPath || client.hasPrefix("/") {
            let exists = FileManager.default.fileExists(atPath: client)
            return ((client as NSString).lastPathComponent, exists ? client : nil)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: client) {
            return (url.deletingPathExtension().lastPathComponent, url.path)
        }
        return (client, nil)
    }
}

// MARK: - 2. Background items

private enum BackgroundScan {
    static func run(home: String, now: Date) -> [PrivacyFinding] {
        let folders: [(path: String, kind: String, asRoot: Bool)] = [
            (home + "/Library/LaunchAgents", "Starts when you log in", false),
            ("/Library/LaunchAgents", "Starts for every user at login", false),
            ("/Library/LaunchDaemons", "Runs as the system (root)", true)
        ]

        var findings: [PrivacyFinding] = []
        let fm = FileManager.default

        for folder in folders {
            guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { continue }

            for name in names where name.hasSuffix(".plist") {
                let path = folder.path + "/" + name
                guard let data = fm.contents(atPath: path),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else {
                    findings.append(PrivacyFinding(
                        category: .background, severity: .review,
                        title: name, detail: "\(folder.kind) · Disko could not read this file", path: path
                    ))
                    continue
                }

                let label = (plist["Label"] as? String) ?? (name as NSString).deletingPathExtension
                let program = launchTarget(plist)
                let modified = (try? fm.attributesOfItem(atPath: path)[.modificationDate]) as? Date

                var notes: [String] = [folder.kind]
                var severity: PrivacySeverity = .info

                if let program {
                    notes.append("Runs " + PrivacyScanner.shortPath(program, home: home))

                    let risky = ["/tmp/", "/private/tmp/", "/Users/Shared/", home + "/Downloads/"]
                    if risky.contains(where: { program.hasPrefix($0) }) {
                        severity = .warning
                        notes.append("The program lives in a folder anything can write to")
                    } else if program.hasPrefix("/") && !fm.fileExists(atPath: program) {
                        severity = .review
                        notes.append("The program it points to is gone, so this is a leftover")
                    }
                } else if plist.isEmpty {
                    notes.append("Empty file that does nothing, left behind by an app")
                } else {
                    notes.append("No program listed")
                }

                if let modified, now.timeIntervalSince(modified) < PrivacyScanner.recentWindow {
                    severity = max(severity, .review)
                    notes.append("Added or changed " + PrivacyScanner.dayText(modified))
                }

                if folder.asRoot && severity == .info && plist["Disabled"] as? Bool != true {
                    // Root daemons are normal for audio drivers and updaters; noted, not flagged.
                    notes.append("Has full control of the Mac")
                }

                findings.append(PrivacyFinding(
                    category: .background, severity: severity,
                    title: label, detail: notes.joined(separator: " · "), path: path
                ))
            }
        }

        return findings
    }

    /// What the item actually runs. When it starts a shell or an interpreter,
    /// the script handed to it is the useful answer, not `/bin/bash`.
    static func launchTarget(_ plist: [String: Any]) -> String? {
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        guard let program = (plist["Program"] as? String) ?? arguments.first ?? (plist["BundleProgram"] as? String) else {
            return nil
        }

        let interpreters = ["bash", "sh", "zsh", "python", "python3", "node", "ruby", "perl", "osascript", "env"]
        if interpreters.contains((program as NSString).lastPathComponent),
           let script = arguments.dropFirst().first(where: { $0.hasPrefix("/") || $0.hasPrefix("~") }) {
            return script
        }
        return program
    }
}

// MARK: - 3. AI tools

private enum AIToolScan {
    static func run(home: String, grants: [PermissionGrant]) -> [PrivacyFinding] {
        var findings: [PrivacyFinding] = []
        findings += claudeCode(home: home)
        findings += claudeDesktop(home: home)
        findings += codex(home: home)
        findings += otherTools(home: home)
        findings += credentialFiles(home: home)
        findings += permissionsHeld(by: grants)
        return findings
    }

    // MARK: Claude Code

    static func claudeCode(home: String) -> [PrivacyFinding] {
        var findings: [PrivacyFinding] = []
        let settingsPath = home + "/.claude/settings.json"
        let statePath = home + "/.claude.json"

        if let settings = json(at: settingsPath) {
            let permissions = settings["permissions"] as? [String: Any] ?? [:]

            if let mode = permissions["defaultMode"] as? String {
                if mode == "bypassPermissions" {
                    findings.append(PrivacyFinding(
                        category: .aiTools, severity: .warning,
                        title: "Claude Code skips permission prompts",
                        detail: "The default mode is bypassPermissions, so it runs commands and edits files without asking",
                        path: settingsPath
                    ))
                } else {
                    findings.append(PrivacyFinding(
                        category: .aiTools, severity: mode == "acceptEdits" || mode == "auto" ? .review : .info,
                        title: "Claude Code default mode: \(mode)",
                        detail: "Set in your user settings", path: settingsPath
                    ))
                }
            }

            let allow = permissions["allow"] as? [String] ?? []
            let broad = allow.filter(isBroadRule)
            if !broad.isEmpty {
                findings.append(PrivacyFinding(
                    category: .aiTools, severity: .review,
                    title: "Claude Code has \(broad.count) broad always-allow rule\(broad.count == 1 ? "" : "s")",
                    detail: "Runs without asking: " + broad.prefix(6).joined(separator: ", ") + (broad.count > 6 ? ", and more" : ""),
                    path: settingsPath
                ))
            } else if !allow.isEmpty {
                findings.append(PrivacyFinding(
                    category: .aiTools, severity: .info,
                    title: "Claude Code has \(allow.count) always-allow rule\(allow.count == 1 ? "" : "s")",
                    detail: "None of them are broad", path: settingsPath
                ))
            }

            let extraFolders = permissions["additionalDirectories"] as? [String] ?? []
            if !extraFolders.isEmpty {
                findings.append(PrivacyFinding(
                    category: .aiTools, severity: .review,
                    title: "Claude Code can reach \(extraFolders.count) extra folder\(extraFolders.count == 1 ? "" : "s")",
                    detail: extraFolders.prefix(5).map { PrivacyScanner.shortPath($0, home: home) }.joined(separator: ", "),
                    path: settingsPath
                ))
            }

            let hooks = settings["hooks"] as? [String: Any] ?? [:]
            if !hooks.isEmpty {
                findings.append(PrivacyFinding(
                    category: .aiTools, severity: .review,
                    title: "Claude Code runs hooks",
                    detail: "Shell commands run on their own for: " + hooks.keys.sorted().joined(separator: ", "),
                    path: settingsPath
                ))
            }
        }

        if let state = json(at: statePath) {
            let servers = (state["mcpServers"] as? [String: Any] ?? [:]).keys.sorted()
            if !servers.isEmpty {
                findings.append(PrivacyFinding(
                    category: .aiTools, severity: .review,
                    title: "Claude Code has \(servers.count) connected tool server\(servers.count == 1 ? "" : "s")",
                    detail: servers.joined(separator: ", "), path: nil
                ))
            }

            let projects = state["projects"] as? [String: Any] ?? [:]
            let trusted = projects.compactMap { path, value -> String? in
                (value as? [String: Any])?["hasTrustDialogAccepted"] as? Bool == true ? path : nil
            }
            findings += trustedFolders(tool: "Claude Code", folders: trusted, home: home)

            let projectServers = projects.reduce(into: Set<String>()) { result, entry in
                let names = ((entry.value as? [String: Any])?["mcpServers"] as? [String: Any] ?? [:]).keys
                result.formUnion(names)
            }
            if !projectServers.isEmpty {
                findings.append(PrivacyFinding(
                    category: .aiTools, severity: .review,
                    title: "Claude Code projects use \(projectServers.count) tool server\(projectServers.count == 1 ? "" : "s")",
                    detail: projectServers.sorted().joined(separator: ", "), path: nil
                ))
            }
        }

        if findings.isEmpty, FileManager.default.fileExists(atPath: home + "/.claude") {
            findings.append(PrivacyFinding(
                category: .aiTools, severity: .info,
                title: "Claude Code uses its default settings",
                detail: "No always-allow rules, hooks, or tool servers in your user settings", path: settingsPath
            ))
        }

        return findings
    }

    static func claudeDesktop(home: String) -> [PrivacyFinding] {
        let path = home + "/Library/Application Support/Claude/claude_desktop_config.json"
        guard let config = json(at: path) else { return [] }
        let servers = (config["mcpServers"] as? [String: Any] ?? [:]).keys.sorted()
        guard !servers.isEmpty else { return [] }

        return [PrivacyFinding(
            category: .aiTools, severity: .review,
            title: "Claude app has \(servers.count) local tool server\(servers.count == 1 ? "" : "s")",
            detail: servers.joined(separator: ", "), path: path
        )]
    }

    // MARK: Codex

    static func codex(home: String) -> [PrivacyFinding] {
        let path = home + "/.codex/config.toml"
        guard let toml = TOML(path: path) else { return [] }
        var findings: [PrivacyFinding] = []

        let approval = toml.value("approval_policy")
        let sandbox = toml.value("sandbox_mode")

        if approval == "never" {
            findings.append(PrivacyFinding(
                category: .aiTools, severity: .warning,
                title: "Codex never asks before running commands",
                detail: "approval_policy is set to never" + (sandbox.map { ", with sandbox mode \($0)" } ?? ""),
                path: path
            ))
        } else if let approval {
            findings.append(PrivacyFinding(
                category: .aiTools, severity: .info,
                title: "Codex approval policy: \(approval)", detail: "Set in your Codex config", path: path
            ))
        }

        if sandbox == "danger-full-access" {
            findings.append(PrivacyFinding(
                category: .aiTools, severity: .warning,
                title: "Codex runs without a sandbox",
                detail: "sandbox_mode is danger-full-access, so commands can touch any file and the network",
                path: path
            ))
        }

        let trusted = toml.tables(prefix: "projects.")
            .filter { toml.value("trust_level", in: "projects.\($0)") == "trusted" }
        findings += trustedFolders(tool: "Codex", folders: trusted, home: home)

        // `mcp_servers.name.env` is a sub-table of `mcp_servers.name`, not another server.
        let servers = toml.tables(prefix: "mcp_servers.").reduce(into: [String]()) { result, table in
            let name = table.split(separator: ".").first.map(String.init) ?? table
            if !result.contains(name) { result.append(name) }
        }
        if !servers.isEmpty {
            findings.append(PrivacyFinding(
                category: .aiTools, severity: .review,
                title: "Codex has \(servers.count) connected tool server\(servers.count == 1 ? "" : "s")",
                detail: servers.sorted().joined(separator: ", "), path: path
            ))
        }

        // Plugins that reach outside the project folder: mail, the browser, the whole screen.
        let reach = ["gmail": "Gmail", "github": "GitHub", "chrome": "Chrome", "browser": "the browser",
                     "computer-use": "your screen and apps", "unified-computer-use": "your screen and apps"]
        var reaches: [String] = []
        for plugin in toml.tables(prefix: "plugins.") {
            let name = plugin.split(separator: "@").first.map(String.init) ?? plugin
            if let target = reach[name], !reaches.contains(target) { reaches.append(target) }
        }
        if !reaches.isEmpty {
            findings.append(PrivacyFinding(
                category: .aiTools, severity: .review,
                title: "Codex plugins can reach beyond your code",
                detail: "Enabled plugins connect to: " + reaches.joined(separator: ", "), path: path
            ))
        }

        return findings
    }

    // MARK: Everything else

    static func otherTools(home: String) -> [PrivacyFinding] {
        let tools: [(name: String, folder: String)] = [
            ("Grok", "/.grok"), ("Cursor", "/.cursor"), ("Gemini", "/.gemini"),
            ("Ollama", "/.ollama"), ("Aider", "/.aider")
        ]
        return tools.compactMap { tool in
            let path = home + tool.folder
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return PrivacyFinding(
                category: .aiTools, severity: .info,
                title: "\(tool.name) is set up on this Mac",
                detail: "Disko does not read \(tool.name)'s settings yet", path: path
            )
        }
    }

    /// Sign-in files should be readable by you alone.
    static func credentialFiles(home: String) -> [PrivacyFinding] {
        let files = ["/.codex/auth.json", "/.grok/auth.json", "/.claude/.credentials.json", "/.claude.json"]
        return files.compactMap { file in
            let path = home + file
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  let mode = attributes[.posixPermissions] as? Int,
                  mode & 0o077 != 0 else { return nil }
            return PrivacyFinding(
                category: .aiTools, severity: .warning,
                title: "\(PrivacyScanner.shortPath(path, home: home)) can be read by other accounts",
                detail: "This file holds sign-in details and should be private to you (mode 600). It is \(String(mode & 0o777, radix: 8))",
                path: path
            )
        }
    }

    /// macOS permissions held by AI apps, pulled out of the general list
    /// because this is the question the scan exists to answer.
    static func permissionsHeld(by grants: [PermissionGrant]) -> [PrivacyFinding] {
        let markers = ["anthropic", "claude", "openai", "chatgpt", "codex", "grok", "x.ai", "xai",
                       "cursor", "ollama", "gemini", "copilot", "perplexity", "windsurf"]
        return grants.compactMap { grant in
            let haystack = (grant.client + " " + grant.appName).lowercased()
            guard markers.contains(where: haystack.contains) else { return nil }
            return PrivacyFinding(
                category: .aiTools,
                severity: grant.powerful.isEmpty ? .info : .review,
                title: "\(grant.appName) holds macOS permissions",
                detail: grant.permissions.joined(separator: ", "),
                path: grant.appPath
            )
        }
    }

    // MARK: Helpers

    static func trustedFolders(tool: String, folders: [String], home: String) -> [PrivacyFinding] {
        guard !folders.isEmpty else { return [] }
        let broad = folders.filter { isBroadFolder($0, home: home) }.sorted()

        if broad.isEmpty {
            return [PrivacyFinding(
                category: .aiTools, severity: .info,
                title: "\(tool) trusts \(folders.count) folder\(folders.count == 1 ? "" : "s")",
                detail: "Each one is a single project folder", path: nil
            )]
        }
        return [PrivacyFinding(
            category: .aiTools, severity: .review,
            title: "\(tool) trusts \(broad.count) wide folder\(broad.count == 1 ? "" : "s")",
            detail: broad.map { PrivacyScanner.shortPath($0, home: home) }.joined(separator: ", ")
                + " · These hold many projects or personal files, out of \(folders.count) trusted in all",
            path: broad.first
        )]
    }

    /// The home folder, the disk root, or one of the big containers inside
    /// home (Documents, Github, Desktop): trusting one covers far more than a project.
    static func isBroadFolder(_ path: String, home: String) -> Bool {
        let clean = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
        if clean == "/" || clean == home { return true }
        guard (clean as NSString).deletingLastPathComponent == home else { return false }

        let containers = ["documents", "desktop", "downloads", "library", "github", "developer", "projects",
                          "code", "src", "repos", "music", "pictures", "movies"]
        return containers.contains((clean as NSString).lastPathComponent.lowercased())
    }

    /// An always-allow rule that covers a whole tool, or a command that can
    /// delete, escalate, or send data out.
    static func isBroadRule(_ rule: String) -> Bool {
        let whole = ["Bash", "Bash(*)", "Bash(:*)", "Write", "Edit", "WebFetch", "*"]
        if whole.contains(rule) { return true }
        let risky = ["Bash(rm", "Bash(sudo", "Bash(curl", "Bash(wget", "Bash(ssh", "Bash(scp",
                     "Bash(chmod", "Bash(osascript", "Bash(bash", "Bash(sh ", "Bash(zsh", "Bash(python", "Bash(node"]
        return risky.contains(where: rule.hasPrefix)
    }

    static func json(at path: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// Just enough TOML to read modes and table names out of a config file:
/// `key = "value"` lines and `[table]` headers. Values are never reported
/// unless the scan asks for a specific, known-safe key.
private struct TOML {
    private var values: [String: [String: String]] = [:]
    private var order: [String] = []

    init?(path: String) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var table = ""

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            if line.hasPrefix("["), line.hasSuffix("]") {
                table = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                    .replacingOccurrences(of: "\"", with: "")
                if !order.contains(table) { order.append(table) }
                continue
            }

            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: equals)...]
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            values[table, default: [:]][key] = value
        }
    }

    func value(_ key: String, in table: String = "") -> String? {
        values[table]?[key]
    }

    /// Names of the tables under a prefix: for `projects.`, the project paths.
    func tables(prefix: String) -> [String] {
        order.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }
}

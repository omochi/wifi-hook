import Foundation

struct EnvironmentVariable: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var value = ""

    var isValid: Bool {
        name.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil && !value.contains("\0")
    }
}

struct ScriptAction: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var script = ""
    var directory = ""
    var environment: [EnvironmentVariable] = []
}

struct Rule: Codable, Identifiable, Equatable {
    var id = UUID()
    var ssid = ""
    var scripts: [ScriptAction] = [ScriptAction()]

    init(id: UUID = UUID(), ssid: String = "", scripts: [ScriptAction] = [ScriptAction()]) {
        self.id = id
        self.ssid = ssid
        self.scripts = scripts
    }

    private enum CodingKeys: String, CodingKey { case id, ssid, scripts, script, directory }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        ssid = try values.decode(String.self, forKey: .ssid)
        if let savedScripts = try values.decodeIfPresent([ScriptAction].self, forKey: .scripts) {
            scripts = savedScripts
        } else {
            scripts = [ScriptAction(script: try values.decode(String.self, forKey: .script),
                                    directory: try values.decodeIfPresent(String.self, forKey: .directory) ?? "")]
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(ssid, forKey: .ssid)
        try values.encode(scripts, forKey: .scripts)
    }
}

struct ScriptOutcome: Codable {
    let name: String
    let success: Bool
    let detail: String
}

struct RunResult: Codable {
    let ssid: String
    let date: Date
    let success: Bool
    let detail: String
    var scripts: [ScriptOutcome] = []

    private enum CodingKeys: String, CodingKey { case ssid, date, success, detail, scripts }

    init(ssid: String, date: Date, success: Bool, detail: String, scripts: [ScriptOutcome] = []) {
        self.ssid = ssid; self.date = date; self.success = success; self.detail = detail; self.scripts = scripts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ssid = try c.decode(String.self, forKey: .ssid)
        date = try c.decode(Date.self, forKey: .date)
        success = try c.decode(Bool.self, forKey: .success)
        detail = try c.decode(String.self, forKey: .detail)
        scripts = try c.decodeIfPresent([ScriptOutcome].self, forKey: .scripts) ?? []
    }
}

struct Configuration: Codable {
    var rules: [Rule] = []
    var monitoring = true
    var showMenuBar = true
    var lastResult: RunResult?
}

enum ScriptRunner {
    static func run(_ rule: Rule) -> RunResult {
        let results = rule.scripts.map { run($0) }
        let failures = results.filter { !$0.success }.count
        let success = failures == 0
        let detail = success ? "\(results.count) 件すべて正常に終了しました" : "\(results.count) 件中 \(failures) 件が失敗しました"
        return RunResult(ssid: rule.ssid, date: Date(), success: success, detail: detail, scripts: results)
    }

    private static func run(_ action: ScriptAction) -> ScriptOutcome {
        let name = action.directory.isEmpty ? "作業ディレクトリ未指定" : action.directory
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", "-c", action.script]
        if !action.directory.isEmpty {
            process.currentDirectoryURL = URL(fileURLWithPath: (action.directory as NSString).expandingTildeInPath, isDirectory: true)
        }
        var environment = ProcessInfo.processInfo.environment
        for variable in action.environment { environment[variable.name] = variable.value }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let success = process.terminationReason == .exit && process.terminationStatus == 0
            let detail = success ? "正常に終了しました" : "終了コード: \(process.terminationStatus)"
            return ScriptOutcome(name: name, success: success, detail: detail)
        } catch {
            return ScriptOutcome(name: name, success: false, detail: "スクリプトを起動できませんでした。作業ディレクトリなどを確認してください。")
        }
    }
}

/// Coalesced observations of the same SSID do not start a script twice.
struct ConnectionTracker {
    private(set) var lastSSID: String?

    mutating func observe(_ ssid: String?, force: Bool = false) -> Bool {
        guard let ssid, !ssid.isEmpty else { lastSSID = nil; return false }
        guard force || ssid != lastSSID else { return false }
        lastSSID = ssid
        return true
    }

    mutating func reset() { lastSSID = nil }
}

import Foundation

@main
struct ScriptRunnerTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("wifi-hook-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent("first")
        let second = directory.appendingPathComponent("second")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        let actions = [
            ScriptAction(name: "one", script: "printf '%s' \"$WIFI_HOOK_TEST_VALUE\" > result.txt\nexit 42", directory: first.path,
                         environment: [EnvironmentVariable(name: "WIFI_HOOK_TEST_VALUE", value: "one")]),
            ScriptAction(name: "two", script: "printf '%s' \"$WIFI_HOOK_TEST_VALUE\" > result.txt", directory: second.path,
                         environment: [EnvironmentVariable(name: "WIFI_HOOK_TEST_VALUE", value: "two")]),
            ScriptAction(name: "missing", script: "exit 0", directory: directory.appendingPathComponent("missing").path)
        ]
        let rule = Rule(ssid: "test", scripts: actions)
        let result = ScriptRunner.run(rule)
        precondition(!result.success && result.scripts.count == 3)
        precondition(result.scripts[0].detail == "終了コード: 42")
        precondition(result.scripts[1].success && !result.scripts[2].success)
        let firstOutput = try String(contentsOf: first.appendingPathComponent("result.txt"), encoding: .utf8)
        let secondOutput = try String(contentsOf: second.appendingPathComponent("result.txt"), encoding: .utf8)
        precondition(firstOutput == "one" && secondOutput == "two")
        let shellConfig = directory.appendingPathComponent("shell-config")
        try FileManager.default.createDirectory(at: shellConfig, withIntermediateDirectories: true)
        try "export PATH=/unexpected\nexport WIFI_HOOK_TEST_VALUE=unexpected\n".write(to: shellConfig.appendingPathComponent(".zshenv"), atomically: true, encoding: .utf8)
        let overrideRule = Rule(ssid: "test", scripts: [ScriptAction(script: "printf '%s|%s' \"$PATH\" \"$WIFI_HOOK_TEST_VALUE\" > result.txt", directory: first.path,
            environment: [EnvironmentVariable(name: "ZDOTDIR", value: shellConfig.path), EnvironmentVariable(name: "PATH", value: "/explicit/bin"), EnvironmentVariable(name: "WIFI_HOOK_TEST_VALUE", value: "configured")])])
        precondition(ScriptRunner.run(overrideRule).success)
        let overrideOutput = try String(contentsOf: first.appendingPathComponent("result.txt"), encoding: .utf8)
        precondition(overrideOutput == "/explicit/bin|configured")
        precondition(EnvironmentVariable(name: "PATH", value: "").isValid)
        precondition(!EnvironmentVariable(name: "BAD NAME", value: "").isValid)
        let original = Configuration(rules: [rule])
        let decoded = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(original))
        precondition(decoded.rules == original.rules && decoded.monitoring && decoded.showMenuBar)
        let legacy = """
        {"rules":[{"id":"00000000-0000-0000-0000-000000000001","ssid":"Home","script":"echo hi","directory":"~/work"}],"monitoring":true,"showMenuBar":true}
        """.data(using: .utf8)!
        let migrated = try JSONDecoder().decode(Configuration.self, from: legacy)
        precondition(migrated.rules[0].scripts.count == 1)
        precondition(migrated.rules[0].scripts[0].script == "echo hi" && migrated.rules[0].scripts[0].directory == "~/work")
        precondition(migrated.rules[0].scripts[0].environment.isEmpty)
        let migratedAgain = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(migrated))
        precondition(migratedAgain.rules == migrated.rules)
        var tracker = ConnectionTracker()
        precondition(tracker.observe("Home"))
        precondition(!tracker.observe("Home"))
        precondition(tracker.observe("Office"))
        precondition(tracker.observe("Office", force: true))
        precondition(!tracker.observe(nil))
        precondition(tracker.observe("Office"))
        tracker.reset()
        precondition(tracker.observe("Office"))
        print("Script execution, environment overrides, settings migration, and connection transitions passed")
    }
}

import Testing
import Foundation
@testable import Macuake

struct PromptThemeTests {

    /// Temp HOME with user startup files, plus a temp shim directory.
    private func sandbox() throws -> (home: URL, shim: URL) {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("prompt-\(UUID().uuidString)")
        let home = base.appendingPathComponent("home")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try "export USER_ENV=1\n".write(to: home.appendingPathComponent(".zshenv"), atomically: true, encoding: .utf8)
        try "USER_RC=1\nPROMPT='old> '\n".write(to: home.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        try "USER_LOGIN=1\n".write(to: home.appendingPathComponent(".zlogin"), atomically: true, encoding: .utf8)
        let shim = try ZshIntegration.install(at: base.appendingPathComponent("shim"))
        return (home, shim)
    }

    /// Runs an interactive zsh with the given extra environment and returns stdout.
    private func zsh(_ args: [String], home: URL, env: [String: String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = args
        p.currentDirectoryURL = home
        p.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TERM": "dumb"]
            .merging(env) { $1 }
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let report = #"print -r -- "${USER_ENV-}|${USER_RC-}|${USER_LOGIN-}|${ZDOTDIR-unset}|${MACUAKE_PROMPT_THEME-unset}|$PROMPT""#

    @Test func themeLoadsAfterUserFilesAndRestoresZdotdir() throws {
        let (home, shim) = try sandbox()
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let out = try zsh(["-l", "-i", "-c", Self.report], home: home,
                          env: ["ZDOTDIR": shim.path, "MACUAKE_PROMPT_THEME": "minimal"])
        let fields = out.components(separatedBy: "|")
        #expect(fields.count >= 6)
        #expect(fields.prefix(3) == ["1", "1", "1"])         // .zshenv, .zshrc and .zlogin all ran
        #expect(fields[3] == "unset")                         // ZDOTDIR handed back to zsh's default
        #expect(fields[4] == "unset")
        #expect(out.hasSuffix("|" + "%4F%1~%f${_mq_git:+ %8F${_mq_git}${_mq_dirty}%f} %(?.%5F.%1F)❯%f"))
    }

    @Test func customUserZdotdirIsRespected() throws {
        let (home, shim) = try sandbox()
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        let config = home.appendingPathComponent(".config/zsh")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try "USER_RC=1\n".write(to: config.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: home.appendingPathComponent(".zshrc"))
        let out = try zsh(["-i", "-c", Self.report], home: home,
                          env: ["ZDOTDIR": shim.path, "MACUAKE_PROMPT_THEME": "classic",
                                "MACUAKE_USER_ZDOTDIR": config.path])
        let fields = out.components(separatedBy: "|")
        #expect(fields[1] == "1")
        #expect(fields[3] == config.path)
        #expect(out.contains("%n@%m"))
    }

    @Test func everyThemeParsesAndRendersOutsideARepo() throws {
        let (home, shim) = try sandbox()
        defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
        for theme in PromptTheme.allCases where theme.zshScript != nil && theme != .starship {
            let out = try zsh(["-i", "-c", #"_mq_precmd; print -rP -- "$PROMPT""#], home: home,
                              env: ["ZDOTDIR": shim.path, "MACUAKE_PROMPT_THEME": theme.rawValue])
            #expect(!out.isEmpty, "\(theme.rawValue) rendered nothing")
            #expect(!out.contains("old>"), "\(theme.rawValue) did not replace the prompt")
            #expect(!out.contains("}") && !out.contains("{"), "\(theme.rawValue) leaks a brace: \(out)")
        }
    }

    @Test func environmentOnlyForZshWithATheme() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("prompt-env-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(ZshIntegration.environment(shell: "/bin/zsh", theme: .shell, autocomplete: false, directory: dir).isEmpty)
        #expect(ZshIntegration.environment(shell: "/bin/bash", theme: .pure, autocomplete: true, directory: dir).isEmpty)
        let env = ZshIntegration.environment(shell: "/opt/homebrew/bin/zsh", theme: .pure, autocomplete: false,
                                                   processEnvironment: ["ZDOTDIR": "/x/zsh"], directory: dir)
        #expect(env == ["ZDOTDIR": dir.path, "MACUAKE_PROMPT_THEME": "pure", "MACUAKE_USER_ZDOTDIR": "/x/zsh"])
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("themes/pure.zsh").path))
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("themes/shell.zsh").path))
    }

    @Test func previewsExistForBuiltInThemes() {
        for theme in PromptTheme.allCases {
            #expect(theme.preview.isEmpty == (theme == .shell || theme == .starship))
        }
    }
}

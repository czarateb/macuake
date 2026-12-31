import Testing
import Foundation
@testable import Macuake

/// Drives a real interactive zsh through a pty (zsh/zpty) with the Macuake shim and checks
/// what's on screen: gray suggestions, accepting them, ranking by context, and recording.
@Suite(.serialized)
struct ZshAutocompleteTests {

    private func run() throws -> String {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("autocomplete-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        try ZshIntegration.install(at: root.appendingPathComponent("shim"))
        let driver = root.appendingPathComponent("drive.zsh")
        try Self.driver.write(to: driver, atomically: true, encoding: .utf8)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-f", driver.path, root.path]
        p.environment = ["PATH": "/usr/bin:/bin", "TERM": "xterm-256color"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        p.standardInput = FileHandle.nullDevice
        try p.run()
        // Every read in the driver times out; this is the outer bound.
        let deadline = Date().addingTimeInterval(90)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        if p.isRunning { p.terminate() }
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    @Test func behavesInARealShell() throws {
        let output = try run()
        let passed = output.split(separator: "\n").filter { $0.hasPrefix("PASS ") }
        #expect(!output.contains("FAIL"), "\(output)")
        #expect(passed.count == 13, "\(output)")
    }

    @Test func environmentAndHistoryFile() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("autocomplete-env-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let history = base.appendingPathComponent("history/commands.tsv")
        let env = ZshIntegration.environment(
            shell: "/bin/zsh", theme: .shell, autocomplete: true, processEnvironment: [:],
            directory: base.appendingPathComponent("shim"), historyFile: history,
            cacheDirectory: base.appendingPathComponent("cache"))
        #expect(env["MACUAKE_AUTOCOMPLETE"] == "1")
        #expect(env["MACUAKE_HISTORY_FILE"] == history.path)
        #expect(env["MACUAKE_PROMPT_THEME"] == nil)
        let perms = try fm.attributesOfItem(atPath: history.path)[.posixPermissions] as? Int
        #expect(perms == 0o600)
        #expect(fm.fileExists(atPath: base.appendingPathComponent("shim/autocomplete.zsh").path))
        // Off with no theme: zsh starts exactly as before.
        #expect(ZshIntegration.environment(shell: "/bin/zsh", theme: .shell, autocomplete: false,
                                           directory: base.appendingPathComponent("shim")).isEmpty)
    }

    static let driver = #"""
    #!/bin/zsh -f
    # Drives an interactive zsh with the Macuake shim through a pty. Bounded: every read times out.
    zmodload zsh/zpty || exit 2
    root=$1
    H=$root/home
    mkdir -p $H/proj $root/elsewhere
    : > $H/.zsh_history
    log=$H/log.tsv
    {
      print -r -- $'1\t0\t'$H$'/proj\t\techo alpha-proj'
      print -r -- $'2\t0\t'$H$'\t\techo alpha-home'
      print -r -- $'3\t1\t'$H$'/proj\t\techo zz-failed'
      print -r -- $'4\t0\t'$root$'/elsewhere\techo step1\techo step2-after1'
      print -r -- $'5\t0\t'$root$'/elsewhere\tls\techo step2-other'
    } > $log
    export HOME=$H ZDOTDIR=$root/shim MACUAKE_AUTOCOMPLETE=1 MACUAKE_HISTORY_FILE=$log \
           MACUAKE_CACHE_DIR=$root/cache TERM=xterm-256color
    unset MACUAKE_PROMPT_THEME
    cd $H/proj
    zpty -b Z 'zsh -i'
    drain() { # read until the output goes quiet (0.3 s), at most ${1:-30} tenths
      local chunk quiet=0; out=''
      repeat ${1:-30}; do
        if zpty -rt Z chunk 2>/dev/null; then
          out+=$chunk; quiet=0
          while zpty -rt Z chunk 2>/dev/null; do out+=$chunk; done
        else
          (( ++quiet >= 3 )) && [[ -n $out ]] && break
        fi
        sleep 0.1
      done
      rawout=$out
      setopt localoptions extendedglob
      out=${out//$'\e'\[[0-9;?]#[a-zA-Z]/}
      out=${out//$'\b'/}
    }
    send() { zpty -wn Z "$1"; }
    check() { # name, condition result
      if eval "$2"; then print "PASS $1"; else print "FAIL $1"; print -r -- "  output: ${(q+)out[-300,-1]}"; fi
    }
    drain 30
    send $'PS1="> "; RPROMPT=\'\'\r'; drain 10
    send 'echo al'; drain
    check suggest-same-folder '[[ $out == *pha-proj* && $out != *pha-home* ]]'
    send $'\e[C\r'; drain
    check accept-arrow-runs '[[ $out == *$'\''\nalpha-proj'\''* ]]'
    send 'echo zz'; drain
    check failed-not-suggested '[[ $out != *-failed* ]]'
    send $'\x15'; drain 5   # ^U clears the line
    send $'echo step1\r'; drain
    send 'echo step2'; drain
    check after-previous-command '[[ $out == *-after1* ]]'
    send $'\x15'; drain 5
    send 'echo alpha-h'; drain
    check fallback-anywhere '[[ $out == *ome* ]]'
    send $'\x15'; drain 5
    send $'echo one two three\r'; drain
    send 'echo o'; drain
    send $'\e[1;3C\r'; drain
    check word-accept '[[ $out == *$'\''\none'\''[$'\''\r\n'\'']* && $out != *$'\''\none two'\''* ]]'
    send $'\x15'; drain 5
    send $' echo secret-space\r'; drain
    send $'print -r -- "HF=$HISTFILE"\r'; drain
    check histfile-restored '[[ $out == *"HF=$H/.zsh_history"* ]]'
    send 'echo st'; drain 5
    send $'\e[A\r'; drain
    check up-prefix-search '[[ $out == *$'\''\nstep1'\''* ]]'
    send $'zstyle -L ":completion:*" menu\r'; drain
    check tab-menu-select '[[ $out == *"menu select"* ]]'
    send 'echo al'; drain
    send $'\r'; drain
    check enter-clears-suggestion '[[ $rawout == *"        "* && $out == *$'\''\nal'\''[$'\''\r\n'\'']* ]]'
    send $'exit\r'; drain 10
    zpty -d Z 2>/dev/null
    check recorded '[[ $(<$log) == *$'\''\t0\t'\''$H$'\''/proj\t\techo alpha-proj'\''* ]]'
    check recorded-with-previous '[[ $(<$log) == *$'\''\techo step1\techo one two three'\''* || $(<$log) == *$'\''echo step1\n'\''* ]]'
    check leading-space-not-recorded '[[ $(<$log) != *secret-space* ]]'
    """#
}

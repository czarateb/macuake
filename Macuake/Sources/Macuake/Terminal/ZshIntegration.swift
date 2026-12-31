import Foundation

/// Macuake's zsh startup shim. New zsh tabs get ZDOTDIR pointing at a Macuake folder whose
/// startup files run the user's own files of the same name first, then hand ZDOTDIR back
/// and load the extras: the prompt theme (PromptTheme) and smart autocomplete
/// (ZshAutocomplete). Dotfiles are never modified.
nonisolated enum ZshIntegration {
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Macuake/prompt/zsh", isDirectory: true)
    }

    /// Each file runs the user's file of the same name with the user's ZDOTDIR, then points
    /// ZDOTDIR back here so zsh keeps reading our files. After .zshrc the user's ZDOTDIR is
    /// restored (so .zlogin and nested shells are untouched) and the extras are loaded.
    static let shimFiles: [String: String] = [
        ".zshenv": #"""
        # Macuake: runs your own startup files, then the prompt theme and autocomplete.
        typeset -g _mq_dir=$ZDOTDIR
        _mq_load() {
          ZDOTDIR=${_mq_user_zdotdir:-${MACUAKE_USER_ZDOTDIR:-$HOME}}
          [[ -r $ZDOTDIR/$1 ]] && source "$ZDOTDIR/$1"
          typeset -g _mq_user_zdotdir=$ZDOTDIR
          ZDOTDIR=$_mq_dir
        }
        _mq_restore() {
          if [[ -z ${MACUAKE_USER_ZDOTDIR+X} && $_mq_user_zdotdir == $HOME ]]; then
            unset ZDOTDIR
          else
            export ZDOTDIR=$_mq_user_zdotdir
          fi
          unset MACUAKE_USER_ZDOTDIR
          unfunction _mq_load _mq_restore
        }
        _mq_cleanup() {
          unset MACUAKE_PROMPT_THEME MACUAKE_AUTOCOMPLETE MACUAKE_HISTORY_FILE MACUAKE_CACHE_DIR \
                _mq_dir _mq_user_zdotdir
          unfunction _mq_cleanup
        }
        _mq_load .zshenv
        # Non-interactive shells never read .zshrc: hand ZDOTDIR back right away.
        [[ -o interactive ]] || { _mq_restore; _mq_cleanup; }
        """#,
        ".zprofile": "_mq_load .zprofile\n",
        ".zshrc": #"""
        _mq_load .zshrc
        _mq_restore
        # /etc/zshrc saw our ZDOTDIR: keep the history in the user's own file.
        [[ $HISTFILE == $_mq_dir/.zsh_history ]] && HISTFILE=${ZDOTDIR:-$HOME}/.zsh_history
        if [[ -n $MACUAKE_PROMPT_THEME && -r $_mq_dir/themes/$MACUAKE_PROMPT_THEME.zsh ]]; then
          source "$_mq_dir/themes/$MACUAKE_PROMPT_THEME.zsh"
        fi
        if [[ $MACUAKE_AUTOCOMPLETE == 1 && -r $_mq_dir/autocomplete.zsh ]]; then
          source "$_mq_dir/autocomplete.zsh"
        fi
        _mq_cleanup
        """#,
    ]

    /// Writes the files when their contents changed. Returns the directory.
    @discardableResult
    static func install(at dir: URL = defaultDirectory) throws -> URL {
        let fm = FileManager.default
        let themes = dir.appendingPathComponent("themes", isDirectory: true)
        try fm.createDirectory(at: themes, withIntermediateDirectories: true)
        var files = shimFiles.map { (dir.appendingPathComponent($0.key), $0.value) }
        files.append((dir.appendingPathComponent("autocomplete.zsh"), ZshAutocomplete.script + "\n"))
        for theme in PromptTheme.allCases {
            if let script = theme.zshScript {
                files.append((themes.appendingPathComponent("\(theme.rawValue).zsh"), script + "\n"))
            }
        }
        for (url, contents) in files where (try? String(contentsOf: url, encoding: .utf8)) != contents {
            try contents.write(to: url, atomically: true, encoding: .utf8)
        }
        // Earlier versions let /etc/zshrc put the history here; drop it if it stayed empty.
        let stray = dir.appendingPathComponent(".zsh_history")
        if let size = (try? fm.attributesOfItem(atPath: stray.path))?[.size] as? Int, size == 0 {
            try? fm.removeItem(at: stray)
        }
        return dir
    }

    /// Extra environment for a new shell, or empty when nothing applies (non-zsh shell,
    /// no theme and no autocomplete, or the files couldn't be written).
    static func environment(
        shell: String,
        theme: PromptTheme,
        autocomplete: Bool,
        processEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        directory: URL = defaultDirectory,
        historyFile: URL = ZshAutocomplete.defaultHistoryFile,
        cacheDirectory: URL = ZshAutocomplete.defaultCacheDirectory
    ) -> [String: String] {
        guard theme != .shell || autocomplete, (shell as NSString).lastPathComponent == "zsh",
              let dir = try? install(at: directory) else { return [:] }
        var env = ["ZDOTDIR": dir.path]
        if theme != .shell {
            env["MACUAKE_PROMPT_THEME"] = theme.rawValue
        }
        if autocomplete {
            ZshAutocomplete.prepareHistoryFile(historyFile)
            env["MACUAKE_AUTOCOMPLETE"] = "1"
            env["MACUAKE_HISTORY_FILE"] = historyFile.path
            env["MACUAKE_CACHE_DIR"] = cacheDirectory.path
        }
        if let userZdotdir = processEnvironment["ZDOTDIR"], !userZdotdir.isEmpty {
            env["MACUAKE_USER_ZDOTDIR"] = userZdotdir
        }
        return env
    }
}

import Foundation

/// Shell prompt themes for zsh. Applied per tab through a Macuake-owned ZDOTDIR that loads
/// the user's own startup files first and the theme last, so dotfiles are never modified.
/// Colors are ANSI palette indexes, so every theme follows the active terminal color theme.
nonisolated enum PromptTheme: String, CaseIterable, Identifiable {
    case shell        // leave the user's prompt alone
    case minimal
    case pure
    case lambda
    case classic
    case blocks
    case starship

    static let defaultsKey = "promptTheme"

    var id: String { rawValue }

    static var current: PromptTheme {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(PromptTheme.init(rawValue:)) ?? .shell
    }

    var name: String {
        switch self {
        case .shell: "Shell default"
        case .minimal: "Minimal"
        case .pure: "Pure (two lines)"
        case .lambda: "Lambda"
        case .classic: "Classic"
        case .blocks: "Blocks"
        case .starship: "Starship"
        }
    }

    var summary: String {
        switch self {
        case .shell: "Your own prompt from ~/.zshrc"
        case .minimal: "Folder, branch and a ❯ that turns red on errors"
        case .pure: "Full path, branch and duration above the ❯"
        case .lambda: "λ, short path and branch"
        case .classic: "user@host:path (branch) %"
        case .blocks: "Colored blocks for path, branch and exit code"
        case .starship: "Your starship.toml (needs Starship installed)"
        }
    }

    /// Starship needs its binary; the built-in themes only need zsh.
    var isAvailable: Bool {
        self != .starship || PromptTheme.starshipPath != nil
    }

    static var starshipPath: String? {
        ["/opt/homebrew/bin/starship", "/usr/local/bin/starship",
         NSHomeDirectory() + "/.cargo/bin/starship"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: Preview

    /// A piece of the sample prompt shown in Settings. `fg`/`bg` are ANSI indexes.
    struct Piece: Equatable {
        var text: String
        var fg: Int? = nil
        var bg: Int? = nil
    }

    /// Sample rendering in ~/projects/web on branch main with uncommitted changes.
    var preview: [[Piece]] {
        switch self {
        case .shell, .starship:
            return []
        case .minimal:
            return [[Piece(text: "web", fg: 4), Piece(text: " main*", fg: 8), Piece(text: " ❯ ", fg: 5)]]
        case .pure:
            return [[Piece(text: "~/projects/web", fg: 4), Piece(text: " main*", fg: 8), Piece(text: " 4s", fg: 3)],
                    [Piece(text: "❯ ", fg: 5)]]
        case .lambda:
            return [[Piece(text: "λ ", fg: 5), Piece(text: "projects/web", fg: 6),
                     Piece(text: " main*", fg: 3), Piece(text: " › ", fg: 8)]]
        case .classic:
            return [[Piece(text: "me@mac", fg: 2), Piece(text: ":"), Piece(text: "~/projects/web", fg: 4),
                     Piece(text: " (main*)", fg: 3), Piece(text: "% ")]]
        case .blocks:
            return [[Piece(text: " ~/projects/web ", fg: 0, bg: 4), Piece(text: " main* ", fg: 0, bg: 2),
                     Piece(text: " ")]]
        }
    }

    // MARK: zsh source

    /// The theme script, sourced after the user's ~/.zshrc. nil for `.shell`.
    var zshScript: String? {
        switch self {
        case .shell:
            return nil
        case .starship:
            // Falls back to Minimal when the binary went missing since it was chosen.
            return """
            typeset -g _mq_starship=${commands[starship]:-}
            for _mq_p in /opt/homebrew/bin/starship /usr/local/bin/starship $HOME/.cargo/bin/starship; do
              [[ -z $_mq_starship && -x $_mq_p ]] && _mq_starship=$_mq_p
            done
            unset _mq_p
            if [[ -n $_mq_starship ]]; then
              eval "$("$_mq_starship" init zsh)"
            else
              source "${0:A:h}/minimal.zsh"
            fi
            """
        case .minimal:
            return Self.common + """
            PROMPT='%4F%1~%f${_mq_git:+ %8F${_mq_git}${_mq_dirty}%f} %(?.%5F.%1F)❯%f '
            RPROMPT='${_mq_took:+%3F${_mq_took}%f}'
            """
        case .pure:
            return Self.common + """
            PROMPT=$'\\n''%4F%~%f${_mq_git:+ %8F${_mq_git}${_mq_dirty}%f}${_mq_took:+ %3F${_mq_took}%f}'$'\\n''%(?.%5F.%1F)❯%f '
            RPROMPT=''
            """
        case .lambda:
            return Self.common + """
            PROMPT='%(?.%5F.%1F)λ%f %6F%2~%f${_mq_git:+ %3F${_mq_git}${_mq_dirty}%f} %8F›%f '
            RPROMPT='${_mq_took:+%3F${_mq_took}%f}'
            """
        case .classic:
            return Self.common + """
            PROMPT='%2F%n@%m%f:%4F%~%f${_mq_git:+ %3F(${_mq_git}${_mq_dirty})%f}%(?..%1F [%?]%f)%# '
            RPROMPT=''
            """
        case .blocks:
            return Self.common + """
            PROMPT='%4K%0F %~ %f%k${_mq_git:+%2K%0F ${_mq_git}${_mq_dirty} %f%k}%(?..%1K%15F %? %f%k) '
            RPROMPT='${_mq_took:+%3F${_mq_took}%f}'
            """
        }
    }

    // Colors use zsh's numeric form (%4F, %2K): braces inside ${var:+...} would close it early.

    /// Shared hooks: git branch (+ * when dirty) and the duration of slow commands.
    /// Values are %-escaped and only referenced from the prompt, so a branch name
    /// can't inject prompt escapes or commands.
    private static let common = #"""
    zmodload zsh/datetime 2>/dev/null
    autoload -Uz add-zsh-hook
    setopt prompt_subst
    typeset -g _mq_git='' _mq_dirty='' _mq_took='' _mq_started=''
    # /usr/bin/git without developer tools opens an install dialog: only use a real git.
    typeset -g _mq_git_ok=0
    if [[ -n ${commands[git]} && ${commands[git]} != /usr/bin/git ]] \
       || [[ -x /Library/Developer/CommandLineTools/usr/bin/git ]] \
       || [[ -e /var/db/xcode_select_link ]]; then
      _mq_git_ok=1
    fi

    _mq_preexec() { _mq_started=$EPOCHREALTIME }

    _mq_precmd() {
      _mq_took=''
      if [[ -n $_mq_started ]]; then
        local -i t=$(( EPOCHREALTIME - _mq_started ))
        _mq_started=''
        if (( t >= 3600 )); then _mq_took="$(( t / 3600 ))h$(( t % 3600 / 60 ))m"
        elif (( t >= 60 )); then _mq_took="$(( t / 60 ))m$(( t % 60 ))s"
        elif (( t >= 3 )); then _mq_took="${t}s"
        fi
      fi
      _mq_git='' _mq_dirty=''
      (( _mq_git_ok )) || return 0
      local b
      b=$(GIT_OPTIONAL_LOCKS=0 command git symbolic-ref --short -q HEAD 2>/dev/null) \
        || b=$(GIT_OPTIONAL_LOCKS=0 command git rev-parse --short -q HEAD 2>/dev/null) \
        || return 0
      _mq_git=${b//\%/%%}
      [[ -n $(GIT_OPTIONAL_LOCKS=0 command git status --porcelain --untracked-files=no --ignore-submodules=dirty 2>/dev/null) ]] \
        && _mq_dirty='*'
      return 0
    }

    add-zsh-hook preexec _mq_preexec
    add-zsh-hook precmd _mq_precmd

    """#
}

/// Writes the ZDOTDIR shim and theme files, and builds the environment for new shells.
nonisolated enum PromptThemeInstaller {
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Macuake/prompt/zsh", isDirectory: true)
    }

    /// Startup files: each one runs the user's file of the same name with the user's
    /// ZDOTDIR, then points ZDOTDIR back here so zsh keeps reading our files.
    /// After .zshrc the user's ZDOTDIR is restored (so .zlogin and nested shells are
    /// untouched) and the theme is loaded.
    static let shimFiles: [String: String] = [
        ".zshenv": #"""
        # Macuake prompt themes: runs your own startup files, then the chosen theme.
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
        _mq_load .zshenv
        # Non-interactive shells never read .zshrc: hand ZDOTDIR back right away.
        [[ -o interactive ]] || { _mq_restore; unset MACUAKE_PROMPT_THEME _mq_dir _mq_user_zdotdir; }
        """#,
        ".zprofile": "_mq_load .zprofile\n",
        ".zshrc": #"""
        _mq_load .zshrc
        _mq_restore
        if [[ -n $MACUAKE_PROMPT_THEME && -r $_mq_dir/themes/$MACUAKE_PROMPT_THEME.zsh ]]; then
          source "$_mq_dir/themes/$MACUAKE_PROMPT_THEME.zsh"
        fi
        unset MACUAKE_PROMPT_THEME _mq_dir _mq_user_zdotdir
        """#,
    ]

    /// Writes the files when their contents changed. Returns the directory.
    @discardableResult
    static func install(at dir: URL = defaultDirectory) throws -> URL {
        let fm = FileManager.default
        let themes = dir.appendingPathComponent("themes", isDirectory: true)
        try fm.createDirectory(at: themes, withIntermediateDirectories: true)
        var files = shimFiles.map { (dir.appendingPathComponent($0.key), $0.value) }
        for theme in PromptTheme.allCases {
            if let script = theme.zshScript {
                files.append((themes.appendingPathComponent("\(theme.rawValue).zsh"), script + "\n"))
            }
        }
        for (url, contents) in files where (try? String(contentsOf: url, encoding: .utf8)) != contents {
            try contents.write(to: url, atomically: true, encoding: .utf8)
        }
        return dir
    }

    /// Extra environment for a new shell, or empty when no theme applies (non-zsh
    /// shell, "Shell default", or the files couldn't be written).
    static func environment(
        shell: String,
        theme: PromptTheme,
        processEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        directory: URL = defaultDirectory
    ) -> [String: String] {
        guard theme != .shell, (shell as NSString).lastPathComponent == "zsh",
              let dir = try? install(at: directory) else { return [:] }
        var env = ["ZDOTDIR": dir.path, "MACUAKE_PROMPT_THEME": theme.rawValue]
        if let userZdotdir = processEnvironment["ZDOTDIR"], !userZdotdir.isEmpty {
            env["MACUAKE_USER_ZDOTDIR"] = userZdotdir
        }
        return env
    }
}

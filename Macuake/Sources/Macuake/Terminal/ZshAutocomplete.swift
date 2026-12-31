import Foundation

/// Smart autocomplete for zsh, loaded after the user's ~/.zshrc (see ZshIntegration):
/// - inline suggestions (gray text) ranked by context: same folder and same previous
///   command first, then same folder, then same previous command, then anywhere,
///   then the plain zsh history. Only commands that succeeded are suggested.
///   → or End accepts the whole suggestion, ⌥→ one word.
/// - a Tab menu you can move through with the arrows, case-insensitive, with groups.
/// - ↑/↓ search the history for lines starting with what's already typed.
/// Each part is skipped when the user already set up the same thing.
nonisolated enum ZshAutocomplete {
    static let defaultsKey = "smartAutocomplete"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
    }

    static var defaultHistoryFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Macuake/history/commands.tsv")
    }

    static var defaultCacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Macuake/zsh", isDirectory: true)
    }

    /// Creates the history file readable only by the user (it holds typed commands).
    static func prepareHistoryFile(_ url: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
    }

    static let script = #"""
    # Macuake smart autocomplete. Loaded after ~/.zshrc; parts the user already has are skipped.
    [[ -o zle ]] || return 0
    zmodload zsh/parameter zsh/datetime 2>/dev/null
    zmodload -i zsh/complist 2>/dev/null
    autoload -Uz add-zsh-hook add-zle-hook-widget

    typeset -g _mq_log=${MACUAKE_HISTORY_FILE:-$HOME/Library/Application Support/Macuake/history/commands.tsv}
    typeset -g _mq_cache=${MACUAKE_CACHE_DIR:-$HOME/Library/Caches/Macuake/zsh}
    typeset -g _mq_sep=$'\x1f' _mq_prev='' _mq_cmd='' _mq_cmd_dir='' _mq_buf='' _mq_hl=''
    typeset -ga _mq_k_dirprev _mq_k_dir _mq_k_prev _mq_k_all

    # ---- Context history ------------------------------------------------------------
    # commands.tsv: one line per command with epoch, exit status, folder, previous
    # command and command. Successful ones are indexed in memory as "context␟command".

    _mq_index() {
      _mq_k_dirprev+=("$1$_mq_sep$2$_mq_sep$3")
      _mq_k_dir+=("$1$_mq_sep$3")
      [[ -n $2 ]] && _mq_k_prev+=("$2$_mq_sep$3")
      _mq_k_all+=("$3")
    }

    _mq_load_log() {
      [[ -r $_mq_log ]] || return 0
      setopt localoptions extendedglob
      local t=$'\t' s=$_mq_sep
      local -a lines rows
      lines=("${(@f)$(<$_mq_log)}")
      if (( ${#lines} > 6000 )); then
        lines=("${(@)lines[-5000,-1]}")
        print -rl -- "${(@)lines}" >| "$_mq_log.$$" && mv -f -- "$_mq_log.$$" "$_mq_log"
      fi
      # Whole-array operations (no per-line loop): keep exit status 0 with exactly
      # five fields, then drop epoch and status -> "folder<TAB>previous<TAB>command".
      lines=("${(@M)lines:#[0-9]##${t}0${t}[^$t]#${t}[^$t]#${t}[^$t]##}")
      rows=("${(@)lines#*${t}*${t}}")
      _mq_k_dirprev=("${(@)rows//$t/$s}")
      _mq_k_dir=("${(@)rows/${t}*${t}/$s}")
      _mq_k_prev=("${(@)${(@)rows#*${t}}:#${t}*}")
      _mq_k_prev=("${(@)_mq_k_prev//$t/$s}")
      _mq_k_all=("${(@)rows##*${t}}")
    }
    _mq_load_log
    unfunction _mq_load_log

    _mq_ac_preexec() {
      _mq_cmd=${1:-$3}
      _mq_cmd_dir=$PWD
    }

    _mq_ac_precmd() {
      local -i st=$?
      [[ -n $_mq_cmd ]] || return 0
      local cmd=$_mq_cmd dir=$_mq_cmd_dir
      _mq_cmd=''
      # Not recorded: multi-line commands and commands typed with a leading space.
      [[ $cmd == *[$'\n\t']* || $cmd == ' '* ]] && return 0
      print -r -- "$EPOCHSECONDS"$'\t'"$st"$'\t'"$dir"$'\t'"$_mq_prev"$'\t'"$cmd" >>| "$_mq_log" 2>/dev/null
      (( st == 0 )) && _mq_index "$dir" "$_mq_prev" "$cmd"
      _mq_prev=$cmd
      return 0
    }

    # First in line, so it sees the command's exit status.
    precmd_functions=(_mq_ac_precmd ${precmd_functions:#_mq_ac_precmd})
    add-zsh-hook preexec _mq_ac_preexec

    # ---- Inline suggestions -----------------------------------------------------------

    # REPLY = the best full command line starting with $1 (longer than it), or empty.
    _mq_suggest() {
      REPLY=''
      [[ -n $1 ]] || return 0
      local m s=$_mq_sep bp=${(b)1} bd=${(b)PWD} bv=${(b)_mq_prev}
      if [[ -n $_mq_prev ]]; then
        m=${_mq_k_dirprev[(R)$bd$s$bv$s$bp?*]}
        [[ -n $m ]] && { REPLY=${m:$(( ${#PWD} + ${#_mq_prev} + 2 ))}; return 0 }
      fi
      m=${_mq_k_dir[(R)$bd$s$bp?*]}
      [[ -n $m ]] && { REPLY=${m:$(( ${#PWD} + 1 ))}; return 0 }
      if [[ -n $_mq_prev ]]; then
        m=${_mq_k_prev[(R)$bv$s$bp?*]}
        [[ -n $m ]] && { REPLY=${m:$(( ${#_mq_prev} + 1 ))}; return 0 }
      fi
      m=${_mq_k_all[(R)$bp?*]}
      [[ -n $m ]] && { REPLY=$m; return 0 }
      m=${history[(r)$bp?*]}
      [[ -n $m && $m != *$'\n'* ]] && REPLY=$m
      return 0
    }

    # Shows $1 in gray after the cursor.
    _mq_show() {
      if [[ -n $_mq_hl ]]; then
        region_highlight=("${(@)region_highlight:#$_mq_hl}")
        _mq_hl=''
      fi
      POSTDISPLAY=$1
      if [[ -n $1 ]]; then
        _mq_hl="${#BUFFER} $(( ${#BUFFER} + ${#1} )) fg=8"
        region_highlight+=("$_mq_hl")
      fi
    }

    _mq_redraw() {
      if (( CURSOR != ${#BUFFER} )) || [[ -z $BUFFER || $KEYMAP == vicmd \
          || $LASTWIDGET == (*complete*|menu-*|*-search|*history*) ]]; then
        _mq_buf=''
        [[ -n $_mq_hl ]] && _mq_show ''
        return 0
      fi
      [[ $BUFFER == "$_mq_buf" ]] && return 0
      _mq_buf=$BUFFER
      _mq_suggest "$BUFFER"
      _mq_show "${REPLY:${#BUFFER}}"
    }

    _mq_finish() {
      _mq_buf=''
      _mq_show ''
    }

    _mq_take() {
      BUFFER+=$1
      CURSOR=${#BUFFER}
      _mq_buf=$BUFFER
    }

    _mq_accept() {
      if [[ -n $_mq_hl ]] && (( CURSOR == ${#BUFFER} )); then
        local rest=$POSTDISPLAY
        _mq_show ''
        _mq_take "$rest"
      else
        zle .forward-char
      fi
    }

    _mq_accept_eol() {
      if [[ -n $_mq_hl ]] && (( CURSOR == ${#BUFFER} )); then
        local rest=$POSTDISPLAY
        _mq_show ''
        _mq_take "$rest"
      else
        zle .end-of-line
      fi
    }

    _mq_accept_word() {
      if [[ -n $_mq_hl ]] && (( CURSOR == ${#BUFFER} )); then
        setopt localoptions extendedglob
        local rest=$POSTDISPLAY word
        word=${(M)rest##[[:space:]]#[^[:space:]]#}
        _mq_show ''
        _mq_take "$word"
        _mq_show "${rest:${#word}}"
      else
        zle .forward-word
      fi
    }

    # zsh-autosuggestions already does this: keep the user's.
    if (( ! $+functions[_zsh_autosuggest_start] )); then
      zle -N _mq_accept
      zle -N _mq_accept_eol
      zle -N _mq_accept_word
      add-zle-hook-widget line-pre-redraw _mq_redraw
      add-zle-hook-widget line-finish _mq_finish
      for _mq_km in emacs viins; do
        bindkey -M $_mq_km '^[[C' _mq_accept '^[OC' _mq_accept \
          '^E' _mq_accept_eol '^[[F' _mq_accept_eol '^[OF' _mq_accept_eol \
          '^[[1;3C' _mq_accept_word '^[f' _mq_accept_word
      done
      unset _mq_km
    fi

    # ---- History search on ↑/↓ ------------------------------------------------------

    if [[ $(bindkey '^[[A') == *' up-line-or-history' ]]; then
      autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
      zle -N up-line-or-beginning-search
      zle -N down-line-or-beginning-search
      bindkey '^[[A' up-line-or-beginning-search '^[OA' up-line-or-beginning-search \
              '^[[B' down-line-or-beginning-search '^[OB' down-line-or-beginning-search
    fi

    # ---- Tab menu -----------------------------------------------------------------------

    _mq_completion() {
      if (( ! $+functions[compdef] )); then
        mkdir -p -- "$_mq_cache" 2>/dev/null
        autoload -Uz compinit && compinit -i -d "$_mq_cache/zcompdump-$ZSH_VERSION"
      fi
      bindkey -M menuselect '^[[Z' reverse-menu-complete 2>/dev/null
      # Completion styles from the user win: only fill in when there are none.
      local -a styles
      styles=(${(f)"$(zstyle -L)"})
      [[ -n ${(M)styles:#*:completion:*} ]] && return 0
      zstyle ':completion:*' menu select
      zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
      zstyle ':completion:*' list-colors "${(@s.:.)LS_COLORS}"
      zstyle ':completion:*' group-name ''
      zstyle ':completion:*' verbose yes
      zstyle ':completion:*' squeeze-slashes true
      zstyle ':completion:*' use-cache on
      zstyle ':completion:*' cache-path "$_mq_cache/compcache"
      zstyle ':completion:*:descriptions' format '%F{4}%B%d%b%f'
      zstyle ':completion:*:warnings' format '%F{1}no matches%f'
      return 0
    }
    _mq_completion
    unfunction _mq_completion
    """#
}

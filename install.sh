#!/bin/bash

trap 'exit 130' INT
trap 'exit 143' TERM

# Display name | Homebrew cask | App bundle | Bundle identifier | Minimum macOS | Apple silicon only
catalog=(
    'Homebrew'
    'Vorssaint|vorssaint|Vorssaint.app|com.vorssaint.utils|14|arm64'
    'Tinycast|tinycast|Tinycast.app|com.abueammar.tinycast|26|arm64'
    'LocalSend|localsend|LocalSend.app|org.localsend.localsendApp||'
    'Ghostty|ghostty|Ghostty.app|com.mitchellh.ghostty|13|'
    'OpenCode Desktop|opencode-desktop|OpenCode.app|ai.opencode.desktop|13|'
)

profile_files=([1]=vorssaint/settings.plist [4]=ghostty/config.ghostty)
profile_url=https://icon3333.github.io/mac-setup/configs
ghostty_font=font-jetbrains-mono-nerd-font

find_brew() {
    local path
    path=$(command -v "$brew_default") || path=$(command -v brew) || return 1
    [[ -f $path && -x $path ]] || return 1
    printf '%s\n' "$path"
}

install_brew() {
    local installer
    installer=$(/usr/bin/curl -fsSL --proto '=https' \
        https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh) || return 1
    [[ -n $installer ]] || return 1
    /bin/bash -c "$installer" || return 1
    brew_bin=$(find_brew)
}

read_menu_key() {
    local character escape parameters=''
    menu_key=other
    IFS= read -rsn 1 character || return 1
    case "$character" in
        ''|$'\r') menu_key=enter ;;
        ' ') menu_key=space ;;
        q|Q) menu_key=cancel ;;
        $'\e')
            if ! IFS= read -rsn 1 -t 1 escape || [[ $escape == $'\e' ]]; then
                menu_key=cancel
            elif [[ $escape == '[' || $escape == O ]]; then
                IFS= read -rsn 1 -t 1 escape || return 0
                while [[ $escape == [0-9\;:] ]]; do
                    parameters+=$escape
                    IFS= read -rsn 1 -t 1 escape || return 0
                done
                case "$escape:$parameters" in
                    A:*) menu_key=up ;;
                    B:*) menu_key=down ;;
                    u:13|u:13\;1) menu_key=enter ;;
                    u:32|u:32\;1) menu_key=space ;;
                    u:27|u:27\;1) menu_key=cancel ;;
                    u:99\;5) exit 130 ;;
                esac
            fi
            ;;
    esac
    return 0
}

run_keyboard_ui() {
    local start=${2-} stop=${3-} status=0
    if [[ ${TERM:-} == xterm-ghostty ]]; then
        # Ask Ghostty to distinguish Escape from the start of an arrow sequence.
        start+=$'\e[>1u'
        stop=$'\e[<u'"$stop"
    fi
    trap 'printf "%s" "$stop"' EXIT
    printf '%s' "$start"
    "$1" || status=$?
    printf '%s' "$stop"
    trap - EXIT
    return "$status"
}

show_menu_row() {
    if [[ $1 == "$2" ]]; then
        printf '  \033[7m > %s \033[0m\n' "$3"
    else
        printf '     %s\n' "$3"
    fi
}

select_tools() {
    local menu_key cursor=0 index checkbox message=''
    local count=${#catalog[@]}
    while true; do
        printf '\033[H\033[2J\nMac Setup\n\n'
        show_menu_row "$cursor" 0 'Install all — essentials'
        show_menu_row "$cursor" 1 'Select individual tools'
        printf '\n↑/↓ Move   Enter Continue   Esc Cancel\n'
        read_menu_key || return 1
        case "$menu_key" in
            up|down) cursor=$((1 - cursor)) ;;
            enter)
                if [[ $cursor == 0 ]]; then
                    selected=(1 1 1 1 1 0)
                    return 0
                fi
                break
                ;;
            cancel) return 1 ;;
        esac
    done
    cursor=0
    selected=(0 0 0 0 0 0)
    while true; do
        printf '\033[H\033[2J\nSelect individual tools\n\nEssentials\n'
        for index in "${!catalog[@]}"; do
            if [[ $index == 5 ]]; then printf '\nOptional\n'; fi
            checkbox='[ ]'
            if [[ ${selected[index]} == 1 ]]; then checkbox='[x]'; fi
            show_menu_row "$cursor" "$index" "$checkbox ${catalog[index]%%|*}"
        done
        printf '\n↑/↓ Move   Space toggle   Enter Review   Esc Cancel\n'
        if [[ -n $message ]]; then printf '%s\n' "$message"; fi
        read_menu_key || return 1
        message=''
        case "$menu_key" in
            up) cursor=$(((cursor + count - 1) % count)) ;;
            down) cursor=$(((cursor + 1) % count)) ;;
            space) selected[cursor]=$((1 - selected[cursor])) ;;
            enter)
                [[ ${selected[*]} == *1* ]] && return 0
                message='Select at least one tool.'
                ;;
            cancel) return 1 ;;
        esac
    done
}

confirm_install() {
    local menu_key
    if [[ -n $profile_names ]]; then
        printf '\n[ ] Apply my settings: %s (Space to toggle)\n' "$profile_names"
        if [[ ${profile_ready[4]} == 1 ]]; then
            printf '    Ghostty settings also add JetBrains Mono Nerd Font (and Homebrew if needed).\n'
        fi
    fi
    printf '\nEnter Install   Esc Cancel\n'
    while read_menu_key; do
        case "$menu_key" in
            enter) return 0 ;;
            cancel) return 1 ;;
            space)
                [[ -n $profile_names ]] || continue
                apply_profiles=$((1 - apply_profiles))
                if [[ $apply_profiles == 1 ]]; then
                    printf '[x] Apply my settings: %s\n' "$profile_names"
                else
                    printf '[ ] Apply my settings: %s\n' "$profile_names"
                fi
                ;;
        esac
    done
    return 1
}

profile_conflicts() {
    local relative=$1 candidate
    local -a candidates
    case "$relative" in
        ghostty/*)
            local mac_path="$HOME/Library/Application Support/com.mitchellh.ghostty"
            candidates=("$config_root/ghostty/config.ghostty" "$config_root/ghostty/config"
                "$mac_path/config.ghostty" "$mac_path/config")
            ;;
        vorssaint/*)
            candidates=("$config_root/$relative" "$HOME/Library/Preferences/com.vorssaint.utils.plist")
            ;;
    esac
    for candidate in "${candidates[@]}"; do
        [[ -e $candidate || -L $candidate ]] && return 0
    done
    return 1
}

install_profile_file() (
    local relative=$1 destination="$config_root/$1" temporary
    local directory=${destination%/*}
    umask 077
    /bin/mkdir -p "$directory" || return 1
    temporary=$(/usr/bin/mktemp "$directory/.mac-setup.XXXXXX") || return 1
    trap '/bin/rm -f "$temporary"' EXIT
    /usr/bin/curl -fsSL --proto '=https' -o "$temporary" "$profile_url/$relative" || exit 1
    [[ -s $temporary ]] || exit 1
    if [[ $relative == *.plist ]]; then /usr/bin/plutil -lint "$temporary" >/dev/null || exit 1; fi
    if profile_conflicts "$relative"; then exit 2; fi
    /bin/mv -n "$temporary" "$destination" || exit 1
    if [[ -e $temporary ]]; then exit 2; fi
)

apply_profile_for_app() {
    local index=$1 relative=${profile_files[$1]} profile_result=0
    local name=${catalog[$1]%%|*}
    case "${status[index]}" in
        installed|'already installed') ;;
        *) printf '  %s settings: app unavailable (skipped)\n' "$name"; return 0 ;;
    esac
    if profile_conflicts "$relative"; then
        printf '  %s settings: existing settings kept\n' "$name"
        return 0
    fi
    if [[ $relative == ghostty/* ]]; then
        if [[ -z $brew_bin ]] || {
            ! "$brew_bin" list --cask "$ghostty_font" >/dev/null 2>&1 &&
                ! "$brew_bin" install --cask "$ghostty_font"
        }; then
            printf '  %s settings: failed to install JetBrains Mono Nerd Font\n' "$name"
            return 1
        fi
    fi
    install_profile_file "$relative" || profile_result=$?
    case "$profile_result" in
        0) printf '  %s settings: applied\n' "$name" ;;
        2) printf '  %s settings: existing settings kept\n' "$name" ;;
        *) printf '  %s settings: could not apply the profile\n' "$name"; return 1 ;;
    esac
}

app_is_installed() {
    local cask=$1 app=$2 bundle_id=$3 directory
    if [[ -n $brew_bin ]] && "$brew_bin" list --cask "$cask" >/dev/null 2>&1; then
        return 0
    fi
    for directory in /Applications "$HOME/Applications"; do
        if [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' \
            "$directory/$app/Contents/Info.plist" 2>/dev/null) == "$bundle_id" ]]; then
            return 0
        fi
    done
    return 1
}

print_statuses() {
    local index
    printf '\n%s\n' "$1"
    for index in "${!selected[@]}"; do
        [[ ${selected[index]} == 1 ]] || continue
        printf '  %s: %s\n' "${catalog[index]%%|*}" "${status[index]}"
    done
}

main() {
    local arch macos brew_default brew_bin index _name cask app bundle_id min_macos required_arch _rest
    local actionable=0 result=0 apply_profiles=0 profile_names=''
    local config_root=${XDG_CONFIG_HOME:-$HOME/.config}
    local -a selected status profile_ready
    if [[ $config_root != /* ]]; then config_root=$HOME/.config; fi

    if [[ $(/usr/bin/uname -s) != Darwin ]]; then
        printf 'Mac Setup runs on macOS only.\n' >&2
        return 1
    fi
    if [[ $EUID -eq 0 || ! -t 0 ]]; then
        printf 'Run Mac Setup in Terminal as your regular user, without sudo.\n' >&2
        return 1
    fi
    if [[ $(/usr/sbin/sysctl -n sysctl.proc_translated 2>/dev/null) == 1 ]]; then
        printf 'Open Terminal without Rosetta and run Mac Setup again.\n' >&2
        return 1
    fi
    arch=$(/usr/bin/uname -m)
    macos=$(/usr/bin/sw_vers -productVersion)
    macos=${macos%%.*}
    brew_default=/usr/local/bin/brew
    if [[ $arch == arm64 ]]; then brew_default=/opt/homebrew/bin/brew; fi
    brew_bin=$(find_brew)

    if ! run_keyboard_ui select_tools $'\e[?1049h' $'\e[?1049l'; then
        printf 'No changes made.\n'
        return 0
    fi

    export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
    for index in 1 2 3 4 5; do
        [[ ${selected[index]} == 1 ]] || continue
        IFS='|' read -r _name cask app bundle_id min_macos required_arch <<< "${catalog[index]}"
        if app_is_installed "$cask" "$app" "$bundle_id"; then
            status[index]='already installed'
        elif [[ -n $required_arch && $arch != "$required_arch" ]]; then
            status[index]='requires Apple silicon (skipped)'
            result=1
        elif [[ -n $min_macos && $macos -lt $min_macos ]]; then
            status[index]="requires macOS $min_macos+ (skipped)"
            result=1
        else
            status[index]='will install'
            actionable=1
            if [[ -z $brew_bin ]]; then selected[0]=1; fi
        fi
    done
    if [[ ${selected[0]} == 1 ]]; then
        if [[ -n $brew_bin ]]; then
            status[0]='already installed'
        else
            status[0]='will install'
            actionable=1
        fi
    fi
    for index in "${!profile_files[@]}"; do
        case "${status[index]}" in
            'already installed'|'will install')
                if ! profile_conflicts "${profile_files[index]}"; then
                    profile_ready[index]=1
                    profile_names+="${profile_names:+, }${catalog[index]%%|*}"
                fi
                ;;
        esac
    done
    if [[ $actionable == 0 && -z $profile_names ]]; then
        print_statuses 'Result'
        return "$result"
    fi
    print_statuses 'Install plan'
    if ! run_keyboard_ui confirm_install; then
        printf 'No changes made.\n'
        return 0
    fi

    if [[ $apply_profiles == 1 && ${profile_ready[4]} == 1 && -z $brew_bin ]]; then
        selected[0]=1
        status[0]='will install'
    fi
    if [[ ${status[0]} == 'will install' ]]; then
        if install_brew; then
            status[0]='installed'
        else
            status[0]='installation failed'
            result=1
        fi
    fi
    for index in 1 2 3 4 5; do
        [[ ${status[index]} == 'will install' ]] || continue
        IFS='|' read -r _name cask _rest <<< "${catalog[index]}"
        if [[ -z $brew_bin ]]; then
            status[index]='Homebrew unavailable (skipped)'
            result=1
        elif "$brew_bin" install --cask "$cask"; then
            status[index]='installed'
        else
            status[index]='installation failed'
            result=1
        fi
    done
    if [[ $apply_profiles == 1 ]]; then
        printf '\nApp settings\n'
        for index in "${!profile_ready[@]}"; do
            apply_profile_for_app "$index" || result=1
        done
    fi
    print_statuses 'Result'
    return "$result"
}

# When Bash receives this script through a pipe, read menu input from Terminal.
if [[ -t 0 ]]; then
    main
elif { : </dev/tty; } 2>/dev/null; then
    main </dev/tty
else
    printf 'Open Terminal to run Mac Setup.\n' >&2
    exit 1
fi

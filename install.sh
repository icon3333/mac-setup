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
    printf '\nEnter Install   Esc Cancel\n'
    while read_menu_key; do
        case "$menu_key" in
            enter) return 0 ;;
            cancel) return 1 ;;
        esac
    done
    return 1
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
    local actionable=0 result=0
    local -a selected status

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
    if [[ $actionable == 0 ]]; then
        print_statuses 'Result'
        return "$result"
    fi
    print_statuses 'Install plan'
    if ! run_keyboard_ui confirm_install; then
        printf 'No changes made.\n'
        return 0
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

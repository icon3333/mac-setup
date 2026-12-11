#!/bin/bash

trap 'exit 130' INT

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

select_tools() {
    local choice number index valid
    local -a numbers
    printf '\nMac Setup\n\n  1) Install all — essentials\n  2) Select individual tools\n\n'
    while true; do
        read -r -p 'Choose 1 or 2 (Enter to quit): ' choice || return 1
        case "$choice" in
            1) selected=(1 1 1 1 1 0); return 0 ;;
            2) break ;;
            '') return 1 ;;
        esac
    done
    printf '\nEssentials:\n'
    for index in 0 1 2 3 4 5; do
        if [[ $index == 5 ]]; then printf '\nOptional:\n'; fi
        printf '  %s) %s\n' "$((index + 1))" "${catalog[index]%%|*}"
    done
    while true; do
        printf '\n'
        read -r -p 'Choose numbers (e.g. 3 4 6; Enter to quit): ' choice || return 1
        IFS=' ' read -r -a numbers <<< "${choice//,/ }"
        [[ ${#numbers[@]} -gt 0 ]] || return 1
        selected=(0 0 0 0 0 0)
        valid=1
        for number in "${numbers[@]}"; do
            case "$number" in
                [1-6]) selected[number-1]=1 ;;
                *) valid=0; break ;;
            esac
        done
        [[ $valid == 1 ]] && return 0
        printf 'Use only the numbers 1 to 6.\n'
    done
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
    local answer actionable=0 result=0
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

    if ! select_tools; then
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
    printf '\n'
    if ! read -r -p 'Proceed? [y/N] ' answer || [[ $answer != [yY] ]]; then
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

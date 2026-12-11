import os
from pathlib import Path
import pty
import subprocess
from tempfile import TemporaryDirectory
import tty

SCRIPT = Path(__file__).resolve().parents[1] / "install.sh"
INSTALLER = "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"
FIXTURE = r"""
function /usr/bin/uname {
    if [[ $1 == -s ]]; then printf 'Darwin\n'; else printf '%s\n' "${TEST_ARCH:-arm64}"; fi
}
function /usr/bin/sw_vers { printf '%s\n' "${TEST_MACOS:-27.2.1}"; }
function /usr/sbin/sysctl { return 1; }
function /usr/libexec/PlistBuddy {
    if [[ ${TEST_MANUAL_APP:-} && $3 == */LocalSend.app/Contents/Info.plist ]]; then
        printf '%s\n' org.localsend.localsendApp
    else
        return 1
    fi
}
command() {
    case "$*" in
        '-v brew') [[ -f "$TEST_BREW" ]] && printf '%s\n' "$TEST_BREW" ;;
        '-v /opt/homebrew/bin/brew'|'-v /usr/local/bin/brew') return 1 ;;
        *) builtin command "$@" ;;
    esac
}
function /usr/bin/curl {
    local url="${@: -1}"
    printf 'download %s\n' "$url" >> "$TEST_LOG"
    if [[ ${TEST_DOWNLOAD_FAIL:-} ]]; then return 22; fi
    if [[ $url == */configs/* ]]; then
        /bin/cp "$TEST_REPO/configs/${url##*/configs/}" "${@: -2:1}"
        return
    fi
    /bin/cat <<'INSTALL'
printf 'bootstrap\n' >> "$TEST_LOG"
/bin/cp "$TEST_BREW_FIXTURE" "$TEST_BREW"
INSTALL
}
"""
BREW = r"""#!/bin/bash
case "$1" in
    list) /usr/bin/grep -Fxq "$3" "$TEST_STATE" ;;
    install)
        printf 'install %s\n' "$3" >> "$TEST_LOG"
        if [[ "$3" == "${TEST_FAIL_CASK:-}" ]]; then exit 1; fi
        printf '%s\n' "$3" >> "$TEST_STATE"
        ;;
    *) exit 99 ;;
esac
"""


def run(scenario, keys, expected_status=0, expected_calls=(), existing_brew=True,
        installed=(), repeats=(), markers=(), existing_files=None, written_profiles=(),
        **overrides):
    with TemporaryDirectory() as directory:
        root = Path(directory)
        shell_fixture, brew_fixture, brew, state, log = (
            root / name for name in ("env", "brew-fixture", "brew", "state", "log")
        )
        shell_fixture.write_text(FIXTURE)
        brew_fixture.write_text(BREW)
        brew_fixture.chmod(0o700)
        if existing_brew:
            brew.write_text(BREW)
            brew.chmod(0o700)
        state.write_text("".join(f"{cask}\n" for cask in installed))
        log.touch()
        home = root / "home"
        home.mkdir()
        for relative, content in (existing_files or {}).items():
            path = home / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
        env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"),
                   TEST_REPO=str(SCRIPT.parent), BASH_ENV=str(shell_fixture), TEST_BREW=str(brew),
                   TEST_BREW_FIXTURE=str(brew_fixture), TEST_STATE=str(state),
                   TEST_LOG=str(log), **overrides)
        for keys in (keys, *repeats):
            master, slave = pty.openpty()
            try:
                # Queue individual keystrokes, not canonical input lines.
                tty.setcbreak(slave)
                os.write(master, keys.encode())
                result = subprocess.run(
                    ["/bin/bash", str(SCRIPT)], stdin=slave, capture_output=True,
                    env=env, text=True, timeout=5,
                )
            finally:
                os.close(master)
                os.close(slave)
            output = result.stdout + result.stderr
            assert result.returncode == expected_status, (scenario, result.returncode, output)
            for marker in markers:
                assert marker in output, (scenario, marker, output)
        assert log.read_text().splitlines() == list(expected_calls), (scenario, output, log.read_text())
        for profile in written_profiles:
            path = home / ".config" / profile
            assert path.read_bytes() == (SCRIPT.parent / "configs" / profile).read_bytes(), (
                scenario, profile
            )
            assert path.stat().st_mode & 0o777 == 0o600, (scenario, profile)
        for relative, content in (existing_files or {}).items():
            assert (home / relative).read_text() == content, (scenario, relative)
        for profile in ("ghostty/config.ghostty", "vorssaint/settings.plist"):
            relative = ".config/" + profile
            if profile not in written_profiles and relative not in (existing_files or {}):
                assert not (home / relative).exists(), (scenario, relative)
        assert not list(home.rglob(".mac-setup.*")), (scenario, "staged profile left behind")
        print(f"PASS {scenario}")


basis = ("install vorssaint", "install tinycast", "install localsend", "install ghostty")
DOWN = "\x1b[B"
UP = "\x1b[A"
ALL = "\n"
SELECT = DOWN + "\n"
CONFIRM = "\n"

profiles_url = "https://icon3333.github.io/mac-setup/configs"
ghostty_profile = "ghostty/config.ghostty"
vorssaint_profile = "vorssaint/settings.plist"
run("opt in to apply both profiles and the font after installing apps",
    ALL + " " + CONFIRM, expected_calls=(
        *basis, f"download {profiles_url}/{vorssaint_profile}", "install font-jetbrains-mono-nerd-font",
        f"download {profiles_url}/{ghostty_profile}",
    ), written_profiles=(ghostty_profile, vorssaint_profile),
    markers=("[x] Apply my settings", "Ghostty settings: applied", "Vorssaint settings: applied"))

run("fresh full setup, then rerun", ALL + CONFIRM, existing_brew=False,
    repeats=(ALL + CONFIRM,), expected_calls=(f"download {INSTALLER}", "bootstrap", *basis),
    markers=("Result",))
run("navigate both directions, toggle, then confirm",
    SELECT + "\x1b[167;5u" + UP + " " + DOWN * 4 + "\x1b[32u" + UP + "  " + "\n" + CONFIRM,
    expected_calls=("install localsend", "install opencode-desktop"),
    markers=("Space toggle", "Install plan"))
run("Homebrew only", SELECT + " " + "\n" + CONFIRM, existing_brew=False,
    expected_calls=(f"download {INSTALLER}", "bootstrap"))
run("app-only selection adds Homebrew", SELECT + UP + " " + "\n" + CONFIRM, existing_brew=False,
    expected_calls=(f"download {INSTALLER}", "bootstrap", "install opencode-desktop"))
run("decline before bootstrap", ALL + "q", existing_brew=False, markers=("No changes made",))
run("empty selection, then cancel", SELECT + "\nq",
    markers=("Select at least one tool", "No changes made"))
run("two rapid Esc presses cancel", SELECT + "\x1b\x1b",
    markers=("No changes made",))
run("Ghostty uses unambiguous Esc and restores the keyboard mode", SELECT + "\x1b[27u",
    TERM="xterm-ghostty", markers=("\x1b[>1u", "\x1b[<u", "No changes made"))
run("Ghostty Ctrl+C still interrupts and restores the terminal", "\x1b[99;5u",
    expected_status=130, TERM="xterm-ghostty", markers=("\x1b[<u", "\x1b[?1049l"))
run("skip an existing manual app and a Brew install", ALL + CONFIRM,
    installed=("ghostty",), TEST_MANUAL_APP="1", expected_calls=basis[:2],
    markers=("already installed",))
run("older Apple Silicon still installs compatible apps", ALL + CONFIRM, expected_status=1,
    TEST_MACOS="15.7", expected_calls=(basis[0], basis[2], basis[3]),
    markers=("Tinycast: requires macOS 26+",))
run("Intel skips ARM-only apps", ALL + CONFIRM, expected_status=1, TEST_ARCH="x86_64",
    expected_calls=basis[2:], markers=("requires Apple silicon",))
run("continue after a failed package", ALL + CONFIRM, expected_status=1, TEST_FAIL_CASK="tinycast",
    expected_calls=basis, markers=("Tinycast: installation failed", "Ghostty: installed"))
run("failed bootstrap blocks dependent apps", ALL + CONFIRM, expected_status=1,
    existing_brew=False, TEST_DOWNLOAD_FAIL="1", expected_calls=(f"download {INSTALLER}",),
    markers=("Homebrew: installation failed", "Homebrew unavailable"))
run("keep existing legacy Ghostty config and Vorssaint preferences", ALL + CONFIRM,
    installed=("vorssaint", "tinycast", "localsend", "ghostty"),
    existing_files={
        ".config/ghostty/config": "local ghostty config\n",
        "Library/Preferences/com.vorssaint.utils.plist": "local vorssaint preferences\n",
    }, markers=("Result",))
run("apply only the selected app's profile when it is already installed",
    SELECT + UP * 2 + " \n " + CONFIRM,
    installed=("ghostty", "font-jetbrains-mono-nerd-font"),
    expected_calls=(f"download {profiles_url}/{ghostty_profile}",),
    written_profiles=(ghostty_profile,))
run("a failed profile download leaves the existing app unconfigured",
    SELECT + UP * 2 + " \n " + CONFIRM, expected_status=1,
    installed=("ghostty", "font-jetbrains-mono-nerd-font"),
    TEST_DOWNLOAD_FAIL="1", expected_calls=(f"download {profiles_url}/{ghostty_profile}",),
    markers=("Ghostty settings: could not apply the profile",))

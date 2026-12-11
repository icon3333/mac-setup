# Mac Setup

Set up the essentials on a new Mac from Terminal. The menu runs from one script and needs no separate installer or Git clone.

## Run

Paste this into macOS Terminal, as your normal user:

```sh
curl -fsSL https://icon3333.github.io/mac-setup/install.sh | /bin/bash
```

The command runs the script from the public GitHub repository and opens the menu. You can [read the source on GitHub](install.sh) first. Use a native Terminal session on Apple silicon (without Rosetta).

- Use **↑ / ↓** to move and **Enter** to open an option.
- **Install all** selects Homebrew, Vorssaint, Tinycast, LocalSend, and Ghostty.
- In **Select individual tools**, press **Space** to check or uncheck any app and **Enter** to review. OpenCode Desktop is available here as an extra.

The script shows the plan before installing anything. Press **Enter** to install, or **Esc** (or `q`) to cancel. If you select an app and Homebrew is missing, the script adds it to the plan. Homebrew's official installer may ask for your Mac administrator password or install Apple's Command Line Tools. Follow Homebrew's “Next steps” if you want `brew` available in new Terminal windows.

## Compatibility and repeat runs

The full essentials set is intended for Apple silicon with macOS 26 or newer. [Tinycast](https://tinycast.dev/docs/install/) needs macOS 26 and Apple silicon; [Vorssaint](https://formulae.brew.sh/cask/vorssaint) needs macOS 14 and Apple silicon. The menu reports incompatible selections and continues with compatible ones. Homebrew also enforces its [own requirements](https://docs.brew.sh/Installation#macos-requirements).

You can run the menu again: it skips Homebrew-managed apps and matching apps already in `/Applications` or `~/Applications`. It does not upgrade apps, sign into accounts, or import settings. Open the installed apps to finish any first-run setup or macOS permissions.

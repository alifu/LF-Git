#!/bin/bash
# Checks why LF-Git will not open or run on this Mac. Read-only: changes nothing.
# Usage: bash Scripts/diagnose.sh        (prints a report; send it to the maintainer)

APP_NAME="LF-Git.app"
BUNDLE_ID="com.alifu.LF-Git"
MIN_MACOS_MAJOR=14
CRASH_LOOKBACK_DAYS=14

FAILS=0
WARNS=0
ok()   { printf '  [ OK ]  %s\n' "$1"; }
warn() { printf '  [WARN]  %s\n' "$1"; WARNS=$((WARNS + 1)); }
fail() { printf '  [FAIL]  %s\n' "$1"; FAILS=$((FAILS + 1)); }
info() { printf '          %s\n' "$1"; }
section() { printf '\n== %s ==\n' "$1"; }

echo "LF-Git diagnosis, $(date '+%Y-%m-%d %H:%M')"

# --- 1. Mac ---------------------------------------------------------------
section "Your Mac"
os_version="$(sw_vers -productVersion 2>/dev/null)"
os_major="${os_version%%.*}"
arch="$(uname -m)"
info "macOS $os_version, $arch"
if [ -z "$os_major" ] || ! [ "$os_major" -eq "$os_major" ] 2>/dev/null; then
  warn "Could not read the macOS version."
elif [ "$os_major" -lt "$MIN_MACOS_MAJOR" ]; then
  fail "LF-Git needs macOS $MIN_MACOS_MAJOR or newer; this Mac has $os_version. Update macOS, or the app cannot open."
else
  ok "macOS is new enough (needs $MIN_MACOS_MAJOR+)."
fi

free_kb="$(df -k "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')"
if [ -n "$free_kb" ] && [ "$free_kb" -lt 1048576 ] 2>/dev/null; then
  warn "Less than 1 GB of free disk space; the app and git may fail to write files."
fi

# --- 2. Find the app --------------------------------------------------------
section "The app"
app=""
for candidate in "/Applications/$APP_NAME" "$HOME/Applications/$APP_NAME"; do
  if [ -d "$candidate" ]; then app="$candidate"; break; fi
done
if [ -z "$app" ] && command -v brew >/dev/null 2>&1; then
  cask_dir="$(brew --caskroom 2>/dev/null)/lf-git"
  found="$(find "$cask_dir" -maxdepth 3 -name "$APP_NAME" -print -quit 2>/dev/null)"
  [ -n "$found" ] && app="$found"
fi

if [ -z "$app" ]; then
  fail "$APP_NAME not found in /Applications or ~/Applications."
  info "Install it:  brew install --cask alifu/tap/lf-git"
  info "Or unzip LF-Git.zip and drag $APP_NAME into /Applications."
else
  ok "Found $app"
  version="$(defaults read "$app/Contents/Info" CFBundleShortVersionString 2>/dev/null)"
  min_sys="$(defaults read "$app/Contents/Info" LSMinimumSystemVersion 2>/dev/null)"
  info "Version: ${version:-unknown}; app requires macOS ${min_sys:-unknown}"

  # Mounted from a disk image or zip folder instead of installed?
  case "$app" in
    /Volumes/*|*/Downloads/*) warn "The app is running from a disk image or Downloads. Drag it into /Applications first." ;;
  esac

  # Architecture of the app binary vs this Mac.
  exe_name="$(defaults read "$app/Contents/Info" CFBundleExecutable 2>/dev/null)"
  exe="$app/Contents/MacOS/${exe_name:-LF-Git}"
  if [ -f "$exe" ]; then
    archs="$(lipo -archs "$exe" 2>/dev/null)"
    info "App binary architectures: ${archs:-unknown}"
    case " $archs " in
      *" $arch "*) ok "The app has a build for this Mac ($arch)." ;;
      *)
        if [ "$arch" = "arm64" ] && [ -n "$archs" ]; then
          if /usr/bin/pgrep -q oahd 2>/dev/null; then
            warn "App is Intel-only; it will run under Rosetta."
          else
            fail "App is Intel-only and Rosetta is not installed. Run: softwareupdate --install-rosetta --agree-to-license"
          fi
        elif [ -n "$archs" ]; then
          fail "The app has no build for this Mac ($arch). Download the matching release."
        fi
        ;;
    esac
  else
    fail "The app is damaged: executable not found. Delete it and install again."
  fi

  # Gatekeeper: the app is not notarized, so a downloaded copy is blocked once.
  quarantine="$(xattr -p com.apple.quarantine "$app" 2>/dev/null)"
  if [ -n "$quarantine" ]; then
    warn "The app still has the download quarantine flag. macOS may say it cannot be opened."
    info "Fix:  xattr -dr com.apple.quarantine \"$app\""
    info "Or: System Settings > Privacy & Security > Open Anyway (see README)."
  else
    ok "No quarantine flag."
  fi

  if codesign --verify --deep --strict "$app" >/dev/null 2>&1; then
    ok "Code signature is intact."
  else
    fail "Code signature is broken (app was modified or the download is incomplete). Delete and install again."
  fi

  assess="$(spctl --assess --type execute "$app" 2>&1)"
  if [ $? -ne 0 ]; then
    warn "Gatekeeper rejects the app: ${assess##*: }"
    info "This is expected for LF-Git (not notarized) until you click Open Anyway or remove the quarantine flag."
  else
    ok "Gatekeeper accepts the app."
  fi

  if pgrep -x "${exe_name:-LF-Git}" >/dev/null 2>&1; then
    ok "The app is running right now."
  fi
fi

# --- 3. Git -----------------------------------------------------------------
section "Git"
if ! xcode-select -p >/dev/null 2>&1; then
  fail "Xcode Command Line Tools are not installed, so git does not work. Run: xcode-select --install"
else
  ok "Command Line Tools at $(xcode-select -p)"
fi

git_path="$(command -v git 2>/dev/null)"
if [ -z "$git_path" ]; then
  fail "git not found in PATH."
elif xcode-select -p >/dev/null 2>&1; then
  git_version="$(git --version 2>&1)"
  ok "$git_version ($git_path)"
  major_minor="$(echo "$git_version" | sed -E 's/[^0-9]*([0-9]+)\.([0-9]+).*/\1 \2/')"
  gm="${major_minor%% *}"; gn="${major_minor##* }"
  if [ "$gm" -lt 2 ] 2>/dev/null || { [ "$gm" -eq 2 ] && [ "$gn" -lt 38 ]; } 2>/dev/null; then
    warn "git is older than 2.38. Merge preview (planned) needs 2.38+; update with: brew install git"
  fi
fi

if [ -n "$(git config --global user.name 2>/dev/null)" ] && [ -n "$(git config --global user.email 2>/dev/null)" ]; then
  ok "git user.name and user.email are set."
else
  warn "git user.name / user.email not set; commits will fail. Set them in LF-Git settings or with git config --global."
fi
helper="$(git config --global credential.helper 2>/dev/null)"
info "credential.helper: ${helper:-(none)}"

# --- 4. Command line tool ---------------------------------------------------
section "lfgit command line tool"
if command -v lfgit >/dev/null 2>&1; then
  ok "lfgit $(lfgit --version 2>&1 | head -1) at $(command -v lfgit)"
  if [ -n "$(xattr -p com.apple.quarantine "$(command -v lfgit)" 2>/dev/null)" ]; then
    warn "lfgit has the quarantine flag. Fix: xattr -dr com.apple.quarantine \"$(command -v lfgit)\""
  fi
else
  warn "lfgit not in PATH (only needed for the terminal and git mergetool)."
fi

# --- 5. Crashes and settings ------------------------------------------------
section "Crashes and settings"
crash_dir="$HOME/Library/Logs/DiagnosticReports"
crashes="$(find "$crash_dir" -maxdepth 1 \( -name 'LF-Git*.ips' -o -name 'LF-Git*.crash' \) -mtime -"$CRASH_LOOKBACK_DAYS" 2>/dev/null | sort | tail -3)"
if [ -n "$crashes" ]; then
  warn "Recent crash reports (last $CRASH_LOOKBACK_DAYS days). Send the newest file to the maintainer:"
  echo "$crashes" | while read -r f; do info "$f"; done
else
  ok "No recent LF-Git crash reports."
fi

if defaults read "$BUNDLE_ID" >/dev/null 2>&1; then
  ok "App settings exist ($BUNDLE_ID); the app has been opened before."
  info "If it opens then quits at once, try resetting: defaults delete $BUNDLE_ID  (this clears app settings only)"
else
  info "No saved settings: the app has not completed a launch on this Mac."
fi

log_out="$(log show --last 10m --style compact --predicate 'process == "LF-Git" OR process == "syspolicyd" OR process == "amfid"' 2>/dev/null | grep -i 'LF-Git' | tail -5)"
if [ -n "$log_out" ]; then
  info "Recent system log lines mentioning LF-Git:"
  echo "$log_out" | cut -c1-200 | while read -r l; do info "$l"; done
fi

# --- Summary ----------------------------------------------------------------
section "Summary"
if [ "$FAILS" -gt 0 ]; then
  echo "  $FAILS problem(s) found. Fix the [FAIL] lines first, then open the app again."
elif [ "$WARNS" -gt 0 ]; then
  echo "  No blocking problem, $WARNS warning(s). Check the [WARN] lines."
else
  echo "  Everything looks fine. If the app still does not work, send this report and a description of what you see."
fi
echo "  This report has your username and folder paths; look it over before sharing."
exit 0

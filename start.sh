#!/usr/bin/env sh
# Playing Human: the first step on macOS (Apple Silicon or Intel) and Linux (x64 or arm64).
# Finds or fetches the team's repository where the person wants it, then starts Luden's own setup
# (which only looks until the person says go). Nothing on this machine is updated, switched, or set
# globally. Run it again whenever it stopped.
set -eu

SELF="$0"
AT=""
GO=0

while [ $# -gt 0 ]; do
  case "$1" in
    --at)
      shift
      [ $# -gt 0 ] || { echo "STOPPED: --at needs a folder path."; exit 3; }
      AT="$1"
      ;;
    --at=*)
      AT="${1#--at=}"
      ;;
    --go)
      GO=1
      ;;
    -h|--help)
      echo "Usage: sh start.sh [--at <folder>] [--go]"
      exit 0
      ;;
    *)
      echo "STOPPED: unknown argument '$1'."
      echo "NEXT: Run: sh \"$SELF\" [--at <folder>] [--go]"
      exit 3
      ;;
  esac
  shift
done

# Ensure standard user-local and Homebrew directories are visible.
for extra in "$HOME/.local/bin" "$HOME/.t3/bin" "/opt/homebrew/bin" "/usr/local/bin"; do
  if [ -d "$extra" ]; then
    case ":$PATH:" in
      *":$extra:"*) ;;
      *) PATH="$extra:$PATH" ;;
    esac
  fi
done
export PATH

stop_here() {
  echo ""
  echo "STOPPED: $1"
  if [ -n "${2:-}" ]; then
    echo "NEXT: $2"
  fi
  exit 3
}

again() {
  cmd="sh \"$SELF\""
  if [ -n "${1:-}" ]; then
    cmd="$cmd --at \"$1\""
  fi
  if [ -n "${2:-}" ]; then
    cmd="$cmd $2"
  fi
  printf '%s' "$cmd"
}

OS_RAW=$(uname -s)
ARCH_RAW=$(uname -m)
case "$OS_RAW" in
  Darwin) OS_KEY="macos"; GH_OS="macOS"; GH_EXT="zip" ;;
  Linux)  OS_KEY="linux"; GH_OS="linux"; GH_EXT="tar.gz" ;;
  *) stop_here "unsupported OS '$OS_RAW'." "Use start.ps1 on Windows." ;;
esac

case "$ARCH_RAW" in
  arm64|aarch64) ARCH_KEY="arm64"; GH_ARCH="arm64" ;;
  x86_64|amd64)  ARCH_KEY="x64";   GH_ARCH="amd64" ;;
  *) stop_here "unsupported CPU architecture '$ARCH_RAW'. Luden requires 64-bit (x64 or arm64)." "" ;;
esac

if ! command -v curl >/dev/null 2>&1; then
  stop_here "curl is not installed on this machine." "Install curl (e.g. sudo apt install curl), then run $(again "$AT") again."
fi

if ! curl -fsSLI --connect-timeout 15 https://github.com >/dev/null 2>&1; then
  stop_here "github.com cannot be reached from this machine." "Look at the internet, then run $(again "$AT") again."
fi

# 1. macOS Command Line Tools (gives real git + python3 for gcloud on a fresh Mac) and Git / GitHub CLI.
if [ "$OS_KEY" = "macos" ] && ! xcode-select -p >/dev/null 2>&1; then
  if [ "$GO" -ne 1 ]; then
    stop_here "macOS Command Line Tools (needed for Git and Python) are not installed yet." \
      "Ask the person for go, then run: $(again "$AT" "--go")"
  fi
  xcode-select --install >/dev/null 2>&1 || true
  stop_here "macOS Command Line Tools installer opened." \
    "Ask the person to click Install on the Apple Developer Tools popup, wait for it to finish, then run: $(again "$AT" "--go")"
fi

MISSING=""
command -v git >/dev/null 2>&1 || MISSING="Git"
command -v gh  >/dev/null 2>&1 || MISSING="${MISSING:+$MISSING and }the GitHub CLI (gh)"

install_gh_user() {
  mkdir -p "$HOME/.local/bin"
  TAG=$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  VER="${TAG#v}"
  [ -n "$VER" ] || return 1
  TMP=$(mktemp -d)
  URL="https://github.com/cli/cli/releases/download/v${VER}/gh_${VER}_${GH_OS}_${GH_ARCH}.${GH_EXT}"
  echo "Fetching GitHub CLI v${VER} (${OS_KEY}-${ARCH_KEY}) into ~/.local/bin/gh (no sudo needed)..."
  if ! curl -fsSL -o "$TMP/gh.${GH_EXT}" "$URL"; then
    rm -rf "$TMP"
    return 1
  fi
  if [ "$GH_EXT" = "zip" ]; then
    if command -v unzip >/dev/null 2>&1; then
      unzip -oq "$TMP/gh.zip" -d "$TMP"
    else
      tar -xf "$TMP/gh.zip" -C "$TMP"
    fi
  else
    tar -xzf "$TMP/gh.tar.gz" -C "$TMP"
  fi
  BIN=$(find "$TMP" -type f -name gh -path "*/bin/gh" | head -n 1)
  if [ -z "$BIN" ]; then
    rm -rf "$TMP"
    return 1
  fi
  cp "$BIN" "$HOME/.local/bin/gh"
  chmod 755 "$HOME/.local/bin/gh"
  rm -rf "$TMP"
  return 0
}

if [ -n "$MISSING" ]; then
  if [ "$GO" -ne 1 ]; then
    stop_here "this needs $MISSING, which is not installed yet. Nothing was changed." \
      "Tell the person: missing CLIs will be installed beside their programs without modifying existing settings. Only when they say yes, run: $(again "$AT" "--go")"
  fi
  if ! command -v git >/dev/null 2>&1; then
    if [ "$OS_KEY" = "macos" ]; then
      if command -v brew >/dev/null 2>&1; then
        brew install git || stop_here "git could not be installed via Homebrew." "Run: xcode-select --install  (then run $(again "$AT" "--go") again)."
      else
        stop_here "Git is not installed on this Mac yet." "Run: xcode-select --install  (click Install in the macOS popup, wait for it to finish, then run $(again "$AT" "--go") again)."
      fi
    else
      if [ "$(id -u)" -eq 0 ] || sudo -n true 2>/dev/null; then
        if command -v apt-get >/dev/null 2>&1; then sudo -n apt-get update && sudo -n apt-get install -y git
        elif command -v dnf >/dev/null 2>&1; then sudo -n dnf install -y git
        elif command -v pacman >/dev/null 2>&1; then sudo -n pacman -Sy --noconfirm git
        elif command -v zypper >/dev/null 2>&1; then sudo -n zypper -n install git
        else stop_here "could not detect a supported package manager for git." "Install git manually, then run $(again "$AT" "--go") again."
        fi
      else
        stop_here "Git is not installed on this Linux machine (sudo needs your password)." "Run: sudo apt install -y git  (or dnf/pacman equivalent), then run $(again "$AT" "--go") again."
      fi
    fi
  fi
  if ! command -v gh >/dev/null 2>&1; then
    if [ "$OS_KEY" = "macos" ] && command -v brew >/dev/null 2>&1; then
      brew install gh || install_gh_user || stop_here "GitHub CLI (gh) could not be installed." "Install gh (https://cli.github.com), then run $(again "$AT" "--go") again."
    else
      install_gh_user || stop_here "GitHub CLI (gh) could not be installed." "Install gh (https://cli.github.com), then run $(again "$AT" "--go") again."
    fi
  fi
  command -v git >/dev/null 2>&1 || stop_here "Git is still not on PATH." "Open a new terminal and run: $(again "$AT" "--go")"
  command -v gh  >/dev/null 2>&1 || stop_here "GitHub CLI (gh) is still not on PATH." "Open a new terminal and run: $(again "$AT" "--go")"
fi

export GIT_TERMINAL_PROMPT=0
export GH_NO_UPDATE_NOTIFIER=1

# 2. Where Luden is, or where it should go. Asked of the person, never guessed.
is_luden() {
  d="$1"
  ([ -f "$d/control-plane/tools/setup.sh" ] || [ -f "$d/harness/tools/setup.sh" ]) && [ -d "$d/.git" ] &&
    git -C "$d" remote get-url origin 2>/dev/null | grep -Eqi 'github\.com[:/]playinghuman/luden(\.git)?$' &&
    git -C "$d" rev-parse --verify -q HEAD >/dev/null 2>&1
}

has_look() {
  [ -f "$1/control-plane/tools/ops/setup-look.ts" ] || [ -f "$1/harness/tools/ops/setup-look.ts" ] || [ -f "$1/harness/tools/setup-look.mjs" ]
}

local_dir() {
  if [ -d "$1/control-plane" ]; then printf '%s/local' "$1"; else printf '%s/harness/local' "$1"; fi
}

setup_script() {
  if [ -f "$1/control-plane/tools/setup.sh" ]; then printf '%s/control-plane/tools/setup.sh' "$1"; else printf '%s/harness/tools/setup.sh' "$1"; fi
}

bad_place() {
  d="$1"
  case "$d" in
    *" "*|*"'"*)
      echo "has a space or quote in the path, which breaks Android builds"
      return 0
      ;;
  esac
  if printf '%s' "$d" | grep -Eqi '/(Dropbox|Google Drive|My Drive|iCloudDrive|Mobile Documents|OneDrive)(/|$)'; then
    echo "is inside a cloud-synced folder, which breaks builds and git"
    return 0
  fi
  return 1
}

if [ -z "$AT" ]; then
  FOUND=""
  for cand in "$HOME/luden" "$HOME/code/luden" "$HOME/Documents/luden" "$HOME/Desktop/luden"; do
    if is_luden "$cand"; then
      FOUND="$cand"
      break
    fi
  done
  if [ -n "$FOUND" ]; then
    echo "Found here: $FOUND"
    stop_here "the person says where." "Ask them: use the one found ($FOUND), or another folder? Then run: $(again "$FOUND")"
  fi
  stop_here "the person says where." "Ask them: is the team's repository on this machine already (where), or where should it go? $HOME/luden is best. Then run: $(again "$HOME/luden")"
fi

# Expand leading ~ and normalize trailing slash.
case "$AT" in
  "~") AT="$HOME" ;;
  "~/"*) AT="$HOME/${AT#~/}" ;;
esac
case "$AT" in
  /*) ;;
  *) stop_here "$AT is not an absolute folder path." "Ask the person for a full path; $HOME/luden is best." ;;
esac
AT="${AT%/}"

BAD_WHY=$(bad_place "$AT" || true)
if [ -n "$BAD_WHY" ]; then
  stop_here "$AT $BAD_WHY." "What is there stays untouched. Ask the person for another folder; $HOME/luden is best."
fi

THERE=0
if is_luden "$AT"; then
  THERE=1
  if ! has_look "$AT"; then
    stop_here "the Luden in $AT is from before setup looked first. Nothing was touched." \
      "Ask the person: update it (git -C \"$AT\" fetch origin main && git -C \"$AT\" merge --ff-only origin/main) or pick a fresh folder, then run $(again "$AT") again."
  fi
else
  if [ -e "$AT" ] && [ -n "$(ls -A "$AT" 2>/dev/null || true)" ]; then
    stop_here "$AT holds something else. Nothing was touched." "Ask the person for an empty or new folder, and run $(again "$HOME/luden") again."
  fi
fi

# 3. GitHub: use the active account if it can read playinghuman/luden; otherwise sign in into Luden's isolated folder.
ASKED="playinghuman/luden"
if [ "$THERE" -eq 1 ]; then
  GH_OWN="$(local_dir "$AT")/gh"
else
  GH_OWN="${AT}.gh"
fi

if [ -f "$GH_OWN/hosts.yml" ]; then
  export GH_CONFIG_DIR="$GH_OWN"
fi

if ! gh repo view "$ASKED" --json name >/dev/null 2>&1; then
  mkdir -p "$GH_OWN"
  chmod 700 "$GH_OWN" 2>/dev/null || true
  export GH_CONFIG_DIR="$GH_OWN"
  echo ""
  echo "STEP 1 of 1: sign in to GitHub (kept for Luden alone; your personal GitHub sign-in stays untouched)."
  echo "Copy the 8-character code shown below, open the GitHub device URL in your browser, sign in with your invited Playing Human GitHub account, and click Authorize."
  echo ""
  GH_EXTRA=""
  if [ "$OS_KEY" = "linux" ] && [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
    GH_EXTRA="--insecure-storage"
  fi
  GH_PROMPT_DISABLED=1 gh auth login --hostname github.com --git-protocol https --web --skip-ssh-key $GH_EXTRA || true
  if ! gh repo view "$ASKED" --json name >/dev/null 2>&1; then
    stop_here "not signed in to a GitHub account that can read $ASKED (either cancelled, or invitation not accepted yet)." \
      "Accept the invitation at https://github.com/playinghuman (or email), or delete $GH_OWN to try another account, then run: $(again "$AT")"
  fi
fi

# 4. Clone Luden with repo-local credential settings (never touching ~/.gitconfig).
if [ "$THERE" -eq 0 ]; then
  OWN_PREFIX=""
  if [ "${GH_CONFIG_DIR:-}" = "$GH_OWN" ]; then
    OWN_PREFIX="GH_CONFIG_DIR='$GH_OWN' "
  fi
  CRED="credential.https://github.com.helper"
  PART="${AT}.part"
  if [ -e "$PART" ]; then
    if git -C "$PART" remote get-url origin 2>/dev/null | grep -Eqi 'github\.com[:/]playinghuman/luden(\.git)?$'; then
      rm -rf "$PART"
    else
      stop_here "$PART is in the way. Nothing was touched." "Move it away or pick another folder."
    fi
  fi
  if ! git clone -c "$CRED=" -c "$CRED=!${OWN_PREFIX}gh auth git-credential" https://github.com/playinghuman/luden.git "$PART"; then
    stop_here "the clone did not finish." "Look at the internet and free disk space, then run: $(again "$AT")"
  fi
  if [ -n "$OWN_PREFIX" ]; then
    LOCAL_PART="$(local_dir "$PART")"
    LOCAL_FINAL="$(local_dir "$AT")"
    mkdir -p "$LOCAL_PART"
    mv "$GH_OWN" "$LOCAL_PART/gh"
    git -C "$PART" config --local --replace-all "$CRED" ""
    git -C "$PART" config --local --add "$CRED" "!GH_CONFIG_DIR='$LOCAL_FINAL/gh' gh auth git-credential"
    unset GH_CONFIG_DIR
  fi
  [ -d "$AT" ] && rmdir "$AT" 2>/dev/null || true
  mv "$PART" "$AT"
  if ! is_luden "$AT"; then
    stop_here "$AT could not be finished." "Close any program holding it and run: $(again "$AT")"
  fi
fi

echo "The repository is in $AT. Luden's setup goes on from here: it looks at this machine first and changes nothing before the person says go."

# 5. Hand off to Luden's own cross-OS setup script.
exec sh "$(setup_script "$AT")"

#!/usr/bin/env sh
# Install the dependencies of this LazyVim configuration and deploy it.
#
# Usage:
#   sh install.sh
#   curl -fsSL https://raw.githubusercontent.com/brianrscode/nvim/main/install.sh | sh
#
# Environment overrides:
#   NVIM_REPO_URL   Repository to clone (default: https://github.com/brianrscode/nvim.git)
#   NVIM_BRANCH     Branch to clone (default: main)
#   XDG_CONFIG_HOME Base config directory (default: ~/.config)

set -eu

REPO_URL="${NVIM_REPO_URL:-https://github.com/brianrscode/nvim.git}"
BRANCH="${NVIM_BRANCH:-main}"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
die() {
  printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2
  exit 1
}
has() { command -v "$1" >/dev/null 2>&1; }

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  if has sudo; then
    SUDO="sudo"
  elif ! has brew; then
    die "sudo is required to install system packages."
  fi
fi

detect_package_manager() {
  for pm in pacman apt-get dnf zypper brew; do
    if has "$pm"; then
      echo "$pm"
      return
    fi
  done
  die "No supported package manager found (pacman, apt-get, dnf, zypper, brew)."
}

# Install base dependencies: git, fzf, ripgrep and fd.
install_base_packages() {
  pm="$1"
  info "Installing git, fzf, ripgrep and fd with $pm"
  case "$pm" in
  pacman) $SUDO pacman -S --needed --noconfirm git fzf ripgrep fd ;;
  apt-get)
    $SUDO apt-get update
    $SUDO apt-get install -y git fzf ripgrep fd-find
    # Debian/Ubuntu ship fd as "fdfind"; expose it as "fd".
    if ! has fd && has fdfind; then
      mkdir -p "$HOME/.local/bin"
      ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"
      warn "Linked fdfind to ~/.local/bin/fd; make sure ~/.local/bin is in PATH."
    fi
    ;;
  dnf) $SUDO dnf install -y git fzf ripgrep fd-find ;;
  zypper) $SUDO zypper --non-interactive install git fzf ripgrep fd ;;
  brew) brew install git fzf ripgrep fd ;;
  esac
}

# tree-sitter-cli is not packaged everywhere: try the system package first,
# then fall back to npm or cargo.
install_tree_sitter_cli() {
  pm="$1"
  if has tree-sitter; then
    info "tree-sitter-cli already installed"
    return
  fi

  info "Installing tree-sitter-cli"
  case "$pm" in
  pacman) $SUDO pacman -S --needed --noconfirm tree-sitter-cli || true ;;
  dnf) $SUDO dnf install -y tree-sitter-cli || true ;;
  brew) brew install tree-sitter-cli || brew install tree-sitter || true ;;
  esac
  has tree-sitter && return

  if has npm; then
    info "Installing tree-sitter-cli with npm"
    if [ -w "$(npm prefix -g 2>/dev/null)/lib" ]; then
      npm install -g tree-sitter-cli
    else
      $SUDO npm install -g tree-sitter-cli
    fi
  elif has cargo; then
    info "Installing tree-sitter-cli with cargo"
    cargo install --locked tree-sitter-cli
    export PATH="$HOME/.cargo/bin:$PATH"
  else
    warn "Could not install tree-sitter-cli: install npm or cargo and run this script again."
    return
  fi
}

backup_path() {
  path="$1"
  if [ -e "$path" ] || [ -L "$path" ]; then
    info "Backing up $path to $path.bak-$TIMESTAMP"
    mv "$path" "$path.bak-$TIMESTAMP"
  fi
}

# Reduce a Git URL to "host/owner/repo" so HTTPS and SSH forms compare equal.
normalize_repo_url() {
  url="${1%/}"
  url="${url%.git}"
  url="${url#*://}"
  url="${url#*@}"
  case "$url" in
  *:*) url="${url%%:*}/${url#*:}" ;;
  esac
  echo "$url"
}

install_config() {
  origin=""
  if [ -d "$CONFIG_DIR/.git" ]; then
    origin="$(git -C "$CONFIG_DIR" remote get-url origin 2>/dev/null || true)"
  fi
  if [ -n "$origin" ] &&
    [ "$(normalize_repo_url "$origin")" = "$(normalize_repo_url "$REPO_URL")" ]; then
    info "Configuration already cloned in $CONFIG_DIR; pulling latest changes"
    git -C "$CONFIG_DIR" pull --ff-only origin "$BRANCH"
    return
  fi

  # Keep any previous configuration and its plugin data instead of deleting it.
  backup_path "$CONFIG_DIR"
  backup_path "${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
  backup_path "${XDG_STATE_HOME:-$HOME/.local/state}/nvim"
  backup_path "${XDG_CACHE_HOME:-$HOME/.cache}/nvim"

  info "Cloning $REPO_URL ($BRANCH) into $CONFIG_DIR"
  mkdir -p "$(dirname "$CONFIG_DIR")"
  git clone --branch "$BRANCH" "$REPO_URL" "$CONFIG_DIR"
}

verify() {
  missing=""
  for cmd in git fzf rg fd tree-sitter; do
    has "$cmd" || missing="$missing $cmd"
  done
  if [ -n "$missing" ]; then
    warn "Missing commands:$missing"
  else
    info "All dependencies are available"
  fi
  if ! has nvim; then
    warn "Neovim is not installed. LazyVim requires Neovim >= 0.11."
  fi
}

main() {
  pm=""
  pm="$(detect_package_manager)"
  install_base_packages "$pm"
  install_tree_sitter_cli "$pm"
  install_config
  verify
  info "Done. Run 'nvim' to let LazyVim install the plugins."
}

main "$@"

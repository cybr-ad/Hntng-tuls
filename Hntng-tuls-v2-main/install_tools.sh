#!/usr/bin/env bash
# install_tools.sh v4 - Self-healing bug bounty toolkit installer
# Auto-troubleshoots common Kali/Debian install failures with live progress logs
# Usage: sudo ./install_tools.sh [--skip-wordlists] [--only-go|--only-rust|--only-python|--only-clones] [--help]

set -u
export GIT_TERMINAL_PROMPT=0
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export PIP_DISABLE_PIP_VERSION_CHECK=1
export PIP_NO_CACHE_DIR=1

# ---------- CLI flags ----------
MODE="all"
SKIP_WORDLISTS=0
for arg in "$@"; do
    case "$arg" in
        --only-go)        MODE="go" ;;
        --only-rust)      MODE="rust" ;;
        --only-python)    MODE="python" ;;
        --only-clones)    MODE="clones" ;;
        --skip-wordlists) SKIP_WORDLISTS=1 ;;
        -h|--help)
            cat <<'EOF'
Usage: sudo ./install_tools.sh [OPTIONS]

Options:
  --only-go         Run preflight + Go tools + verification only
  --only-rust       Run preflight + Rust/Cargo tools + verification only
  --only-python     Run preflight + Python tools + verification only
  --only-clones     Run preflight + GitHub clones/wrappers + verification only
  --skip-wordlists  Skip cloning large wordlist repositories
  -h, --help        Show this help message
EOF
            exit 0
            ;;
        *)
            echo "[!] Unknown option: $arg (use --help)"
            exit 1
            ;;
    esac
done

# ---------- Capture script directory BEFORE any cd ----------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---------- Detect non-root target user (when run via sudo) ----------
TARGET_USER="${SUDO_USER:-root}"
TARGET_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6 || true)"
[[ -z "$TARGET_HOME" || ! -d "$TARGET_HOME" ]] && TARGET_HOME="/root"

# ================= COLORS =================
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; BOLD='\033[1m'; DIM='\033[2m'; NC='\033[0m'

# ================= LOG =================
LOG_FILE="/var/log/tool_install.log"
mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
touch "$LOG_FILE" 2>/dev/null || LOG_FILE="/tmp/tool_install.log"
exec > >(tee -a "$LOG_FILE") 2>&1

log_ok()   { echo -e "  ${GREEN}✓${NC} $*"; }
log_warn() { echo -e "  ${YELLOW}⚠${NC} $*"; }
log_err()  { echo -e "  ${RED}✗${NC} $*"; }
log_fix()  { echo -e "  ${CYAN}🔧${NC} $*"; }
log_info() { echo -e "  ${DIM}ℹ${NC} $*"; }

# ================= ROOT CHECK =================
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}[!] Run as root: sudo $0${NC}"
    exit 1
fi

clear
cat <<'BANNER'
╔══════════════════════════════════════════════════════════════╗
║    Self-Healing Bug Bounty Toolkit Installer v4             ║
║    Live progress · Rust/Cargo · Venv-safe · Non-root aware  ║
╚══════════════════════════════════════════════════════════════╝
BANNER
echo ""
log_info "Log file    : $LOG_FILE"
log_info "Target user : $TARGET_USER ($TARGET_HOME)"
log_info "Mode        : $MODE (skip_wordlists=$SKIP_WORDLISTS)"
log_info "Started     : $(date)"

# ================= VENV WARNING =================
if [[ -n "${VIRTUAL_ENV:-}" ]]; then
    echo ""
    log_warn "Running inside virtualenv: $VIRTUAL_ENV"
    log_warn "This can break pipx and shadow system tools."
    log_warn "Recommended: run 'deactivate' first, then rerun this script."
    log_warn "Continuing in 8 seconds (Ctrl+C to abort)..."
    sleep 8
fi
echo ""

# Tracking arrays (initialized for partial --only-* runs)
APT_FAILED=()
GO_FAILED=()
RUST_FAILED=()
PY_FAILED=()
CLONE_FAILED=()
TOOLS_DIR=/opt/tools
VENV_DIR="$TOOLS_DIR/.venv"
VENV_PY="$VENV_DIR/bin/python3"

run_stage() {
    local name="$1"
    [[ "$MODE" == "all" || "$MODE" == "$name" ]]
}

link_dir_bins() {
    local src_dir="$1"
    [[ -d "$src_dir" ]] || return 0
    for bin_path in "$src_dir"/*; do
        [[ -f "$bin_path" && -x "$bin_path" ]] || continue
        local bname
        bname="$(basename "$bin_path")"
        [[ ! -e "/usr/local/bin/$bname" ]] && ln -sfn "$bin_path" "/usr/local/bin/$bname" 2>/dev/null || true
    done
}

# ================= 0. PREFLIGHT: AUTO-FIX =================
echo -e "${MAGENTA}━━━ [0/9] Preflight checks & auto-repair ━━━${NC}"

# --- Fix 1: apt lock held by another process ---
if fuser /var/lib/dpkg/lock-frontend &>/dev/null || fuser /var/lib/apt/lists/lock &>/dev/null; then
    log_fix "APT lock held — waiting up to 60s for it to release..."
    for _ in {1..60}; do
        fuser /var/lib/dpkg/lock-frontend &>/dev/null || break
        sleep 1
    done
    if fuser /var/lib/dpkg/lock-frontend &>/dev/null; then
        log_warn "Still locked — killing stale apt/unattended-upgrade processes..."
        pkill -9 -f 'unattended-upgrade' 2>/dev/null || true
        pkill -9 -f 'apt-get' 2>/dev/null || true
        rm -f /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock \
              /var/cache/apt/archives/lock 2>/dev/null || true
        dpkg --configure -a 2>&1 || true
    fi
fi
log_ok "APT lock check done"

# --- Fix 2: interrupted dpkg ---
if ! dpkg --audit 2>/dev/null | grep -q .; then
    log_ok "dpkg state clean"
else
    log_fix "Repairing interrupted dpkg state..."
    dpkg --configure -a 2>&1 || true
    apt -f install -y 2>&1 || true
fi

# --- Fix 3: disk space ---
AVAIL_MB=$(df / --output=avail -BM 2>/dev/null | tail -1 | tr -dc '0-9')
if [[ -z "$AVAIL_MB" ]] || [[ "$AVAIL_MB" -lt 2048 ]]; then
    log_warn "Low disk space (${AVAIL_MB:-0} MB free) — cleaning apt cache"
    apt clean 2>&1 || true
    apt autoremove -y 2>&1 || true
    log_info "Cleaned. Free now: $(df -h / | tail -1 | awk '{print $4}')"
else
    log_ok "Disk space OK (${AVAIL_MB} MB free)"
fi

# --- Fix 4: DNS resolution ---
if ! getent hosts github.com >/dev/null 2>&1; then
    log_fix "DNS failing — resetting resolv.conf to public DNS"
    cp /etc/resolv.conf /etc/resolv.conf.bak.$$ 2>/dev/null || true
    cat > /etc/resolv.conf <<'EOF'
nameserver 1.1.1.1
nameserver 8.8.8.8
nameserver 9.9.9.9
EOF
    getent hosts github.com >/dev/null 2>&1 && log_ok "DNS restored" || log_err "DNS still broken"
else
    log_ok "DNS resolution OK"
fi

# --- Fix 5: Git global config ---
git config --global --add safe.directory '*' 2>/dev/null || true
git config --global http.postBuffer 524288000 2>/dev/null || true
git config --global http.lowSpeedLimit 1000 2>/dev/null || true
git config --global http.lowSpeedTime 60 2>/dev/null || true
git config --global core.compression 0 2>/dev/null || true
log_ok "Git config tuned"

# --- Fix 6: stale Go module cache size check ---
if [[ -d /root/go/pkg/mod/cache/download ]]; then
    CACHE_MB=$(du -sm /root/go/pkg/mod/cache/download 2>/dev/null | cut -f1)
    if [[ "${CACHE_MB:-0}" -gt 4000 ]]; then
        log_fix "Go cache is ${CACHE_MB}MB — clearing to free disk space"
        go clean -modcache 2>&1 || true
        log_ok "Go module cache cleared"
    fi
fi

# --- Fix 7: PATH baseline ---
export GOPATH="${GOPATH:-/root/go}"
export GOBIN="$GOPATH/bin"
export CARGO_HOME="${CARGO_HOME:-/root/.cargo}"
export PATH="/usr/local/go/bin:$GOPATH/bin:$CARGO_HOME/bin:/root/.local/bin:/usr/local/bin:$PATH"
log_ok "PATH prepared"

# ================= 1. BASE DEPS =================
if run_stage "base"; then
    echo ""
    echo -e "${MAGENTA}━━━ [1/9] Base dependencies ━━━${NC}"
    apt update 2>&1 || {
        log_warn "apt update failed — retrying with --fix-missing"
        apt update --fix-missing 2>&1 || true
    }

    BASE_PKGS=(
        git curl wget unzip jq
        python3 python3-pip python3-venv python3-dev
        pipx
        golang-go
        cargo
        ruby ruby-full ruby-dev
        nodejs npm
        build-essential pkg-config
        libpcap-dev libssl-dev libffi-dev
        ca-certificates software-properties-common
        autoconf automake libtool
        cmake gcc g++ make python3-setuptools python3-wheel
    )
    TOTAL_BASE=${#BASE_PKGS[@]}
    IDX=0
    for pkg in "${BASE_PKGS[@]}"; do
        IDX=$((IDX+1))
        dpkg -s "$pkg" &>/dev/null && { log_ok "[$IDX/$TOTAL_BASE] $pkg (already installed)"; continue; }
        log_info "[$IDX/$TOTAL_BASE] installing $pkg ..."
        apt install -y "$pkg" && log_ok "[$IDX/$TOTAL_BASE] $pkg installed" || log_warn "[$IDX/$TOTAL_BASE] $pkg (skipped)"
    done

    pipx ensurepath 2>&1 || true
fi

# ================= 2. GO UPGRADE CHECK =================
if run_stage "go"; then
    echo ""
    echo -e "${MAGENTA}━━━ [2/9] Go toolchain check ━━━${NC}"
    NEED_GO_UPGRADE=0
    if ! command -v go &>/dev/null; then
        NEED_GO_UPGRADE=1
        log_warn "Go not installed"
    else
        GO_VER=$(go version | awk '{print $3}' | sed 's/go//')
        GO_MAJOR=$(echo "$GO_VER" | cut -d. -f1)
        GO_MINOR=$(echo "$GO_VER" | cut -d. -f2)
        if [[ "$GO_MAJOR" -lt 1 ]] || [[ "$GO_MAJOR" -eq 1 && "$GO_MINOR" -lt 21 ]]; then
            NEED_GO_UPGRADE=1
            log_warn "Go $GO_VER too old (need ≥ 1.21) — will upgrade"
        else
            log_ok "Go $GO_VER OK"
        fi
    fi

    if [[ $NEED_GO_UPGRADE -eq 1 ]]; then
        log_fix "Downloading latest Go from go.dev..."
        ARCH=$(uname -m)
        case "$ARCH" in
            x86_64)  GOARCH=amd64 ;;
            aarch64) GOARCH=arm64 ;;
            *)       GOARCH=amd64 ;;
        esac
        GO_LATEST=$(curl -sL 'https://go.dev/VERSION?m=text' | head -1)
        if [[ -n "$GO_LATEST" ]]; then
            GO_TAR="${GO_LATEST}.linux-${GOARCH}.tar.gz"
            log_info "Fetching $GO_TAR"
            if curl -#L --retry 3 -o "/tmp/$GO_TAR" "https://go.dev/dl/$GO_TAR"; then
                rm -rf /usr/local/go
                tar -C /usr/local -xzf "/tmp/$GO_TAR" && log_ok "Go upgraded to $GO_LATEST" || log_err "Go extract failed"
                rm -f "/tmp/$GO_TAR"
                export PATH="/usr/local/go/bin:$PATH"
            else
                log_err "Go download failed — using apt version"
            fi
        fi
    fi

    # Persist Go & Cargo env to shells
    for rc in /root/.bashrc /root/.profile /etc/profile.d/golang.sh; do
        [[ "$rc" == /etc/profile.d/* ]] && mkdir -p "$(dirname "$rc")"
        {
            grep -q 'export GOPATH=' "$rc" 2>/dev/null || echo 'export GOPATH=/root/go'
            grep -q 'export GOBIN=' "$rc" 2>/dev/null || echo 'export GOBIN=/root/go/bin'
            grep -q 'export CARGO_HOME=' "$rc" 2>/dev/null || echo 'export CARGO_HOME=/root/.cargo'
            grep -q 'GOPATH/bin' "$rc" 2>/dev/null || echo 'export PATH=$PATH:/usr/local/go/bin:/root/go/bin:/root/.cargo/bin:/root/.local/bin'
        } >> "$rc" 2>/dev/null || true
    done
    chmod +x /etc/profile.d/golang.sh 2>/dev/null || true
fi

# ================= 3. RUST / CARGO TOOLS (PRIORITY 1) =================
# Installed FIRST: fastest compiled binaries with official Rust releases.
if run_stage "rust"; then
    echo ""
    echo -e "${MAGENTA}━━━ [3/9] Rust / Cargo tools (Priority 1 — High-Impact) ━━━${NC}"

    if ! command -v cargo &>/dev/null; then
        log_fix "cargo not found — installing via apt install -y cargo"
        apt install -y cargo || log_warn "cargo install failed — Rust tools will fall back to apt/prebuilt where available"
    fi

    if command -v cargo &>/dev/null; then
        log_ok "cargo ready: $(cargo --version)"
    fi

    # High-impact official Rust tools
    RUST_TOOLS=(
        "findomain|findomain"
        "rustscan|rustscan"
        "feroxbuster|feroxbuster"
        "x8|x8"
        "jwt-hack|jwt-hack"
        "monocle|monocle"
    )

    install_rust_tool() {
        local crate="$1" bin="$2" label="$3"
        command -v "$bin" &>/dev/null && { log_ok "$label $bin (already installed)"; return 0; }

        if command -v cargo &>/dev/null; then
            log_info "$label installing $bin via cargo install $crate ..."
            if cargo install "$crate"; then
                log_ok "$label $bin installed (cargo)"
                return 0
            fi
            log_warn "$label cargo install $crate failed — trying apt fallback"
        else
            log_warn "$label cargo unavailable — trying apt fallback for $bin"
        fi

        if apt install -y "$bin"; then
            log_ok "$label $bin installed (apt fallback)"
            return 0
        fi

        log_err "$label $bin (cargo and apt both failed)"
        return 1
    }

    TOTAL_RUST=${#RUST_TOOLS[@]}
    IDX=0
    for entry in "${RUST_TOOLS[@]}"; do
        IDX=$((IDX+1))
        crate="${entry%%|*}"; bin="${entry##*|}"
        install_rust_tool "$crate" "$bin" "[$IDX/$TOTAL_RUST]" || RUST_FAILED+=("$bin")
    done

    # Symlink Cargo binaries to /usr/local/bin so non-root users can run them
    link_dir_bins "$CARGO_HOME/bin"
fi

# ================= 4. GO TOOLS (PRIORITY 2) =================
# High-Impact Must-Haves listed FIRST within Go tools.
if run_stage "go"; then
    echo ""
    echo -e "${MAGENTA}━━━ [4/9] Go tools (Priority 2 — High-Impact first) ━━━${NC}"

    GO_TOOLS=(
        # --- High-Impact Must-Haves (install first) ---
        "github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest|subfinder"
        "github.com/projectdiscovery/dnsx/cmd/dnsx@latest|dnsx"
        "github.com/projectdiscovery/httpx/cmd/httpx@latest|httpx"
        "github.com/projectdiscovery/naabu/v2/cmd/naabu@latest|naabu"
        "github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest|nuclei"
        "github.com/projectdiscovery/katana/cmd/katana@latest|katana"
        "github.com/ffuf/ffuf/v2@latest|ffuf"
        "github.com/OJ/gobuster/v3@latest|gobuster"
        "github.com/zricethezav/gitleaks/v8@latest|gitleaks"
        "github.com/trufflesecurity/trufflehog/v3@latest|trufflehog"
        "github.com/assetnote/kiterunner/cmd/kiterunner@latest|kr"
        "github.com/lc/gau/v2/cmd/gau@latest|gau"
        "github.com/tomnomnom/waybackurls@latest|waybackurls"
        "github.com/hahwul/dalfox/v2@latest|dalfox"
        "github.com/d3mondev/puredns/v2@latest|puredns"
        "github.com/BishopFox/jsluice/cmd/jsluice@latest|jsluice"
        "github.com/sensepost/gowitness@latest|gowitness"
        "github.com/projectdiscovery/asnmap/cmd/asnmap@latest|asnmap"
        "github.com/projectdiscovery/tlsx/cmd/tlsx@latest|tlsx"
        "github.com/projectdiscovery/cdncheck/cmd/cdncheck@latest|cdncheck"
        "github.com/projectdiscovery/uncover/cmd/uncover@latest|uncover"
        "github.com/projectdiscovery/mapcidr/cmd/mapcidr@latest|mapcidr"

        # --- Additional ProjectDiscovery / Recon / Helper Go tools ---
        "github.com/projectdiscovery/shuffledns/cmd/shuffledns@latest|shuffledns"
        "github.com/projectdiscovery/alterx/cmd/alterx@latest|alterx"
        "github.com/projectdiscovery/notify/cmd/notify@latest|notify"
        "github.com/projectdiscovery/chaos-client/cmd/chaos@latest|chaos"
        "github.com/projectdiscovery/interactsh/cmd/interactsh-client@latest|interactsh-client"
        "github.com/LukaSikic/subzy@latest|subzy"
        "github.com/j3ssie/metabigor@latest|metabigor"
        "github.com/tomnomnom/assetfinder@latest|assetfinder"
        "github.com/tomnomnom/gf@latest|gf"
        "github.com/tomnomnom/anew@latest|anew"
        "github.com/tomnomnom/qsreplace@latest|qsreplace"
        "github.com/tomnomnom/httprobe@latest|httprobe"
        "github.com/hakluke/hakrawler@latest|hakrawler"
        "github.com/hakluke/hakcheckurl@latest|hakcheckurl"
        "github.com/jaeles-project/gospider@latest|gospider"
        "github.com/003random/getJS@latest|getJS"
        "github.com/KathanP19/Gxss@latest|Gxss"
        "github.com/Emoe/kxss@latest|kxss"
        "github.com/dwisiswant0/crlfuzz/cmd/crlfuzz@latest|crlfuzz"
        "github.com/brosck/mantra@latest|mantra"
    )

    install_gh_release_bin() {
        local repo="$1" bin="$2"
        local arch raw_arch url tmpdir
        raw_arch="$(uname -m)"
        case "$raw_arch" in
            x86_64|amd64)   arch="amd64" ;;
            aarch64|arm64)  arch="arm64" ;;
            *)              return 1 ;;
        esac

        url=$(curl -sL --max-time 20 "https://api.github.com/repos/${repo}/releases/latest" \
            | jq -r --arg a "linux_${arch}.tar.gz" '.assets[]? | select(.name | endswith($a)) | .browser_download_url' 2>/dev/null \
            | head -1)
        [[ -n "$url" && "$url" != "null" ]] || return 1

        tmpdir="$(mktemp -d)"
        if curl -sL --retry 3 --max-time 120 "$url" -o "$tmpdir/pkg.tar.gz" \
            && tar -xzf "$tmpdir/pkg.tar.gz" -C "$tmpdir" 2>/dev/null; then
            local found_bin
            found_bin="$(find "$tmpdir" -type f -name "$bin" | head -1)"
            if [[ -n "$found_bin" ]]; then
                mkdir -p "$GOBIN"
                install -m 755 "$found_bin" "$GOBIN/$bin"
                rm -rf "$tmpdir"
                return 0
            fi
        fi
        rm -rf "$tmpdir"
        return 1
    }

    install_go_from_source() {
        local repo="$1" pkg="$2" bin="$3"
        local tmpdir
        tmpdir="$(mktemp -d)"
        if git clone --depth 1 "https://github.com/${repo}.git" "$tmpdir/src" >/dev/null 2>&1; then
            mkdir -p "$GOBIN"
            if (cd "$tmpdir/src" && go build -o "$GOBIN/$bin" "$pkg"); then
                rm -rf "$tmpdir"
                return 0
            fi
        fi
        rm -rf "$tmpdir"
        return 1
    }

    install_go_tool() {
        local mod="$1" bin="$2" label="$3"
        command -v "$bin" &>/dev/null && { log_ok "$label $bin (already installed)"; return 0; }
        log_info "$label installing $bin ($mod) ..."

        # Tools whose go.mod has replace directives or release binaries instead of go install
        case "$bin" in
            trufflehog)
                if install_gh_release_bin "trufflesecurity/trufflehog" "trufflehog"; then
                    log_ok "$label $bin installed (GitHub release)"; return 0
                fi
                log_fix "$label $bin release failed — building from source"
                if install_go_from_source "trufflesecurity/trufflehog" "." "trufflehog"; then
                    log_ok "$label $bin installed (source build)"; return 0
                fi
                log_err "$label $bin (release and source build both failed)"
                return 1
                ;;
            kr)
                if install_gh_release_bin "assetnote/kiterunner" "kr"; then
                    log_ok "$label $bin installed (GitHub release)"; return 0
                fi
                log_fix "$label $bin release failed — building from source"
                if install_go_from_source "assetnote/kiterunner" "./cmd/kiterunner" "kr"; then
                    log_ok "$label $bin installed (source build)"; return 0
                fi
                log_err "$label $bin (release and source build both failed)"
                return 1
                ;;
        esac

        if go install -v "$mod"; then
            log_ok "$label $bin installed"; return 0
        fi

        log_fix "$label $bin failed — retrying with CGO_ENABLED=1 + -mod=mod"
        if CGO_ENABLED=1 GOFLAGS=-mod=mod go install -v "$mod"; then
            log_ok "$label $bin installed (retry)"; return 0
        fi

        log_err "$label $bin (install failed — continuing without wiping module cache)"
        return 1
    }

    TOTAL_GO=${#GO_TOOLS[@]}
    IDX=0
    for entry in "${GO_TOOLS[@]}"; do
        IDX=$((IDX+1))
        mod="${entry%%|*}"; bin="${entry##*|}"
        install_go_tool "$mod" "$bin" "[$IDX/$TOTAL_GO]" || GO_FAILED+=("$bin")
    done

    # Symlink Go binaries to /usr/local/bin so non-root users can run them
    link_dir_bins "$GOBIN"
fi

# ================= 5. PYTHON TOOLS (PRIORITY 3 — PIPX + DEDICATED VENV) =================
# Keeps system Python intact (does NOT delete PEP 668 EXTERNALLY-MANAGED).
if run_stage "python"; then
    echo ""
    echo -e "${MAGENTA}━━━ [5/9] Python tools (Priority 3 — High-Impact first) ━━━${NC}"

    PY_TOOLS=(
        # --- High-Impact Must-Haves ---
        uro
        xnLinkFinder
        arjun
        dirsearch
        waymore
        wafw00f
        jsleak
        bbot

        # --- Additional Python tools ---
        droopescan
        xsstrike
        commix
        git-dumper
        shodan
        py-altdns
    )

    install_py_tool() {
        local tool="$1" label="$2"
        pipx list 2>/dev/null | grep -q "package $tool " && { log_ok "$label $tool (already installed)"; return 0; }
        log_info "$label installing $tool via pipx ..."

        if pipx install --pip-args="--no-cache-dir" "$tool"; then
            log_ok "$label $tool installed (pipx)"; return 0
        fi

        if command -v python3.11 &>/dev/null; then
            log_fix "$label $tool retrying pipx with python3.11"
            if pipx install --python python3.11 "$tool"; then
                log_ok "$label $tool installed (py3.11)"; return 0
            fi
        fi

        log_warn "$label $tool (pipx failed — falling back to dedicated venv)"
        if [[ -x "$VENV_DIR/bin/pip" ]] && "$VENV_DIR/bin/pip" install "$tool"; then
            log_ok "$label $tool installed (venv)"; return 0
        fi

        log_err "$label $tool (all attempts failed)"
        return 1
    }

    # Prepare dedicated venv for cloned Python repos & shared libs
    mkdir -p "$TOOLS_DIR"
    if [[ ! -x "$VENV_PY" ]]; then
        log_info "creating dedicated Python venv at $VENV_DIR ..."
        python3 -m venv "$VENV_DIR" && log_ok "venv ready: $VENV_DIR" || log_warn "venv creation failed"
    else
        log_ok "venv already exists: $VENV_DIR"
    fi

    if [[ -x "$VENV_DIR/bin/pip" ]]; then
        log_info "installing core Python libraries into $VENV_DIR ..."
        "$VENV_DIR/bin/pip" install --upgrade pip \
            requests urllib3 beautifulsoup4 lxml dnspython \
            pyOpenSSL colorama termcolor tqdm \
            && log_ok "python libs installed in venv" \
            || log_warn "some python libs failed in venv"
    fi

    TOTAL_PY=${#PY_TOOLS[@]}
    IDX=0
    for tool in "${PY_TOOLS[@]}"; do
        IDX=$((IDX+1))
        install_py_tool "$tool" "[$IDX/$TOTAL_PY]" || PY_FAILED+=("$tool")
    done

    # Symlink pipx binaries to /usr/local/bin so non-root users can run them
    link_dir_bins "/root/.local/bin"
fi

# ================= 6. APT SECURITY TOOLS (PRIORITY 4) =================
# Only tools without official Rust/Go/pipx priority installs above.
# Deduplicated: feroxbuster/x8 (Rust), gobuster/ffuf (Go), wafw00f (pipx), seclists (Git).
if run_stage "apt"; then
    echo ""
    echo -e "${MAGENTA}━━━ [6/9] APT security tools (Priority 4) ━━━${NC}"
    APT_PKGS=(
        nmap sqlmap massdns amass nikto
        wpscan whatweb theharvester
        wfuzz sublist3r dirb
        awscli dnsutils whois
        impacket-scripts dnsrecon fierce
    )

    TOTAL_APT=${#APT_PKGS[@]}
    IDX=0
    for pkg in "${APT_PKGS[@]}"; do
        IDX=$((IDX+1))
        dpkg -s "$pkg" &>/dev/null && { log_ok "[$IDX/$TOTAL_APT] $pkg (already installed)"; continue; }
        log_info "[$IDX/$TOTAL_APT] installing $pkg ..."
        if apt install -y "$pkg"; then
            log_ok "[$IDX/$TOTAL_APT] $pkg installed"
        else
            log_warn "[$IDX/$TOTAL_APT] $pkg (not in repo — will try alternative)"
            APT_FAILED+=("$pkg")
        fi
    done

    # Auto-fix: renamed packages
    if [[ " ${APT_FAILED[*]} " =~ " impacket-scripts " ]]; then
        log_fix "impacket-scripts unavailable — trying python3-impacket"
        apt install -y python3-impacket && log_ok "python3-impacket installed" || true
    fi
fi

# ================= 7. GITHUB CLONES (PRIORITY 5) =================
if run_stage "clones"; then
    echo ""
    echo -e "${MAGENTA}━━━ [7/9] GitHub repositories (Priority 5 — High-Impact first) ━━━${NC}"

    mkdir -p "$TOOLS_DIR"
    cd "$TOOLS_DIR" || exit 1

    # Ensure venv exists even when invoked with --only-clones
    if [[ ! -x "$VENV_PY" ]]; then
        python3 -m venv "$VENV_DIR" 2>&1 || true
    fi

    clone_repo() {
        local url="$1" name="${2:-$(basename "$url" .git)}" label="$3"
        if [[ -d "$name/.git" ]]; then
            log_ok "$label $name (already cloned — pulling latest)"
            git -C "$name" pull --ff-only 2>&1 || true
            return 0
        fi

        log_info "$label cloning $name ($url) ..."
        if git clone --progress --depth 1 "$url" "$name"; then
            log_ok "$label $name cloned"; return 0
        fi

        log_fix "$label $name shallow clone failed — trying full clone"
        if git clone --progress "$url" "$name"; then
            log_ok "$label $name cloned (full)"; return 0
        fi

        local repo_path
        repo_path="$(echo "$url" | sed -E 's|https://github.com/([^/]+)/([^/]+)\.git|\1/\2|')"
        local new_url
        new_url=$(curl -sL -o /dev/null -w '%{url_effective}' "https://github.com/$repo_path" 2>/dev/null)
        if [[ -n "$new_url" ]] && [[ "$new_url" != "https://github.com/$repo_path" ]] && [[ "$new_url" != *"404"* ]]; then
            log_fix "$label $name renamed → $new_url"
            if git clone --progress --depth 1 "${new_url%.git}.git" "$name"; then
                log_ok "$label $name cloned (renamed source)"; return 0
            fi
        fi

        log_warn "$label $name (clone failed — repo may be deleted/private)"
        rm -rf "$name" 2>/dev/null || true
        return 1
    }

    CLONE_TARGETS=(
        # --- High-Impact Must-Haves (install first) ---
        "https://github.com/1ndianl33t/Gf-Patterns.git|Gf-Patterns"
        "https://github.com/projectdiscovery/nuclei-templates.git|nuclei-templates"
        "https://github.com/m4ll0k/SecretFinder.git|SecretFinder"
        "https://github.com/vladko312/SSTImap.git|SSTImap"
        "https://github.com/initstring/cloud_enum.git|cloud_enum"
        "https://github.com/ticarpi/jwt_tool.git|jwt_tool"
        "https://github.com/devanshbatham/ParamSpider.git|ParamSpider"
        "https://github.com/swisskyrepo/SSRFmap.git|SSRFmap"
        "https://github.com/s0md3v/Corsy.git|corsy"

        # --- Additional Web / CMS / Cloud / Recon ---
        "https://github.com/Tuhinshubhra/CMSeeK.git|CMSeeK"
        "https://github.com/rezasp/joomscan.git|joomscan"
        "https://github.com/0ang3el/aem-hacker.git|aem-hacker"
        "https://github.com/stevenvachon/broken-link-checker.git|broken-link-checker"
        "https://github.com/gwen001/s3-buckets-finder.git|s3-buckets-finder"
        "https://github.com/chenjj/CORScanner.git|CORScanner"
        "https://github.com/greycatz/CloudUnflare.git|CloudUnflare"
        "https://github.com/securing/DumpsterDiver.git|dumpsterdiver"
        "https://github.com/cihanmehmet/sub.sh.git|sub.sh"
    )

    if [[ $SKIP_WORDLISTS -eq 0 ]]; then
        CLONE_TARGETS+=(
            # --- Wordlists ---
            "https://github.com/danielmiessler/SecLists.git|SecLists"
            "https://github.com/swisskyrepo/PayloadsAllTheThings.git|PayloadsAllTheThings"
            "https://github.com/1N3/IntruderPayloads.git|IntruderPayloads"
            "https://github.com/fuzzdb-project/fuzzdb.git|fuzzdb"
            "https://github.com/assetnote/commonspeak2-wordlists.git|commonspeak2-wordlists"
        )
    else
        log_info "Skipping wordlist clones (--skip-wordlists)"
    fi

    TOTAL_CLONE=${#CLONE_TARGETS[@]}
    IDX=0
    for entry in "${CLONE_TARGETS[@]}"; do
        IDX=$((IDX+1))
        url="${entry%%|*}"; name="${entry##*|}"
        clone_repo "$url" "$name" "[$IDX/$TOTAL_CLONE]" || CLONE_FAILED+=("$name")
    done

    # --- Create wrapper commands for cloned Python tools (using dedicated venv) ---
    PY_BIN="$VENV_PY"
    [[ -x "$PY_BIN" ]] || PY_BIN="python3"

    declare -A PY_CANDIDATES=(
        [corsy]="corsy.py"
        [ParamSpider]="paramspider/__main__.py paramspider/main.py paramspider.py"
        [SSRFmap]="ssrfmap.py"
        [SSTImap]="sstimap.py"
        [SecretFinder]="SecretFinder.py"
        [cloud_enum]="cloud_enum.py"
        [jwt_tool]="jwt_tool.py"
    )

    for dir_name in "${!PY_CANDIDATES[@]}"; do
        found=""
        for cand in ${PY_CANDIDATES[$dir_name]}; do
            if [[ -f "$TOOLS_DIR/$dir_name/$cand" ]]; then
                found="$TOOLS_DIR/$dir_name/$cand"
                break
            fi
        done

        if [[ -n "$found" ]]; then
            chmod +x "$found" 2>/dev/null || true
            cmd=$(echo "$dir_name" | tr '[:upper:]' '[:lower:]')

            pkg_dir="$(dirname "$found")"
            if [[ -f "$pkg_dir/__init__.py" ]]; then
                parent_dir="$(dirname "$pkg_dir")"
                pkg_name="$(basename "$pkg_dir")"
                cat > "/usr/local/bin/$cmd" <<EOF
#!/bin/bash
cd "$parent_dir" && exec "$PY_BIN" -m $pkg_name "\$@"
EOF
            else
                cat > "/usr/local/bin/$cmd" <<EOF
#!/bin/bash
exec "$PY_BIN" "$found" "\$@"
EOF
            fi
            chmod +x "/usr/local/bin/$cmd"
            log_ok "$cmd → wrapper → $found ($PY_BIN)"
        else
            log_warn "$dir_name — no entry script found (skipped wrapper)"
        fi
    done

    chmod -R a+rX "$TOOLS_DIR" 2>/dev/null || true
fi

# ================= 8. API KEY DISTRIBUTION =================
if [[ "$MODE" == "all" ]]; then
    if [[ -f "$SCRIPT_DIR/api_setup.sh" ]]; then
        source "$SCRIPT_DIR/api_setup.sh" "$SCRIPT_DIR/api_keys.txt"
    else
        echo ""
        echo -e "${MAGENTA}━━━ [8/9] API key distribution ━━━${NC}"
        log_warn "api_setup.sh not found in $SCRIPT_DIR — skipping API configuration"
    fi
fi

# ================= 9. POST-INSTALL =================
if [[ "$MODE" == "all" || "$MODE" == "clones" ]]; then
    echo ""
    echo -e "${MAGENTA}━━━ [9/9] Post-install fixes ━━━${NC}"

    install_requirements_smart() {
        local req_file="$1" tool="$2"
        local total=0 ok=0
        local pip_cmd="$VENV_DIR/bin/pip"
        [[ -x "$pip_cmd" ]] || return 0

        log_info "installing Python requirements for $tool into venv ..."
        local base_pkg pkg_lc
        while IFS= read -r line; do
            line=$(echo "$line" | sed 's/#.*//;s/^[[:space:]]*//;s/[[:space:]]*$//')
            [[ -z "$line" ]] && continue
            [[ "$line" =~ ^- ]] && continue
            [[ "$line" =~ ^git\+ ]] && continue
            [[ "$line" =~ ^https?:// ]] && continue

            # Extract bare package name (strip environment markers, version specs, extras)
            base_pkg=$(echo "$line" | sed -E 's/;.*//;s/\[[^]]*\]//g;s/[<>=!~].*//;s/[[:space:]]+//g')
            [[ -z "$base_pkg" ]] && continue
            pkg_lc=$(echo "$base_pkg" | tr '[:upper:]' '[:lower:]')

            # Skip obsolete Python 2 / stdlib backport packages that break Python 3.12+
            case "$pkg_lc" in
                wsgiref|enum34|futures|ipaddress|argparse|typing|pathlib|functools32|configparser|backports.*)
                    log_info "  skipped legacy/stdlib pkg for $tool: $line"
                    continue
                    ;;
            esac

            total=$((total+1))
            # Avoid downgrading packages already installed in the shared venv due to legacy pins
            if [[ "$line" =~ (==|<=|<|~=) ]] && [[ -x "$VENV_PY" ]] \
                && "$VENV_PY" -c "import importlib.metadata as m; m.version('$base_pkg')" >/dev/null 2>&1; then
                ok=$((ok+1))
                log_info "  kept existing version of $base_pkg (skipped legacy pin: $line)"
                continue
            fi

            if "$pip_cmd" install "$line"; then
                ok=$((ok+1))
            elif [[ "$line" != "$base_pkg" ]] && "$pip_cmd" install "$base_pkg"; then
                ok=$((ok+1))
                log_fix "  installed unpinned $base_pkg instead of incompatible pin ($line)"
            else
                log_warn "  skipped unsupported req for $tool: $line"
            fi
        done < "$req_file"

        if [[ $total -eq 0 ]]; then
            return
        elif [[ $ok -eq $total ]]; then
            log_ok "$tool requirements ($ok/$total)"
        elif [[ $ok -gt 0 ]]; then
            log_warn "$tool requirements ($ok/$total, $((total-ok)) unsupported)"
        else
            log_warn "$tool requirements (unsupported — tool still works)"
        fi
    }

    for dir in "$TOOLS_DIR"/*/; do
        [[ -f "$dir/requirements.txt" ]] || continue
        install_requirements_smart "$dir/requirements.txt" "$(basename "$dir")"
    done

    # Install Gf-Patterns so `gf xss`, `gf sqli`, etc. work out of the box
    if [[ -d "$TOOLS_DIR/Gf-Patterns" ]]; then
        for gf_home in /root "$TARGET_HOME"; do
            mkdir -p "$gf_home/.gf"
            cp -f "$TOOLS_DIR/Gf-Patterns/"*.json "$gf_home/.gf/" 2>/dev/null || true
            if [[ "$gf_home" == "$TARGET_HOME" && "$TARGET_USER" != "root" ]]; then
                chown -R "$TARGET_USER:$TARGET_USER" "$gf_home/.gf" 2>/dev/null || true
            fi
        done
        log_ok "Gf-Patterns copied to ~/.gf (root & $TARGET_USER)"
    fi

    # Nuclei templates
    if command -v nuclei &>/dev/null; then
        log_info "updating nuclei templates ..."
        if nuclei -update-templates; then
            log_ok "nuclei templates updated"
        else
            log_fix "nuclei update failed — retrying with -duc"
            nuclei -update-templates -duc && log_ok "nuclei templates (retry)" || log_warn "nuclei templates (failed)"
        fi
    fi

    # Massdns resolvers + puredns config symlink
    RESOLVERS=/etc/massdns/resolvers.txt
    mkdir -p /etc/massdns
    if [[ ! -s "$RESOLVERS" ]]; then
        for url in \
            "https://raw.githubusercontent.com/blechschmidt/massdns/master/lists/resolvers.txt" \
            "https://public-dns.info/nameservers.txt" \
            "https://raw.githubusercontent.com/trickest/resolvers/main/resolvers.txt"; do
            log_info "fetching resolvers from $url ..."
            if curl -#L --retry 2 --max-time 30 "$url" -o "$RESOLVERS" && [[ -s "$RESOLVERS" ]]; then
                log_ok "massdns resolvers ($(wc -l < "$RESOLVERS") entries)"
                break
            fi
        done
    fi
    [[ -s "$RESOLVERS" ]] || log_warn "massdns resolvers (not fetched)"
    chmod 644 "$RESOLVERS" 2>/dev/null || true

    if [[ -s "$RESOLVERS" ]]; then
        for pd_home in /root "$TARGET_HOME"; do
            mkdir -p "$pd_home/.config/puredns"
            ln -sfn "$RESOLVERS" "$pd_home/.config/puredns/resolvers.txt"
            if [[ "$pd_home" == "$TARGET_HOME" && "$TARGET_USER" != "root" ]]; then
                chown -R "$TARGET_USER:$TARGET_USER" "$pd_home/.config/puredns" 2>/dev/null || true
            fi
        done
        log_ok "puredns resolvers symlink → ~/.config/puredns/resolvers.txt"
    fi

    # Wordlist symlinks (SecLists cloned once, linked to standard paths)
    if [[ -d "$TOOLS_DIR/SecLists" ]]; then
        for L in /usr/share/wordlists/seclists /usr/share/seclists /opt/SecLists; do
            mkdir -p "$(dirname "$L")"
            if [[ ! -e "$L" ]]; then
                ln -sfn "$TOOLS_DIR/SecLists" "$L" 2>/dev/null && log_ok "seclists symlink → $L"
            fi
        done
    fi

    # Inject online wordlist usage tips into `-h`/`--help`/`help` output (non-intrusive shims)
    declare -A WL_TIPS=(
        [ffuf]='curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallmicro.txt" | ffuf -u https://target.com/FUZZ -w -'
        [gobuster]='curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallmicro.txt" | gobuster dir -u https://target.com -w -'
        [dnsx]='curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/DNS/subdomains-top1million-20000.txt" | dnsx -d target.com -w -'
        [wfuzz]='wfuzz -u https://target.com/FUZZ -w <(curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallmicro.txt")'
        [feroxbuster]='curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallshort.txt" -o /tmp/wl.txt && feroxbuster -u https://target.com -w /tmp/wl.txt && rm -f /tmp/wl.txt'
        [dirsearch]='curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallshort.txt" -o /tmp/wl.txt && dirsearch -u https://target.com -w /tmp/wl.txt && rm -f /tmp/wl.txt'
        [dirb]='curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallmicro.txt" -o /tmp/wl.txt && dirb https://target.com /tmp/wl.txt && rm -f /tmp/wl.txt'
        [puredns]='curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/DNS/subdomains-top1million-20000.txt" -o /tmp/subs.txt && puredns bruteforce /tmp/subs.txt target.com -r ~/.config/puredns/resolvers.txt && rm -f /tmp/subs.txt'
        [shuffledns]='curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/DNS/subdomains-top1million-20000.txt" -o /tmp/subs.txt && shuffledns -d target.com -w /tmp/subs.txt -r /etc/massdns/resolvers.txt && rm -f /tmp/subs.txt'
        [altdns]='curl -sL "https://raw.githubusercontent.com/infosec-au/altdns/master/words.txt" -o /tmp/alt.txt && altdns -i subs.txt -o data_output -w /tmp/alt.txt && rm -f /tmp/alt.txt'
        [arjun]='curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/Web-Content/burp-parameter-names.txt" -o /tmp/params.txt && arjun -u https://target.com -w /tmp/params.txt && rm -f /tmp/params.txt'
        [x8]='curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/Web-Content/burp-parameter-names.txt" -o /tmp/params.txt && x8 -u "https://target.com/" -w /tmp/params.txt && rm -f /tmp/params.txt'
        [kr]='curl -sL "https://wordlists-cdn.assetnote.io/data/kiterunner/routes-small.kite.tar.gz" -o /tmp/routes.tar.gz && tar -xzf /tmp/routes.tar.gz -C /tmp && kr scan https://target.com -w /tmp/routes-small.kite && rm -f /tmp/routes.tar.gz /tmp/routes-small.kite'
        [findomain]='curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/DNS/subdomains-top1million-20000.txt" -o /tmp/subs.txt && findomain -t target.com --wordlist /tmp/subs.txt && rm -f /tmp/subs.txt'
        [amass]='curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/DNS/subdomains-top1million-20000.txt" -o /tmp/subs.txt && amass enum -brute -d target.com -w /tmp/subs.txt && rm -f /tmp/subs.txt'
    )

    install_wl_help_shim() {
        local tool="$1" tip="$2"
        local shim="/usr/local/bin/$tool"
        local real_bin=""

        # If already a managed shim, leave real target lookup intact by updating in place only if missing
        if [[ -f "$shim" && ! -L "$shim" ]] && grep -q 'managed-by: install_tools.sh wordlist-help' "$shim" 2>/dev/null; then
            return 0
        fi

        for cand in "$GOBIN/$tool" "$CARGO_HOME/bin/$tool" "/root/.local/bin/$tool" "/usr/bin/$tool" "/bin/$tool" "$shim"; do
            [[ -e "$cand" ]] || continue
            local resolved
            resolved="$(readlink -f "$cand" 2>/dev/null || echo "$cand")"
            if [[ "$resolved" != "$shim" && -x "$resolved" ]]; then
                real_bin="$resolved"
                break
            fi
        done

        [[ -n "$real_bin" ]] || return 0

        cat > "$shim" <<EOF
#!/usr/bin/env bash
# managed-by: install_tools.sh wordlist-help
REAL_BIN="$real_bin"
SHOW_TIP=0
for _arg in "\$@"; do
    case "\$_arg" in
        -h|--help|help) SHOW_TIP=1 ;;
    esac
done
if [[ \$SHOW_TIP -eq 1 ]]; then
    "\$REAL_BIN" "\$@"
    RC=\$?
    printf '\n[Online Wordlist Tip — no full clone needed]\n  %s\n  (See also: man wordlist-tips)\n\n' '$tip' >&2
    exit \$RC
fi
exec "\$REAL_BIN" "\$@"
EOF
        chmod +x "$shim"
        log_ok "help-tip shim → $shim (wraps $real_bin)"
    }

    for wl_tool in "${!WL_TIPS[@]}"; do
        install_wl_help_shim "$wl_tool" "${WL_TIPS[$wl_tool]}"
    done

    # Create a quick man page (`man wordlist-tips`)
    MAN_DIR="/usr/local/share/man/man7"
    mkdir -p "$MAN_DIR"
    {
        echo '.TH WORDLIST-TIPS 7 "2026" "hun8g-tul" "Online Wordlist Usage"'
        echo '.SH NAME'
        echo 'wordlist-tips \- stream or auto-delete online wordlists for recon tools'
        echo '.SH EXAMPLES'
        for wl_tool in ffuf gobuster dnsx wfuzz feroxbuster dirsearch dirb puredns shuffledns altdns arjun x8 kr findomain amass; do
            echo ".TP"
            echo ".B $wl_tool"
            echo "${WL_TIPS[$wl_tool]}"
        done
    } > "$MAN_DIR/wordlist-tips.7"
    command -v mandb &>/dev/null && mandb -q 2>/dev/null || true
    log_ok "man page installed → man wordlist-tips"
fi

# ================= FINAL VERIFICATION =================
echo ""
echo -e "${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}${BOLD}  ✅  INSTALLATION COMPLETE${NC}"
echo -e "${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

CRITICAL=(gobuster ffuf nikto sqlmap nmap httpx katana nuclei subfinder naabu)
MISSING=()
echo -e "${CYAN}Critical tool check:${NC}"
for bin in "${CRITICAL[@]}"; do
    if command -v "$bin" &>/dev/null; then
        printf "  %-18s ${GREEN}✓${NC}  %s\n" "$bin" "$(command -v "$bin")"
    else
        printf "  %-18s ${RED}✗${NC}  missing\n" "$bin"
        MISSING+=("$bin")
    fi
done

echo ""
echo -e "${CYAN}Extended tool check:${NC}"
OPTIONAL=(
    puredns shuffledns alterx dnsx asnmap mapcidr tlsx cdncheck uncover
    findomain rustscan feroxbuster x8 jwt-hack monocle
    kr uro gowitness jsluice secretfinder gitleaks trufflehog crlfuzz mantra
    jsleak arjun subzy dalfox gau hakrawler corsy paramspider ssrfmap sstimap
    cloud_enum jwt_tool bbot theHarvester
)
for bin in "${OPTIONAL[@]}"; do
    if command -v "$bin" &>/dev/null; then
        printf "  %-18s ${GREEN}✓${NC}\n" "$bin"
    else
        printf "  %-18s ${YELLOW}–${NC} (optional)\n" "$bin"
    fi
done

echo ""
echo -e "${CYAN}Manual / GUI items:${NC}"
echo "  • Burp Suite / Caido : intercepting proxy"
echo "  • Wappalyzer         : browser extension (https://www.wappalyzer.com/)"
echo "  • FoxyProxy          : browser proxy switcher"
echo "  • PayloadBox         : multi-repo org (https://github.com/payloadbox)"

if [[ $SKIP_WORDLISTS -eq 1 ]]; then
    echo ""
    echo -e "${CYAN}Wordlists skipped (--skip-wordlists) — stream or use temp files:${NC}"
    echo "  • ffuf / gobuster / dnsx (stdin): curl -sL \"<URL>\" | ffuf -u https://target.com/FUZZ -w -"
    echo "  • feroxbuster/dirsearch/puredns/x8/arjun (temp file): curl -sL \"<URL>\" -o /tmp/wl.txt && <tool> -w /tmp/wl.txt && rm -f /tmp/wl.txt"
    echo "  • See full per-tool examples in README.md → 'Using Wordlists Directly From the Internet'"
fi

echo ""
echo -e "${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
REPOS_OK=$(find "$TOOLS_DIR" -maxdepth 1 -mindepth 1 -type d ! -name '.venv' 2>/dev/null | wc -l)
echo -e "  Go binaries    : $GOPATH/bin (symlinked → /usr/local/bin)"
echo -e "  Cargo binaries : $CARGO_HOME/bin (symlinked → /usr/local/bin)"
echo -e "  Python venv    : $VENV_DIR"
echo -e "  GitHub repos   : $TOOLS_DIR  ($REPOS_OK folders)"
echo -e "  Wordlists      : /usr/share/seclists  +  $TOOLS_DIR/SecLists"
echo -e "  Log file       : $LOG_FILE"
echo ""

[[ ${#APT_FAILED[@]} -gt 0 ]]   && echo -e "${YELLOW}  APT failed     : ${APT_FAILED[*]}${NC}"
[[ ${#GO_FAILED[@]} -gt 0 ]]    && echo -e "${YELLOW}  Go failed      : ${GO_FAILED[*]}${NC}"
[[ ${#RUST_FAILED[@]} -gt 0 ]]  && echo -e "${YELLOW}  Rust failed    : ${RUST_FAILED[*]}${NC}"
[[ ${#PY_FAILED[@]} -gt 0 ]]    && echo -e "${YELLOW}  Python failed  : ${PY_FAILED[*]}${NC}"
[[ ${#CLONE_FAILED[@]} -gt 0 ]] && echo -e "${YELLOW}  Clones failed  : ${CLONE_FAILED[*]}${NC}"

if [[ ${#MISSING[@]} -gt 0 ]]; then
    echo ""
    echo -e "${YELLOW}${BOLD}  Missing critical tools:${NC}"
    for m in "${MISSING[@]}"; do echo "    - $m"; done
    echo ""
    echo -e "${CYAN}  Auto-fix suggestions:${NC}"
    for m in "${MISSING[@]}"; do
        case "$m" in
            nikto|sqlmap|nmap)
                echo "    • apt install -y $m"
                ;;
            gobuster)
                echo "    • CGO_ENABLED=1 go install -v github.com/OJ/gobuster/v3@latest"
                ;;
            ffuf)
                echo "    • CGO_ENABLED=1 go install -v github.com/ffuf/ffuf/v2@latest"
                ;;
            httpx|katana|nuclei|subfinder|naabu)
                echo "    • CGO_ENABLED=1 go install -v github.com/projectdiscovery/${m}/cmd/${m}@latest"
                ;;
        esac
    done
    echo ""
    echo -e "${YELLOW}  [i] Run the installer again after fixing — it will skip what's already installed.${NC}"
fi

echo ""
echo -e "${GREEN}  Finished at: $(date)${NC}"
echo -e "${CYAN}  →  Open a NEW terminal (or run: source ~/.bashrc) to load new PATH.${NC}"
echo ""

# ================= POST-SCRIPT: env hint =================
{
    echo "#!/bin/bash"
    echo "# Auto-generated by install_tools.sh — PATH for bug bounty tools"
    echo 'export GOPATH=/root/go'
    echo 'export GOBIN=/root/go/bin'
    echo 'export CARGO_HOME=/root/.cargo'
    echo 'export PATH=$PATH:/usr/local/go/bin:/root/go/bin:/root/.cargo/bin:/root/.local/bin'
    echo '# Massdns resolver'
    echo 'export MASSDNS_RESOLVERS=/etc/massdns/resolvers.txt'
} > /etc/profile.d/bugbounty.sh
chmod +x /etc/profile.d/bugbounty.sh

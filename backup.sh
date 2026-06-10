#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOME_DIR="${HOME:-/home/qwer}"

source "$SCRIPT_DIR/lib/sanitize.sh"

DRY_RUN=false
VERBOSE=false
BACKUP_DIR="$SCRIPT_DIR/config"

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --dry-run)
                DRY_RUN=true
                echo "[DRY RUN] No files will be modified"
                ;;
            -v|--verbose)
                VERBOSE=true
                SANITIZE_VERBOSE=true
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            *)
                echo "Unknown option: $1"
                show_help
                exit 1
                ;;
        esac
        shift
    done
}

show_help() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

Backup opencode, oh-my-opencode, and openclaw configuration files.

Options:
  --dry-run    Show what would be done without making changes
  -v, --verbose  Enable verbose output
  -h, --help   Show this help message

Files backed up:
  - ~/.config/opencode/opencode.json (sanitized)
  - ~/.opencode/opencode.json (sanitized, if exists)
  - ~/.openclaw/openclaw.json (sanitized)
  - ~/.config/clawhub/config.json (sanitized)

Secrets removed:
  - API keys (apiKey, CONTEXT7_API_KEY)
  - Tokens (botToken, gateway token, perplexity apiKey)
EOF
}

log_info() {
    echo -e "${GREEN}[backup]${NC} $1"
}

log_verbose() {
    if [ "$VERBOSE" = true ]; then
        echo -e "${YELLOW}[backup]${NC} $1"
    fi
}

log_error() {
    echo -e "${RED}[backup ERROR]${NC} $1" >&2
}

create_directories() {
    log_verbose "Creating backup directory structure..."
    
    local dirs=(
        "$BACKUP_DIR/opencode"
        "$BACKUP_DIR/openclaw"
        "$BACKUP_DIR/clawhub"
    )
    
    for dir in "${dirs[@]}"; do
        if [ "$DRY_RUN" = false ]; then
            mkdir -p "$dir"
        fi
        log_verbose "Created: $dir"
    done
}

copy_file() {
    local src="$1"
    local dest="$2"
    local sanitize_type="${3:-generic}"
    
    if [ ! -f "$src" ]; then
        log_verbose "Skipping (not found): $src"
        return 0
    fi
    
    if [ "$DRY_RUN" = true ]; then
        log_verbose "Would copy: $src -> $dest"
        return 0
    fi
    
    mkdir -p "$(dirname "$dest")"
    
    case "$sanitize_type" in
        opencode)
            sanitize_opencode_config "$src"
            cp -p "$src" "$dest"
            ;;
        openclaw)
            sanitize_openclaw_config "$src"
            cp -p "$src" "$dest"
            ;;
        clawhub)
            sanitize_clawhub_config "$src"
            cp -p "$src" "$dest"
            ;;
        verbatim)
            cp -p "$src" "$dest"
            ;;
    esac
    
    log_verbose "Backed up: $src -> $dest"
}

verify_backup() {
    if [ "$DRY_RUN" = true ]; then
        return 0
    fi
    
    log_info "Verifying backup..."
    
    local errors=0
    local total_files=0
    
    while IFS= read -r -d '' file; do
        total_files=$((total_files + 1))
        
        if grep -qE '"(apiKey|CONTEXT7_API_KEY|botToken)": *"[a-zA-Z0-9_-]{10,}"' "$file" 2>/dev/null; then
            log_error "Secret detected in: $file"
            errors=$((errors + 1))
        fi
    done < <(find "$BACKUP_DIR" -type f -name "*.json" -print0 2>/dev/null)
    
    if [ $errors -gt 0 ]; then
        log_error "Verification FAILED: $errors files contain secrets"
        exit 1
    fi
    
    log_info "Verification passed: $total_files files backed up, no secrets detected"
}

main() {
    parse_args "$@"
    
    log_info "Starting backup..."
    log_verbose "Script directory: $SCRIPT_DIR"
    log_verbose "Home directory: $HOME_DIR"
    log_verbose "Backup directory: $BACKUP_DIR"
    
    create_directories
    
    if [ -f "$HOME_DIR/.config/opencode/opencode.json" ]; then
        log_info "Backing up ~/.config/opencode/opencode.json..."
        copy_file "$HOME_DIR/.config/opencode/opencode.json" \
                  "$BACKUP_DIR/opencode/config.json" \
                  "opencode"
    fi
    
    if [ -f "$HOME_DIR/.opencode/opencode.json" ]; then
        log_info "Backing up ~/.opencode/opencode.json..."
        copy_file "$HOME_DIR/.opencode/opencode.json" \
                  "$BACKUP_DIR/opencode/opencode-secondary.json" \
                  "opencode"
    fi
    
    if [ -f "$HOME_DIR/.openclaw/openclaw.json" ]; then
        log_info "Backing up ~/.openclaw/openclaw.json..."
        copy_file "$HOME_DIR/.openclaw/openclaw.json" \
                  "$BACKUP_DIR/openclaw/config.json" \
                  "openclaw"
    fi
    
    if [ -f "$HOME_DIR/.config/clawhub/config.json" ]; then
        log_info "Backing up ~/.config/clawhub/config.json..."
        copy_file "$HOME_DIR/.config/clawhub/config.json" \
                  "$BACKUP_DIR/clawhub/config.json" \
                  "clawhub"
    fi
    
    verify_backup
    
    local size=$(du -sh "$BACKUP_DIR" 2>/dev/null | cut -f1)
    log_info "Backup size: $size"
    log_info "Backup completed successfully!"
}

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

main "$@"

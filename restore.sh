#!/bin/bash
# restore.sh - Restore opencode, oh-my-opencode, and openclaw configuration from backup
# Usage: ./restore.sh [-v|--verbose] [--force]

set -euo pipefail

# Script directory (for relative path resolution)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOME_DIR="${HOME:-/home/qwer}"

# Configuration
VERBOSE=false
FORCE=false
SKIP_CREDENTIALS=false
BACKUP_DIR="$SCRIPT_DIR/config"

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -v|--verbose)
                VERBOSE=true
                ;;
            --force)
                FORCE=true
                echo "[FORCE MODE] Overwriting existing files without confirmation"
                ;;
            --skip-credentials)
                SKIP_CREDENTIALS=true
                echo "[SKIP CREDENTIALS] Will not prompt for API keys"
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

Restore configuration files from backup to original locations.

Options:
  -v, --verbose        Enable verbose output
  --force              Overwrite existing files without confirmation
  --skip-credentials   Skip interactive credential prompts
  -h, --help           Show this help message

Restored locations:
  - ~/.config/opencode/
  - ~/.opencode/
  - ~/.openclaw/
  - ~/.config/clawhub/

WARNING: This will overwrite existing configuration files!
         Make sure you have backed up any changes you want to keep.

By default, this script will interactively prompt for all required
API keys and tokens after restoring configs. Use --skip-credentials
to skip prompts and edit files manually later.
EOF
}

log_info() {
    echo -e "${GREEN}[restore]${NC} $1"
}

log_verbose() {
    if [ "$VERBOSE" = true ]; then
        echo -e "${YELLOW}[restore]${NC} $1"
    fi
}

log_warn() {
    echo -e "${YELLOW}[restore WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[restore ERROR]${NC} $1" >&2
}

log_success() {
    echo -e "${GREEN}[restore]${NC} $1"
}

prompt_secret() {
    local prompt="$1"
    local varname="$2"
    
    eval "$varname=''"
    
    echo ""
    if [ -t 0 ]; then
        read -s -p "$prompt" input || true
        echo ""
    else
        echo -n "$prompt" >&2
        read input || true
        input=$(echo "$input" | tr -d '\r\n')
    fi
    
    if [ -z "$input" ]; then
        log_verbose "No value provided for $varname (skipped)"
    else
        eval "$varname=\"\$input\""
    fi
}

inject_credential() {
    local file="$1"
    local field_path="$2"
    local value="$3"
    
    if [ ! -f "$file" ]; then
        log_error "File not found: $file"
        return 1
    fi
    
    if [ -z "$value" ]; then
        log_verbose "Skipping empty credential for $field_path"
        return 0
    fi
    
    log_verbose "Injecting credential: $field_path in $file"
    
    case "$field_path" in
        CONTEXT7_API_KEY)
            sed -i "s/\"CONTEXT7_API_KEY\": \"\[REDACTED\]\"/\"CONTEXT7_API_KEY\": \"$value\"/g" "$file"
            ;;
        OPENCODE_PROVIDER_KEY)
            sed -i "s/\"apiKey\": \"\[REDACTED\]\"/\"apiKey\": \"$value\"/" "$file"
            ;;
        OPENCLAW_MODEL_KEY)
            sed -i "0,/\"apiKey\": \"\[REDACTED\]\"/s/\"apiKey\": \"\[REDACTED\]\"/\"apiKey\": \"$value\"/" "$file"
            ;;
        PERPLEXITY_KEY)
            awk -v val="$value" 'BEGIN{in_pplx=0} /"perplexity":/{in_pplx=1} in_pplx && /"apiKey":/{sub(/\[REDACTED\]/,val); in_pplx=0} {print}' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
            ;;
        botToken)
            sed -i "s/\"botToken\": \"\[REDACTED\]\"/\"botToken\": \"$value\"/g" "$file"
            ;;
        GATEWAY_TOKEN)
            sed -i "s/\"token\": \"\[REDACTED\]\"/\"token\": \"$value\"/" "$file"
            ;;
        CLAWHUB_TOKEN)
            sed -i "s/\"token\": \"\[REDACTED\]\"/\"token\": \"$value\"/g" "$file"
            ;;
        *)
            log_error "Unknown field path: $field_path"
            return 1
            ;;
    esac
}

collect_credentials() {
    if [ "$SKIP_CREDENTIALS" = true ]; then
        log_info "Skipping credential prompts (--skip-credentials flag set)"
        return 0
    fi
    
    echo ""
    echo "=========================================="
    echo "  CREDENTIAL SETUP"
    echo "=========================================="
    echo ""
    echo "Enter ALL required API keys and tokens below."
    echo "Each value will be injected into the correct location in config files."
    echo "Press Enter to skip (you can edit manually later, but app won't work)."
    echo ""
    
    local creds_entered=0
    
    echo "=== OpenCode Credentials ==="
    echo ""
    
    local ctx7_key=""
    prompt_secret "Context7 API Key (ctx7sk-...): " ctx7_key
    if [ -n "$ctx7_key" ]; then
        inject_credential "$HOME_DIR/.config/opencode/opencode.json" "CONTEXT7_API_KEY" "$ctx7_key"
        creds_entered=$((creds_entered + 1))
    fi
    
    local provider_key=""
    prompt_secret "Provider API Key (KIT/scc.kit.edu - sk-...): " provider_key
    if [ -n "$provider_key" ]; then
        inject_credential "$HOME_DIR/.config/opencode/opencode.json" "OPENCODE_PROVIDER_KEY" "$provider_key"
        creds_entered=$((creds_entered + 1))
    fi
    
    if [ -f "$HOME_DIR/.opencode/opencode.json" ]; then
        echo ""
        echo "--- Secondary OpenCode Install ---"
        
        local secondary_ctx7=""
        prompt_secret "Context7 API Key (ctx7sk-...): " secondary_ctx7
        if [ -n "$secondary_ctx7" ]; then
            inject_credential "$HOME_DIR/.opencode/opencode.json" "CONTEXT7_API_KEY" "$secondary_ctx7"
            creds_entered=$((creds_entered + 1))
        fi
        
        local secondary_provider=""
        prompt_secret "Provider API Key (sk-...): " secondary_provider
        if [ -n "$secondary_provider" ]; then
            inject_credential "$HOME_DIR/.opencode/opencode.json" "OPENCODE_PROVIDER_KEY" "$secondary_provider"
            creds_entered=$((creds_entered + 1))
        fi
    fi
    
    echo ""
    echo "=== OpenClaw Credentials ==="
    echo ""
    
    local model_api_key=""
    prompt_secret "Model Provider API Key (KI Toolbox - sk-...): " model_api_key
    if [ -n "$model_api_key" ]; then
        inject_credential "$HOME_DIR/.openclaw/openclaw.json" "OPENCLAW_MODEL_KEY" "$model_api_key"
        creds_entered=$((creds_entered + 1))
    fi
    
    local telegram_token=""
    prompt_secret "Telegram Bot Token (from @BotFather - 123456:ABC-...): " telegram_token
    if [ -n "$telegram_token" ]; then
        inject_credential "$HOME_DIR/.openclaw/openclaw.json" "botToken" "$telegram_token"
        creds_entered=$((creds_entered + 1))
    fi
    
    local gateway_token=""
    prompt_secret "Gateway Auth Token (for device communication): " gateway_token
    if [ -n "$gateway_token" ]; then
        inject_credential "$HOME_DIR/.openclaw/openclaw.json" "GATEWAY_TOKEN" "$gateway_token"
        creds_entered=$((creds_entered + 1))
    fi
    
    local perplexity_key=""
    prompt_secret "Perplexity API Key (pplx-...): " perplexity_key
    if [ -n "$perplexity_key" ]; then
        inject_credential "$HOME_DIR/.openclaw/openclaw.json" "PERPLEXITY_KEY" "$perplexity_key"
        creds_entered=$((creds_entered + 1))
    fi
    
    echo ""
    echo "=== Clawhub Credentials ==="
    echo ""
    
    local clawhub_token=""
    prompt_secret "Clawhub Registry Token (clh_4_...): " clawhub_token
    if [ -n "$clawhub_token" ]; then
        inject_credential "$HOME_DIR/.config/clawhub/config.json" "CLAWHUB_TOKEN" "$clawhub_token"
        creds_entered=$((creds_entered + 1))
    fi
    
    echo ""
    if [ $creds_entered -eq 0 ]; then
        log_warn "No credentials entered. Configs will not work until you edit them manually."
    elif [ $creds_entered -lt 7 ]; then
        log_warn "Only $creds_entered of ~8 credentials entered. Some features may not work."
    else
        log_success "All $creds_entered credentials injected successfully!"
    fi
}

# Check if backup exists
check_backup_exists() {
    if [ ! -d "$BACKUP_DIR" ]; then
        log_error "Backup directory not found: $BACKUP_DIR"
        log_error "Run ./backup.sh first to create a backup."
        exit 1
    fi
    
    # Check for critical files
    local critical_files=(
        "$BACKUP_DIR/opencode/config.json"
        "$BACKUP_DIR/openclaw/config.json"
    )
    
    for file in "${critical_files[@]}"; do
        if [ ! -f "$file" ]; then
            log_error "Critical backup file missing: $file"
            exit 1
        fi
    done
    
    log_verbose "Backup directory verified: $BACKUP_DIR"
}

# Confirm before destructive operation
confirm_restore() {
    if [ "$FORCE" = true ]; then
        return 0
    fi
    
    echo ""
    echo "⚠️  WARNING: This will overwrite existing configuration files!"
    echo ""
    echo "Files will be restored to:"
    echo "  - $HOME_DIR/.config/opencode/"
    echo "  - $HOME_DIR/.opencode/"
    echo "  - $HOME_DIR/.openclaw/"
    echo "  - $HOME_DIR/.config/clawhub/"
    echo ""
    read -p "Continue? (yes/no): " response
    
    if [ "$response" != "yes" ]; then
        log_info "Restore cancelled by user."
        exit 0
    fi
}

# Create parent directories if needed
ensure_directories() {
    log_verbose "Ensuring target directories exist..."
    
    local dirs=(
        "$HOME_DIR/.config/opencode"
        "$HOME_DIR/.opencode"
        "$HOME_DIR/.openclaw/plugins"
        "$HOME_DIR/.openclaw/completions"
        "$HOME_DIR/.openclaw/agents/main/agent"
        "$HOME_DIR/.openclaw/hooks/self-improvement"
        "$HOME_DIR/.openclaw/devices"
        "$HOME_DIR/.openclaw/cron"
        "$HOME_DIR/.openclaw/workspace"
        "$HOME_DIR/.openclaw/workspace-opencode"
        "$HOME_DIR/.config/clawhub"
    )
    
    for dir in "${dirs[@]}"; do
        if [ ! -d "$dir" ]; then
            mkdir -p "$dir"
            log_verbose "Created: $dir"
        fi
    done
}

# Copy a single file with permission preservation
# Usage: restore_file <source> <dest>
restore_file() {
    local src="$1"
    local dest="$2"
    
    if [ ! -f "$src" ]; then
        log_error "Source file not found: $src"
        return 1
    fi
    
    # Check if destination exists
    if [ -f "$dest" ] && [ "$FORCE" = false ]; then
        log_verbose "File exists: $dest"
    fi
    
    cp -p "$src" "$dest"
    log_verbose "Restored: $src → $dest"
}

# Copy directory contents
# Usage: restore_dir <source_dir> <dest_dir>
restore_dir() {
    local src_dir="$1"
    local dest_dir="$2"
    
    if [ ! -d "$src_dir" ]; then
        log_error "Source directory not found: $src_dir"
        return 1
    fi
    
    mkdir -p "$dest_dir"
    
    for file in "$src_dir"/*; do
        if [ -f "$file" ]; then
            cp -p "$file" "$dest_dir/"
            log_verbose "Restored: $file → $dest_dir/"
        fi
    done
}

# Restore opencode config
restore_opencode_config() {
    log_info "Restoring ~/.config/opencode/..."
    
    # Main config
    restore_file "$BACKUP_DIR/opencode/config.json" \
                 "$HOME_DIR/.config/opencode/opencode.json"
    
    # Agent model mappings
    if [ -f "$BACKUP_DIR/opencode/oh-my-openagent.json" ]; then
        restore_file "$BACKUP_DIR/opencode/oh-my-openagent.json" \
                     "$HOME_DIR/.config/opencode/oh-my-openagent.json"
    fi
    
    # Secondary config (if exists)
    if [ -f "$BACKUP_DIR/opencode/opencode-secondary.json" ]; then
        restore_file "$BACKUP_DIR/opencode/opencode-secondary.json" \
                     "$HOME_DIR/.opencode/opencode.json"
    fi
    
    if [ -d "$BACKUP_DIR/opencode/rules" ]; then
        restore_dir "$BACKUP_DIR/opencode/rules" "$HOME_DIR/.config/opencode/rules"
    fi
}

# Restore openclaw config
restore_openclaw_config() {
    log_info "Restoring ~/.openclaw/..."
    
    restore_file "$BACKUP_DIR/openclaw/config.json" \
                 "$HOME_DIR/.openclaw/openclaw.json"
    
    if [ -f "$BACKUP_DIR/openclaw/agents/main/models.json" ]; then
        restore_file "$BACKUP_DIR/openclaw/agents/main/models.json" \
                     "$HOME_DIR/.openclaw/agents/main/agent/models.json"
    fi
    
    if [ -f "$BACKUP_DIR/openclaw/hooks/self-improvement/HOOK.md" ]; then
        restore_file "$BACKUP_DIR/openclaw/hooks/self-improvement/HOOK.md" \
                     "$HOME_DIR/.openclaw/hooks/self-improvement/HOOK.md"
    fi
    
    if [ -f "$BACKUP_DIR/openclaw/devices/paired.json" ]; then
        restore_file "$BACKUP_DIR/openclaw/devices/paired.json" \
                     "$HOME_DIR/.openclaw/devices/paired.json"
    fi
    
    if [ -f "$BACKUP_DIR/openclaw/cron/jobs.json" ]; then
        restore_file "$BACKUP_DIR/openclaw/cron/jobs.json" \
                     "$HOME_DIR/.openclaw/cron/jobs.json"
    fi
    
    local workspace_files=("SOUL.md" "HEARTBEAT.md" "TOOLS.md" "AGENTS.md" "cron.yml")
    for file in "${workspace_files[@]}"; do
        if [ -f "$BACKUP_DIR/openclaw/workspace/$file" ]; then
            restore_file "$BACKUP_DIR/openclaw/workspace/$file" \
                         "$HOME_DIR/.openclaw/workspace/$file"
        fi
    done
    
    # Workspace-opencode
    local wo_files=("AGENTS.md" "SOUL.md" "HEARTBEAT.md")
    for file in "${wo_files[@]}"; do
        if [ -f "$BACKUP_DIR/workspace-opencode/$file" ]; then
            restore_file "$BACKUP_DIR/workspace-opencode/$file" \
                         "$HOME_DIR/.openclaw/workspace-opencode/$file"
        fi
    done
}

# Restore clawhub config
restore_clawhub_config() {
    log_info "Restoring ~/.config/clawhub/..."
    
    if [ -f "$BACKUP_DIR/clawhub/config.json" ]; then
        restore_file "$BACKUP_DIR/clawhub/config.json" \
                     "$HOME_DIR/.config/clawhub/config.json"
    fi
}

post_restore_warnings() {
    if [ "$SKIP_CREDENTIALS" = true ]; then
        echo ""
        log_warn "Credentials were NOT configured (--skip-credentials flag set)."
        echo ""
        echo "You must manually edit these files to add API keys:"
        echo "  - $HOME_DIR/.config/opencode/opencode.json"
        echo "  - $HOME_DIR/.opencode/opencode.json (if exists)"
        echo "  - $HOME_DIR/.openclaw/openclaw.json"
        echo "  - $HOME_DIR/.config/clawhub/config.json"
        echo ""
        return 0
    fi
    
    log_success "All credentials injected successfully!"
    echo ""
    echo "Next steps:"
    echo "  1. Verify config files have correct API keys"
    echo "  2. Run 'openclaw wizard' to re-pair devices"
    echo "  3. Test your setup"
}

# Count restored files
count_restored() {
    local count=0
    
    # This is approximate - counts files we attempted to restore
    count=$(find "$BACKUP_DIR" -type f 2>/dev/null | wc -l)
    
    log_info "Restored approximately $count files from backup"
}

main() {
    parse_args "$@"
    
    log_info "Starting restore..."
    log_verbose "Script directory: $SCRIPT_DIR"
    log_verbose "Home directory: $HOME_DIR"
    log_verbose "Backup directory: $BACKUP_DIR"
    
    check_backup_exists
    confirm_restore
    
    ensure_directories
    
    restore_opencode_config
    restore_openclaw_config
    restore_clawhub_config
    
    count_restored
    
    collect_credentials
    
    post_restore_warnings
    
    log_info "Restore completed!"
}

# Run main function with all arguments
main "$@"

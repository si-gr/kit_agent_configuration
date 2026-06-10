#!/bin/bash
# sanitize.sh - Secret sanitization functions for config backup
# Source this file: source lib/sanitize.sh

set -euo pipefail

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Verbose mode flag (set by caller)
SANITIZE_VERBOSE=${SANITIZE_VERBOSE:-false}

log_verbose() {
    if [ "$SANITIZE_VERBOSE" = true ]; then
        echo -e "${YELLOW}[sanitize]${NC} $1"
    fi
}

log_error() {
    echo -e "${RED}[sanitize ERROR]${NC} $1" >&2
}

log_success() {
    echo -e "${GREEN}[sanitize]${NC} $1"
}

# Sanitize API keys (sk-*, pplx-*, etc.)
# Pattern: "apiKey": "value" → "apiKey": "[REDACTED]"
sanitize_apiKey() {
    local file="$1"
    log_verbose "Sanitizing apiKey fields in $file"
    
    # Match apiKey with any string value
    sed -i -E 's/"apiKey"[[:space:]]*:[[:space:]]*"[^"]+"/"apiKey": "[REDACTED]"/g' "$file"
}

# Sanitize Context7 API key
# Pattern: "CONTEXT7_API_KEY": "ctx7sk-*" → "CONTEXT7_API_KEY": "[REDACTED]"
sanitize_ctx7Key() {
    local file="$1"
    log_verbose "Sanitizing CONTEXT7_API_KEY fields in $file"
    
    sed -i -E 's/"CONTEXT7_API_KEY"[[:space:]]*:[[:space:]]*"[^"]+"/"CONTEXT7_API_KEY": "[REDACTED]"/g' "$file"
}

# Sanitize generic tokens (clh_4_*, gateway tokens, socket tokens, etc.)
# Pattern: "token": "value" → "token": "[REDACTED]"
# Special handling for devices/paired.json - preserve deviceId, redact tokens
sanitize_token() {
    local file="$1"
    local context="${2:-generic}"
    log_verbose "Sanitizing token fields in $file (context: $context)"
    
    if [ "$context" = "paired_devices" ]; then
        # For paired.json: preserve deviceId and metadata, redact tokens and keys
        # This is more complex - we need to redact specific nested fields
        sanitize_paired_devices "$file"
    else
        # Generic token sanitization
        sed -i -E 's/"token"[[:space:]]*:[[:space:]]*"[^"]+"/"token": "[REDACTED]"/g' "$file"
    fi
}

# Special sanitization for devices/paired.json
# Preserves: deviceId, platform, clientId, clientMode, role, roles, scopes, approvedScopes
# Redacts: tokens, publicKey, privateKey
sanitize_paired_devices() {
    local file="$1"
    log_verbose "Sanitizing paired devices file: $file"
    
    # Create temp file for processing
    local tmpfile=$(mktemp)
    
    # Use a more sophisticated approach with multiple sed passes
    # Pass 1: Redact publicKey at top level of each device entry
    sed -E 's/"publicKey"[[:space:]]*:[[:space:]]*"[^"]+"/"publicKey": "[REDACTED]"/g' "$file" > "$tmpfile"
    
    # Pass 2: Redact tokens within each device (nested under each deviceId)
    # This handles the tokens.operator.token pattern
    sed -i -E 's/"token"[[:space:]]*:[[:space:]]*"[^"]+"/"token": "[REDACTED]"/g' "$tmpfile"
    
    # Move sanitized content back
    mv "$tmpfile" "$file"
}

# Sanitize botToken (Telegram bot tokens)
# Pattern: "botToken": "123456:ABC-DEF1234ghIkl-zyx57W2v1u123ew11" → "botToken": "[REDACTED]"
sanitize_botToken() {
    local file="$1"
    log_verbose "Sanitizing botToken fields in $file"
    
    sed -i -E 's/"botToken"[[:space:]]*:[[:space:]]*"[^"]+"/"botToken": "[REDACTED]"/g' "$file"
}

# Sanitize PEM private keys
# Pattern: "privateKeyPem": "-----BEGIN PRIVATE KEY-----\n..." → "privateKeyPem": "[REDACTED]"
sanitize_privateKeyPem() {
    local file="$1"
    log_verbose "Sanitizing privateKeyPem fields in $file"
    
    # PEM keys span multiple lines in JSON they're escaped with \n
    sed -i -E 's/"privateKeyPem"[[:space:]]*:[[:space:]]*"[^"]+"/"privateKeyPem": "[REDACTED]"/g' "$file"
}

# Sanitize PEM public keys (when sensitive, e.g., in device identity files)
sanitize_publicKeyPem() {
    local file="$1"
    log_verbose "Sanitizing publicKeyPem fields in $file"
    
    sed -i -E 's/"publicKeyPem"[[:space:]]*:[[:space:]]*"[^"]+"/"publicKeyPem": "[REDACTED]"/g' "$file"
}

# Sanitize socket tokens
sanitize_socketToken() {
    local file="$1"
    log_verbose "Sanitizing socketToken fields in $file"
    
    sed -i -E 's/"socketToken"[[:space:]]*:[[:space:]]*"[^"]+"/"socketToken": "[REDACTED]"/g' "$file"
}

# Comprehensive sanitization for openclaw.json
# Handles: botToken, gateway token, perplexity apiKey, socket tokens, model provider apiKeys
sanitize_openclaw_config() {
    local file="$1"
    log_verbose "Running comprehensive openclaw sanitization on $file"
    
    sanitize_apiKey "$file"
    sanitize_botToken "$file"
    sanitize_token "$file"
    sanitize_socketToken "$file"
    
    # Additional openclaw-specific patterns
    
    # Gateway auth token
    sed -i -E 's/"gatewayToken"[[:space:]]*:[[:space:]]*"[^"]+"/"gatewayToken": "[REDACTED]"/g' "$file"
    
    # Perplexity API key (nested in plugins.entries.perplexity.config.webSearch.apiKey)
    # Already handled by sanitize_apiKey, but ensure it's caught
    log_verbose "  - Perplexity API keys sanitized via sanitize_apiKey"
}

# Comprehensive sanitization for opencode config
# Handles: apiKey, CONTEXT7_API_KEY
sanitize_opencode_config() {
    local file="$1"
    log_verbose "Running comprehensive opencode sanitization on $file"
    
    sanitize_apiKey "$file"
    sanitize_ctx7Key "$file"
}

# Comprehensive sanitization for clawhub config
# Handles: token
sanitize_clawhub_config() {
    local file="$1"
    log_verbose "Running comprehensive clawhub sanitization on $file"
    
    sanitize_token "$file"
}

# Full sanitization pipeline for a file based on its type
# Usage: sanitize_file <filepath> <filetype>
# filetypes: opencode, openclaw, clawhub, paired_devices, generic
sanitize_file() {
    local file="$1"
    local filetype="${2:-generic}"
    
    if [ ! -f "$file" ]; then
        log_error "File not found: $file"
        return 1
    fi
    
    log_verbose "Sanitizing $file as type: $filetype"
    
    case "$filetype" in
        opencode)
            sanitize_opencode_config "$file"
            ;;
        openclaw)
            sanitize_openclaw_config "$file"
            ;;
        clawhub)
            sanitize_clawhub_config "$file"
            ;;
        paired_devices)
            sanitize_token "$file" "paired_devices"
            ;;
        generic)
            sanitize_apiKey "$file"
            sanitize_token "$file"
            ;;
        *)
            log_error "Unknown filetype: $filetype"
            return 1
            ;;
    esac
    
    log_success "Sanitized: $file"
}

# Verify sanitization - check if file still contains secrets
# Returns 0 if clean, 1 if secrets found
verify_sanitization() {
    local file="$1"
    local patterns=(
        'sk-[a-zA-Z0-9]+'
        'ctx7sk-[a-zA-Z0-9-]+'
        'clh_4_[a-zA-Z0-9-]+'
        'pplx-[a-zA-Z0-9]+'
        '[0-9]{9}:[A-Za-z0-9_-]{35}'  # Telegram bot token pattern
    )
    
    local found_secrets=false
    
    for pattern in "${patterns[@]}"; do
        if grep -qE "$pattern" "$file" 2>/dev/null; then
            log_error "Potential secret found in $file (pattern: $pattern)"
            found_secrets=true
        fi
    done
    
    if [ "$found_secrets" = true ]; then
        return 1
    fi
    
    log_success "Verification passed: $file"
    return 0
}

# Export functions for use in subshells
export -f sanitize_apiKey
export -f sanitize_ctx7Key
export -f sanitize_token
export -f sanitize_botToken
export -f sanitize_privateKeyPem
export -f sanitize_publicKeyPem
export -f sanitize_socketToken
export -f sanitize_openclaw_config
export -f sanitize_opencode_config
export -f sanitize_clawhub_config
export -f sanitize_file
export -f verify_sanitization
export -f log_verbose
export -f log_error
export -f log_success

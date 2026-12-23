#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

CURRENT_USER="$(whoami || true)"
CURRENT_HOST="$(hostname -s || true)"

FOUND_ISSUES=0

scan_pattern() {
    local label="$1"
    local regex="$2"
    local matches

    matches="$(grep -rnEI \
        --exclude-dir=.git \
        --exclude-dir=.build \
        --exclude-dir=.swiftpm \
        --exclude-dir=dist \
        --exclude-dir=.agents \
        --exclude-dir=.claude \
        --exclude-dir=.cursor \
        --exclude-dir=xcuserdata \
        --exclude=privacy_check.sh \
        -- "${regex}" "${REPO_ROOT}" || true)"

    if [[ -n "${matches}" ]]; then
        echo "[FAIL] ${label}:"
        echo "${matches}"
        FOUND_ISSUES=1
    fi
}

scan_fixed() {
    local label="$1"
    local needle="$2"
    local matches

    if [[ -z "${needle}" || "${#needle}" -lt 4 ]]; then
        return
    fi

    matches="$(grep -rnFI \
        --exclude-dir=.git \
        --exclude-dir=.build \
        --exclude-dir=.swiftpm \
        --exclude-dir=dist \
        --exclude-dir=.agents \
        --exclude-dir=.claude \
        --exclude-dir=.cursor \
        --exclude-dir=xcuserdata \
        --exclude=privacy_check.sh \
        -- "${needle}" "${REPO_ROOT}" || true)"

    if [[ -n "${matches}" ]]; then
        echo "[FAIL] ${label}:"
        echo "${matches}"
        FOUND_ISSUES=1
    fi
}

scan_pattern "Hardcoded home path (/Users/... or /home/...)" '/(Users|home)/[A-Za-z0-9._-]+'
scan_pattern "Apple Developer Team ID key (DEVELOPMENT_TEAM)" 'DEVELOPMENT_TEAM'
scan_pattern "Email address" '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
scan_fixed "Local username (from whoami)" "${CURRENT_USER}"
scan_fixed "Local hostname (from hostname -s)" "${CURRENT_HOST}"

if [[ "${FOUND_ISSUES}" -ne 0 ]]; then
    echo ""
    echo "Privacy check FAILED. Remove the flagged items above."
    exit 1
fi

echo "Privacy check PASSED: no PII or local identifiers found."
exit 0

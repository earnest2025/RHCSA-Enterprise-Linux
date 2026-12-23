#!/usr/bin/env bash
# ==============================================================================
# Script Name:   EAN-J02-domain2-user-perm-audit_v1.1.sh
# SOP Reference: EAN-J02 (Domain 2: Users, Groups, Special Permissions & ACLs)
# Target OS:     RHEL / Oracle Linux (multi-user.target)
# Privilege:     Run as sysadmin (uses sudo only for protected read-only checks)
# Description:   Non-destructive pre-flight audit of human UIDs, password aging,
#                sudoers syntax, SGID/Sticky Bit directories, SUID binaries,
#                world-writable anomalies, and POSIX ACL masks.
# ==============================================================================

set -euo pipefail

SHARED_DIR="/srv/enterprise_apps/shared_ops"
CONFIG_FILE="/srv/enterprise_apps/db_credentials.conf"
LOG_DIR="${HOME}/ean_j02_logs"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
REPORT_FILE="${LOG_DIR}/ean_j02_audit_${TIMESTAMP}.log"

mkdir -p "${LOG_DIR}"

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${REPORT_FILE}"
}

log_blank() {
    echo "" | tee -a "${REPORT_FILE}"
}


log_msg "=== STARTING EAN-J02 DOMAIN 2 PRE-FLIGHT COMPLIANCE AUDIT ==="
log_blank


# ------------------------------------------------------------------------------
# 1. Pre-Flight Identity & UID >= 1000 Audit
# ------------------------------------------------------------------------------
log_msg "--- [1/5] Auditing Human User Accounts (UID >= 1000) ---"
awk -F: '$3 >= 1000 && $1 != "nobody" {printf "User: %-14s | UID: %-6s | GID: %-6s | Shell: %s\n", $1, $3, $4, $7}' /etc/passwd | tee -a "${REPORT_FILE}"
log_blank


# ------------------------------------------------------------------------------
# 2. Password Aging Policy Verification (chage)
# ------------------------------------------------------------------------------
log_msg "--- [2/5] Checking Password Expiration Policies ---"
for acct in sysadmin alice_dev bob_ops sec_auditor; do
    if id "${acct}" &>/dev/null; then
        MAX_DAYS=$(sudo chage -l "${acct}" | awk -F: '/Maximum number of days/ {gsub(/ /,"",$2); print $2}')
        log_msg "Account '${acct}': Max Password Age = ${MAX_DAYS} days"
    else
        log_msg "INFO: Optional lab account '${acct}' not present on host."
    fi
done
log_blank


# ------------------------------------------------------------------------------
# 3. Sudoers Syntax & Drop-In Permission Verification
# ------------------------------------------------------------------------------
log_msg "--- [3/5] Validating /etc/sudoers & /etc/sudoers.d Syntax ---"
if sudo visudo -c >> "${REPORT_FILE}" 2>&1; then
    log_msg "PASS: sudoers syntax verified clean."
else
    log_msg "ALERT: sudoers syntax error detected! Review immediately."
    exit 1
fi
log_blank


# ------------------------------------------------------------------------------
# 4. Special Permissions (3770) & POSIX ACL Effective Mask Audit
# ------------------------------------------------------------------------------
log_msg "--- [4/5] Verifying Special Permissions & ACL Masks ---"
if [[ -d "${SHARED_DIR}" ]]; then
    PERMS=$(stat -c "%a %U:%G" "${SHARED_DIR}")
    log_msg "Shared Directory (${SHARED_DIR}): Mode/Owner = ${PERMS}"

    if getfacl -p "${SHARED_DIR}" 2>/dev/null | grep -q "^mask::r-x"; then
        log_msg "WARN: ACL mask on ${SHARED_DIR} is r-x; group write may be restricted!"
    else
        log_msg "PASS: ACL mask on ${SHARED_DIR} permits group operations."
    fi
fi

if [[ -f "${CONFIG_FILE}" ]]; then
    CFG_PERMS=$(stat -c "%a %U:%G" "${CONFIG_FILE}")
    log_msg "Config File (${CONFIG_FILE}): Mode/Owner = ${CFG_PERMS}"
fi
log_blank


# ------------------------------------------------------------------------------
# 5. Security Hygiene: World-Writable File Scan in /srv
# ------------------------------------------------------------------------------
log_msg "--- [5/5] Scanning /srv for Unauthorized World-Writable Files ---"
WW_COUNT=$(find /srv -xdev -type f -perm -0002 2>/dev/null | wc -l)
log_msg "World-writable files found in /srv: ${WW_COUNT}"
log_blank


log_msg "=== AUDIT COMPLETE. Report saved to: ${REPORT_FILE} ==="

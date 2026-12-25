#!/usr/bin/env bash
# ==============================================================================
# Script Name:   08-EAN-J04-domain4-boot-tuned-audit_v1.0.sh
# SOP Reference: EAN-J04 (Domain 4: Boot Process, GRUB2, Systemd Targets & tuned)
# Target OS:     RHEL / Oracle Linux (multi-user.target)
# Privilege:     Run as sysadmin (uses sudo for protected grubby/SELinux checks)
# Description:   Non-destructive post-reboot compliance audit verifying default
#                target, active kernel cmdline args, GRUB timeout, tuned daemon
#                persistence, and SELinux enforcing state after boot recovery.
# ==============================================================================

set -euo pipefail

LOG_DIR="${HOME}/ean_j04_logs"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
REPORT_FILE="${LOG_DIR}/ean_j04_audit_${TIMESTAMP}.log"

mkdir -p "${LOG_DIR}"

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${REPORT_FILE}"
}

log_blank() {
    echo "" | tee -a "${REPORT_FILE}"
}

log_msg "=== STARTING EAN-J04 DOMAIN 4 POST-REBOOT COMPLIANCE AUDIT ==="
log_blank

# ------------------------------------------------------------------------------
# 1. Verify Default Systemd Target
# ------------------------------------------------------------------------------
log_msg "--- [1/5] Checking Default Systemd Target ---"
DEF_TARGET=$(systemctl get-default)
if [[ "${DEF_TARGET}" == "multi-user.target" ]]; then
    log_msg "PASS: Default target is multi-user.target."
else
    log_msg "WARN: Default target is ${DEF_TARGET} (expected multi-user.target)."
fi
log_blank

# ------------------------------------------------------------------------------
# 2. Verify Running Kernel Boot Parameters (/proc/cmdline)
# ------------------------------------------------------------------------------
log_msg "--- [2/5] Checking Active Kernel Boot Parameters ---"
CMDLINE=$(cat /proc/cmdline)
log_msg "Active /proc/cmdline: ${CMDLINE}"
if echo "${CMDLINE}" | grep -qw "audit=1"; then
    log_msg "PASS: Kernel parameter 'audit=1' persisted across reboot."
else
    log_msg "ALERT: Kernel parameter 'audit=1' missing from /proc/cmdline!"
fi
log_blank

# ------------------------------------------------------------------------------
# 3. Verify GRUB2 Configuration & Default Kernel Entry
# ------------------------------------------------------------------------------
log_msg "--- [3/5] Checking GRUB2 Timeout & Default BLS Kernel ---"
GRUB_TO=$(grep "^GRUB_TIMEOUT=" /etc/default/grub || echo "NOT_SET")
DEF_KERN=$(sudo grubby --default-kernel)
log_msg "GRUB Setting: ${GRUB_TO} | Default Kernel: ${DEF_KERN}"
log_blank

# ------------------------------------------------------------------------------
# 4. Verify tuned Service Persistence & Active Profile
# ------------------------------------------------------------------------------
log_msg "--- [4/5] Checking tuned Service & Active Tuning Profile ---"
TUNED_ENABLED=$(systemctl is-enabled tuned 2>/dev/null || echo "disabled")
TUNED_ACTIVE=$(systemctl is-active tuned 2>/dev/null || echo "inactive")
TUNED_PROF=$(tuned-adm active 2>/dev/null || echo "unknown")
log_msg "tuned Service: enabled=${TUNED_ENABLED}, active=${TUNED_ACTIVE}"
log_msg "Profile Status: ${TUNED_PROF}"
log_blank

# ------------------------------------------------------------------------------
# 5. Verify SELinux Enforcing State (Post-Recovery Integrity Check)
# ------------------------------------------------------------------------------
log_msg "--- [5/5] Checking SELinux Mode After Boot / Password Recovery ---"
SE_MODE=$(getenforce)
if [[ "${SE_MODE}" == "Enforcing" ]]; then
    log_msg "PASS: SELinux is Enforcing (/.autorelabel integrity intact)."
else
    log_msg "ALERT: SELinux is ${SE_MODE} (expected Enforcing)!"
fi
log_blank

log_msg "=== AUDIT COMPLETE. Report saved to: ${REPORT_FILE} ==="

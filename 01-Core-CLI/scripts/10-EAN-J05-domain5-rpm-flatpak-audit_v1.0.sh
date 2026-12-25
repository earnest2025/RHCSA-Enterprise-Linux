#!/usr/bin/env bash
# ==============================================================================
# Script Name:   10-EAN-J05-domain5-rpm-flatpak-audit_v1.0.sh
# SOP Reference: EAN-J05 (Domain 5: Software Package & Repository Management)
# Target OS:     RHEL 9 / RHEL 10 / Oracle Linux
# Privilege:     Run as sysadmin (read-only verification)
# Description:   Non-destructive post-reboot compliance audit verifying active
#                DNF repositories, RPM database health, GPG enforcement on
#                vendor repos, and system-wide Flatpak remotes/applications.
# ==============================================================================

set -euo pipefail

LOG_DIR="${HOME}/ean_j05_logs"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
REPORT_FILE="${LOG_DIR}/ean_j05_audit_${TIMESTAMP}.log"

mkdir -p "${LOG_DIR}"

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${REPORT_FILE}"
}

log_blank() {
    echo "" | tee -a "${REPORT_FILE}"
}

log_msg "=== STARTING EAN-J05 DOMAIN 5 POST-REBOOT COMPLIANCE AUDIT ==="
log_blank

# ------------------------------------------------------------------------------
# 1. Verify Enabled DNF / RPM Repositories
# ------------------------------------------------------------------------------
log_msg "--- [1/4] Auditing Enabled RPM Repositories (dnf repolist) ---"
dnf repolist | tee -a "${REPORT_FILE}"
if dnf repolist | grep -q "ean-enterprise-local"; then
    log_msg "PASS: Custom RPM repository 'ean-enterprise-local' persisted across reboot."
else
    log_msg "ALERT: Custom RPM repository 'ean-enterprise-local' is missing!"
fi
log_blank

# ------------------------------------------------------------------------------
# 2. Audit GPG Signature Enforcement Across Vendor .repo Files
# ------------------------------------------------------------------------------
log_msg "--- [2/4] Auditing gpgcheck=1 on Vendor Repositories ---"
UNPROTECTED=$(grep -rn "gpgcheck=0" /etc/yum.repos.d/ | grep -v "ean-enterprise-local.repo" || true)
if [[ -z "${UNPROTECTED}" ]]; then
    log_msg "PASS: All vendor repositories enforce gpgcheck=1."
else
    log_msg "WARN: Found gpgcheck=0 in non-lab repo files:"
    echo "${UNPROTECTED}" | tee -a "${REPORT_FILE}"
fi
log_blank

# ------------------------------------------------------------------------------
# 3. Verify System-Wide Flatpak Remotes (--system)
# ------------------------------------------------------------------------------
log_msg "--- [3/4] Auditing System-Wide Flatpak Remotes ---"
flatpak remotes --system --show-details | tee -a "${REPORT_FILE}"
if flatpak remotes --system --columns=name | grep -qx "ean-local-flatpak"; then
    log_msg "PASS: System-wide Flatpak remote 'ean-local-flatpak' persisted across reboot."
else
    log_msg "ALERT: System-wide Flatpak remote 'ean-local-flatpak' not found!"
fi
log_blank

# ------------------------------------------------------------------------------
# 4. List Installed System Flatpak Applications & Runtimes
# ------------------------------------------------------------------------------
log_msg "--- [4/4] Listing Installed System Flatpak Packages ---"
flatpak list --system | tee -a "${REPORT_FILE}"
log_blank

log_msg "=== AUDIT COMPLETE. Report saved to: ${REPORT_FILE} ==="

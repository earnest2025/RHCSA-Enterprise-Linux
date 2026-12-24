#!/usr/bin/env bash
# ==============================================================================
# Script Name:   EAN-J03-domain3-storage-lvm-audit_v1.0.sh
# SOP Reference: EAN-J03 (Domain 3: GPT Storage, File Systems, LVM, Swap & autofs)
# Target OS:     RHEL / Oracle Linux (multi-user.target)
# Privilege:     Run as sysadmin (uses sudo only for read-only LVM/fstab checks)
# ==============================================================================

set -euo pipefail

LOG_DIR="${HOME}/ean_j03_logs"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
REPORT_FILE="${LOG_DIR}/ean_j03_audit_${TIMESTAMP}.log"

mkdir -p "${LOG_DIR}"

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${REPORT_FILE}"
}

log_blank() {
    echo "" | tee -a "${REPORT_FILE}"
}

log_msg "=== STARTING EAN-J03 DOMAIN 3 STORAGE, LVM & AUTOFS AUDIT ==="
log_blank

# ------------------------------------------------------------------------------
# 1. Pre-Flight /etc/fstab Dry-Run Verification (mount -a --fake)
# ------------------------------------------------------------------------------
log_msg "--- [1/5] Validating /etc/fstab Syntax via mount -a --fake ---"
if sudo mount -a --fake >> "${REPORT_FILE}" 2>&1; then
    log_msg "PASS: /etc/fstab entries parsed cleanly with zero syntax errors."
else
    log_msg "ALERT: /etc/fstab validation failed! Review /etc/fstab immediately."
    exit 1
fi
log_blank

# ------------------------------------------------------------------------------
# 2. Persistent Local & LVM Mount Verification (XFS, ext4, VFAT)
# ------------------------------------------------------------------------------
log_msg "--- [2/5] Checking Mounted Lab File Systems ---"
for mnt in /mnt/data_xfs /mnt/data_ext4 /mnt/data_vfat /mnt/lvm_app /mnt/lvm_logs; do
    if mountpoint -q "${mnt}"; then
        FSTYPE=$(findmnt -n -o FSTYPE "${mnt}")
        SIZE=$(findmnt -n -o SIZE "${mnt}")
        log_msg "PASS: ${mnt} is mounted (Type: ${FSTYPE}, Size: ${SIZE})"
    else
        log_msg "WARN: ${mnt} is NOT currently mounted."
    fi
done
log_blank

# ------------------------------------------------------------------------------
# 3. LVM Volume Group & Logical Volume Health
# ------------------------------------------------------------------------------
log_msg "--- [3/5] Auditing Volume Group 'vg_enterprise' & Logical Volumes ---"
if sudo vgs vg_enterprise &>/dev/null; then
    sudo vgs --noheadings -o vg_name,vg_size,vg_free vg_enterprise | awk '{printf "VG: %s | Total: %s | Free: %s\n", $1, $2, $3}' | tee -a "${REPORT_FILE}"
    sudo lvs --noheadings -o lv_name,vg_name,lv_size,lv_attr vg_enterprise | awk '{printf "LV: %-14s | VG: %-14s | Size: %-8s | Attr: %s\n", $1, $2, $3, $4}' | tee -a "${REPORT_FILE}"
else
    log_msg "INFO: Volume group 'vg_enterprise' not present on host."
fi
log_blank

# ------------------------------------------------------------------------------
# 4. Active Swap Verification
# ------------------------------------------------------------------------------
log_msg "--- [4/5] Verifying Active Swap Devices ---"
swapon --show | tee -a "${REPORT_FILE}"
log_blank

# ------------------------------------------------------------------------------
# 5. autofs Service & On-Demand NFS Mount Verification
# ------------------------------------------------------------------------------
log_msg "--- [5/5] Checking autofs Service & On-Demand NFS Reachability ---"
if systemctl is-active --quiet autofs && systemctl is-enabled --quiet autofs; then
    log_msg "PASS: autofs.service is active and enabled at boot."
else
    log_msg "WARN: autofs.service is not active/enabled."
fi

if [[ -f /mnt/autofs_shares/engineering/release_notes.txt ]]; then
    log_msg "PASS: On-demand autofs mount triggered and verified (/mnt/autofs_shares/engineering)."
else
    log_msg "INFO: /mnt/autofs_shares/engineering not accessible or node2 NFS offline."
fi
log_blank

log_msg "=== AUDIT COMPLETE. Report saved to: ${REPORT_FILE} ==="

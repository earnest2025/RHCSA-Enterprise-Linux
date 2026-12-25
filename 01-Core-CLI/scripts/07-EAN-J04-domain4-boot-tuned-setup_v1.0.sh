#!/usr/bin/env bash
# ==============================================================================
# Script Name:   07-EAN-J04-domain4-boot-tuned-setup_v1.0.sh
# SOP Reference: EAN-J04 (Domain 4: Boot Process, GRUB2, Systemd Targets & tuned)
# Target OS:     RHEL / Oracle Linux (multi-user.target)
# Privilege:     Run as sysadmin (escalates via sudo for bootloader/system edits)
# Description:   Idempotent setup for Domain 4: backs up /etc/default/grub, sets
#                multi-user.target default, configures GRUB_TIMEOUT=5, appends
#                audit=1 via grubby, and enables tuned with virtual-guest/rec.
# ==============================================================================

set -euo pipefail

BACKUP_DIR="/var/backups/ean_j04_preflight"
LOG_DIR="${HOME}/ean_j04_logs"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
LOG_FILE="${LOG_DIR}/ean_j04_setup_${TIMESTAMP}.log"

mkdir -p "${LOG_DIR}"

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${LOG_FILE}"
}

log_blank() {
    echo "" | tee -a "${LOG_FILE}"
}

log_msg "=== STARTING EAN-J04 DOMAIN 4 SETUP (BOOT, GRUB2, TARGETS & TUNED) ==="
log_blank

# ------------------------------------------------------------------------------
# 1. Pre-Flight Backup of GRUB2 & Current Boot State
# ------------------------------------------------------------------------------
log_msg "--- [1/4] Creating Pre-Flight Backups in ${BACKUP_DIR} ---"
sudo mkdir -p "${BACKUP_DIR}"
sudo chmod 700 "${BACKUP_DIR}"
sudo cp -p /etc/default/grub "${BACKUP_DIR}/grub_${TIMESTAMP}.bak"
sudo grubby --info=DEFAULT | sudo tee "${BACKUP_DIR}/grubby_default_${TIMESTAMP}.txt" > /dev/null
log_msg "PASS: Backup of /etc/default/grub and default kernel saved."
log_blank

# ------------------------------------------------------------------------------
# 2. Enforce Persistent multi-user.target Boot Mode
# ------------------------------------------------------------------------------
log_msg "--- [2/4] Setting Persistent Default Systemd Target ---"
sudo systemctl set-default multi-user.target >> "${LOG_FILE}" 2>&1
CURRENT_DEFAULT=$(systemctl get-default)
log_msg "PASS: Default systemd target verified as: ${CURRENT_DEFAULT}"
log_blank

# ------------------------------------------------------------------------------
# 3. Configure GRUB2 Timeout & Kernel Boot Parameters via grubby
# ------------------------------------------------------------------------------
log_msg "--- [3/4] Configuring GRUB_TIMEOUT=5 and Kernel Parameter (audit=1) ---"
sudo sed -i.bak 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=5/' /etc/default/grub
sudo grub2-mkconfig -o /boot/grub2/grub.cfg >> "${LOG_FILE}" 2>&1
sudo grubby --update-kernel=ALL --args="audit=1"
log_msg "PASS: GRUB2 menu regenerated and audit=1 applied across all kernels."
log_blank

# ------------------------------------------------------------------------------
# 4. Install, Enable & Configure Recommended System Tuning Profile (tuned)
# ------------------------------------------------------------------------------
log_msg "--- [4/4] Enabling tuned Daemon & Applying Recommended Profile ---"
if ! rpm -q tuned &>/dev/null; then
    sudo dnf install -y tuned >> "${LOG_FILE}" 2>&1
fi
sudo systemctl enable --now tuned >> "${LOG_FILE}" 2>&1
REC_PROFILE=$(tuned-adm recommend)
sudo tuned-adm profile "${REC_PROFILE}"
ACTIVE_PROFILE=$(tuned-adm active)
log_msg "PASS: ${ACTIVE_PROFILE}"
log_blank

log_msg "=== SETUP COMPLETE. Reboot node1 (sudo systemctl reboot) to verify persistence. ==="

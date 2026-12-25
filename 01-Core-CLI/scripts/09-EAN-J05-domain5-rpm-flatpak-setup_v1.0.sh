#!/usr/bin/env bash
# ==============================================================================
# Script Name:   09-EAN-J05-domain5-rpm-flatpak-setup_v1.0.sh
# SOP Reference: EAN-J05 (Domain 5: Software Package & Repository Management)
# Target OS:     RHEL 9 / RHEL 10 / Oracle Linux
# Privilege:     Run as sysadmin (escalates via sudo for repo/package operations)
# Description:   Idempotent offline-ready setup for Domain 5: backs up /etc/yum.repos.d,
#                builds a local RPM repo (/srv/local_repo) with createrepo_c,
#                registers /etc/yum.repos.d/ean-enterprise-local.repo, initializes
#                an OSTree-backed local Flatpak repo (/srv/local_flatpak), and
#                registers ean-local-flatpak system-wide (--system).
# ==============================================================================

set -euo pipefail

BACKUP_DIR="/var/backups/ean_j05_preflight"
LOCAL_RPM_DIR="/srv/local_repo"
LOCAL_FLATPAK_DIR="/srv/local_flatpak"
LOG_DIR="${HOME}/ean_j05_logs"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
LOG_FILE="${LOG_DIR}/ean_j05_setup_${TIMESTAMP}.log"

mkdir -p "${LOG_DIR}"

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${LOG_FILE}"
}

log_blank() {
    echo "" | tee -a "${LOG_FILE}"
}

log_msg "=== STARTING EAN-J05 DOMAIN 5 SETUP (RPM/DNF & FLATPAK REPOSITORIES) ==="
log_blank

# ------------------------------------------------------------------------------
# 1. Pre-Flight Backup of Existing YUM/DNF Repository Definitions
# ------------------------------------------------------------------------------
log_msg "--- [1/4] Creating Pre-Flight Backup of /etc/yum.repos.d ---"
sudo mkdir -p "${BACKUP_DIR}"
sudo chmod 700 "${BACKUP_DIR}"
sudo cp -p /etc/yum.repos.d/*.repo "${BACKUP_DIR}/" 2>/dev/null || true
log_msg "PASS: Existing .repo files backed up to ${BACKUP_DIR}."
log_blank

# ------------------------------------------------------------------------------
# 2. Build & Configure Local RPM Repository (/srv/local_repo)
# ------------------------------------------------------------------------------
log_msg "--- [2/4] Configuring Local RPM Repository (${LOCAL_RPM_DIR}) ---"
for pkg in createrepo_c dnf-utils; do
    if ! rpm -q "${pkg}" &>/dev/null; then
        sudo dnf install -y "${pkg}" >> "${LOG_FILE}" 2>&1
    fi
done

sudo mkdir -p "${LOCAL_RPM_DIR}"
if ! ls "${LOCAL_RPM_DIR}"/*.rpm &>/dev/null; then
    sudo dnf download --destdir="${LOCAL_RPM_DIR}" tree >> "${LOG_FILE}" 2>&1 || true
fi
sudo createrepo_c "${LOCAL_RPM_DIR}" >> "${LOG_FILE}" 2>&1

sudo tee /etc/yum.repos.d/ean-enterprise-local.repo > /dev/null << EOF
[ean-enterprise-local]
name=EAN Enterprise Local Practice Repository
baseurl=file://${LOCAL_RPM_DIR}
enabled=1
gpgcheck=0
EOF

sudo dnf clean all >> "${LOG_FILE}" 2>&1
sudo dnf makecache --repo=ean-enterprise-local >> "${LOG_FILE}" 2>&1
log_msg "PASS: Local RPM repo 'ean-enterprise-local' built and metadata cached."
log_blank

# ------------------------------------------------------------------------------
# 3. Install Flatpak & OSTree Dependencies
# ------------------------------------------------------------------------------
log_msg "--- [3/4] Verifying flatpak and ostree Packages ---"
for pkg in flatpak ostree; do
    if ! rpm -q "${pkg}" &>/dev/null; then
        sudo dnf install -y "${pkg}" >> "${LOG_FILE}" 2>&1
    fi
done
log_msg "PASS: flatpak and ostree are installed."
log_blank

# ------------------------------------------------------------------------------
# 4. Initialize & Register System-Wide Local Flatpak Repository
# ------------------------------------------------------------------------------
log_msg "--- [4/4] Configuring Local Offline Flatpak Repo (${LOCAL_FLATPAK_DIR}) ---"
if flatpak remotes --system --columns=name | grep -qx "ean-local-flatpak"; then
    sudo flatpak remote-delete --system ean-local-flatpak >> "${LOG_FILE}" 2>&1
fi

sudo mkdir -p "${LOCAL_FLATPAK_DIR}"
if [[ ! -d "${LOCAL_FLATPAK_DIR}/objects" ]]; then
    sudo ostree init --mode=archive-z2 --repo="${LOCAL_FLATPAK_DIR}"
fi
sudo flatpak build-update-repo "${LOCAL_FLATPAK_DIR}" >> "${LOG_FILE}" 2>&1
sudo flatpak remote-add --system --no-gpg-verify ean-local-flatpak "file://${LOCAL_FLATPAK_DIR}"
log_msg "PASS: System-wide Flatpak remote 'ean-local-flatpak' registered cleanly."
log_blank

log_msg "=== SETUP COMPLETE. Run 10-EAN-J05-domain5-rpm-flatpak-audit_v1.0.sh after reboot. ==="

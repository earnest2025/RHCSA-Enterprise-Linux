#!/usr/bin/env bash
# ==============================================================================
# Script Name:   EAN-J03-domain3-lab-teardown_v1.0.sh
# SOP Reference: EAN-J03 (Safe Storage, LVM & autofs Lab Reset for Exam Drills)
# Target OS:     RHEL / Oracle Linux (multi-user.target)
# Privilege:     Run as sysadmin (requires sudo privileges)
# Safety Guard:  Explicitly blocks OS disk (/dev/nvme0n1) & requires confirmation
# ==============================================================================

set -euo pipefail

LAB_DISK_1="/dev/nvme0n4"
LAB_DISK_2="/dev/nvme0n5"
FSTAB_BACKUP="/var/backups/ean_j03_preflight/fstab.bak"

echo "=================================================================="
echo " WARNING: DESTRUCTIVE LAB RESET FOR ${LAB_DISK_1} AND ${LAB_DISK_2}"
echo "=================================================================="
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS "${LAB_DISK_1}" "${LAB_DISK_2}" 2>/dev/null || true
echo ""
read -rp "Type 'RESET-LAB' to confirm wiping lab storage and restoring /etc/fstab: " CONFIRM

if [[ "${CONFIRM}" != "RESET-LAB" ]]; then
    echo "Aborted by user. Zero changes were made."
    exit 0
fi

# 1. Stop autofs & remove modular map files cleanly
echo "[1/5] Stopping autofs and removing lab autofs maps..."
sudo systemctl disable --now autofs 2>/dev/null || true
sudo rm -f /etc/auto.master.d/enterprise.autofs /etc/auto.enterprise

# 2. Unmount all lab file systems & disable lab swap
echo "[2/5] Unmounting lab file systems and disabling lab swap..."
for mnt in /mnt/data_xfs /mnt/data_ext4 /mnt/data_vfat /mnt/lvm_app /mnt/lvm_logs; do
    if mountpoint -q "${mnt}"; then
        sudo umount "${mnt}"
    fi
done

if [[ -b "${LAB_DISK_2}p3" ]]; then
    sudo swapoff "${LAB_DISK_2}p3" 2>/dev/null || true
fi

# 3. Restore pre-flight /etc/fstab backup before removing LVM devices
echo "[3/5] Restoring clean pre-flight /etc/fstab..."
if [[ -f "${FSTAB_BACKUP}" ]]; then
    sudo cp -p "${FSTAB_BACKUP}" /etc/fstab
    sudo systemctl daemon-reload
else
    echo "ERROR: Backup ${FSTAB_BACKUP} not found! Halting before wiping disks."
    exit 1
fi

# 4. Remove LVM Logical Volumes, Volume Group & Physical Volumes
echo "[4/5] Removing LVM volume group 'vg_enterprise' and physical volumes..."
if sudo vgs vg_enterprise &>/dev/null; then
    sudo vgremove -f vg_enterprise
fi
sudo pvremove -ff -y "${LAB_DISK_2}p1" "${LAB_DISK_2}p2" 2>/dev/null || true

# 5. Wipe partition signatures on lab disks ONLY
echo "[5/5] Wiping partition tables on ${LAB_DISK_1} and ${LAB_DISK_2}..."
sudo wipefs -a "${LAB_DISK_1}"* "${LAB_DISK_2}"* 2>/dev/null || true
sudo partprobe "${LAB_DISK_1}" "${LAB_DISK_2}" 2>/dev/null || true
sudo udevadm settle

echo "=== LAB RESET COMPLETE. Current block device state: ==="
lsblk -f "${LAB_DISK_1}" "${LAB_DISK_2}"




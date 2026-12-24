# 1. [STANDARD USER: sysadmin] Pre-flight block device check (verify nvme0n4 & nvme0n5 have no mounts)
lsblk -f /dev/nvme0n4 /dev/nvme0n5

# 2. [ROOT REQUIRED: sudo] Backup /etc/fstab before making any changes
sudo mkdir -p /var/backups/ean_j03_preflight
sudo chmod 700 /var/backups/ean_j03_preflight
sudo cp -p /etc/fstab /var/backups/ean_j03_preflight/fstab.bak

# 3. [ROOT REQUIRED: sudo] Create GPT table & three 1 GiB aligned partitions on /dev/nvme0n4
sudo parted -s /dev/nvme0n4 mklabel gpt
sudo parted -s /dev/nvme0n4 mkpart primary xfs 1MiB 1025MiB
sudo parted -s /dev/nvme0n4 mkpart primary ext4 1025MiB 2049MiB
sudo parted -s /dev/nvme0n4 mkpart primary fat32 2049MiB 3073MiB
sudo udevadm settle
sudo parted -s /dev/nvme0n4 print

# 4. [ROOT REQUIRED: sudo] Install dosfstools & format XFS, ext4, and VFAT with labels
sudo dnf install -y dosfstools
sudo mkfs.xfs -L DATA_XFS /dev/nvme0n4p1
sudo mkfs.ext4 -L DATA_EXT4 /dev/nvme0n4p2
sudo mkfs.vfat -n DATA_VFAT /dev/nvme0n4p3
sudo blkid /dev/nvme0n4p1 /dev/nvme0n4p2 /dev/nvme0n4p3

# 5. [ROOT REQUIRED: sudo] Configure persistent UUID/LABEL mounts in /etc/fstab & run mount -a pre-flight
sudo mkdir -p /mnt/data_xfs /mnt/data_ext4 /mnt/data_vfat
UUID_XFS=$(sudo blkid -s UUID -o value /dev/nvme0n4p1)
UUID_EXT4=$(sudo blkid -s UUID -o value /dev/nvme0n4p2)

sudo tee -a /etc/fstab > /dev/null << EOF
# EAN-J03 Section 3.1 Persistent Storage Mounts
UUID=${UUID_XFS}   /mnt/data_xfs   xfs    defaults  0 0
UUID=${UUID_EXT4}  /mnt/data_ext4  ext4   defaults  0 0
LABEL=DATA_VFAT    /mnt/data_vfat  vfat   defaults  0 0
EOF

sudo systemctl daemon-reload
sudo mount -a
df -hT | grep -E "Filesystem|/mnt/data_"

# 1. [ROOT REQUIRED: sudo] Partition /dev/nvme0n5 for LVM (p1, p2) and Swap (p3)
sudo parted -s /dev/nvme0n5 mklabel gpt
sudo parted -s /dev/nvme0n5 mkpart primary 1MiB 1537MiB
sudo parted -s /dev/nvme0n5 set 1 lvm on
sudo parted -s /dev/nvme0n5 mkpart primary 1537MiB 3073MiB
sudo parted -s /dev/nvme0n5 set 2 lvm on
sudo parted -s /dev/nvme0n5 mkpart primary linux-swap 3073MiB 4097MiB
sudo udevadm settle

# 2. [ROOT REQUIRED: sudo] Initialize PV, create VG 'vg_enterprise', and verify before creating LVs
sudo pvcreate /dev/nvme0n5p1
sudo vgcreate vg_enterprise /dev/nvme0n5p1
sudo vgs vg_enterprise

# 3. [ROOT REQUIRED: sudo] Create XFS & ext4 Logical Volumes, mount persistently, and seed test data
sudo lvcreate -L 800M -n lv_app_xfs vg_enterprise
sudo lvcreate -L 400M -n lv_logs_ext4 vg_enterprise
sudo mkfs.xfs -L LVM_APP /dev/vg_enterprise/lv_app_xfs
sudo mkfs.ext4 -L LVM_LOGS /dev/vg_enterprise/lv_logs_ext4

sudo mkdir -p /mnt/lvm_app /mnt/lvm_logs
sudo tee -a /etc/fstab > /dev/null << 'EOF'
# EAN-J03 Section 3.2 Persistent LVM Mounts
/dev/vg_enterprise/lv_app_xfs   /mnt/lvm_app   xfs   defaults  0 0
/dev/vg_enterprise/lv_logs_ext4 /mnt/lvm_logs  ext4  defaults  0 0
EOF

sudo systemctl daemon-reload
sudo mount -a
echo "PRODUCTION_DATA_INTACT=true" | sudo tee /mnt/lvm_app/critical_record.txt

# 4. [ROOT REQUIRED: sudo] Extend VG with /dev/nvme0n5p2 & resize both LVs online (-r)
sudo pvcreate /dev/nvme0n5p2
sudo vgextend vg_enterprise /dev/nvme0n5p2
sudo lvextend -r -L +1G /dev/vg_enterprise/lv_app_xfs
sudo lvextend -r -L 800M /dev/vg_enterprise/lv_logs_ext4
df -hT | grep /mnt/lvm_
cat /mnt/lvm_app/critical_record.txt

# 5. [ROOT REQUIRED: sudo] Add non-destructive swap (/dev/nvme0n5p3) persistently via UUID
sudo mkswap -L SWAP_LAB /dev/nvme0n5p3
UUID_SWAP=$(sudo blkid -s UUID -o value /dev/nvme0n5p3)
echo "UUID=${UUID_SWAP}  none  swap  defaults  0 0" | sudo tee -a /etc/fstab > /dev/null

sudo systemctl daemon-reload
sudo swapon -a
swapon --show

# --- PART A: Execute on NFS Storage Server (node2) ---
# 1. [ROOT REQUIRED: sudo on node2] Install nfs-utils first so rpcbind & nfs-server units exist
sudo dnf install -y nfs-utils
rpm -q nfs-utils

# 2. [ROOT REQUIRED: sudo on node2] Create export folder, test payload, and /etc/exports
sudo mkdir -p /srv/nfs_share/engineering
sudo chmod 777 /srv/nfs_share/engineering
echo "NFS_REMOTE_DATA_VERIFIED=true" | sudo tee /srv/nfs_share/engineering/release_notes.txt
sudo cp -p /etc/exports /etc/exports.bak 2>/dev/null || true
echo "/srv/nfs_share/engineering *(rw,sync,no_root_squash)" | sudo tee /etc/exports

# 3. [ROOT REQUIRED: sudo on node2] Enable services & open clean firewalld zone (strip '(default)')
sudo systemctl enable --now rpcbind nfs-server
sudo exportfs -rav

ACTIVE_ZONE=$(sudo firewall-cmd --get-active-zones | awk 'NR==1 {print $1}')
sudo firewall-cmd --zone="${ACTIVE_ZONE}" --permanent --add-service=nfs --add-service=rpc-bind --add-service=mountd
sudo firewall-cmd --reload
sudo firewall-cmd --zone="${ACTIVE_ZONE}" --list-services

# --- PART B: Execute on NFS Client (node1) ---
# 4. [ROOT REQUIRED: sudo on node1] Install nfs-utils & autofs, then verify RPC export visibility
sudo dnf install -y nfs-utils autofs
showmount -e node2

# 5. [ROOT REQUIRED: sudo on node1] Create modular autofs master drop-in & indirect map
echo "/mnt/autofs_shares  /etc/auto.enterprise  --timeout=60" | sudo tee /etc/auto.master.d/enterprise.autofs
echo "engineering  -fstype=nfs,rw,sync  node2:/srv/nfs_share/engineering" | sudo tee /etc/auto.enterprise
sudo chmod 644 /etc/auto.master.d/enterprise.autofs /etc/auto.enterprise

# 6. [ROOT REQUIRED: sudo on node1] Enable autofs, validate map syntax, and test on-demand access
sudo systemctl enable --now autofs
sudo automount -m | grep -A 6 "/mnt/autofs_shares"
cat /mnt/autofs_shares/engineering/release_notes.txt
df -hT | grep autofs_shares

# 7. [ROOT REQUIRED: sudo on node1] Mandatory RHCSA Reboot Persistence Verification
sudo systemctl reboot

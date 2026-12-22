#!/usr/bin/env bash
# Script: EAN-J01-domain1-master-audit_v1.1.sh
# Purpose: Complete Domain 1 Automation (FHS Audit, Archiving, Rsync, Log Triage & Safe Config Patching)
# Privilege: Standard User (sysadmin)
set -euo pipefail

WORK_DIR="${HOME}/ean_j01_master_audit"
VAULT_DIR="${HOME}/ean_j01_master_vault"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOG_FILE="${WORK_DIR}/audit_${TIMESTAMP}.log"

mkdir -p "${WORK_DIR}"/{configs,logs,archives} "${VAULT_DIR}"
exec > >(tee -a "${LOG_FILE}") 2>&1

echo "[INFO] Starting EAN-J01 Master Domain 1 Audit on $(hostname) at ${TIMESTAMP}"

# 1. FHS Verification (Domain 1.1)
for dir in /etc /var /opt /usr /proc /sys; do
  [[ -d "${dir}" ]] && echo "[PASS] FHS directory verified: ${dir}" || { echo "[FAIL] Missing ${dir}"; exit 1; }
done

# 2. Sample Payload & Safe Config Patching with sed -i.bak (Domain 1.3)
cat << 'EOF' > "${WORK_DIR}/configs/cluster.conf"
ENV_MODE=staging
ENABLE_SSL=false
LOG_LEVEL=DEBUG
EOF
sed -i.bak 's/ENV_MODE=staging/ENV_MODE=production/g; s/ENABLE_SSL=false/ENABLE_SSL=true/g' "${WORK_DIR}/configs/cluster.conf"
echo "[PASS] Config patched with rollback backup at cluster.conf.bak"

# 3. Log Triage Summary with awk (Domain 1.3)
cat << 'EOF' > "${WORK_DIR}/logs/app.log"
2026-12-22 11:01:12 INFO  [db-01] Ready
2026-12-22 11:03:10 ERROR [db-02] ORA-01017 Auth Failure
2026-12-22 11:05:33 CRIT  [fs-01] /var/log at 94%
EOF
echo "[INFO] Incident Severity Breakdown:"
awk '{count[$3]++} END {for (lvl in count) print "  ", lvl ":", count[lvl]}' "${WORK_DIR}/logs/app.log"

# 4. Archive & Incremental Sync (Domain 1.2)
ARCHIVE="${WORK_DIR}/archives/domain1_backup_${TIMESTAMP}.tar.gz"
tar -cpzf "${ARCHIVE}" -C "${WORK_DIR}" configs logs
tar -tzf "${ARCHIVE}" > /dev/null && echo "[PASS] Verified archive: ${ARCHIVE}"
rsync -az "${WORK_DIR}/archives/" "${VAULT_DIR}/"
echo "[PASS] Incremental rsync completed to ${VAULT_DIR}"

# 5. Cleanup temporary directories
rm -rf "${WORK_DIR}" "${VAULT_DIR}"
echo "[INFO] Domain 1 Master Audit completed cleanly."

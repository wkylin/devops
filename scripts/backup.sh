#!/usr/bin/env bash
# ============================================================
# DevOps Compose — Backup Script
# ============================================================
# Usage:  ./scripts/backup.sh [SERVICE]
#         make backup [SERVICE=gitlab]
#
# Backs up to: ./backups/<timestamp>/
# Retention:   keeps the last 7 backups (configurable)
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_DIR="${PROJECT_DIR}/backups"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
CURRENT_BACKUP="${BACKUP_DIR}/${TIMESTAMP}"
RETENTION_COUNT=${RETENTION_COUNT:-7}

# Create backup directory
mkdir -p "${CURRENT_BACKUP}"

echo "=========================================="
echo " DevOps Backup — ${TIMESTAMP}"
echo "=========================================="

# ----- GitLab Backup -----
backup_gitlab() {
  echo "[*] Backing up GitLab..."
  if docker ps --format '{{.Names}}' | grep -q '^gitlab$'; then
    docker exec gitlab gitlab-backup create BACKUP="gitlab_${TIMESTAMP}" \
      && docker cp "gitlab:/var/opt/gitlab/backups/gitlab_${TIMESTAMP}_gitlab_backup.tar" \
           "${CURRENT_BACKUP}/gitlab_backup.tar" 2>/dev/null \
      && echo "  GitLab backup: OK" \
      || echo "  GitLab backup: PARTIAL (backup created inside container)"
    # Also grab GitLab config
    tar czf "${CURRENT_BACKUP}/gitlab_config.tar.gz" -C "${PROJECT_DIR}" gitlab/config 2>/dev/null \
      && echo "  GitLab config: OK" \
      || echo "  GitLab config: SKIPPED (no config directory)"
  else
    echo "  GitLab: SKIPPED (container not running)"
  fi
}

# ----- PostgreSQL Backup -----
backup_postgres() {
  echo "[*] Backing up PostgreSQL (SonarQube DB)..."
  if docker ps --format '{{.Names}}' | grep -q '^sonarqube-db$'; then
    docker exec sonarqube-db pg_dump -U sonar sonar \
      > "${CURRENT_BACKUP}/sonarqube_db.sql" \
      && gzip "${CURRENT_BACKUP}/sonarqube_db.sql" \
      && echo "  PostgreSQL backup: OK" \
      || echo "  PostgreSQL backup: FAILED"
  else
    echo "  PostgreSQL: SKIPPED (container not running)"
  fi
}

# ----- Jenkins Backup -----
backup_jenkins() {
  echo "[*] Backing up Jenkins..."
  if [ -d "${PROJECT_DIR}/jenkins_home" ]; then
    tar czf "${CURRENT_BACKUP}/jenkins_home.tar.gz" \
      -C "${PROJECT_DIR}" jenkins_home \
      && echo "  Jenkins backup: OK" \
      || echo "  Jenkins backup: FAILED"
  else
    echo "  Jenkins: SKIPPED (no jenkins_home directory)"
  fi
}

# ----- Execute Backups -----
SERVICE="${1:-}"

case "${SERVICE}" in
  gitlab)       backup_gitlab ;;
  postgres|sonarqube-db) backup_postgres ;;
  jenkins)      backup_jenkins ;;
  "")
    backup_gitlab
    backup_postgres
    backup_jenkins
    ;;
  *)
    echo "Unknown service: ${SERVICE}"
    echo "Available: gitlab, postgres, jenkins (or empty for all)"
    exit 1
    ;;
esac

# ----- Backup Summary -----
echo ""
echo "Backup saved to: ${CURRENT_BACKUP}"
echo "Size: $(du -sh "${CURRENT_BACKUP}" | cut -f1)"

# ----- Retention: remove old backups -----
echo ""
echo "Cleaning old backups (keeping last ${RETENTION_COUNT})..."
ls -1dt "${BACKUP_DIR}"/*/ 2>/dev/null | tail -n +"$((RETENTION_COUNT + 1))" | xargs rm -rf 2>/dev/null || true
REMAINING=$(ls -1d "${BACKUP_DIR}"/*/ 2>/dev/null | wc -l | tr -d ' ')
echo "Remaining backups: ${REMAINING}"

echo "=========================================="
echo " Backup complete."
echo "=========================================="

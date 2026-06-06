#!/usr/bin/env bash
# ============================================================
# DevOps Compose — Image Vulnerability Scanner
# ============================================================
# Usage:  ./scripts/scan-images.sh
#         make scan
#
# Requires: trivy (https://github.com/aquasecurity/trivy)
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Check trivy is installed
if ! command -v trivy &>/dev/null; then
  echo "ERROR: trivy is not installed."
  echo "Install: brew install trivy"
  echo "Or visit: https://github.com/aquasecurity/trivy"
  exit 1
fi

echo "=========================================="
echo " Image Vulnerability Scan"
echo "=========================================="

# Read images from .env or use defaults
source_env() {
  local env_file="${PROJECT_DIR}/.env"
  if [ -f "${env_file}" ]; then
    # shellcheck disable=SC1090
    set -a; source "${env_file}"; set +a
  fi
}

source_env

IMAGES=(
  "${GITLAB_IMAGE:-gitlab/gitlab-ce:17.11.2-ce.0}"
  "${POSTGRES_IMAGE:-postgres:15.8-alpine3.20}"
  "${SONARQUBE_IMAGE:-sonarqube:10.6.0-community}"
  "${JENKINS_IMAGE:-jenkins/jenkins:2.504.3-lts-jdk21}"
  "${NGINX_IMAGE:-nginx:1.27.5-alpine}"
)

SEVERITY="${TRIVY_SEVERITY:-CRITICAL,HIGH}"
EXIT_CODE=0

for IMAGE in "${IMAGES[@]}"; do
  echo ""
  echo "──────────────────────────────────────────"
  echo " Scanning: ${IMAGE}"
  echo "──────────────────────────────────────────"
  if trivy image --severity "${SEVERITY}" --no-progress "${IMAGE}"; then
    echo "  Result: NO ISSUES at ${SEVERITY} level"
  else
    echo "  Result: ISSUES FOUND — review above"
    EXIT_CODE=1
  fi
done

echo ""
echo "=========================================="
if [ ${EXIT_CODE} -eq 0 ]; then
  echo " All images passed (${SEVERITY})."
else
  echo " Some images have vulnerabilities."
fi
echo "=========================================="

exit ${EXIT_CODE}

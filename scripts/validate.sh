#!/usr/bin/env bash
# ============================================================
# DevOps Compose — Configuration Validation Script
# ============================================================
# Usage:  ./scripts/validate.sh
#         make validate
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
PASS=0
FAIL=0
WARN=0

check() {
  local description="$1"
  local cmd="$2"
  if eval "$cmd" >/dev/null 2>&1; then
    echo "  \033[32m✓\033[0m ${description}"
    PASS=$((PASS + 1))
  else
    echo "  \033[31m✗\033[0m ${description}"
    FAIL=$((FAIL + 1))
  fi
}

warn() {
  local description="$1"
  echo "  \033[33m!\033[0m ${description}"
  WARN=$((WARN + 1))
}

echo "=========================================="
echo " Configuration Validation"
echo "=========================================="

# ----- 1. Tool Prerequisites -----
echo ""
echo "[1] Tool Prerequisites"
check "docker is installed"         "command -v docker"
check "docker compose is available" "docker compose version"
check "openssl is available"        "command -v openssl"

# ----- 2. Configuration Files -----
echo ""
echo "[2] Configuration Files"
check ".env file exists"            "test -f ${PROJECT_DIR}/.env"
check ".env.example exists"         "test -f ${PROJECT_DIR}/.env.example"
check "docker-compose.yml exists"   "test -f ${PROJECT_DIR}/docker-compose.yml"
check "nginx.conf exists"           "test -f ${PROJECT_DIR}/gateway/nginx.conf"
check "security-headers.conf exists" "test -f ${PROJECT_DIR}/gateway/snippets/security-headers.conf"
check "proxy-params.conf exists"    "test -f ${PROJECT_DIR}/gateway/snippets/proxy-params.conf"

# ----- 3. Compose Syntax -----
echo ""
echo "[3] Docker Compose Syntax"
if docker compose config --quiet 2>/dev/null; then
  echo "  \033[32m✓\033[0m docker-compose.yml syntax is valid"
  PASS=$((PASS + 1))
else
  echo "  \033[31m✗\033[0m docker-compose.yml syntax is INVALID"
  FAIL=$((FAIL + 1))
  docker compose config 2>&1 | head -5
fi

# ----- 4. Nginx Syntax -----
echo ""
echo "[4] Nginx Configuration Syntax"
NGINX_IMAGE="${NGINX_IMAGE:-nginx:1.27.5-alpine}"
if docker run --rm \
    -v "${PROJECT_DIR}/gateway/nginx.conf:/etc/nginx/nginx.conf:ro" \
    -v "${PROJECT_DIR}/gateway/snippets:/etc/nginx/snippets:ro" \
    "${NGINX_IMAGE}" nginx -t 2>/dev/null; then
  echo "  \033[32m✓\033[0m nginx.conf syntax is valid"
  PASS=$((PASS + 1))
else
  echo "  \033[31m✗\033[0m nginx.conf syntax is INVALID"
  FAIL=$((FAIL + 1))
  docker run --rm \
    -v "${PROJECT_DIR}/gateway/nginx.conf:/etc/nginx/nginx.conf:ro" \
    -v "${PROJECT_DIR}/gateway/snippets:/etc/nginx/snippets:ro" \
    "${NGINX_IMAGE}" nginx -t 2>&1 | grep "emerg\|error" || true
fi

# ----- 5. Secrets & Certificates -----
echo ""
echo "[5] Secrets & Certificates"
check "sonar_db_password.txt exists"    "test -f ${PROJECT_DIR}/secrets/sonar_db_password.txt"
check "TLS certificate exists"          "test -f ${PROJECT_DIR}/gateway/certs/devops.local.crt"
check "TLS private key exists"          "test -f ${PROJECT_DIR}/gateway/certs/devops.local.key"

# Check cert expiry
if [ -f "${PROJECT_DIR}/gateway/certs/devops.local.crt" ]; then
  if openssl x509 -checkend 2592000 -noout -in "${PROJECT_DIR}/gateway/certs/devops.local.crt" 2>/dev/null; then
    echo "  \033[32m✓\033[0m TLS certificate is valid for >30 days"
    PASS=$((PASS + 1))
  else
    warn "TLS certificate expires within 30 days — regenerate it"
  fi
fi

# ----- 6. /etc/hosts -----
echo ""
echo "[6] /etc/hosts Entries"
for HOST in gitlab.devops.local jenkins.devops.local sonar.devops.local; do
  if grep -q "${HOST}" /etc/hosts 2>/dev/null; then
    echo "  \033[32m✓\033[0m ${HOST} found in /etc/hosts"
    PASS=$((PASS + 1))
  else
    warn "${HOST} not found in /etc/hosts (add: 127.0.0.1 ${HOST})"
  fi
done

# ----- 7. Security Checks -----
echo ""
echo "[7] Security Checks"
check "sonar_db_password.txt has restrictive permissions (600)" \
  "[ \"$(stat -f '%Lp' "${PROJECT_DIR}/secrets/sonar_db_password.txt" 2>/dev/null || stat -c '%a' "${PROJECT_DIR}/secrets/sonar_db_password.txt" 2>/dev/null)\" = '600' ]"

# Check .env is gitignored
if grep -q '\.env' "${PROJECT_DIR}/.gitignore" 2>/dev/null; then
  echo "  \033[32m✓\033[0m .env is listed in .gitignore"
  PASS=$((PASS + 1))
else
  warn ".env is NOT in .gitignore — risk of committing secrets"
fi

# ----- Summary -----
echo ""
echo "=========================================="
echo " Results: \033[32m${PASS} passed\033[0m, \033[31m${FAIL} failed\033[0m, \033[33m${WARN} warnings\033[0m"
echo "=========================================="

if [ ${FAIL} -gt 0 ]; then
  exit 1
fi
exit 0

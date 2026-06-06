# ============================================================
# DevOps Compose — Makefile
# ============================================================
# Usage:  make <target>   (e.g. make init, make up, make logs SERVICE=gitlab)
# ============================================================

# Allow optional SERVICE parameter for relevant targets
SERVICE ?=

# ---------- Help ----------

.PHONY: help
help: ## Show this help
	@echo "DevOps Compose — Available Targets:"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'
	@echo ""
	@echo "Variables:"
	@echo "  SERVICE=<name>   Target service (used by logs, restart, backup)"

# ---------- Prerequisites ----------

.PHONY: check-prereqs
check-prereqs: ## Check that Docker and required tools are available
	@echo "Checking prerequisites..."
	@command -v docker  >/dev/null 2>&1 || { echo "ERROR: docker not found"; exit 1; }
	@command -v openssl >/dev/null 2>&1 || { echo "ERROR: openssl not found"; exit 1; }
	@docker compose version >/dev/null 2>&1 || { echo "ERROR: docker compose not available"; exit 1; }
	@echo "All prerequisites met."

# ---------- Initialization ----------

.PHONY: init
init: check-prereqs init-secrets generate-certs ## First-time setup (secrets + certs + env)
	@test -f .env || { cp .env.example .env; echo "Created .env from .env.example — review and edit if needed."; }
	@echo ""
	@echo "Add the following to /etc/hosts if not already present:"
	@echo "  127.0.0.1 gitlab.devops.local jenkins.devops.local sonar.devops.local"
	@echo ""
	@echo "Initialization complete. Run 'make up' to start services."

.PHONY: init-secrets
init-secrets: ## Create secrets directory with placeholder password
	@mkdir -p secrets
	@if [ ! -f secrets/sonar_db_password.txt ]; then \
		openssl rand -base64 24 > secrets/sonar_db_password.txt; \
		chmod 600 secrets/sonar_db_password.txt; \
		echo "Generated random password in secrets/sonar_db_password.txt"; \
	else \
		echo "secrets/sonar_db_password.txt already exists — skipping."; \
	fi

.PHONY: generate-certs
generate-certs: ## Generate self-signed TLS certificates
	@mkdir -p gateway/certs
	@if [ ! -f gateway/certs/devops.local.crt ] || [ ! -f gateway/certs/devops.local.key ]; then \
		openssl req -x509 -nodes -newkey rsa:4096 -days 365 \
			-keyout gateway/certs/devops.local.key \
			-out gateway/certs/devops.local.crt \
			-subj "/CN=devops.local" \
			-addext "subjectAltName=DNS:gitlab.devops.local,DNS:jenkins.devops.local,DNS:sonar.devops.local"; \
		echo "Certificates generated in gateway/certs/"; \
	else \
		echo "Certificates already exist in gateway/certs/ — skipping."; \
	fi

# ---------- Lifecycle ----------

.PHONY: pull
pull: ## Pull all container images
	docker compose pull

.PHONY: up
up: ## Start all services in detached mode
	docker compose up -d

.PHONY: down
down: ## Stop and remove all containers
	docker compose down

.PHONY: restart
restart: ## Restart a specific service (SERVICE=gitlab)
	@test -n "$(SERVICE)" || { echo "Usage: make restart SERVICE=<name>"; exit 1; }
	docker compose restart $(SERVICE)

.PHONY: status
status: ps ## Alias for 'ps'

.PHONY: ps
ps: ## Show running service status
	docker compose ps

# ---------- Logs ----------

.PHONY: logs
logs: ## Tail service logs (SERVICE=gitlab, defaults to all)
	docker compose logs -f $(SERVICE)

# ---------- Validation ----------

.PHONY: validate
validate: ## Validate compose and nginx configurations
	@echo "Validating docker-compose.yml..."
	@docker compose config --quiet && echo "  compose: OK" || echo "  compose: FAILED"
	@echo "Validating nginx.conf..."
	@docker run --rm -v "$(PWD)/gateway/nginx.conf:/etc/nginx/nginx.conf:ro" \
		-v "$(PWD)/gateway/snippets:/etc/nginx/snippets:ro" \
		$(NGINX_IMAGE:-nginx:1.27.5-alpine) nginx -t 2>&1 | tail -1
	@echo "Checking required files..."
	@test -f .env && echo "  .env: OK" || echo "  .env: MISSING (run: make init)"
	@test -f secrets/sonar_db_password.txt && echo "  secrets: OK" || echo "  secrets: MISSING (run: make init-secrets)"
	@test -f gateway/certs/devops.local.crt && echo "  certs: OK" || echo "  certs: MISSING (run: make generate-certs)"

# ---------- Backup ----------

.PHONY: backup
backup: ## Backup all service data to backups/ directory
	@bash scripts/backup.sh $(SERVICE)

# ---------- Monitoring ----------

.PHONY: monitoring-up
monitoring-up: ## Start monitoring stack (Prometheus + Grafana)
	docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d prometheus grafana cadvisor node-exporter
	@echo ""
	@echo "Monitoring started:"
	@echo "  Prometheus:  http://localhost:9090"
	@echo "  Grafana:     http://localhost:3000  (admin / $(shell grep GRAFANA_ADMIN_PASSWORD .env 2>/dev/null | cut -d= -f2 || echo changeme))"

.PHONY: monitoring-down
monitoring-down: ## Stop monitoring stack
	docker compose -f docker-compose.yml -f docker-compose.monitoring.yml down

# ---------- Security Scanning ----------

.PHONY: scan
scan: ## Scan container images for vulnerabilities (requires trivy)
	@bash scripts/scan-images.sh

# ---------- Cleanup ----------

.PHONY: clean
clean: ## Remove all containers, volumes, and local data (DESTRUCTIVE)
	@echo "WARNING: This will delete all service data. Press Ctrl+C to cancel."
	@sleep 5
	docker compose down -v
	rm -rf gitlab/ jenkins_home/ postgresql/ sonarqube/ backups/
	@echo "Cleaned up all data directories."

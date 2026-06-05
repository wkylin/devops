# DevOps Compose (HTTPS + TLS + Production Hardening)

本项目通过 Docker Compose 启动四个核心服务，并新增统一 HTTPS 网关。

当前版本包含以下生产向强化：

- 镜像固定版本（避免 latest 漂移）
- 数据库密码使用 Docker secrets（不再明文写在 Compose）
- 最小权限收敛（网关只保留必要能力，Jenkins 取消 privileged）
- PostgreSQL 健康检查 + SonarQube 等待数据库健康

- GitLab CE
- SonarQube Community
- PostgreSQL (SonarQube 数据库)
- Jenkins LTS
- Nginx Gateway (80/443 统一入口)

## 1. 目录说明

- `docker-compose.yml`: 主编排文件
- `gateway/nginx.conf`: HTTPS 反向代理配置
- `gateway/certs/`: TLS 证书目录

## 2. 前置要求

- 已安装 Docker Desktop
- Docker Desktop 资源已提高（你已完成）
- 本机可修改 `/etc/hosts`
- OpenSSL 可用（用于本地证书生成）

## 3. 初始化 secrets（必做）

在项目根目录执行：

```bash
mkdir -p secrets
printf '替换为你的强密码\n' > secrets/sonar_db_password.txt
chmod 600 secrets/sonar_db_password.txt
```

说明：

- `secrets/sonar_db_password.txt` 会以 Docker secret 方式挂载到容器内。
- 请不要把真实密码提交到 Git（项目已通过 `.gitignore` 忽略该文件）。

## 4. 生成本地 TLS 证书

在项目根目录执行：

```bash
mkdir -p gateway/certs
openssl req -x509 -nodes -newkey rsa:4096 -days 365 \
  -keyout gateway/certs/devops.local.key \
  -out gateway/certs/devops.local.crt \
  -subj "/CN=devops.local" \
  -addext "subjectAltName=DNS:gitlab.devops.local,DNS:jenkins.devops.local,DNS:sonar.devops.local"
```

说明：

- 这是自签名证书，浏览器会提示不受信任，手动继续访问即可。
- 如果你希望浏览器不报错，可改用 `mkcert` 生成受本机信任证书。

## 5. 配置本地域名

编辑 `/etc/hosts`，添加：

```text
127.0.0.1 gitlab.devops.local
127.0.0.1 jenkins.devops.local
127.0.0.1 sonar.devops.local
```

## 6. 启动方式

在项目根目录执行：

```bash
docker compose pull
docker compose up -d
```

查看启动状态：

```bash
docker compose ps
```

查看日志：

```bash
docker compose logs -f gateway
docker compose logs -f gitlab
docker compose logs -f sonarqube-db
docker compose logs -f sonarqube
docker compose logs -f jenkins
```

## 7. 数据库可用性保证

本版本已在 Compose 中做了两层保障：

1. `sonarqube-db` 增加了 `healthcheck`（`pg_isready`）。
2. `sonarqube` 使用 `depends_on.condition: service_healthy`，仅在数据库健康后启动。

你可以执行以下命令验证数据库健康状态：

```bash
docker inspect --format='{{json .State.Health}}' sonarqube-db
```

## 8. 访问地址

统一通过 HTTPS 访问：

- GitLab: `https://gitlab.devops.local`
- Jenkins: `https://jenkins.devops.local`
- SonarQube: `https://sonar.devops.local`

其他端口：

- GitLab SSH: `localhost:2222`
- Jenkins Agent: `localhost:50000`

## 9. 常用运维命令

重启单个服务：

```bash
docker compose restart sonarqube
```

停止全部服务：

```bash
docker compose down
```

仅重建网关（证书更新后常用）：

```bash
docker compose up -d --force-recreate gateway
```

## 10. 故障排查

- 打开网页提示 502：通常是后端服务仍在初始化，先看该服务日志。
- SonarQube 启动慢：先确认 `sonarqube-db` 健康检查是否为 `healthy`。
- GitLab 首次启动较慢：属于正常现象，可等待数分钟。

## 11. 生产向强化清单

- 镜像均为固定标签：
  - `gitlab/gitlab-ce:17.11.2-ce.0`
  - `postgres:15.8-alpine3.20`
  - `sonarqube:10.6.0-community`
  - `jenkins/jenkins:2.504.3-lts-jdk21`
  - `nginx:1.27.5-alpine`
- PostgreSQL 使用 `POSTGRES_PASSWORD_FILE` 读取 secret。
- SonarQube 通过 secret 文件注入 JDBC 密码。
- Nginx 网关启用只读根文件系统、临时目录 tmpfs、`cap_drop: ALL` + `NET_BIND_SERVICE`。
- Jenkins 已移除 `privileged: true`，仅保留 docker.sock 挂载。

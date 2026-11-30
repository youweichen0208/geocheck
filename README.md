# GeoCheck Lab

自建客户端内研究设备定位、IP 地理位置估计与图像水印的可复现实验平台。

## 这是实验平台，不是考勤工具

- 不接入任何第三方考勤/打卡系统，不修改其他 App 的位置。
- 不生成可冒充真实出勤的记录；所有实验图片必须带「实验数据 / 非出勤证明」水印（移动端实现待做）。
- `synthetic` 模式只使用服务端预置样本（RFC 5737 文档地址 + 虚构坐标），不改变真实网络出口。
- GeoIP 半径是估计范围，不是边界；每条评估都带 `radius_not_boundary` 说明，不能用来证明设备位置或出勤真实性。

架构方案见 `docs/architecture.md`，实施状态与决策见 `docs/changes/poc-foundation/design.md`，接口见 `docs/api.md`。

## 当前状态

| 模块 | 状态 |
|---|---|
| 服务端（FastAPI + SQLite + GeoLite2） | 已实现 |
| 本机 Docker Compose 部署 | 已实现 |
| 保留策略任务（默认 7 天） | 已实现 |
| Flutter 客户端（定位 / 水印相机 / 历史） | **部分实现**：`mobile/` 已有四 Tab、观测、实验、记录、相机与照片预览；`flutter analyze` 无问题、`flutter test` 27 passed / 1 skipped；Android/iOS 构建与真机未验证 |
| 阿里云 ECS 部署与 HTTPS | **未开始**：参数待实测 |

## 服务端

```bash
cd server
uv sync                      # 首次
uv run pytest                # GeoIP 缺库时相关测试跳过
uv run uvicorn --no-proxy-headers --no-access-log app.main:create_app --factory --port 8000
```

必填环境变量：`API_TOKEN`、`IP_HASH_SALT`。其余见 `app/core/config.py`。

未配置 GeoIP 库时服务照常启动：`/healthz` 报 `geoip.loaded=false`，观测接口返回 `resolved=false` + `geoip_unavailable`。
放置路径：`$DATA_DIR/geoip/GeoLite2-City.mmdb`（GeoLite2 需按 MaxMind 许可自行下载）。

## 本机部署

```bash
cd deploy
cp .env.example .env         # 改掉两个密钥
docker compose up -d --build
./smoke.sh                   # 通过 nginx 的端到端冒烟
```

- 只有 nginx 映射宿主端口，且默认只绑 `127.0.0.1`（本机 POC，宿主在会被扫描的网络上）。
- `api` 不暴露端口，因为容器内设了 `TRUSTED_PROXY_COUNT=1`。
- nginx 用 `$remote_addr` **覆盖** `X-Forwarded-For`，客户端伪造的转发头不会进入应用。
- 数据在 `deploy/data/`（SQLite + 图片），已加入 `.gitignore`。
- `retention` 旁容器每分钟执行删除过期实验与文件；`docker compose run --rm retention python -m app.retention --once` 可手动跑一次。

本机未配 TLS（HTTP 8080）。域名、证书与备案留给 ECS 阶段。

镜像可从镜像源覆盖（Docker Hub 不可达时用）：`deploy/.env` 里设 `PYTHON_IMAGE` / `NGINX_IMAGE`，
例如 `PYTHON_IMAGE=public.ecr.aws/docker/library/python:3.12-slim-bookworm`、`NGINX_IMAGE=nginx:stable-alpine`。

## 目录

```text
server/            FastAPI 服务端（api / models / repositories / services / core）
server/tests/      pytest 用例与测试数据
mobile/            Flutter 客户端（lib/features、test/）
deploy/            compose.yaml、nginx 配置、环境变量样例
docs/              architecture.md（方案）、api.md（接口）、frontend-design.md、changes/（设计记录）
```

## 客户端

```bash
cd mobile
flutter pub get
flutter analyze
flutter test                    # 集成测试默认跳过
```

真实后端的水印上传链路需显式指定本地实例（会创建并删除一条实验）：

```bash
flutter test test/integration/photo_pipeline_test.dart \
  --dart-define=GEOCHECK_IT_URL=http://127.0.0.1:8080 \
  --dart-define=GEOCHECK_IT_TOKEN=<本机测试 token>
```

客户端设计与实施状态见 `docs/changes/mobile-frontend/design.md`。

## 数据库升级与回退

空目录启动自动通过 Alembic 初始化。已有旧库必须停写后显式迁移；不应直接重启新版服务尝试升级。

```bash
cd deploy
docker compose stop api retention
# 同一份备份包含 SQLite、图片及 GeoIP 文件；写入进程必须保持停止。
backup="geocheck-backup-$(date +%Y%m%d-%H%M%S).tar"
tar -cf "$backup" data
docker compose build
docker compose run --rm --no-deps api python -m app.migrate
docker compose up -d
```

迁移遇到无法恢复的记录会输出记录 ID 和原因并回滚；修复诊断后可重跑。回退时停止 api/retention，保留失败目录，恢复同一份 data 备份并使用对应旧版本镜像；不能仅回退代码或单独恢复数据库。

Nginx 访问日志仅记录请求 ID、方法、状态及耗时。错误日志独立存于 `deploy/logs/nginx`，按 UTC 日 copy/truncate 轮转，删除七天前归档；轮转瞬间并发错误日志可能少量丢失。`DATA_PATH`、`NGINX_LOG_PATH` 可用于隔离验收目录。官方 Uvicorn 入口关闭自动代理头处理及原始访问日志。

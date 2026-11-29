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
| Flutter 客户端（定位 / 水印相机 / 历史） | **未实现**：本机缺 Flutter、Android SDK、Xcode |
| 阿里云 ECS 部署与 HTTPS | **未开始**：参数待实测 |

## 服务端

```bash
cd server
uv sync                      # 首次
uv run pytest                # 70 passed, 1 skipped
uv run uvicorn app.main:create_app --factory --port 8000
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
- `retention` 旁容器每日执行删除过期实验与文件；`docker compose run --rm retention python -m app.retention --once` 可手动跑一次。

本机未配 TLS（HTTP 8080）。域名、证书与备案留给 ECS 阶段。

镜像可从镜像源覆盖（Docker Hub 不可达时用）：`deploy/.env` 里设 `PYTHON_IMAGE` / `NGINX_IMAGE`，
例如 `PYTHON_IMAGE=public.ecr.aws/docker/library/python:3.12-slim-bookworm`、`NGINX_IMAGE=nginx:stable-alpine`。

## 目录

```text
server/            FastAPI 服务端（api / models / repositories / services / core）
server/tests/      pytest 用例与测试数据
deploy/            compose.yaml、nginx 配置、环境变量样例
docs/              architecture.md（方案）、api.md（接口）、changes/（设计记录）
```
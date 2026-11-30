# GeoCheck Lab POC 基础设计

状态：已批准，后端实施中（revision 2）
来源方案：`docs/architecture.md`（v0.1 POC，用户提供）
本次范围：服务端 `server/` + `deploy/`。`mobile/` 推迟——本机缺 Flutter / Android SDK / Xcode（见第 10 节）

## Goal

把架构方案 v0.1 细化到可直接照着写代码的程度：数据模型字段约束、API 请求/响应 schema、一致性判定表、测试种子、部署参数。为后续 M1–M4 提供无歧义的实现依据。

### 明确不做

- 不接入任何第三方考勤/打卡系统，不修改其他 App 的位置。
- 不生成可冒充真实出勤的记录；所有实验图片必须带「实验数据 / 非出勤证明」水印。
- 不做多租户、不做 JWT 签发、不做 Kubernetes / Redis / 托管数据库。
- 本次交付不包含任何可运行代码。

### 已确认的上层决策

| 决策 | 取值 | 影响 |
|---|---|---|
| 代码归属 | 独立仓库 `~/projects/geocheck-lab`（已存在，空目录） | 零耦合，md 第 7 节目录结构可原样落地 |
| 交付范围 | 只到设计文档 | 本文件是唯一交付物 |
| 身份模型 | 单用户共享令牌 `API_TOKEN`，`owner_id` 恒定 | schema 仍保留 `owner_id`，未来换 JWT 不改表 |
| 部署目标 | 本机 Docker Compose；ECS 留到 M4 评估 | 第 8 节参数标注为「待实测」 |
| observed 网络样本采集时点 | `POST /experiments` 时服务端重新观测并同事务落库 | `GET /network/observe` 降级为纯预览，不产生证据（见 §2.1） |
| 本轮实施范围 | 先让后端跑通：切片 1–5 + 8；移动端切片 6–7 推迟 | `mobile/` 本轮不建；验收只覆盖服务端 |

---

## Design

Design revision: 2

revision 2 变更（相对 r1）：§2.1 observed 采集时点、fixtures 不建表、network_samples 补约束、保留任务改旁容器、`TRUSTED_PROXY_COUNT` 默认 0、分页稳定序。r1 其余内容未改动。

### 1. 仓库结构（落地形态）

```text
geocheck-lab/
  mobile/                      # Flutter
    lib/
      core/                    # 配置、Dio 客户端、令牌、错误类型、时钟
      features/
        location/              # LocationProvider 抽象与两实现
        network/               # 观测与 fixture 切换
        camera/                # 采集、水印渲染
        experiments/           # 创建、评估、上传编排
        history/               # 分页、详情、删除
    android/
    ios/
    test/
  server/                      # FastAPI
    app/
      api/                     # 路由层，仅做校验与序列化
      models/                  # SQLAlchemy 表定义
      services/                # 规则引擎、GeoIP、存储、哈希
      repositories/            # 查询封装
      core/                    # 配置、鉴权依赖、日志
    migrations/                # Alembic
    tests/
      fixtures/                # GeoLite2 测试库 + 固定样本
  deploy/
    compose.yaml
    nginx/
  docs/
    architecture.md            # 原方案（不改动）
    api.md
    changes/poc-foundation/    # 本设计
  README.md
```

服务端为单进程 `uvicorn`（`--workers 1`）。SQLite 与单进程是配套约束：多 worker 会放大写锁竞争，本项目不做该优化。

### 2. 数据模型与字段约束

统一约定：所有时间为 `TEXT` 存储的 ISO-8601 UTC（`2026-11-29T10:00:00Z`），SQLite 无原生时间类型；所有主键为 `TEXT`（ULID）；布尔用 `INTEGER 0/1`；金额类不存在。

#### experiments

| 字段 | 类型 | 约束 |
|---|---|---|
| id | TEXT | PK，ULID |
| owner_id | TEXT | NOT NULL，索引；POC 恒为 `local-owner` |
| mode | TEXT | NOT NULL，`CHECK (mode IN ('observed','synthetic'))` |
| status | TEXT | NOT NULL，`CHECK (status IN ('created','evaluated','completed'))` |
| fixture_id | TEXT | NULL；`mode='synthetic'` 时必填 |
| idempotency_key | TEXT | NULL；UNIQUE(owner_id, idempotency_key) |
| created_at | TEXT | NOT NULL |
| updated_at | TEXT | NOT NULL |

约束补强（Alembic 手写 check，SQLite 支持）：

- `CHECK ((mode='synthetic' AND fixture_id IS NOT NULL) OR (mode='observed' AND fixture_id IS NULL))`

#### location_samples

| 字段 | 类型 | 约束 |
|---|---|---|
| id | TEXT | PK |
| experiment_id | TEXT | NOT NULL，FK → experiments.id ON DELETE CASCADE |
| lat | REAL | NOT NULL，`CHECK (lat BETWEEN -90 AND 90)` |
| lon | REAL | NOT NULL，`CHECK (lon BETWEEN -180 AND 180)` |
| accuracy_m | REAL | NOT NULL，`CHECK (accuracy_m >= 0)`；写入前校验非 NaN/Inf |
| source | TEXT | NOT NULL，`CHECK (source IN ('device','synthetic'))` |
| permission_state | TEXT | NOT NULL，`CHECK (permission_state IN ('granted','denied','unavailable'))` |
| captured_at | TEXT | NOT NULL |

每个 experiment 最多一条 location_sample（POC 不做轨迹）。`mode='observed'` 时 `source` 必须为 `device`；`mode='synthetic'` 时必须为 `synthetic`——由服务层强制，DB 层用触发器或应用层断言（择一，倾向应用层，避免 SQLite 触发器迁移成本）。

权限拒绝场景：`permission_state IN ('denied','unavailable')` 时允许创建 experiment，但不写 location_sample，评估结果为 `unknown`。

#### network_samples

| 字段 | 类型 | 约束 |
|---|---|---|
| id | TEXT | PK |
| experiment_id | TEXT | NOT NULL，FK ON DELETE CASCADE |
| source | TEXT | NOT NULL，`CHECK (source IN ('server_observed','fixture'))` |
| masked_ip | TEXT | NOT NULL，IPv4 保留前两段（`203.0.113.x`），IPv6 保留 `/64` 后掩码 |
| ip_hash | TEXT | NOT NULL，SHA-256(salt ∥ 完整 IP)，salt 存服务端配置 |
| fixture_id | TEXT | NULL |
| country | TEXT | NULL |
| city | TEXT | NULL |
| lat | REAL | NULL，`CHECK (lat IS NULL OR lat BETWEEN -90 AND 90)` |
| lon | REAL | NULL，`CHECK (lon IS NULL OR lon BETWEEN -180 AND 180)` |
| radius_km | REAL | NULL |
| db_version | TEXT | NULL，例 `GeoLite2-City 2026-11-05` |
| captured_at | TEXT | NOT NULL |

`source` 与 `fixture_id` 强绑定（r2）：

- `CHECK ((source='fixture' AND fixture_id IS NOT NULL) OR (source='server_observed' AND fixture_id IS NULL))`

`masked_ip` 与 `ip_hash` 成对存在，`fixture` 来源的 `ip_hash` 用文档地址计算（保留可复现性，不代表真实出口）。`country/lat/lon` 全 NULL 表示「无法解析」，必须显式记录而不是省略该行——`unknown` 判定依赖「有网络样本但无坐标」这件事本身。

#### evaluations

| 字段 | 类型 | 约束 |
|---|---|---|
| id | TEXT | PK |
| experiment_id | TEXT | NOT NULL，FK ON DELETE CASCADE |
| result | TEXT | NOT NULL，`CHECK (result IN ('compatible','different','unknown'))` |
| distance_km | REAL | NULL；`result != 'unknown'` 时必填 |
| rule_version | TEXT | NOT NULL，POC 固定 `geocheck-rule/1` |
| reasons | TEXT | NOT NULL，JSON 数组，例 `["geoip_radius_unavailable"]` |
| evaluated_at | TEXT | NOT NULL |

同一 experiment 允许多条 evaluation（规则升级后重跑），读取时取 `evaluated_at` 最大者。这样「重跑」不会覆盖历史，符合 md「记录规则版本」的意图。

#### photos

| 字段 | 类型 | 约束 |
|---|---|---|
| id | TEXT | PK |
| experiment_id | TEXT | NOT NULL，FK ON DELETE CASCADE，UNIQUE |
| storage_key | TEXT | NOT NULL，`{owner_id}/{experiment_id}.jpg` |
| sha256 | TEXT | NOT NULL，64 位十六进制 |
| size_bytes | INTEGER | NOT NULL，`CHECK (size_bytes > 0)` |
| created_at | TEXT | NOT NULL |

UNIQUE(experiment_id) 保证每个实验只有一张照片；上传幂等由独立的 upload_photo scope、请求指纹与响应快照实现。

### 2.1 observed 网络样本的采集时点（r2 决策）

服务端**在 `POST /api/v1/experiments` 请求内重新观测一次**，并把结果与 experiment、location_sample 写入同一事务。

- `GET /api/v1/network/observe` 只做 UI 预览：响应加 `"preview_only": true`，不落库、不参与评估。
- 客户端在任何接口都不传 IP。observed 实验的 `network_samples.source` 恒为 `server_observed`，`fixture_id` 恒为 NULL。
- 预览与落库可能不一致（请求间网络切换）：详情页展示落库值，并提示「以服务端记录为准」。
- 评估只读库，不读请求体，因此无法通过请求体伪造网络证据。

### 3. 一致性判定表（rule_version = `geocheck-rule/1`）

输入：GPS `(lat_g, lon_g, acc_m)`；GeoIP `(lat_i, lon_i, radius_km)`。
`d = haversine(lat_g, lon_g, lat_i, lon_i)`，单位 km，R = 6371.0088。

先判 `unknown`（证据不足），再判是否重叠：

| # | 条件 | result |
|---|---|---|
| 1 | 无 location_sample（权限拒绝 / 不可用） | `unknown` |
| 2 | 无 network_sample | `unknown` |
| 3 | network_sample 无坐标（`lat/lon/radius_km` 任一 NULL，含私网、无法解析） | `unknown` |
| 4 | `accuracy_m` 为 NULL 或 > 50000（50 km，明显不可用的定位） | `unknown` |
| 5 | 有全部输入 | 见下 |

可判定时的阈值（单位 km）：

- `gps_r = accuracy_m / 1000`
- `geo_r = radius_km`
- `overlap = |d - (gps_r + geo_r)|` 无需计算；判定用区间是否相交：
  - `d <= gps_r + geo_r` → `compatible`
  - `d > gps_r + geo_r` → `different`

`different` 额外要求距离超出幅度足够大，避免舍入抖动误判：

- `d - (gps_r + geo_r) >= max(50, 2 * gps_r)` → `different`
- 否则（超出但在容差带内）→ `compatible`，`reasons` 追加 `within_tolerance_band`

`reasons` 枚举（固定词表，便于测试断言）：

| code | 含义 |
|---|---|
| `no_location` | 无定位样本 |
| `no_network` | 无网络样本 |
| `geoip_unresolved` | IP 无法解析或私网 |
| `geoip_no_radius` | 有坐标但缺半径 |
| `gps_low_quality` | accuracy_m 不可用 |
| `within_tolerance_band` | 超出半径但在容差带内 |
| `distance_over_threshold` | 超出半径且达到判定阈值 |
| `radius_not_boundary` | 恒出现，声明 GeoIP 半径非严格边界 |

`radius_not_boundary` 恒在 `reasons` 中，保证每条 evaluation 都显式携带「不是真实性证明」这一解释。

判定函数签名（纯函数，测试缝合点）：

```python
def evaluate(gps: GpsSample | None, geoip: GeoIpSample | None) -> Evaluation
```

不读数据库、不读时钟。`distance_km` 保留 3 位小数。

### 4. API 契约

通用：

- 前缀 `/api/v1`，除 `/healthz` 外全部要求 `Authorization: Bearer <API_TOKEN>`。
- 令牌错误 → `401 {"error":{"code":"unauthorized","message":"..."}}`。使用 `secrets.compare_digest` 比较。
- 资源不属于 `owner_id` → `404`（不区分「不存在」与「无权限」，防枚举）。
- 错误体统一 `{"error":{"code":str,"message":str}}`；校验失败 `422` 附 `{"error":{"code":"validation_error","fields":{...}}}`。
- 所有响应 `Cache-Control: no-store`。

| 方法 | 路径 | 请求 | 响应 |
|---|---|---|---|
| GET | `/healthz` | — | `200 {"status":"ok","version":"0.1.0"}`，无鉴权、无敏感信息 |
| GET | `/api/v1/network/observe` | — | `200 NetworkObservation` |
| GET | `/api/v1/fixtures` | — | `200 {"items":[Fixture]}` |
| POST | `/api/v1/experiments` | `CreateExperimentRequest` + 可选 `Idempotency-Key` 头 | `201 Experiment` / 幂等命中 `200` |
| POST | `/api/v1/experiments/{id}/evaluate` | `{}`（空体） | `200 Evaluation` |
| POST | `/api/v1/experiments/{id}/photo` | multipart `file` + 可选 `Idempotency-Key` | `201 Photo` / `409 photo_exists` |
| GET | `/api/v1/experiments/{id}` | — | `200 ExperimentDetail` |
| GET | `/api/v1/experiments?limit&cursor` | `limit` 1–50 默认 20 | `200 {"items":[...],"next_cursor":str\|null}`；稳定序 `ORDER BY created_at DESC, id DESC`，cursor = base64(`created_at\|id`)，取该元组之后的页 |
| DELETE | `/api/v1/experiments/{id}` | — | `204`；不存在/非本人 `404` |

#### NetworkObservation

```json
{
  "observed_ip_masked": "203.0.113.x",
  "source": "server_observed",
  "resolved": true,
  "country": "CN",
  "city": "Hangzhou",
  "lat": 30.2936,
  "lon": 120.1614,
  "radius_km": 50,
  "db_version": "GeoLite2-City 2026-11-05",
  "captured_at": "2026-11-29T10:00:00Z",
  "notes": []
}
```

无法解析时 `resolved=false`，`country/city/lat/lon/radius_km` 全为 `null`，`notes` 含 `geoip_unresolved` 或 `private_address`。完整 IP 不出现于任何响应；仅以 `ip_hash` 形式留存在库。

#### Fixture

```json
{
  "id": "fx-tokyo-01",
  "label": "东京（虚构样本）",
  "ip": "192.0.2.10",
  "country": "JP",
  "city": "Tokyo",
  "lat": 35.6895,
  "lon": 139.6917,
  "radius_km": 80,
  "db_version": "fixture/1"
}
```

全部 IP 必须落在 RFC 5737 段：`192.0.2.0/24`、`198.51.100.0/24`、`203.0.113.0/24`。服务端启动时断言此约束，防止误引真实 IP。

#### CreateExperimentRequest

```json
{
  "mode": "synthetic",
  "fixture_id": "fx-tokyo-01",
  "location": {
    "lat": 35.68, "lon": 139.76, "accuracy_m": 30,
    "source": "synthetic", "permission_state": "granted",
    "captured_at": "2026-11-29T10:00:00Z"
  }
}
```

校验：

- `lat ∈ [-90, 90]`、`lon ∈ [-180, 180]`、`accuracy_m` 有限且 ≥ 0（Pydantic `allow_inf_nan=False`）。
- `mode='synthetic'` 必须带 `fixture_id` 且存在于 `server/app/data/fixtures.json` 种子（r2：fixture 不建数据表，`fixture_id` 是逻辑外键，DB 层不加 FK）；`mode='observed'` 禁止带 `fixture_id`。
- `mode='observed'` 时 `location.source` 必须 `device`；`mode='synthetic'` 时必须 `synthetic`。
- `location` 可为 `null`，此时 `permission_state` 必须为 `denied`/`unavailable`。

#### Experiment / ExperimentDetail

```json
{
  "id": "01JC...", "mode": "synthetic", "status": "created",
  "fixture_id": "fx-tokyo-01",
  "created_at": "...", "updated_at": "...",
  "location_sample": { "...": "..." },
  "network_sample": { "...": "..." },
  "evaluation": { "result": "compatible", "distance_km": 3.412,
                  "rule_version": "geocheck-rule/1",
                  "reasons": ["radius_not_boundary"], "evaluated_at": "..." },
  "photo": { "sha256": "...", "size_bytes": 143210, "created_at": "..." }
}
```

`Experiment`（列表项）只含 `id/mode/status/created_at/evaluation.result`；`photo` 只在详情中给出元数据，不返回 URL（图片通过带鉴权的内部端点或直接不暴露；POC 阶段不提供下载接口，只提供哈希，避免把「实验图片」当证据分发）。

#### 幂等语义

- 请求头 `Idempotency-Key` 存在时，`(owner_id, key, scope)` 唯一。首次成功返回 201，同键重放返回首次结果的完整响应体与 `200`（按首次状态码记录于 `idempotency_records` 辅助表：`owner_id, key, scope, resource_id, status_code, created_at`）。
- 同键不同请求体 → `409 idempotency_conflict`（比较规范化 JSON 的 SHA-256）。
- 未带键时 POST 不幂等；照片上传仍受 `UNIQUE(experiment_id)` 保护。

### 5. 网络与可信代理

- Nginx 为唯一公网入口，`proxy_set_header X-Forwarded-For $remote_addr;`（用 `$remote_addr` 而非 `$proxy_add_x_forwarded_for`，覆盖客户端伪造的转发头）。
- FastAPI 侧**不**使用 `request.client` 之外的推断；服务读取配置 `TRUSTED_PROXY_COUNT`（默认 `0`：完全忽略 XFF，仅用 `request.client.host`；compose 中设 `1`：取 XFF 最右侧 1 个值），并校验其为合法 IP，否则回退 `request.client.host`。
- 残留风险（显式声明）：`TRUSTED_PROXY_COUNT=1` 时直连 api 容器就能伪造 XFF，因而不映射 api 到宿主端口；开发/测试环境保持 `0`。
- 私网判定用 `ipaddress.ip_address(ip).is_private | is_loopback | is_link_local | is_reserved`，命中则 `resolved=false` + `notes:["private_address"]`，不查询 GeoIP。
- GeoLite2 缺失或加载失败：服务仍启动，`/network/observe` 返回 `resolved=false` + `notes:["geoip_unavailable"]`，`/healthz` 保持 `ok` 但附 `geoip` 状态字段。更新失败继续用旧库并显示版本。

### 6. 客户端设计

- `LocationProvider` 接口：`Future<LocationReading> read()`；实现 `DeviceLocationProvider`（Geolocator）与 `ManualLocationProvider`（表单输入）。权限拒绝抛 `LocationPermissionDenied`，UI 不构造假坐标。
- `NetworkClient.observe()`：不带任何客户端自报 IP；仅解析服务端响应。
- 水印渲染：`Canvas` 纯函数 `renderWatermark(ExperimentWatermark) -> Uint8List`（测试缝合点，在 `flutter test` 中用无相机路径验证）。水印必须包含：
  - 「实验数据 · 非出勤证明」大字
  - 实验编号、服务器时间、数据来源（`device`/`synthetic`）、脱敏 IP
  - 合成模式附加「模拟位置」角标
- 上传：先创建实验 → 评估 → 拍照 → 水印 → 上传 → 展示 SHA-256。断网时任务进本地队列（仅 POC 内存队列），重试使用同一 `Idempotency-Key`。

### 7. 部署参数（本机 Compose，ECS 待 M4 实测）

| 项 | 值 |
|---|---|
| 服务 | `nginx`（80/443）、`api`（仅 expose 8000，不映射宿主） |
| 卷 | `data/sqlite`、`data/photos`、`data/geoip` |
| 上传上限 | Nginx `client_max_body_size 12m`；FastAPI 校验 ≤ 10 MB，且仅接受 `image/jpeg` |
| 频率限制 | Nginx `limit_req zone=api burst=20 nodelay rate=10r/s` |
| 日志 | `log-driver json-file`, `max-size=10m`, `max-file=3` |
| 保留 | `RETENTION_DAYS=7`，定时任务每分钟删除过期实验（含文件），备份同策略 |
| 环境变量 | `API_TOKEN`、`IP_HASH_SALT`、`TRUSTED_PROXY_COUNT`（默认 `0`，compose 中为 `1`）、`RETENTION_DAYS=7`、`MAX_UPLOAD_BYTES=10485760` |
| 保留任务 | 不在 uvicorn 内起后台线程（单进程无调度器）；`deploy/compose.yaml` 中用同镜像的 `retention` 旁容器跑 `python -m app.retention` |
| 备份 | 每日 `sqlite3 .backup` + `photos/` 打包，恢复演练一次 |

### 8. 测试种子与用例

`server/tests/fixtures/`：

- `geoip_test.mmdb`：用 `maxminddb-writer` 生成的最小库，含 `192.0.2.10 → JP/Tokyo`、`198.51.100.7 → 无坐标`、`203.0.113.99 → 无条目`。
- `fixtures.json`：与 `GET /fixtures` 同源，三条样本（东京、圣保罗、未知）。
- `photo.jpg`：1×1 JPEG 与 12 MB 超限文件。

规则用例（纯函数，无 IO）：

| 用例 | 输入 | 期望 |
|---|---|---|
| 完全重叠 | d=3km, gps_r=0.03, geo_r=80 | `compatible` |
| 典型差异 | d=8000km, gps_r=0.05, geo_r=50 | `different` |
| 临界限内 | d=78, geo_r=50, gps_r=0.03 | `compatible` + `within_tolerance_band` |
| 临界限外 | d=191, geo_r=50, gps_r=0.03 | `different` |
| 无定位 | gps=None | `unknown` + `no_location` |
| 私网 IP | 观测样本无坐标 | `unknown` + `geoip_unresolved` |
| 极端坐标 | lat=90, lon=180 | 正常计算，不抛异常 |
| 低质量定位 | accuracy_m=60000 | `unknown` + `gps_low_quality` |

集成用例：

- 伪造 `X-Forwarded-For: 8.8.8.8` → 观测 IP 仍为真实对端。
- `synthetic` 实验无 `fixture_id` → 422；`observed` 带 `fixture_id` → 422。
- 同键重放 → 相同 `id`，201 后 200；同键不同体 → 409。
- 重复上传照片 → 409，磁盘只有一个文件。
- 删除实验 → 记录 404、图片文件消失。
- 超 10 MB 上传 → 413。
- 两种 mode 的数据互不覆盖：`observed` 实验的 `network_samples.source` 恒为 `server_observed`。

客户端用例：水印文本断言、权限拒绝时不出假坐标、断网重试不产生重复实验。

### 9. 对方案 v0.1 的修订建议

以下为细化时发现需要与 md 对齐或补充的点，建议回写进 `docs/architecture.md`：

1. 补 `idempotency_records` 表（md 只提「支持幂等键」，未给存储）。
2. `network_samples` 补 `ip_hash` 与 `masked_ip` 成对约束（md「默认不长期保存完整 IP」需要可校验手段）。
3. 规则判定需要容差带，否则 `unknown` 与 `compatible` 之间会出现抖动误判为 `different`。
4. `photos` 需显式 `UNIQUE(experiment_id)` 才能落实上传幂等。
5. `/healthz` 应附 `geoip` 状态（md 要求「更新失败显示版本状态」，healthz 是最自然的暴露点）。

---

## Approval

Status: approved
Approved revision: 2
Approved content SHA-256: 4c0cfe6fdccb0343136d45962e45e5f81162419238f47e3ab7d0c9a6d0c38556
Evidence: 会话内用户确认
- 「可以按照这个设计方案来吗」→ 认可 `docs/architecture.md` v0.1 作为实现依据
- 决策 1 采集时点：用户答「1. 重新观测」→ 采纳 POST 内重新观测（§2.1）
- 决策 2 范围：用户答「2.先让后端跑通」→ 本轮仅服务端切片 1–5 + 8

## Acceptance Criteria

- [x] 服务端覆盖 md 第 4–6 节：API schema、字段约束、判定表均有实现与测试
- [x] 判定规则对 8 条纯函数用例给出唯一确定的 `result` 与 `reasons`
- [x] 每个 API 端点写明请求体、响应体、错误码与鉴权行为，并有测试断言
- [x] 身份模型为单令牌 + 恒定 `owner_id`，未来换 JWT 不改表结构
- [x] `device` 与 `synthetic` 两类数据不可互相覆盖（§2.1 + fixture 校验）
- [x] 本机 Compose 可启动、`/healthz` 通，ECS 相关参数标注「待实测」
- [x] 保留任务可独立运行，删除过期记录与磁盘文件

## Implementation

- [x] 切片 1：服务端骨架 + `/healthz` + 鉴权依赖
- [x] 切片 2：`geocheck-rule/1` 纯函数 + 表驱动测试
- [x] 切片 3：`/network/observe` + 信任代理头 + GeoIP 缺失降级
- [x] 切片 4：实验创建/评估/查询/删除 + 幂等键
- [x] 切片 5：照片上传 + SHA-256 + 大小/类型限制
- [x] 切片 8：Compose 本机联调 + 保留策略
- [ ] 推迟：切片 6–7（Flutter 骨架、水印渲染）——需 Flutter / Android SDK / Xcode

## 偏差记录

- 已引入 Alembic：0001 为原 schema 基线，0002 增加可靠性字段和文件清理任务。
- 缝合点沿用 r1 §8 与上方 Implementation，实施中不新增未约定的缝合点。
- `idempotency_records` 增加 `request_hash`：没有它就区分不了「同键同体」（返回 200）与「同键异体」（409）。
- 新增错误码 `client_ip_unavailable`（422）：observed 实验拿不到对端 IP 时拒绝创建，而不是写入空 IP 行；`masked_ip` 的 NOT NULL 约束因此不必放宽。
- `mask_ip` 按 r1 示例实现为保留前三段（`203.0.113.x`），与「保留前两段」的文字描述不一致，取示例。
- 照片先读取、校验和计算哈希，再在写事务内检查重放、资源及状态。无键重复有效 JPEG 返回 409。
- nginx 端口只绑 `127.0.0.1`：真机联调时观察到外部地址探测 `/api/student`，本机 POC 不应暴露到所有网卡。
- 基础镜像可覆盖（`PYTHON_IMAGE` / `NGINX_IMAGE`）：本机 Docker Hub 不可达，实际用 ECR 镜像与本地 `nginx:stable-alpine` 构建。

## Delivery

已交付服务端与部署，验收全部通过。

验证记录：

| 检查 | 结果 |
|---|---|
| `uv run pytest` | 92 passed, 1 skipped |
| `docker compose up -d --build` | api healthy、nginx、retention 均运行 |
| `deploy/smoke.sh`（经 nginx 的真实 HTTP） | 全部 PASS（鉴权 401、伪造 XFF 被丢弃、observed 服务端采集、幂等重放 200 与冲突 409、规则 compatible、校验 422、照片 201/409/415/413、删除 204→404） |
| 删除是否清磁盘 | 照片数 3 → 上传后 4 → 删除后 3 |
| `python -m app.retention --once` | removed 0（无过期数据） |
| `network_samples` 抽样 | `masked_ip` 为 `172.31.0.x` / `192.0.2.x`，`ip_hash` 64 位，库内无完整 IP |

未验证 / 未运行：

- **真实 GeoLite2 库**：`test_public_peer_resolves_against_real_database` 保持 skip。本机 GitHub 不可达，GeoLite2 需许可下载；地理映射逻辑由注入桩覆盖，第三方库格式未验证。
- **ECS 部署、HTTPS、备案**：未开始，参数仍为「待实测」。
- **Flutter 客户端**：未开始。


## 后端可靠性修订（2026-11-30）

保留单实例 FastAPI、SQLite、共享令牌和现有规则版本。服务层控制写事务，使用 BEGIN IMMEDIATE 串行化 API 与保留进程写入。同步处理器在线程池执行数据库、JPEG 解码和磁盘工作。创建及上传原子保存幂等快照，删除清除快照并留下默认七天删除标记。上传使用独立文件名，提交失败补偿删除；持久化文件清理队列每分钟重试，超过一小时的无引用图片由孤立文件扫描回收。

Alembic 0001 固定旧 schema，0002 增加快照、删除标记和清理队列。升级已有库须停写并配套备份数据库及图片，迁移恢复可重建创建响应，无法修复时输出诊断。Flutter、水印客户端及 ECS 仍属后续里程碑。接口细节见 docs/api.md，升级与回退操作见 README.md。

### 可靠性计划验收证据

2026-11-30，使用临时数据库、固定旧 schema 样本及独立 `geocheck-acceptance` Compose project，未升级已有实例的数据目录。

| 计划要求 | 证据 |
|---|---|
| 原子创建、短写事务、跨进程互斥、锁超时 503 | `test_create_commit_failure_is_atomic`、`test_cross_process_writer_lock`、`test_lock_timeout_is_retryable`、`test_commit_lock_timeout_rolls_back` |
| 并发上传不覆盖、数据库哈希等于文件哈希 | `test_different_concurrent_photos_never_overwrite`、`test_upload_replay_and_delete` |
| 创建/上传同键重放、不同内容冲突、固定响应快照 | `test_concurrent_create`、`test_snapshot_and_tombstone`、`test_upload_fingerprint_includes_resource_and_bytes` 及既有幂等冲突测试 |
| 删除/过期保护、清除快照、保护期结束清理 | `test_snapshot_and_tombstone`、`test_expiry_clears_snapshot_and_tombstone_can_expire` |
| 文件删除失败重试、提交失败补偿、进程中断孤立文件回收 | `test_cleanup_failure_is_retried`、`test_commit_failure_cleans_upload`、`test_orphan_sweep_preserves_recent_files` |
| 状态、权限、时间、游标、键、JPEG、字节/像素边界 | `test_photos.py`、`test_invalid_inputs_are_structured`、`test_utc_normalization_and_permission_agreement`、`test_pixels_and_truncation_rejected` |
| 旧库升级保留记录/照片引用、可重复执行、配套恢复、异常诊断 | `test_migrations.py` |
| 官方代理链路 | Dockerfile 使用 `--no-proxy-headers --no-access-log`；实际容器内 Uvicorn 对非法 XFF 保留 socket 对端 `127.0.0.x`，Nginx 冒烟拒绝伪造 `8.8.8.8` |
| 日志最小化与保留 | 实际 HTTP 请求的三条日志均匹配“32位请求ID GET 200 耗时”，不含查询参数/IP；保留容器 `--once` 验证跨日归档及七天前日志删除；`test_log_retention.py` |
| 可重复冒烟与清理 | 隔离环境多次运行 `deploy/smoke.sh` 全部通过，运行后 experiments 数量为零 |

全量测试 92 passed、1 skipped（缺 GeoIP 测试数据库），存在一条上游 Starlette/httpx 弃用提示。数据库和图片升级/回退操作见 README；生产实例未在本轮自动迁移。Nginx 错误日志 copy/truncate 轮转存在瞬间少量日志丢失窗口，已在启动说明记录。

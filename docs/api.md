# API

前缀 `/api/v1`。除 `/healthz` 外全部要求 `Authorization: Bearer <API_TOKEN>`。

错误体统一 `{"error":{"code":str,"message":str}}`；字段校验失败为 `422` 且附 `"fields":{...}`。
资源不存在 **与** 不属于当前 owner 都返回 `404 not_found`（防枚举）。所有响应 `Cache-Control: no-store`。

## GET /healthz

无鉴权。`{"status":"ok","version":"0.1.0","geoip":{"loaded":false,"db_version":null}}`

## GET /api/v1/network/observe

观测真实对端 IP 与地理区域。**只做预览，不落库**（`preview_only: true`）；实验证据在创建实验时由服务端重新观测。

```json
{
  "observed_ip_masked": "81.2.69.x",
  "source": "server_observed",
  "resolved": true,
  "country": "GB",
  "city": "London",
  "lat": 51.5074,
  "lon": -0.1198,
  "radius_km": 50,
  "db_version": "GeoLite2-City 2026-11-05",
  "captured_at": "2026-11-29T10:00:00Z",
  "preview_only": true,
  "notes": []
}
```

完整 IP 不出现在任何响应中。`notes` 取值：`private_address`、`geoip_unresolved`、`geoip_no_radius`、`geoip_unavailable`、`client_ip_unknown`。

IP 解析规则：`TRUSTED_PROXY_COUNT=0`（默认）完全忽略 `X-Forwarded-For`；`=1`（compose）取最右侧一跳。非法值回退到 socket 对端。

## GET /api/v1/fixtures

预置实验样本。IP 必须落在 RFC 5737 段，启动时校验。

```json
{"items":[{"id":"fx-tokyo-01","label":"东京（虚构样本）","ip":"192.0.2.10","country":"JP",
           "city":"Tokyo","lat":35.6895,"lon":139.6917,"radius_km":80,"db_version":"fixture/1"}]}
```

## POST /api/v1/experiments

可选请求头 `Idempotency-Key`。`201` 创建；同键重放返回首次结果与 `200`；同键不同体返回 `409 idempotency_conflict`。

```json
{
  "mode": "synthetic",
  "fixture_id": "fx-tokyo-01",
  "location": {"lat": 35.68, "lon": 139.76, "accuracy_m": 30,
               "source": "synthetic", "permission_state": "granted",
               "captured_at": "2026-11-29T10:00:00Z"}
}
```

校验规则：

- `mode=synthetic` 必须带已知 `fixture_id`；`mode=observed` 禁止带 `fixture_id`。
- `location.source` 必须与 mode 匹配（`observed→device`，`synthetic→synthetic`）。
- `location=null` 时 `permission_state` 必须是 `denied`/`unavailable`；反之必须是 `granted`。
- `lat ∈ [-90,90]`、`lon ∈ [-180,180]`、`accuracy_m` 有限且 ≥ 0。
- 客户端不能传 IP：`observed` 的网络样本在**本次请求内**由服务端采集并落库。
- 拿不到对端地址时拒绝创建：`422 client_ip_unavailable`（不会写入空 IP 行）。

## POST /api/v1/experiments/{id}/evaluate

空请求体。写入一条 `evaluations` 记录并把未完成实验状态改为 `evaluated`；重复评估会追加历史记录。

```json
{"result":"compatible","distance_km":6.279,"rule_version":"geocheck-rule/1",
 "reasons":["radius_not_boundary"],"evaluated_at":"2026-11-29T10:01:00Z"}
```

规则 `geocheck-rule/1`：`unknown`（缺定位 / 缺网络样本 / 无坐标 / 缺半径 / 精度 > 50 km）优先；
否则 `d ≤ gps_r + geo_r` 为 `compatible`，超出量 `< max(50 km, 2·gps_r)` 时仍是 `compatible` 并附 `within_tolerance_band`，否则 `different`。

## POST /api/v1/experiments/{id}/photo

`multipart/form-data`，字段名 `file`；仅 `image/jpeg`，≤ `MAX_UPLOAD_BYTES`（默认 10 MB），完整解码校验 JPEG。

`201 {"sha256":"...","size_bytes":143210,"created_at":"..."}`，实验状态改为 `completed`。
重复上传 `409 photo_exists`（`photos.experiment_id` 唯一）；类型不符 `415`；超限 `413`。

## GET /api/v1/experiments/{id}

```json
{"id":"01JC...","mode":"synthetic","status":"completed","fixture_id":"fx-tokyo-01",
 "created_at":"...","updated_at":"...",
 "location_sample":{...},"network_sample":{...},"evaluation":{...},
 "photo":{"sha256":"...","size_bytes":143210,"created_at":"..."}}
```

不返回图片 URL：POC 只暴露哈希，避免把实验图片当证据分发。

## GET /api/v1/experiments?limit=&cursor=

`limit` 1–50（默认 20）。稳定序 `created_at DESC, id DESC`，`cursor` 为 `base64url("created_at|id")`。
列表项只含 `id/mode/status/created_at/evaluation.result`。

## DELETE /api/v1/experiments/{id}

`204`，事务删除关联样本和评估记录，登记磁盘图片清理任务。
## 可靠性契约

创建与上传均支持 `Idempotency-Key`（1–128 个可见 ASCII 字符，不含空格）。键按 owner 和操作隔离；首次成功 201，同键同内容返回首次响应快照与 200，同键不同内容返回 409。上传指纹包含实验 ID 和原始字节 SHA-256，重放不写文件；创建重放不重新观测网络。删除及过期后清除快照，保留最小删除标记，保护期内返回 `410 resource_deleted`；`TOMBSTONE_DAYS` 默认 7，期满由每分钟任务清理。

有定位时 `location.permission_state` 必须为 `granted`，顶层权限可省略，提供时必须一致；无定位时顶层权限必须为 `denied` 或 `unavailable`。`captured_at` 必须是合法带时区时间，归一化为 UTC；非法时间、游标和幂等键返回结构化 422。

上传前必须已评估，否则 `409 invalid_state`。JPEG 经过完整解码，拒绝损坏、截断和仅有魔数的文件；原始字节用于存储及哈希。默认字节上限 10 MB，`MAX_IMAGE_PIXELS` 默认 25000000。无键重复上传仍返回 `409 photo_exists`。完成后重新评估追加历史，状态保持 `completed`。

`compatible` 表示“在规则容差内相容”，不表示位置相同；容差算法及 `geocheck-rule/1` 保持不变。

删除先原子提交资源删除与文件清理任务，再尝试删除磁盘文件；失败每分钟重试。SQLite 写锁等待超时返回 `503 database_busy`，客户端可退避后用原幂等键重试。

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

空请求体。写入一条 `evaluations` 记录并把实验状态改为 `evaluated`；重复评估会追加历史记录。

```json
{"result":"compatible","distance_km":6.279,"rule_version":"geocheck-rule/1",
 "reasons":["radius_not_boundary"],"evaluated_at":"2026-11-29T10:01:00Z"}
```

规则 `geocheck-rule/1`：`unknown`（缺定位 / 缺网络样本 / 无坐标 / 缺半径 / 精度 > 50 km）优先；
否则 `d ≤ gps_r + geo_r` 为 `compatible`，超出量 `< max(50 km, 2·gps_r)` 时仍是 `compatible` 并附 `within_tolerance_band`，否则 `different`。

## POST /api/v1/experiments/{id}/photo

`multipart/form-data`，字段名 `file`；仅 `image/jpeg`，≤ `MAX_UPLOAD_BYTES`（默认 10 MB），校验 JPEG 头部。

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

`204`，同时删除关联样本、评估记录与磁盘图片文件。
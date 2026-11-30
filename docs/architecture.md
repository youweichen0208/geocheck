# GeoCheck Lab — 跨平台定位与水印相机实验平台

版本：v0.1（POC 设计）

## 1. 目标与边界

在 Android、iOS 自建客户端内研究设备定位、IP 地理位置估计、图像水印和实验打卡规则。使用真实观测与独立测试数据开展可复现实验。实验不接入第三方考勤系统，不修改其他 App 的位置，不生成可冒充真实出勤的记录。所有实验图片必须包含显著的“实验数据 / 非出勤证明”标记。

## 2. 架构

```mermaid
flowchart TD
    A[Android] --> F[Flutter / Dart]
    I[iOS] --> F
    F --> L[Location Provider]
    F --> N[Network Diagnostics]
    F --> C[Camera / Watermark]
    F --> E[Experiment UI]
    F -->|HTTPS / Token| G[Nginx on Alibaba Cloud ECS]
    G --> B[FastAPI]
    B --> V[Validation Engine]
    B --> P[GeoIP Service]
    B --> R[Experiment and Check-in Service]
    P --> M[(GeoLite2)]
    R --> S[(SQLite)]
    R --> O[Private Image Storage]
```

客户端统一采用 Flutter、Riverpod、Dio、Geolocator、Camera 和 Canvas；按需使用 Platform Channel。后端采用 FastAPI、Pydantic、SQLAlchemy、SQLite、GeoLite2；Nginx 提供 HTTPS，Docker Compose 管理部署。上述依赖为建议，实际版本需在 POC 中验证并锁定。

## 3. 核心模块

### 3.1 位置服务

抽象 `LocationProvider`，包括设备定位与应用内实验数据两种实现。真实模式调用系统授权定位；测试模式在自建 App 内输入经纬度、误差和测试场景。校验纬度 [-90,90]、经度 [-180,180]、误差为有限非负值。记录采集时间、来源与权限状态。拒绝定位权限时允许继续网络实验，不构造真实坐标。

Android 和 iOS 分别使用官方开发环境测试自身应用的定位处理；真实相机与权限在真机验证。客户端自报来源只是实验元数据，不是设备真实性证明。

### 3.2 网络诊断

真实模式：后端通过可信接入层获取实际请求对端 IP，解析国家、城市、中心坐标、误差半径与数据版本。私网、无法解析或缺少坐标的地址标记为未知。Nginx 覆盖不可信转发头，FastAPI 仅信任受控代理。

实验模式：以服务端预置 `fixture_id` 切换虚拟网络地理位置样本，使用 RFC 5737 文档地址（如 192.0.2.10）与虚构坐标；不改变设备实际网络出口。真实网络对照通过用户正常使用的 Wi-Fi、蜂窝网络分别请求自建服务进行观测。记录 observed_ip 与 fixture 分离，不能互相覆盖。服务器部署地域不代表客户端出口地域。

### 3.3 一致性校验

通过 Haversine 计算 GPS 坐标与 GeoIP 区域中心的球面距离。输出 `compatible`（在规则容差内相容）、`different`（估计范围存在差异）或 `unknown`（证据不足）。保留距离、GPS 精度、GeoIP 半径、数据库版本和规则版本。此规则仅用于自建实验场景的解释性对照；GeoIP 半径非严格边界，不能用来证明设备位置或考勤真实性。实验模式与观测模式均不产生真实出勤通过标记。

### 3.4 水印相机与实验记录

相机采集 → 生成实验记录 → 服务端分配实验编号与服务器时间 → 客户端渲染显著实验水印 → 上传图片 → 服务端计算 SHA-256 并保存记录。水印显示数据来源、实验编号、时间、实验位置与非出勤证明标识；默认不展示完整 IP。服务端哈希可发现已存储字节的后续变化，不能证明拍摄地点、时间或原始照片真实性。

## 4. API 设计

| 方法 | 路径 | 用途 |
|---|---|---|
| GET | /healthz | 健康检查，不返回敏感信息 |
| GET | /api/v1/network/observe | 观测真实网络 IP 与地理区域 |
| GET | /api/v1/fixtures | 读取预置实验网络场景 |
| POST | /api/v1/experiments | 创建实验，记录模式与位置样本 |
| POST | /api/v1/experiments/{id}/evaluate | 运行自建位置对照规则 |
| POST | /api/v1/experiments/{id}/photo | 上传实验图片 |
| GET | /api/v1/experiments/{id} | 读取实验结果 |
| GET | /api/v1/experiments | 分页获取历史记录 |
| DELETE | /api/v1/experiments/{id} | 删除记录及关联图片 |

所有业务接口要求身份验证和资源归属检查。真实网络 IP 由服务端采集，不接受客户端传入的 IP 作为真实证据。实验接口通过预置 fixture ID 指定模拟样本，服务端强制标注实验模式。创建与上传支持幂等键。

## 5. 数据模型

| 表 | 主要字段 |
|---|---|
| experiments | id, owner_id, mode, created_at, status |
| location_samples | experiment_id, lat, lon, accuracy_m, source, captured_at |
| network_samples | experiment_id, source, masked_ip, fixture_id, country, city, lat, lon, radius_km, db_version |
| evaluations | experiment_id, result, distance_km, rule_version, reasons, evaluated_at |
| photos | experiment_id, storage_key, sha256, size_bytes, created_at |

mode 取 observed 或 synthetic；source 区分设备上报、服务器观测、实验样本。状态流转：created → evaluated → completed；失败可重试，不可静默转为 completed。服务端时间统一使用 UTC，客户端本地展示。

## 6. 客户端页面

- 首页：实验模式、真实定位与网络观测状态。
- 实验配置：应用内坐标、预置网络样本、误差参数；明确模拟标签。
- 一致性分析：坐标范围、距离、数据来源、结果解释。
- 水印相机：拍照、实验水印预览、上传。
- 历史记录：实验结果、证据与删除入口。

## 7. 工程结构

```text
geocheck-lab/
  mobile/
    lib/
      core/
      features/{location,network,camera,experiments,history}/
    android/
    ios/
    test/
  server/
    app/{api,models,services,repositories}/
    migrations/
    tests/fixtures/
  deploy/
    compose.yaml
    nginx/
  docs/
    architecture.md
    api.md
  README.md
```

## 8. 阿里云部署

建议杭州 ECS 2 vCPU、2 GB RAM、20–40 GB 磁盘；现有 2 核 1 GB 实例可在确认剩余资源后用于低流量 POC。容器采用 Nginx 与单进程 FastAPI，SQLite、GeoLite2 与实验图片使用持久卷。FastAPI 不暴露公网端口，SSH 限制授权来源，HTTPS 对外；按需配置域名及适用的备案要求。配置上传大小、请求频率、存储配额、日志轮转及备份恢复演练。GeoIP 数据库按授权条款定期更新，更新失败继续使用旧版并显示版本状态。

默认不长期保存完整 IP；精确位置、图片按敏感数据处理，需明确授权。实验记录默认保留 7 天（可配置），支持删除关联文件，备份同样遵循保留策略。令牌不得写入仓库或日志。不需要 Kubernetes、Redis 或托管数据库。

## 9. 研发里程碑与验收

| 阶段 | 内容 | 验收 |
|---|---|---|
| M1 | Flutter 双端基础与 FastAPI | Android、iOS 可登录并调用 HTTPS 接口 |
| M2 | 定位与网络观测、独立样本 | 真实与模拟来源不可混淆；权限拒绝及无法解析可处理 |
| M3 | 一致性分析与水印相机 | 重叠、差异、未知场景正确展示；图片带明显实验标识 |
| M4 | ECS 部署与真机联调 | 双端记录可查、越权被拒、重复提交幂等、备份恢复通过 |

测试还需覆盖极端经纬度、IP 数据缺失、客户端伪造转发头、上传超限、断网重试、删除记录、两类数据隔离与图片存储完整性。建议先进行模拟器测试，再各用一台 Android 与 iOS 真机验收。

## 10. 设计假设及限制

单用户或小团队、低并发、单实例部署；Flutter 插件具体版本、设备 OS 兼容范围、现有 ECS 剩余资源尚未实测。实验数据源不改变其他应用的位置或网络，不包含第三方考勤系统兼容承诺。项目目前为架构方案，尚未编写或部署实现。

## 官方参考

- [Flutter 支持平台](https://docs.flutter.dev/reference/supported-platforms)
- [Android Emulator 测试能力](https://developer.android.com/studio/run/emulator-extended-controls)
- [Apple Xcode 定位测试](https://developer.apple.com/documentation/xcode/simulating-location-in-tests)
- [MaxMind GeoLite2](https://dev.maxmind.com/geoip/geolite2-free-geolocation-data/)
- [MaxMind 地理位置精度](https://support.maxmind.com/knowledge-base/articles/maxmind-geolocation-accuracy)
- [FastAPI 可信代理](https://fastapi.tiangolo.com/advanced/behind-a-proxy/)


## 后端可靠性修订（2026-11-30）

保留单实例 FastAPI、SQLite、共享令牌和现有规则版本。服务层控制写事务，使用 BEGIN IMMEDIATE 串行化 API 与保留进程写入。同步处理器在线程池执行数据库、JPEG 解码和磁盘工作。创建及上传原子保存幂等快照，删除清除快照并留下默认七天删除标记。上传使用独立文件名，提交失败补偿删除；持久化文件清理队列每分钟重试，超过一小时的无引用图片由孤立文件扫描回收。

Alembic 0001 固定旧 schema，0002 增加快照、删除标记和清理队列。升级已有库须停写并配套备份数据库及图片，迁移恢复可重建创建响应，无法修复时输出诊断。Flutter、水印客户端及 ECS 仍属后续里程碑。接口细节见 docs/api.md，升级与回退操作见 README.md。

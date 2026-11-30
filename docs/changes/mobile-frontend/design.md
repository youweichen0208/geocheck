# GeoCheck Flutter 客户端

状态：设计待确认（revision 1）
来源方案：`docs/frontend-design.md`（用户提供，已保存并完成 M0 源码对齐）
本次范围：新增 `mobile/`；复用现有 `server/` 与 `deploy/`，不改变服务端公共契约。

## Goal

交付 GeoCheck 的 Flutter Android/iOS 客户端及可自动验证的核心行为：

- M1：语义主题、四 Tab App Shell、设置、服务连接、安全凭证存储和公共状态组件。
- M2：真实 GPS 与服务端网络预览的独立状态；独立模拟样本表单、实验创建/评估、权威结果报告。
- M3：相机权限与生命周期、统一水印预览和 JPEG 导出、本地保存、显式关联上传、实验历史查询/详情/删除。
- 使用现有本地 FastAPI/Compose 做真实 HTTP 联调；运行 `flutter analyze`、`flutter test` 及当前环境可执行的运行验证。

### 非目标与边界

- 不接入第三方考勤，不修改其他 App，不做系统级位置修改、后台持续定位、地图 SDK 或复杂统计。
- 不把网络预览当成已落库证据，不请求或展示服务端不会返回的完整出口 IP。
- 不自动上传照片，不上传未关联实验的照片，不在相机中隐式创建实验。
- 不为了让前端状态名一致而修改后端规则或 API；前端只映射 `compatible / different / unknown`。
- 本轮不执行 ECS 部署、HTTPS、备案、发布签名或真机认证；这些属于 M4，必须在 Delivery 中明确记为未运行。
- 本机没有 Flutter、Dart、Android SDK/adb；需要先引导 Flutter SDK。无法由当前环境证明的 Android/iOS 构建和真机行为不得标记通过。

## Design

Design revision: 1

### 1. M0 源码核查结论

仓库当前只有 FastAPI、SQLite、GeoLite2、Compose 和测试，没有 `mobile/` 或既有前端可复用。服务端已经实现所有计划调用的端点。

| 项目 | 已核实契约 | 前端决策 |
|---|---|---|
| 鉴权 | 除 `/healthz` 外均为 Bearer Token | Token 只放安全存储；Dio 拦截器注入，日志过滤授权头 |
| 网络预览 | 返回 `observed_ip_masked`，可能为 null；`preview_only=true` | 展示脱敏 IP、未知状态及“仅预览，未保存” |
| 观测时间 | 字段为 `captured_at`，UTC ISO 8601 | 模型使用实际字段，本地时区展示 |
| 实验位置 | `lat/lon/accuracy_m/source/permission_state/captured_at` | 使用实际字段，严格校验范围、有限值和空输入 |
| 实验创建 | `mode=synthetic` 必须带有效 `fixture_id` | 只从 `/fixtures` 选择，不构造网络证据 |
| 幂等 | 创建和上传支持 `Idempotency-Key`；同键同体重放返回 200 | 超时/重试保留原键；成功后才能更换键 |
| 评估 | 服务端权威结果为 `compatible/different/unknown` | 分别显示“范围相容 / 位置差异 / 证据不足”，不另写算法 |
| 照片 | 仅 JPEG，默认 ≤10 MB；上传前必须已评估；每个实验一张 | 仅允许关联 `status=evaluated` 的实验；409 不伪装成成功 |
| 历史 | `limit/cursor` 分页；列表只有摘要；DELETE 204 | 游标分页、详情单独获取、服务端删除成功后再移除 |
| 错误 | `error.code/message`，422 可有 `error.fields` | 统一错误模块保留 code/fields/HTTP 状态并映射 UI |
| 记录范围 | 网络预览不落库，没有独立观测历史接口 | 历史页只展示实验，不伪造“观测”记录 |

详细契约以 `docs/api.md` 和 `server/app/api/` 为准。基线文档中的 `overlap/difference/insufficient`、`observedAt`、完整 IP 等建议由上述实际契约取代。

### 2. 模块结构的两个候选形状

#### 方案 A：页面直接拥有插件和 HTTP 调用

每个 Page 直接调用 Geolocator、Camera、Dio 和首选项，页面内解析 JSON、维护请求键和错误文案。

- 优点：最初文件少，页面连线直观。
- 缺点：GPS/IP 独立状态、真实/模拟来源隔离、相机释放、幂等重试和错误映射会复制到多个页面；Widget 测试必须依赖平台插件；后续修改契约的影响面大。

#### 方案 B：feature-first 纵向模块 + 单一组合根（采用）

`mobile/lib/main.dart` 只负责引导；`app/dependencies.dart` 构造实际 Adapter；各 feature 通过小接口获得能力，Riverpod Controller 拥有页面状态，feature repository 隐藏 HTTP、DTO 和错误映射。

- 优点：接口同时是调用缝和测试缝；每类状态只有一个所有者；可用内存 Fake 测完整业务，不需要模拟插件内部；服务端字段变化集中在 DTO/Adapter。
- 代价：比方案 A 多少量接口和文件，但不建立无意义的三层目录，也不为每个 Widget 创建接口。

采用方案 B。只有在同一 feature 内确实出现数据、编排和 UI 的独立变化时才细分目录。

### 3. 目录与公共接口

```text
mobile/
├── lib/
│   ├── main.dart
│   ├── app/{app.dart,router.dart,dependencies.dart}
│   ├── core/
│   │   ├── theme/             # AppColors/AppSpacing/AppTheme
│   │   ├── widgets/           # AppScaffold、SourceLabel、状态组件等
│   │   ├── network/           # Dio、ApiException、鉴权
│   │   └── utils/             # 时间、验证、ID 生成
│   └── features/
│       ├── settings/          # 配置、凭证、隐私、主题
│       ├── dashboard/         # 设备定位、网络预览、连接状态
│       ├── laboratory/        # fixtures、样本表单、运行实验
│       ├── report/            # 权威结果和证据展示
│       ├── camera/            # 权限、生命周期、拍摄和水印草稿
│       └── history/           # 分页、筛选、详情、删除
└── test/
```

核心接口（Dart 类型名为草图，字段以实际 DTO 为准）：

```dart
abstract interface class DeviceLocationProvider {
  Future<DeviceLocationObservation> read();
}

abstract interface class ObservationRepository {
  Future<HealthStatus> checkHealth();
  Future<NetworkObservation> observeNetwork();
}

abstract interface class ExperimentRepository {
  Future<List<NetworkFixture>> fixtures();
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  });
  Future<ExperimentPage> page({int limit, String? cursor});
  Future<ExperimentDetail> detail(String id);
  Future<void> delete(String id);
  Future<PhotoReceipt> uploadPhoto(
    String experimentId,
    Uint8List jpeg, {
    required String idempotencyKey,
  });
}

abstract interface class SettingsStore {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

abstract interface class WatermarkRenderer {
  Future<Uint8List> renderJpeg(Uint8List cameraJpeg, WatermarkSpec spec);
}
```

- `runSynthetic` 是深接口：隐藏创建、评估、同键重试、DTO 转换和详情读取；调用方只提交一次实验意图。
- `DeviceLocationObservation` 与 `ExperimentLocationSample` 是不同类型；网络预览和 fixture 也不共用可覆盖来源的对象。
- `SettingsStore` 的非敏感首选项与 Token 安全存储可在实现内组合，调用方不接触存储细节。
- `WatermarkRenderer` 接受实际相机字节并返回最终上传/保存的同一组 JPEG 字节；后端仍对收到的字节计算哈希。
- 所有接口注入依赖，不允许 Page 自行创建 Dio、Geolocator 或 CameraController。

### 4. 路由、导航与状态所有权

使用 GoRouter `StatefulShellRoute.indexedStack` 保留首页、实验室、相机、记录四个分支。设置和详情从对应分支进入并支持系统返回；`/camera/preview` 没有内存草稿时重定向 `/camera`，不能深链出空照片。

- `SettingsController`：baseUrl、ThemeMode、敏感坐标显示开关；Token 单独写入安全存储。保存与连接测试分开。
- `DashboardController`：GPS 与 network 各有 `idle/loading/success/empty/error`，结果另带 `stale`；并行刷新、独立成败，最新请求优先。
- `LabController`：表单、fixtures、提交状态和本次幂等键；提交中禁用重复操作，失败保留输入，重试不换键。
- `CameraController`：权限、初始化、预览、拍照、退后台/中断释放和恢复；页面退出释放资源。
- `PhotoDraftController`：只持有当前拍摄的内存草稿、选中实验、渲染后 JPEG 和上传键；退出草稿流程可丢弃，不持久化敏感图片。
- `HistoryController`：游标、筛选、详情和删除。筛选在客户端执行；为得到完整筛选结果，刷新时沿 `next_cursor` 读完全部小体量 POC 记录。删除等待 204 后更新列表。

页面销毁后的可取消请求被忽略；GPS/IP 刷新采用最新请求优先。创建和上传不可假定取消成功，只能以相同幂等键查询/重试。

### 5. 页面行为与数据映射

#### 首页

首次无服务配置时给出设置入口，不强制同时请求相机权限。用户点击“重新检测”后并行读取前台定位和网络预览。GPS 失败不阻塞网络，网络失败保留 GPS 成功结果；旧结果保留采集时间并标为过期。默认遮盖精确坐标，IP 本来就只显示服务端脱敏值。GeoIP 为空时显示“地理位置未知”，不能填空坐标。

#### 实验室与报告

纬度和经度使用独立文本字段，精度允许 0，拒绝空值、非法字符串、NaN/Infinity 和越界值。fixture 加载失败可独立重试。运行实验使用 UTC `captured_at`、`source=synthetic`、`permission_state=granted` 和固定到该次提交意图的幂等键。

报告直接展示服务端 `evaluation.result/rule_version/reasons/distance_km`，映射为“范围相容 / 位置差异 / 证据不足”；`radius_not_boundary` 和“不代表真实位置或出勤证明”始终有文本说明。示意图只画关系，不画地图、不写“验证通过”。缺失证据必须保持未知。

#### 相机与照片预览

1. 进入相机时才请求相机权限；拒绝/永久拒绝显示原因、重试和系统设置入口。
2. 拍照后生成未关联草稿。水印至少包含“实验数据 · 非出勤证明”、“本机拍摄”、“仅用于实验”、拍摄本地时间和“未关联实验”。
3. 预览可选择状态为 `evaluated` 的实验。关联 synthetic 实验后显示实验 ID、数据来源“模拟样本”以及“图像：本机拍摄”，避免把实验位置来源误写成照片真实性来源。
4. 预览和导出共享 `WatermarkSpec`、`WatermarkPainter` 与布局参数。输出重新编码为后端接受的 JPEG；保存和上传使用完全相同字节。
5. “保存本地”和“关联并上传”是两个显式操作。未关联时只允许本地保存；关联上传成功才展示服务端 SHA-256。重试保留上传幂等键。
6. 默认不显示精确坐标；即使关闭坐标显示，也不能移除实验标识和来源。

不构造“未关联也可上传”的旁路，不在拍照时自动保存或上传。

#### 历史与设置

历史按创建时间倒序和本地日期分组，支持 `observed/synthetic` 来源及结果状态筛选；由于后端没有观测历史接口，不提供伪造的“观测记录”类别。详情复用 Report 的证据组件。删除有确认，失败保留记录并允许重试。

设置包含 HTTPS API 地址、非明文 Token、独立连接测试、定位/相机/相册权限入口、敏感数据显示开关、跟随系统/浅色/深色、应用与服务端版本。Release 拒绝 HTTP；Debug 只允许用户明确输入的 loopback/本地测试 HTTP 地址，不全局关闭 ATS 或 Android 明文限制。

### 6. UI、平台与隐私

- 使用基线文档的语义颜色令牌和 4/8dp 间距，Material 3 + 系统字体，不额外打包大字体；页面不得散落硬编码语义色。
- 使用统一 Material 图标，不用 emoji 充当结构图标；主操作至少 48dp，独立图标按钮有可访问性标签。
- 所有长内容、表单和固定 CTA 配合滚动/安全区；验证 200% 字体、长 IPv6/地址、小屏和横屏。状态同时使用文本与图标。
- Geolocator 只申请使用期间/前台定位；Camera 只申请相机；相册按实际保存操作请求最小权限。Android/iOS 声明用途，不申请后台定位。
- 退后台、系统中断和离开相机时释放相机；回前台重新初始化并展示加载状态。
- Token 使用 flutter_secure_storage；主题、URL 和隐私开关使用 SharedPreferences。日志不得输出 Token、精确坐标、完整 IP、图片路径或字节。

### 7. 依赖建议与测试缝

使用 Flutter/Dart、Material 3、Riverpod、GoRouter、Dio、Geolocator、Camera、SharedPreferences、Flutter Secure Storage；相册保存选用维护中的最小权限插件（实施时锁定兼容版本）。水印使用 Flutter Canvas/TextPainter 和 `ui.Image`，JPEG 编码由 `image` 完成。具体版本以 Flutter SDK 兼容性和锁文件为准，不预设未验证版本。

公共测试缝就是上述接口：

- DTO：真实 API 样例、null/未知字段、UTC、分页、结构化错误。
- 表单：边界值、空输入、非法字符串、NaN/Infinity、fixture 缺失。
- Controller：GPS/IP 四种成败组合、旧响应、防重复提交、同键重试、来源隔离、删除失败。
- Widget：四 Tab、二级返回、设置、错误/空状态、200% 字体、长文本和深浅主题。
- 水印：必需文案、不可关闭来源/实验标识、预览与导出共用 spec，输出为有效 JPEG 且与无水印图不同。
- 本地 HTTP：真实 FastAPI 鉴权、fixtures、创建+评估、分页、上传、删除和幂等重放；不伪造通过率。

## Approval

Status: approved
Approved revision: 1
Approved content SHA-256: aa1b95094f2220cbbf700fc6fd33bbb35e839899260fe012c6b5f9855533de08
Evidence: 2026-11-30T14:12:09Z，用户在「(a) 确认，按 revision 1 开始开发；(b) 需要调整范围或相机流程」中明确回复「a」。

指纹计算范围：按 Goal、Design、Acceptance Criteria 的顺序连接各完整章节（含章节标题，不含 Approval/Implementation/Delivery），对 UTF-8 文本计算 SHA-256。

## Acceptance Criteria

- [ ] 新增可由 Flutter 工具识别的 `mobile/` Android/iOS 工程，四 Tab、设置及二级路由行为正确。
- [ ] 浅色/深色/跟随系统、语义令牌、安全区、主要控件语义和 200% 字体的主要操作可用。
- [ ] 首页 GPS/IP 独立显示成功、失败、旧结果和未知；未授权定位仍可网络检测。
- [ ] 实验室严格校验输入，只使用服务端 fixtures；失败保留输入；重复点击、超时和重试不悄悄创建重复实验。
- [ ] 报告只展示服务端 `compatible/different/unknown` 与证据，真实/模拟来源不互相覆盖。
- [ ] 相机按需授权并在离开、退后台、中断时释放；返回后重新初始化。
- [ ] 水印预览和 JPEG 成品共用布局；成品始终带实验与非出勤标识、来源和实验关联状态。
- [ ] 本地保存和上传都由用户主动触发；只有已评估实验可关联；重试同键；成功后才显示服务端哈希。
- [ ] 历史只展示真实实验记录，支持分页数据、日期分组、来源/结果筛选、详情和确认删除；删除失败不移除。
- [ ] Token 不明文展示或写日志；Release 仅 HTTPS；隐私开关不能隐藏实验来源。
- [ ] `flutter analyze`、`flutter test` 和本地 FastAPI 真实 HTTP 联调有实际结果。
- [ ] M4 的 ECS、HTTPS、发布构建和双端真机项目若未运行，在 Delivery 明确列出，不声称完成。

## Implementation

- [x] 切片 1：Flutter 引导、主题、App Shell、公共组件、设置与安全存储；Widget/存储测试。
- [x] 切片 2：设备定位与网络预览，独立 Dashboard 状态；Controller/Widget 测试。
- [x] 切片 3：fixtures、样本表单、幂等创建+评估、报告；DTO/Controller/Widget 测试。
- [x] 切片 4：历史分页、完整筛选、详情和删除；Repository/Controller/Widget 测试。
- [x] 切片 5：相机生命周期、统一水印、JPEG 导出、本地保存、关联上传；渲染/Controller 测试。
  - 相机页：权限拒绝/永久拒绝恢复入口、实时水印预览、拍摄、翻转、退后台释放与回前台重建。
  - `/camera/preview`：只列出 `status=evaluated` 的实验；未关联时上传按钮禁用且控制器拒绝上传；保存与上传使用同一份渲染字节。
- [x] 切片 6：本地 FastAPI 真实 HTTP 联调、全量静态检查与测试、可运行 Artifact 验证及文档同步。
  - 真实链路：隔离 Compose 实例上完成创建→评估→水印渲染→上传→服务端哈希比对→详情/列表→删除→404。
  - 未完成：相机与相册的真机权限验证、`flutter build` 产物验证（见 Delivery）。

## Delivery

本轮交付可运行的客户端骨架与三条主要流程（观测、实验、记录），相机流程仅到渲染与生命周期层。

验证记录（2026-11-30，Flutter 3.50.1 stable / Dart 3.14.0，macOS arm64）：

| 检查 | 命令 | 结果 |
|---|---|---|
| 静态检查 | `flutter analyze` | No issues found |
| 单元/Widget 测试 | `flutter test` | 23 passed，0 failed |
| iOS plist 结构 | `plutil -lint ios/Runner/Info.plist` | OK |
| Android 清单结构 | XML 解析 | OK |
| 真实后端探测 | 隔离 Compose（项目名 `geocheck-mobile-it`，`127.0.0.1:18080`，数据在 `/tmp`） | `/healthz` 200；`/api/v1/fixtures` 返回 3 条样本；`/api/v1/network/observe` 返回 `private_address` + 脱敏 IP，未伪造 GeoIP 结果 |
| 照片端到端 | `flutter test test/integration/photo_pipeline_test.dart --dart-define=...` | passed：服务端返回的 `sha256` 等于本地对上传字节计算的值，`size_bytes` 一致；上传后状态 `completed`、详情哈希一致；删除后详情 404，磁盘图片被清理，实验数为 0 |

已确认的行为证据（`flutter test` 27 passed，集成测试默认跳过）：GPS 拒绝不影响网络结果、网络离线保留 GPS 结果；坐标默认“已隐藏”；报告只展示服务端 `compatible/different/unknown` 与 `rule_version`；表单边界（90/-180/0、空值、NaN、Infinity、越界）就地报错；超时重试复用同一幂等键与采集时间；历史筛选跨页生效、删除失败保留记录；相机退后台释放、回前台重建、离开释放；导出 JPEG 与源图不同且含水印。

实施偏差：

- 依赖 `connectivity_plus` 锁在 `7.3.1`：`7.3.2` 的 `nm 0.6 → dbus 0.8` 与 `geolocator_linux` 的 `dbus 0.7.3` 冲突。
- Flutter 3.50 已把 Material/Cupertino 拆成独立包，因此使用 `material_ui` / `cupertino_ui` 直接依赖，而非关闭弃用检查。
- 相册保存经 `Gal.putImageBytes`；`Gal` 会在首次保存时自行申请权限，失败映射为 `permission_denied`/`save_failed`。
- 集成测试用 `HttpOverrides.global = null` 关闭测试 binding 的 HTTP 桩，只能指向一次性本地实例，需显式 `--dart-define` 才会运行。
- 界面未提供“最近照片”入口：当前只做本地保存，没有读取相册的权限与接口，避免放置无效按钮。

未验证 / 未运行：

- 相机、相册在真机上的权限流程与中断恢复（代码与 Widget 测试已覆盖状态机，未在设备上执行）。
- Android 构建与真机（本机无 Android SDK/adb）；iOS 构建、模拟器与真机（无已安装的 iOS runtime）。
- ECS、HTTPS、域名备案、发布签名。
- 200% 字体缩放的实机视觉验收；无障碍读屏（TalkBack/VoiceOver）实测。

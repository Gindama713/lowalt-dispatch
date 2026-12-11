# HarmonyOS 手机端（第一期）

原生 HarmonyOS 应用，ArkTS + ArkUI 声明式，Stage 模型（UIAbility），Hvigor 工程，三方库走 ohpm。不使用 Flutter、React Native 或 ArkUI-X。

这一期只对接仓库里的 FastAPI（默认端口 8000）。手机端可以看健康状态、任务、场景和航线，也可以提交任务单、从场景生成快照、请求规划。**不下发飞控或执行指令。** `dispatch_enabled` / `operationally_approved` 保持关闭。

界面是简体中文。业务坐标仍是局部 ENU 米。地图页用上海显示锚点把 ENU 换成经纬度，只用于底图显示，不回写规划器或后端。

## 工程结构

```text
apps/harmony/
  AppScope/                         应用名、包名、图标
  entry/src/main/ets/
    entryability/EntryAbility.ets   UIAbility 入口
    model/                          与 core/models.py、envelopes.py 对齐的类型和解析
    client/                         DataSource、MockDataSource、HttpDataSource、偏好设置、本地告警
    pages/                          七个页面
    view/                           顶部 MOCK/真实 角标、「仿真数据」提示、CR30 3D 旋转/拆解背景组件
  entry/src/main/resources/
    base/profile/network_config.json  明文 HTTP（局域网调试）
    rawfile/mock/*.json               示例数据，文件内 example_note 写明「示例」
    rawfile/drone3d/                  离线 CR30 3D 模型（cr30_lod1.glb，318 零件）与本地 Three.js/Draco 场景
  hvigor/hvigor-config.json5
  build-profile.json5               SDK 与空的 signingConfigs
  test/                             Node 类型检查、mock 行为测试、和真实接口的字段对照
```

数据层目录叫 `client`，不是 `data`。仓库根 `.gitignore` 会忽略任意名为 `data/` 的目录（那里是本地 SQLite）。

页面：

| 页面 | 做什么 |
|---|---|
| 首页 | `GET /health`，前台每 10 秒轮询，下拉刷新；入口到其他页 |
| 任务列表 | `GET /tasks`，下拉刷新，进入详情或新建 |
| 新建任务 | 任务单 `POST /tasks` → 场景 v0 `POST .../snapshots/from-scene` → `POST .../plan` |
| 任务详情 | 任务单、最新快照、航线版本、备降余量；「重新规划」「在地图看」 |
| 地图 | 默认是街道或卫星底图加仿真叠层。灰格 ENU 只在「ENU示意」次级页。选中航线后有贴底的「规划演练 · 未下发」时间轴 |
| 告警 | 没有后端告警接口。规划 `found=false`、409 快照过期、请求失败或超时、`/health` 为 degraded，记在本机列表 |
| 设置 | Mock / 真实接口、API 地址、测试连接（直接打 `/health`）。用 Preferences 记住 |

顶部始终有数据源角标（`MOCK` 或 `真实接口`）、「仿真数据」提示以及 `3D背景：开/关` 快捷切换。场景和航线在服务端也会标成仿真。

## 规划演练时间轴（未下发）

地图页在已有航线或助手几何预览上读取只读时序，不新开计算接口，也不改任务规划。角标仍是仿真。演练位置画在地理底图上（ENU 示意页也会画同一点），不写入遥测，也不表示已经下发或正在飞行。

请求：

- `POST {assistantBase}/api/assistant/navigation/insight`
- 头与助手 turn 相同：`Content-Type: application/json`、`X-Aeris-Request: 1`
- 体与控制台 `useFlightPreview` 一致：`route_id`、`task_id`、`frame`、`source`、`waypoints`、`intake_id`、`scheduled_for`、`preview_speed_mps`
- 鸿蒙航线和几何预览只有局部 ENU 米，所以 `frame` 固定为 `"ENU"`。没有 ENU 坐标就不请求，也不把经纬度画进 Canvas

播放、暂停、重置、拖动和倍速（1 / 10 / 30 / 60）只改变观看进度。时刻用响应里的 `time_knots` 和 `waypoint_times`，手机端不另算一套 ETA。倍速不改变预计耗时。真实接口下可以把 `preview_speed_mps` 设在 0.5 到 100，服务端会返回新的时序。Mock 只用 `rawfile/mock/insight_v1.json`，而且只在航线 id 和航点与示例折线 `v1` 一致、又没有地速覆盖时套用；对不上就提示，不把示例时间套到别的航线上。

面板写出响应里的 `timing_source` 和 `limitation`，标题是「规划演练 · 未下发」。

助手富界面：

- `presentation.version` 为 1 或 2 都会解析。带 `focus` 的时间线在服务端是版本 2
- 时间线条目可以没有 `focus`。有的话只读取 `route_id`、`inspection_digest`（64 位小写十六进制）、`waypoint`（1 到 1000 的整数）
- 合法时条目上出现「定位航点」。`inspection_digest` 或 `route_id` 与当前演练不一致、航点超出时刻表，或被标成实时遥测时，按钮禁用，并提示「请加载与本条证据一致的工单路线；旧版本不能跳转」
- 不认识的富界面块（例如 `env_matrix`）跳过，不连累同一次回复里的 metrics、table、route、timeline
- 校验通过后时间轴跳到该航点的 `elapsed_s` 并暂停。`frame` 为 `ENU` 时，Canvas 把镜头移到该点，画出该点前后的原折线，以及转向记录里的直连虚线，并显示 `turns[].reason` 和 `building_basis.reason`（快照可用时改为场景编号和抓取时间）。`building_features` 本期不解析、不绘制

航点时刻表上的「定位航点」使用这一次 insight 自己的 `route_id` 和 `inspection_digest`，走同一套校验。助手时间线上的按钮则必须和这次 insight 一致。

Mock 数据源不会为了演练去请求网络。真实接口失败时只在演练面板里显示原因，不把它记成飞控告警。

写下本节时，这一部分没有在 DevEco、HAP 或模拟器里跑过；能在云端复跑的是 `node test/check.mjs`（解析和演练状态机）。2026-12-08 用户 Mac（DevEco）已编出未签名 HAP，并在 Mate 90 Pro 模拟器走通「规划演练 · 未下发」与航点定位，见根目录《事实文档.md》当天记录。那次未签名、非真机、非真实后端；模拟器 3D Web 背景为 WEBGL UNAVAILABLE，不否定二维 Canvas 演练。

## 地图底图（视觉 v1 + 地图可信度 v1.1）

主地图不是灰格。进入 `pages/MapPage` 时，底下先铺已经配准到显示锚点的离线街道图，保证第一眼是街道而不是空白或灰格；同时按下面的顺序尝试更靠近系统地图的底图，成功才盖上去。任何一级失败都不把灰格 ENU 画布放回主界面。

| 顺序 | 路径 | 什么时候停在这里 |
|---|---|---|
| P0 | `view/GeoMapView.ets` 里的 HarmonyOS Map Kit（`@kit.MapKit`） | 地图 `mapLoad` 成功，并且 WGS84↔GCJ-02 转换可用。卫星图从 API 20 起；更低版本把「卫星」置灰，并写「当前系统版本不支持卫星图」 |
| P1 | `view/WebGeoMap.ets` 加载 `rawfile/geomap/map.html` | P0 回调失败、5 秒没有底图，或 GCJ-02 转换抛错。页面用栅格瓦片，不依赖 WebGL。街道是 OpenStreetMap，卫星是 EOX Sentinel-2 cloudless |
| P2 | `view/EnuSketchCanvas.ets` 叠在 `rawfile/geomap/street.png` / `satellite.jpg` 上 | P0 和 P1 都失败，或还在探测。这是模拟器上预期能看见的底图 |

显示锚点与 `apps/console/src/geo.ts` 相同，在上海，不是深圳湾：

- `DEMO_ANCHOR = [121.4737, 31.2304]`
- `enuToLngLat([x, y]) = [121.4737 + x/95188.9, 31.2304 + y/111320]`
- `lngLatToEnu` 是上面的逆运算

实现在 `common/EnuGeo.ets`。自检三点：`(0,0) → (121.473700, 31.230400)`，`(150,150) → (121.475276, 31.231747)`，`(3000,3000) → (121.505216, 31.257349)`。

P2 街道图由 OpenStreetMap 道路、水系矢量画成浅色图（© OpenStreetMap contributors）。CARTO Positron 现在要 API key，这里不编造密钥。卫星图是 EOX 的 Sentinel-2 cloudless 2021 切片（CC BY 4.0，包含修改后的 Copernicus Sentinel 数据）。四角写在 `rawfile/geomap/bounds.json`，和 `OFFLINE_IMAGE_BOUNDS` 对齐。这是显示锚点叠加，左下角常驻「显示锚点叠加 · 非测绘配准」；走 P2 时再加「离线底图 · 演示用」。

P0 需要在 AGC 开通地图服务，并在开通后重新申请调试 Profile、手动签名。`module.json5` **没有**填写 `client_id`：规范写明从 5.0.2(14) 起通常不需要，真要填也只能由用户在 AGC 取，不能写占位密钥。Map Kit 在模拟器上经常是空白；空白或 5 秒超时会离开 P0。

顶栏「ENU示意」进入 `pages/EnuSketchPage`。那一页才是原来的灰格 Canvas，顶部常驻「局部 ENU 示意 · 非地理底图」，并保留图层开关、点选、缩放和全览。地图页不挂 `Drone3DBackground`。

演练面板贴在底图下沿，默认折叠（`drillDetailOpen = false`）。折叠时仍能播放、暂停、重置、倍速和拖动时间轴，并看得到「规划演练 · 未下发」「仿真」「不是实时遥测，也不会下发。」展开后才是时刻来源、限制说明、起飞到达、直连核对和航点列表。定位航点成功会把面板展开。仿真标签用棕橙色，不用品牌绿。

选点仍回填 ENU 米（`MapBridge.setPick` 不变）。主地图点击先得到经纬度，再 `lngLatToEnu`。若将来换成没有配准信息的离线底图，选点会提示「当前为离线底图，选点请在 ENU 示意中完成」。当前这份预置影像是配准过的，选点留在主地图。

本段写入时，这台环境没有 DevEco / 模拟器，**没有**宣称 `hvigorw assembleHap` 已通过。能复跑的是 `node test/check.mjs`。


## 2026-12-09 模拟器演示：离线地理底图、卫星与深圳湾三维

工作副本是 `/Users/cr/Public/dsh/demo/harmony-geo-visual-v11`，分支 `cursor/harmony-geo-visual-v11-999d`。没有改动桌面主工程 `~/Desktop/华为ict/lowalt-dispatch`，没有改 M3，自动派飞保持关闭。

本轮相对上一提交补了这些：

- 演示主地图锁定离线地理底图 P2。`p0-fail` 和 `p1-ok` 都停在 `shownTier = 'p2'`，避免 OSM 公共瓦片的拦截页盖住离线街道图。
- 离线街道图和卫星图改为在同一块 Canvas 上用 PixelMap 绘制，卫星图铺满地图区，不再只剩局部。
- 首页「深圳湾三维」从说明弹窗改为进入 `pages/ShenzhenPage`。离线包在 `rawfile/shenzhen/`，来源是控制台深圳湾程序生成艺术场景，不是测绘地图。
- 模拟器 Mate 90 Pro 的 ArkWeb 关闭了 WebGL。深圳页在创建三维渲染失败时改播预渲染 `rawfile/shenzhen/flight.mp4`。这是仿真回放，不是实时三维交互，也不是实飞。兜底时页面内的说明条和视角按钮会被隐藏，所以模拟器画面本身不带这句说明；演示视频底部字幕写了「模拟器内预渲染仿真飞行 · 不是实飞」。
- 去掉首页三维背景底部那句会和入口重叠的说明。演练时间轴 Slider 改为 InSet，并关掉气泡，避免露出多余小数。

模拟器上看到的是：任务列表、任务详情、街道底图上的红色禁飞区和绿色航线、规划演练播放（未下发）、卫星底图、深圳湾城区和沿航线移动的飞机。演示视频约 35.5 秒，留在本机 `/Users/cr/Public/dsh/demo/artifacts/preview-20261209/harmony-demo-20261209.mp4`，这个拼好的演示视频不入库。

仍未验证：真机、签名、AGC、真实后端。2026-12-09 晚补修：首页 `onPageShow` 把滚动条拉回顶部，从深圳页或地图返回后任务列表、新建任务、调度助手重新可见；禁飞区与备降点标签去掉白底矩形，改为浅色错位描边，编号仍能读，不再盖住红框。模拟器 Mate 90 Pro 已看到这两处。

## 3D 无人机背景（CR30 旋转与零件循环拆解）

- 资产来源：上游 `Gindama713/lowalt-dispatch` 的 `references/rea-city-flight/web/public/models/cr30_lod1.glb`（约 844 KB，内置 318 个带 `explodeDir` / `explodeDist` / `stagger` 元数据的零件）。
- 离线渲染：`view/Drone3DBackground.ets` 通过 `@kit.ArkWeb` 的 `onInterceptRequest` 将虚拟域 `https://local.aeris.app/drone3d/` 映射到 `rawfile/drone3d/`（含离线 Three.js 0.182 + GLTFLoader + DRACOLoader + Draco WASM），无需外网 CDN 即可运行。
- 动效与交互隔离：背景持续 360° 平稳旋转并按 12 秒周期循环执行「合拢 → 错峰零件爆炸拆解 → 悬停展示 → 复原」；底层 `Web` 设置 `HitTestMode.None` 与 `focusable(false)`，配合暗色遮罩与前景半透明卡片，确保点击、滚动、下拉刷新与地图手势完全不受影响。顶部栏和「设置」页均可随时开关 3D 背景。

## SDK 写法

以 DevEco Studio / HarmonyOS SDK **26.0.0 Release** 为准，不用 26.0.1 Beta。

`build-profile.json5`：

- `compileSdkVersion` / `targetSdkVersion`：`"26.0.0"`
- `compatibleSdkVersion`：`"5.0.2(14)"`
- `runtimeOS`：`"HarmonyOS"`
- `signingConfigs`：`[]`，产品上**不写** `signingConfig`

依据（2026-10 之后的官方说明）：

- 工程级 `build-profile.json5`：从 API 26.0.0 起，这三个 SDK 字段用字符串，例如 `"26.0.0"`。更早的 HarmonyOS 版本仍是 `"5.0.2(14)"` 这种写法。`runtimeOS` 为 HarmonyOS 时用字符串，而不是 OpenHarmony 的数字 API。
- 升级到 26.0.0 时，官方步骤是把已写明的 `compileSdkVersion` / `targetSdkVersion` 改成 `"26.0.0"`，`compatibleSdkVersion` 通常保持原来的最低安装版本。这里按第一期要求保持 `"5.0.2(14)"`，让包仍可能装到 HarmonyOS 5.0.2。官方示例里升级前的兼容版本是 `"5.0.0(12)"`，字段形态相同。
- `hvigor/hvigor-config.json5` 和工程级 `oh-package.json5` 的 `modelVersion` 都是 `"26.0.0"`，两边必须一致。官方对 DevEco Studio 26.0.0 的说明就是这个版本号。
- `signingConfig` 不填时，官方说明该产品不签名。因此没有证书、没有密码。

`network_config.json` 放在官方固定路径 `entry/src/main/resources/base/profile/network_config.json`，不挂到 `module.json5` 的 metadata。明文开关：

- `base-config.cleartextTrafficPermitted`：API 18 起
- `component-config` 里的 `"Network Kit": true`：API 20 起

Network Kit 从 API 18 起默认允许明文；目标 SDK 26 可以用组件级配置关掉它。这里显式打开，是为了局域网里的 `http://` 调试。公网应改成 `https`。兼容版本 5.0.2(14) 早于这些字段，旧系统不读这份组件配置。

权限：`ohos.permission.INTERNET`、`ohos.permission.GET_NETWORK_INFO`。后者只用来在首页显示当前是 Wi-Fi、蜂窝还是没有默认网络。

写下本节时那台机器没有装上命令行工具，当时**没有用 hvigor 编过这个配置**。2026-12-08 用户 Mac 上的未签名 `hvigorw assembleHap` 见《事实文档.md》当天记录。DevEco Studio 26.0.0 Release 打开后如果改写 `modelVersion` 或提示兼容版本字符串不合法，以 IDE 的修正为准，不要升到 26.0.1 Beta。

## 用 DevEco Studio 打开

1. 安装 **DevEco Studio 26.0.0 Release**（不要用 26.0.1 Beta）。
2. 打开目录 `apps/harmony`（不是仓库根目录）。
3. 等 ohpm / hvigor Sync 结束。IDE 可能会补上 `hvigor/hvigor-wrapper.js`，那是工具链文件，可以留在本机。
4. 签名：`File` → `Project Structure` → `Signing Configs`，勾选自动签名。证书、`.p12`、`.cer`、`.p7b` 和密码不要提交。
5. 连真机或模拟器后 Run。未签名的 HAP 不能当正式包安装；自动签名只留在你的电脑上。

命令行在装好 Command Line Tools 且设置 `DEVECO_HOME` 之后：

```bash
cd apps/harmony
ohpm install
codelinter
hvigorw --mode module -p product=default -p module=entry@default assembleHap
```

工程自带的 `hvigorw` 会优先调用 `hvigor/hvigor-wrapper.js`，否则转给 `$DEVECO_HOME/tools/hvigor/bin/hvigorw`。

## Mock 和真实接口

第一次启动默认是 **Mock**。种子在 `entry/src/main/resources/rawfile/mock/`，外层有 `example: true` 和带「示例」的 `example_note`，真正的接口字段在 `payload` 里。重新生成：

```bash
python apps/harmony/test/build_mock.py
```

设置页可以改成「真实接口」。API 地址默认是占位 `http://192.168.1.10:8000`，请改成手机实际能访问的主机。手机和后端是同 Wi-Fi 还是公网还没定，所以地址必须可改，并写在 Preferences（文件名 `lowalt_settings`）里。

- 模拟器访问本机服务时，常常要写电脑的局域网地址，而不是手机自己的 `127.0.0.1`。
- 「测试连接」总是请求输入框里的地址的 `GET /health`，即使当前数据源仍是 Mock。
- 真实进程：在仓库根目录执行 `STORAGE_BACKEND=memory python -m services.api`（默认 `127.0.0.1:8000`）。无鉴权。

Mock 的规划**不是** A*。终点落在已生效限制区多边形里时返回 `found=false`，原因文字与几何基线无解时一致；其他情况给一条三点示意折线。绕开障碍的航线只在真实接口里出现。`margin_status=unavailable` 时，`min_margin_wh`、`negative_sample_count`、`is_feasible` 保持 null，不用 0 代替。

## 已验证

下面几段是最初写下本节时那台 Linux 机器的历史记录，不是 2026-12-07 云端验收已经完成 DevEco 编译、HAP、Previewer、模拟器或真机。云端若只复跑 `node test/check.mjs`，以当次命令输出为准，不要把本节改写成已编译通过或已真机验收。2026-12-08 用户 Mac 的未签名 HAP 与模拟器演练记在根目录《事实文档.md》；那次不能写成已签名、真机或真实后端。

在那台机器上做了下面这些，当时都通过了。

数据层类型检查和 Mock 行为（TypeScript 5.6.3，`strict`，再由 Node 22 跑同一份解析代码）：

```bash
cd apps/harmony
node test/check.mjs
```

结果：`mock parse tests passed`。覆盖健康检查、任务、v0 场景（20 个障碍、R01–R04、L1–L4）、快照、示意航线长度、`found=false`、余量 null、422 的 `detail` 数组、重复任务 409、未知限制区 422、R04 内终点无路、过期快照 409 且不留下航线。

对照正在运行的 API：

```bash
STORAGE_BACKEND=memory API_HOST=127.0.0.1 API_PORT=8000 python -m services.api
python apps/harmony/test/compare_shapes.py http://127.0.0.1:8000
```

结果：`shape compare passed`。mock 的 health、task、scene、snapshot、route、agent、margin 字段集合与真实响应一致；`POST /tasks` 重复为 409 且 `detail` 是字符串；多余字段为 422 且 `detail` 是数组；手机端那种不带经纬度的任务体返回 201；过期快照可以入库，再规划返回 409；`from-scene` 点名 R01 / L2 后占用状态和区号正确；默认规划 `found=true`，余量 `unavailable` 且三个派生值为 null，`agent.applied` 为 false。

另外用 curl 取了真实响应，再用页面同一套解析函数读入：

```bash
curl -sS http://127.0.0.1:8000/health
curl -sS http://127.0.0.1:8000/scenes/v0
curl -sS -H 'content-type: application/json' -d '{}' \
  http://127.0.0.1:8000/tasks/T-20261109-001/plan
```

`/health` 与这次规划都是 HTTP 200。当时的规划结果是 `found=true`、`length_m=3764.406922210657`、283 个航点、`margin_status=unavailable`、`agent.applied=false`。解析测试通过。这个长度是规划器算出来的，不是 mock 折线。

## 没能验证

下面这份清单属于最初写下本节的那台 Linux 机器，以及 2026-12-07 云端未跑 DevEco 的记录，不是「此后没有任何一次 HAP」。2026-12-08 用户 Mac 已跑通未签名 `hvigorw assembleHap` 和模拟器安装，见《事实文档.md》；真机、签名、AGC 内测和真实后端仍未做。当时这台 Linux 机器上 Command Line Tools 没有装上。官方下载页 `https://developer.huawei.com/consumer/cn/download/command-line` 返回 **403**，下载需要华为开发者账号，页面也要求登录后才能取 Linux 包（文件名类似 `commandline-tools-linux-x64-26.0.0.851.zip`）。因此下面几项在那台机器上**没有运行**：

- `ohpm install`
- `codelinter`
- `hvigorw assembleHap`
- 没有生成 `.hap`，也没有在模拟器或真机上打开界面

ArkTS 语法和 ArkUI 组件（Canvas 手势、Preferences、`@kit.NetworkKit`）没有经过华为编译器。Node 检查只覆盖 `model/` 和 `MockDataSource`，不覆盖页面和 HTTP 实现。HTTP 客户端没有在手机上打过局域网。

## 已知限制

- 业务几何仍是局部 ENU 米。经纬度只用于地图显示。Map Kit 是否真的画出底图取决于 AGC 开通和签名；没有这两样时界面应停在 P1 或 P2，而不是灰格主地图。
- Mock 不跑 `planner.astar`，不绕障碍。
- 真实接口里请求体的 `algorithm` 不会切换规划器；Mock 同样不切换，只把名字写进 `limitations`。
- 默认规划没有 `RoutePlan.energy_budget_wh`，也没有备降剖面。详情页按 `unavailable` 原样显示。
- 告警只存在手机里，最多 50 条，没有服务端列表。
- 快照历史没有列表接口。详情页只显示最新一张；更早的编号要自己记住。
- 明文 HTTP 是为了调试。不要把带 `cleartextTrafficPermitted: true` 的包当成可以上架的配置。

# 山径 · Crest Watch

Apple Watch 上的室内骑行仪表与 ERG 遥控器。手表通过局域网直接连接山径桌面端。iPhone App 可以通过 WatchConnectivity 把桌面地址发给手表。手表自行配对、保存会话并发送控制命令，骑行时可独立使用。最低版本为 watchOS 10 和 iOS 17。

## 第一次连接

1. 在桌面山径开启局域网共享，记下显示的地址、端口和四位配对码。让手表能访问桌面所在局域网。
2. 打开手表的「桌面连接」页，输入类似 `http://192.168.1.8:8765` 的地址。也可先用 iPhone 输入并发送地址，再在手表点「使用 iPhone 地址」。桌面显示的 `.local` 地址也可使用。
3. 输入配对码并点「配对并连接」。下次打开会复用会话。如果桌面撤销了会话，手表会显示「需要配对」。同机开发调试或已配对的设备可将配对码留空，直接连接。
4. 在桌面开始训练。自由 ERG 下，转动表冠，每格调节 5 W，表盘即时显示目标。结构化 ERG 课表可在控制页暂停、继续、跳过当前块，或每次调整 5 个百分点的强度（50%–150%）。横向轻扫可切换表盘、控制和连接页。

功率为唯一大号读数，色环的加粗区段及 Z 编号表示实时功率分区。下方显示 ERG 目标、心率及踏频，上方显示阶段与剩余时间。自由 ERG 没有阶段倒计时。手表在前台约每秒刷新，暂停时遵循桌面时钟。读数失效显示「—」。退出前台即取消轮询与尚未发送的表冠调节。

## 桌面协议

对齐 Crest `02ac59a` 的 `handlers.rs`、`network.rs`、`native.rs`、`crest-core/src/workout/engine.rs`、`web/src/lib/types.ts`、`zones.ts` 与 `docs/DESIGN.md`。

| 端点 | 使用方式 |
| --- | --- |
| `POST /api/pair` | JSON `{"code":"0123"}`，保留前导零。成功为 204，响应设置 `crest_pair_<port>` HttpOnly Cookie。配对码只在用户点配对时提交，桌面管理其有效期与更换。 |
| `GET /api/sensors` | 同一响应提供 `live`、`workout`、`recording.sessionId` 和 `profileRevision`。功率与心率分别检查 `powerFresh` 与 `heartFresh`。 |
| `GET /api/profile` | 首次连接和版本变化时读取桌面 FTP。实时功率及 FTP 按 Crest 的整数取整、区间上界包含规则判断 Z1–Z7。 |
| `GET /api/workout` | 返回单个 WorkoutSnapshot。常态轮询使用 `sensors.workout`，避免同一秒重复请求。 |
| `POST /api/workout/command` | 发送 `pause`、`resume`、`skip`、`bias + delta_pct` 或 `adjust_target + delta_watts`，以回包中的 `workout` 校准显示。 |

所有 POST 都发送与桌面 HTTP 地址一致的 `Origin` 和 JSON Content-Type。手表按主机和端口使用 Cookie，并接受服务端会话续期。轮询失败后按 2、4、8 秒重试，401 时停下等待重新配对。表冠输入合并 300 毫秒后串行发送；写入结果不明时先重新读取桌面状态，防止重复增加目标或重复跳段。

心率取自桌面已选传感器。若后续需要手表光学心率，需在手表增加 HealthKit 授权和 `HKWorkoutSession`，并在桌面定义带会话鉴权、时间戳及来源优先级的心率输入。当前 Crest 接口已满足路线 1 的显示与遥控。

## 编译

XcodeGen 根据 `project.yml` 生成 iPhone 容器 `Crest` 与单 target 的原生 SwiftUI Watch App `CrestWrist`。两个 target 导出时使用同一版本和构建号。

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project CrestWatch.xcodeproj -scheme Crest -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

GitHub Actions 的 `Crest Watch` 工作流在 `macos-latest` 上执行 Swift 契约检查、用本机 HTTP 服务测试完整配对及续期、编译两个原生 target，并核对容器内的手表可执行文件。推送 main、提交 PR 或手动运行均可触发无签名验证。

## 从 Windows 发布 TestFlight

1. 在 App Store Connect 新建 iOS App，主 Bundle ID 选 `site.bupt.crest.watch`，SKU 可填 `crest-watch`。内嵌 Watch Bundle ID 为 `site.bupt.crest.watch.watchkitapp`。两个 ID 已注册，两个 App Store Profile 已签发，均匹配 Apple Distribution 证书 `TZZTRVZTZK`，本次签发的有效期至 2027-12-07。
2. 将本项目推到自己的 GitHub 仓库 main 分支。使用已登录目标账号的 GitHub CLI，在项目根目录运行下方的 Secrets 配置命令一次。脚本从本机 `%USERPROFILE%\.crest\ios-signing\` 读取两个 Profile、证书及其口令，通过标准输入写入目标仓库的 Actions Secrets。ASC 私钥用于 Windows 本机直传。
3. 执行带 `sign=true` 的工作流，完成后从 Actions 运行链接取得数字 Run ID。导出的 artifact 包含 IPA 和来自包内 Info.plist 的版本信息。
4. 运行本地发布脚本。它按主 Bundle ID 查找 ASC App，配置默认内部测试组，下载对应构建，调用本机 `asc-deploy.mjs upload` 通过 `/v1/buildUploads` 直传，最后查询 Apple 的处理状态。等待状态为 `VALID` 和 `IN_BETA_TESTING` 后从 TestFlight 安装。

```powershell
$repo = 'OWNER/crest-watch'
node scripts/signing-secrets.mjs $repo
gh workflow run watch.yml --repo $repo --ref main -f sign=true
# 将 123456 替换为本次签名构建的 Run ID
.\scripts\publish.ps1 -Repo $repo -RunId 123456
```

发布脚本使用 `%USERPROFILE%\.agents\skills\ios-testflight-no-mac\scripts\asc-deploy.mjs` 和 `%USERPROFILE%\.crest\asc.json`。若 Apple 仍在处理，可再次运行 `node <asc-deploy.mjs 路径> status --app-id <App ID>` 查该次构建。新 TestFlight 构建请新建一次 workflow run，以取得新的构建号。签名 runner 临时密钥链和证书位于 runner 的 `~/.crest`，退出时清理。

## 骑行台验收

- 在自由 ERG 连转三格，确认手表预览和桌面目标均增加 15 W，再反向一格回退 5 W。目标值与骑行者当下踩出的功率分别观察。
- 在结构化课表暂停并确认倒计时冻结，恢复踩踏后继续。跳段一次，核对新阶段，再分别用 −5%、+5% 核对桌面 Bias。在 PowerMatch 生效时，表盘使用骑手侧目标。
- 切断局域网后确认读数清空、控件禁用，恢复网络后自动同步。撤销设备会话后应提示重新配对。手腕点击反馈、不同表径可读性与训练台实际阻力变化须在真机上验收。

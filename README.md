# ICE Code Mobile

用手机或平板连接电脑上正在运行的 Ice Code，查看多环境项目与会话实时进度、处理命令审批与结构化提问、新建任务或续聊发送图文消息，并按需检视代码 Diff、工作区关联文件、子代理详情与跨环境 Token 用量。移动端本身不运行 Agent，所有授权范围均以分享链接授予的权限为准（`orchestration:read` 只读；授予 `orchestration:operate`、`filesystem:read`、`diagnostics:read` 后按需解锁对应操作与检视能力）。

[设计文档](docs/ice-code-mobile-design.md) · [M0 方案](docs/ice-code-mobile-m0-plan.md) · [实施与测量记录](docs/m0-progress.md) · [服务端协作清单](docs/ice-code-mobile-server-requests.md)

## 连接电脑与数据安全

1. **配对与入口校验**：在电脑端创建分享链接或二维码，在手机端粘贴、系统分享接收或按需扫码。输入框默认明文展示协议与主机以便核对；支持 HTTPS、可信局域网私网 IP、mDNS（`.local`）、Tailscale（`100.64.0.0/10` 与 `.ts.net`）及回环地址，严格拒绝公网明文 HTTP 与任何 HTTP/WebSocket 重定向。
2. **多环境与断线恢复**：支持同一入口下切换本机与 WSL 等多环境（同名环境自动附短 ID 区分）。网络短暂抖动或短时切后台（12 秒宽限期）保持当前会话视图与滚动锚点并冻结写入；超宽限期进入后台后释放连接与未校验快照，回到前台重新校验授权。
3. **本机加密草稿与出站对账**：配对凭据与 256 位对称密钥保存在系统安全存储（Keystore / Keychain），本地 SQLite 中的未发送草稿与 `pending_sends` 出站记录均采用 ChaCha20-Poly1305 AEAD 密文落盘（AAD 绑定连接、环境、作用域、键名与修订号），撤销或移除环境/连接时外键级联清理。发送中断进入 `uncertain` 待核实状态，重连后先与服务端快照对账，绝不盲目自动重发。
4. **最小手机权限与脱敏诊断**：启动时不申请相机、相册、定位或通知常驻权限；仅在主动点击扫码或添加附件时调用系统相机或选择器。设置页严格分离“清除临时资源缓存”与“清理本地未发送草稿”，诊断报告导出前可预览且彻底剔除 URL、令牌、Cookie、正文与文件路径。

## 本地开发

已使用 Flutter 3.44+、Dart 3.11+ 和 Android API 34+ 验证。Android 应用 ID 为 `dev.icecode.mobile`。iOS 需在 macOS 上配置签名并验证 Keychain。

```powershell
flutter pub get
flutter devices
flutter run -d <设备ID>
```

### 使用模拟数据

在项目根目录先启动本机回环服务。两个数字分别控制目录会话数和每个会话的条目数，`--live` 让当前详情每秒更新。服务只使用合成内容和固定测试凭据，供本地联调使用。

```powershell
dart tool/demo.dart 250 2000 --live
```

在另一个终端执行以下命令，替换设备 ID。把服务输出的模拟链接粘贴进应用。结束后用 Ctrl+C 关闭模拟服务并移除端口转发。

```powershell
adb -s <设备ID> reverse tcp:38774 tcp:38774
flutter run -d <设备ID>
adb -s <设备ID> reverse --remove tcp:38774
```

### 验证与构建

以下命令依次执行。集成测试在设备内使用回环服务、独立测试键前缀和真实安全存储插件。

```powershell
flutter analyze
flutter test
flutter test integration_test/mobile_test.dart -d <设备ID>
dart tool/pressure.dart
dart tool/server_smoke.dart ..\ice-code\target\debug\ice.exe
flutter build apk --release --split-per-abi
```

`server_smoke.dart` 需要已构建的本地 Ice CLI。它在移动工程的 `build/` 下临时启动空实例，验证真实配对、会话恢复、环境描述、配置与目录订阅、探活与注销，结束时自动清理。

`tool/measure.dart` 是专用帧率与首屏测量入口。先配对模拟服务，使用 `flutter run --profile -t tool/measure.dart -d <设备ID>` 打开详情并持续滚动，4 秒预热后每 60 秒输出一组 `M0_SCROLL`。正式应用入口是 `lib/main.dart`。

## Android 发版

[Android Release 工作流](.github/workflows/android-release.yml) 使用 Flutter 3.44.2 和 Java 17，按 [Flutter 官方 Android 发布指南](https://docs.flutter.dev/deployment/android#build-an-apk) 执行 `flutter build apk --release --split-per-abi`。一个版本对应一个 GitHub Release，包含三个可独立下载的 APK 和 `SHA256SUMS.txt`。只发布 Android，安装时选择其中一个 APK 即可。

| 架构 | 适用设备 | 下载文件示例 |
| --- | --- | --- |
| `arm64-v8a` | 多数现代安卓手机和平板 | `ICE-Code-Mobile-v0.2.0-arm64-v8a.apk` |
| `armeabi-v7a` | 32 位 ARM 设备 | `ICE-Code-Mobile-v0.2.0-armeabi-v7a.apk` |
| `x86_64` | 64 位 x86 模拟器和设备 | `ICE-Code-Mobile-v0.2.0-x86_64.apk` |

可通过 `adb shell getprop ro.product.cpu.abilist` 查看设备按优先级支持的架构。Flutter 会给每种架构的 Android `versionCode` 加上不同偏移，升级时请继续选择同一架构。

### 首次配置签名

在 GitHub 仓库的 **Settings → Secrets and variables → Actions** 添加以下四个 Repository secrets。按 [Flutter 持续交付指南](https://docs.flutter.dev/deployment/cd) 保存签名材料。已有正式版本时，请沿用原发布密钥。首次发布可按 [Flutter 的密钥创建步骤](https://docs.flutter.dev/deployment/android#create-an-upload-keystore) 在仓库外生成 JKS 并妥善备份。

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 整个签名密钥库文件的单行 Base64 |
| `ANDROID_KEYSTORE_PASSWORD` | 密钥库密码 |
| `ANDROID_KEY_ALIAS` | 发布密钥别名 |
| `ANDROID_KEY_PASSWORD` | 对应别名的私钥密码 |

Windows 上可用以下 PowerShell 命令把 Base64 复制到剪贴板。粘贴到 GitHub Secrets 后清空剪贴板，避免把密钥写入仓库或日志。

```powershell
$keyPath = Join-Path $HOME '.android/ice-code-mobile/release.jks'
[Convert]::ToBase64String([IO.File]::ReadAllBytes($keyPath)) | Set-Clipboard
```

**覆盖安装需要相同的签名证书。** 本地默认构建和分支预览使用 Debug 签名。此前安装的 Debug 签名版本无法直接升级为新密钥签名的正式包。卸载会清除应用本地数据，请先妥善保存未发送的草稿和配对入口。

### 预览和发布

1. **分支预览**　向 `main` 提交的 PR 自动运行静态分析和测试。推送到 `main` 或在 **Actions → Android Release → Run workflow** 选择分支，还会生成三个文件名带 `-preview-` 的 APK 和 `SHA256SUMS.txt`，可从 Artifacts 下载。分支构建不使用发布密钥，也不会创建 Release。
2. **正式发布**　在待发布的提交上创建并推送 `vX.Y.Z` 标签。工作流直接从标签生成 Flutter 的 `--build-name`、`--build-number`、诊断报告版本和 APK 文件名，无需同步修改 `pubspec.yaml`。例如，推送 `v0.2.1` 后，应用版本为 `0.2.1`，基础构建号为 `4004`。
3. **预发布**　例如 `v0.3.0-rc.1`，GitHub Release 会标记为预发布，应用内更新只跟踪正式版。建议在 GitHub 中限制 `v*` 标签的创建和修改权限。

标签中的三个数字各为 0 至 999，不能有前导零。正式版的基础构建号是 `2 × (X × 1000000 + Y × 1000 + Z + 1)`。同一版本的预发布包共用比正式版小 1 的构建号，保证正式版可覆盖候选版。Flutter 分架构打包时再分别加上 `1000`（armeabi-v7a）、`2000`（arm64-v8a）或 `4000`（x86_64）。分支预览保留 `pubspec.yaml` 中的开发版本和构建号。

发布前，工作流会核对签名、安装权限、应用 ID、各架构的版本号与原生库，并复验三个 APK 的 SHA-256。已有正式版时，再用上一版 arm64 APK 检查签名一致性及构建号递增。密钥缺失或检测到 Debug 证书时发布会失败。

### 应用内更新

Android 用户可在 **设置 → 关于 → 检查更新** 或配对页右上角手动检查，也可以在更新弹窗中关闭「启动时检查更新」。默认在首屏显示后检查，成功检查后 12 小时内跳过启动检查。手动检查不受此间隔限制。

应用向 [GitHub Releases](https://github.com/un4gt/ice-code-mobile/releases) 查询最新正式版，使用独立的 HTTPS 请求和 ETag 缓存，不发送配对凭据或会话内容。仅识别 `v主版本.次版本.修订号` 标签及同一架构的 `ICE-Code-Mobile-<标签>-<架构>.apk`。没有正式版时显示「暂未发布正式版」，缺少匹配的 APK 时可以打开发布页。

点击「下载更新」后，应用将 APK 流式写入私有缓存，核对文件大小及 GitHub 提供的 SHA-256。若资产没有摘要，则读取同一 Release 的 `SHA256SUMS.txt`。点击「继续安装」后再次校验文件，并由 Android 端核对包名、架构、版本、构建号和签名。首次安装可能需要在系统设置允许本应用安装未知应用，返回后可复用已下载的安装包。最后由用户在系统安装器确认。

## 代码布局

- `lib/protocol`：配对链接解析、无重定向同源 HTTP 网关、WebSocket RPC 协议与无损 DTO / 快照解码。
- `lib/connection`：安全存储密钥管理、多配对与多环境生命周期、宽限期恢复、草稿防抖加密、附件上传、出站对账与操作命令派发。
- `lib/data`：ChaCha20-Poly1305 载荷加密器、加密 SQLite 存储、24 MiB 签名资源 LRU 缓存、Inbox V2 紧迫度目录计算、语义阅读锚点、本机偏好与脱敏诊断日志。
- `lib/features`：配对与按需扫码、Inbox V2 / 项目树双视图首页与窄屏推栈 / 宽屏分栏自适应布局、富 Markdown 会话流与续聊输入栏、命令审批与结构化问答卡片、新建会话与队列管理、单轮/全会话 Diff、只读工作区文件预览、双模型子代理检视器、跨环境用量看板与本机设置。
- `lib/widgets`：局部切片监听 `Slice`、富 Markdown AST 缓存渲染器、带 Cookie 同源鉴权与 404 单次重签的图片组件。
- `test/fixtures`：保留主仓脱敏协议帧；`reference/` 仅作交互阅读参考，不参与编译或资源打包。

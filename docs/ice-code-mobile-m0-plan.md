# ICE Code Mobile · M0 联通评审稿

2026-12-28 · 主仓复核通过。下文保留评审时的计划，实际结果见 [M0 实施记录](m0-progress.md)。

依据为[产品设计](ice-code-mobile-design.md)第 1.2、2、4–6、8–10 节和 Ice Code 主仓 `fff1818e3631a677b0c4ff806011ae3766c785b2`。主仓 `docs/openapi.json` 标注 API 0.8.0。线上行为按该提交的 Rust 实现核对，采用 Orchestration V2 和 Shell schema 1。[服务端协作清单](ice-code-mobile-server-requests.md)单独维护。

## 验收路径

在 Android 真机上主动粘贴分享链接，核对入口并配对。仅凭 `orchestration:read` 就能查看授权环境，在 Windows 与 WSL 之间切换，打开已有项目中的会话，看到另一端持续更新的正文。切后台、断网、重启应用后能回到正确环境。Desktop 撤销会话后，手机停止访问并清理该配对的数据。

允许的变更仅限兑换、切换环境和注销等连接管理。即使链接授权更广，也不发送任何业务写命令，包括 `thread.visit`。不展示输入框、审批按钮或后续功能的占位入口。

## 结构与依赖

| 位置 | 持有的状态和职责 | 释放时机 |
| --- | --- | --- |
| `lib/app/` | 组装依赖、导航、系统主题、生命周期监听 | 应用根组件销毁时注销监听 |
| `lib/protocol/` | 纯 Dart 的 HTTP、WS 传输及编解码，按请求 ID 路由响应和订阅，解析需要的 DTO | 套接字关闭时结束全部等待者、定时器和订阅 |
| `lib/connection/` | 安全存储、配对档案、当前环境、连接代次、心跳和重试。前台只维护一个活动入口 | 切换、暂停、重连和移除时先使旧代次失效，再释放资源 |
| `lib/data/` | 当前环境的项目与会话索引、当前会话的可见时间线、有限的阅读位置记录 | 退出详情释放正文，环境切换清空旧索引，撤销清理对应授权 |
| `lib/features/{pairing,home,chat}/` | 页面控制器和局部可监听状态。环境选择器属于首页，详情只持有自己的订阅句柄 | 页面离开时取消监听、释放滚动控制器并退订详情 |
| `test/fixtures/`、`integration_test/` | 合成协议帧、可替换传输、故障注入、设备验证 | 每例结束检查未完成请求、订阅和定时器 |

使用 Flutter SDK 的导航、`AppLifecycleListener`、`ValueNotifier`、`ListView.builder` 或 `SliverList`，以及 `dart:io`、`dart:async`、`dart:convert`。只对传输、凭据和时间等需要替换的边界提供注入点。协议层不依赖 Flutter。

建议唯一直接引入的第三方运行时包为 [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage)（评审版本 11.2.0）。Android 使用 Keystore 保护存储密钥并排除备份，iOS 使用本机 Keychain，限制解锁后访问。保存按本地 `connectionId` 区分的入口和会话凭据，禁止持久化一次性 token、完整链接、聊天记录和原始帧。安全存储不可用时给出明确提示，不回写明文。M0 无需 SQLite、状态框架、协议生成器或 Rust FFI。

## 建连与隔离

1. 仅接受 Ice 分享的 `/pair#token=<uuid>`，拒绝混入用户信息、查询串、多个 token 或其他协议的 URL。片段只在本地解析。优先 HTTPS，可信局域网 HTTP 需用户明确确认风险。HTTP 和 WS 握手均禁止自动重定向，保留系统 TLS 校验。只向原入口的协议、主机和有效端口发送凭据。
2. 新配对使用独立空凭据，先读 `GET /api/auth/session` 的 `auth.sessionCookieName`。用 `POST /api/auth/browser-session` 提交 `credential`，从 `Set-Cookie` 取匹配的名称和值并遵守 Secure。只向入口发送该 Cookie。展示权限和 `expiresAt`，优先读 `permissions`，仅在缺失时看 `scopes`。兑换结果不确定时校验已收到的 Cookie，禁止自动重放一次性令牌。
3. 恢复时重新校验入口会话，读取 `GET /api/auth/environments`。仅采信名单中的 `activeEnvironmentId`，不默认选择第一项。通过入口读取 `GET /.well-known/t3/environment` 并核对 ID 和协议版本。授权环境离线时保留选择器。
4. 同源升级 `/ws`，订阅 `subscribeServerConfig` 与 `orchestration.subscribeShell`，均请求 `requestCompletionMarker: true`。核对 `config.environment.environmentId` 和协议版本，确认配置及目录首份快照与同步标记后展示数据。不要用目标环境配置中的 Cookie 名覆盖入口凭据。
5. 只在进入会话时订阅 `orchestration.subscribeThread`。按 `visibleTurnItems.position` 排序，以 `sourceThreadId + sourceItemId` 定位行，按需关联消息和轮次。完整快照替换已有内容。Shell 归档或删除当前会话时退订并退回列表。常规路径不同时拉 HTTP 快照。确需核实时，HTTP 快照带 `x-t3-orchestration-protocol: 2`，且不能覆盖更新的 WS 结果。
6. 切换串行执行。先使旧代次失效、隐藏旧数据并关闭旧连接，再发 `POST /api/auth/environment`。响应丢失或失败时重读授权列表，以实际选择恢复。每个异步结果校验所属配对和代次，环境数据再校验环境 ID，详情再校验会话和订阅 ID。即使 A → B → A 或同源重新配对，旧结果也不能生效。

## 订阅、恢复和负载

- WS 是按 `_tag` 分派的 JSON 文本协议。每个请求独立发帧，字符串 ID 在同一连接内不复用。按顺序处理 `Chunk.values[]`，区分配置的 `type` 与同步标记的 `kind`。局部 `providerStatuses` 更新保留配置身份。处理 `Exit` 的成功、失败、超时和意外结束。主动 `Interrupt` 对应的取消静默结束。
- 每代、每条订阅独立比较 `snapshotSequence`。允许跳号，同号按内容更新，丢弃倒退的快照。重建订阅后接受新基线。未知条目安全降级，身份不明、版本不兼容或无读取权限时阻止展示。
- 建议普通连接超时 10 秒，WS 升级单设 15 秒起步，覆盖网关连接上游的 12 秒等待。空闲 25 秒发送应用层 `Ping`，10 秒未收到 `Pong` 则重建。临时故障按 1、2、4、8、16、30 秒加抖动重试，只保留一个任务，支持立即重试。配置、证书、授权和版本错误停止循环。
- 短暂 `inactive` 不销毁连接。真正退后台时停止重试和心跳、释放订阅与套接字。恢复前台重验授权和环境，目录就绪且仍属原环境、原会话仍存在时才恢复详情。入口确认失效后清除该凭据及敏感状态。转接请求出现 401 时先锁定数据，再向入口核实授权，避免误删仍有效的配对。
- 出站按最终 UTF-8 字节数校验 256 KiB 上限。入站完整消息可能更大，Dart WS 将消息交给应用时已完成组装。分别测量接收、解码、投影和渲染开销。只保留当前详情，不缓存历史投影副本。异常大帧或持续积压时停止详情、给出返回和重试入口，避免反复自动拉取同一超大快照。客户端无法保证在接收前限制整条 WS 消息的内存。

## 交互与视觉

借鉴 T3 Mobile 的[前后台区分](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/connection/app-state-wakeups.ts)、[项目分组](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/home/homeThreadList.ts)、[列表状态组织](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/threadListV2.ts)和[阅读锚点](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadFeed.tsx)。Ice 按配对和环境共同隔离，不照搬跨环境聚合、落盘缓存或配对格式。

- 首页顶部选择环境，项目列表可展开会话。保留置顶和状态文字，区分同步中、空项目、无权限、离线和失败。只读待处理提示来自 Shell，不预取详情。
- 详情顶栏标明环境和项目。正文保留中文换行和代码，长输出按需展开，敏感请求提示回电脑处理。位于底部才跟随流式更新，上翻保留锚点并提示新内容。拆分列表结构与可见行的监听，避免一次文本更新重建整页。
- 使用 Ice Desktop 的 `ice-code` 主题与自有标识。浅色画布 `#FCFCFC`、正文 `#18181B`，深色画布 `#000000`、正文 `#F5F5F5`。蓝色用于选中和重点操作。使用系统中文字体与字号缩放，Android 触控区至少 48 dp，iOS 至少 44 pt，尊重系统减少动态效果设置。

## 实施顺序与每步验证

| 步骤 | 交付 | 退出检查 |
| --- | --- | --- |
| 1 | 在仓库根目录初始化 Android、iOS 工程，配置主题与测试入口 | 原文档和参考文件保持原样。检查分析排除和 APK 资源，记录同 ABI 空壳 Release 包体 |
| 2 | 链接解析、配对、恢复、注销、安全存储和模拟 HTTP | 覆盖一次性链接、错误 Cookie、跨源与降级跳转、过期撤销、同源多次配对、重启恢复。日志无凭据 |
| 3 | WS 编解码、请求表、订阅、心跳、切换与生命周期 | 回放同帧标记、乱序、同号变化、取消、超时、切换丢响应、同 ID 双环境和迟到帧。验证最多一条活动连接 |
| 4 | 项目、会话和只读详情，双环境模拟数据 | 首页两条常驻订阅，详情增一条，返回恢复两条。业务写请求为零。验证远端改名、删除、归档、流式更新、滚动和主题缩放 |
| 5 | Android 构建、Windows 与 WSL 联调、性能报告 | 覆盖产品设计 P0-01 至 P0-06、P0-14 至 P0-16、P0-18、P0-20 中 M0 适用项，区分模拟、真机通过、失败与未测 |

每一步执行 `flutter analyze` 和 `flutter test`。设备具备后执行 `flutter test integration_test -d <deviceId>`。以 `flutter build apk --release --split-per-abi` 记录各 ABI 包体，区分 APK 文件大小与安装占用。对比同设备、同 ABI、相同网络条件下的数据。

| 测量 | 方法和记录 |
| --- | --- |
| 冷启动 | Release 已配对、250 条摘要、局域网 RTT ≤ 50 ms，至少 10 次。分别记录启动至首个可交互页面和目录就绪的 P95，目标为 2 秒和 4 秒 |
| 内存 | Release 记录进程 PSS、峰值与空闲回落。预热后每轮切换会话 30 次，共 3 轮。比较第 3 轮与第 1 轮稳定值，增幅目标 ≤ 15% |
| 滚动 | Profile 在 60 Hz 真机回放更新，单会话 2,000 项，持续滚动 60 秒共 3 轮。记录 UI、Raster 各自 P95 和超过 33.3 ms 的慢帧比例，目标分别为 ≤ 16.7 ms 和 < 1% |
| 恢复与极限 | 断网及前后台恢复 10 次，检查活动连接和订阅数。另将 140 MiB 合成历史分散到多个会话，单独逐级增大一个会话，记录帧大小、峰值、积压和退出行为 |

各目标均为待测值。M0 不含图片解码和写操作，对应验收项留到实际实现后测量。真机退出条件以真实授权的 Windows 和 WSL 切换、恢复且无数据混用为准。

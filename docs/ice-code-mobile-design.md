# ICE Code Mobile · 架构设计与开发验收

**交接稿 v0.2 · 2026-12-28 · 面向 Android / iOS 客户端、Ice Server 与测试伙伴**

| 项目 | 基线 |
| --- | --- |
| 目标 | 手机接入已运行的 Ice，查看任务、继续对话、处理审批，回到电脑后状态一致 |
| 客户端 | 建议 Flutter + Dart，先验证 Android 真机，同一套代码覆盖 iOS。框架选择以第 10 节数据为依据 |
| 服务端 | [un4gt/ice-code](https://github.com/un4gt/ice-code)，本地提交 `fff1818e3631a677b0c4ff806011ae3766c785b2`。这份基线尚未推送，请向主仓工作区取得匹配版本 |
| 协议 | Ice Orchestration V2，Shell schema 1。HTTP 及 WS 操作表见主仓 `docs/openapi.json`，本文补充实际投影和时序 |
| 参考 | [T3 Code Mobile 参考源码](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/README.md)，上游 `43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3`。只对照交互，独立实现 |
| 文档约定 | **现有** 指已从 Ice 源码核对的行为。**方案** 指移动端拟实现的选择。**待测** 指需要联调或真机数据的目标。本文不代表客户端已经交付 |

[功能边界与计划](#part-1) · [架构](#part-2) · [交互](#part-3) · [HTTP](#part-4) · [WebSocket](#part-5) · [数据 Schema](#part-6) · [业务命令](#part-7) · [安全与错误](#part-8) · [验收](#part-9) · [性能](#part-10) · [源码索引](#part-11)

**第一条可验收路径**　电脑创建限定环境和权限的分享链接 → 手机配对 → 选中 Ubuntu → 打开已有会话 → 发送一条消息 → 手机批准一次 → 电脑看到同一轮继续 → 手机切后台再回来，记录无重复。

验收先看三件事。离开电脑后，用户能否一眼找到等待自己的任务，能否在了解影响后作出一次决定，回到电脑后能否接着同一轮工作。文档列出的服务端接口多于手机需要实现的功能，范围按第 1 节执行。

<a id="part-1"></a>

## 1. 功能边界与交付顺序

**产品定位（建议）**　手机负责远程看进度、解阻和短对话。服务器拥有会话、任务和执行结果。项目配置、密钥和工作区维护留给电脑。判断一个功能是否进入首版，先看它能否让用户在离开电脑时安全完成眼前的一步。

### 1.1 接手时先看这张表

| 用户要做的事 | M1 首版必须能做 | M2 有真实需求再做 | 交给电脑或服务端 |
| --- | --- | --- | --- |
| 连接到正确的机器 | 粘贴链接配对、恢复连接、切换已授权环境、查看权限与到期时间、断开及移除 | 扫码、系统分享入口 | 创建授权链接、管理其他设备、配置 WSL / SSH / 网络转发 |
| 找到需要自己的任务 | 当前环境的待处理、运行中、失败和最近会话，本地筛选已加载标题，返回会话后恢复阅读位置 | 跨历史全文搜索、归档查询 | 项目增删、批量整理、删除或重写会话历史 |
| 判断是否可以继续 | 阅读回复、命令摘要、变更摘要、图片、子任务状态。点进原会话查看具体请求 | 按需看单轮 Diff、关联文件片段、子任务详情 | 完整工作区浏览和编辑、Git 操作、独立工作树和终端 |
| 作出一次决定 | 一次性批准或拒绝、回答结构化问题、停止指定轮次。信息不足时保留待处理 | 只在具备安全触达机制后评估系统提醒 | 永久放行、输入密钥、批准未知请求、代其他会话处理审批 |
| 交代下一步 | 在已有项目新建、续聊、选择已配置模型、收发附件、运行中排队、查看和取消排队项、空闲时明确启动 | 排队编辑、插入当前轮、失败重试、可选模型参数 | 安装 Provider、调整全局偏好、中断并重启、分叉回退、原生会话交接及迁移 |
| 手机暂时离线 | 保住草稿、显示连接状态、恢复后重新同步并核对发送结果 | 有证据需要时增加有限的只读缓存 | 离线执行、自动补发、持久化整份历史、常驻后台保活、代管 Provider 进程 |
| 了解资源消耗 | 保留会话已有的上下文提示、额度不足和失败原因。数据缺失时不猜 | 需要判断是否继续任务时再加简要用量 | 扫描日志、刷新价格、账单分析与全环境统计看板 |

**无需单独建设的页面**　M1 只需要连接、会话列表、会话详情和本机设置。环境切换用选择器，待处理用首页筛选，审批和队列放在会话内。不要为服务端已有的每个 RPC 创建页面。未实现的动作不占位，遇到只能在电脑处理的事项时，显示环境、项目、会话名和具体原因，允许复制定位信息，保留原任务状态。

### 1.2 按阶段交付

| 阶段 | 交付内容 | 退出条件 |
| --- | --- | --- |
| M0 · 联通 | 可替换的模拟传输、粘贴配对链接、会话恢复、环境列表、配置与 Shell 订阅、只读详情 | 一台真机能看见授权的本机和 WSL，能切换，重连后不串数据 |
| M1 · 首版 | 先跑通待处理、审批与问答、续聊和恢复，再加在已有项目中新建、排队、停止和附件 | 第 9 节 P0 全部通过，完成第 10 节真机测量。双端发布前分别通过平台门槛 |
| M2 · 按需增强 | 仅在首版试用出现具体阻碍时，从上表按需选择，先考虑单轮 Diff 和关联文件片段 | 在对应 P1 用例通过后单独开放。没有用例的候选项，先补使用场景和验收依据 |

首版只连接已有服务器，选择已有项目。Provider、模型密钥、Git、Shell、文件读写和运行队列均由服务器管理。客户端不启动 Agent，不引入账号、云中转或常驻后台服务。手机与浏览器分别通过桌面分享入口配对，桌面已连接的环境不会自动授权给手机。

### 1.3 最小授权和系统权限

| 场景 | 分享链接建议权限 | 应用行为 |
| --- | --- | --- |
| 查看进度 | `orchestration:read` | 可以查看会话和待处理提示、切换获准环境。不能发送、审批、停止、上传或修改已读状态 |
| 继续工作 | 再加 `orchestration:operate` | M1 的会话操作均在这两项内。无需额外授权终端、文件系统、Provider 管理、访问管理或诊断 |
| 只准审批、只看某一项目 | 现有手机配对协议没有这样的独立授权 | 不向用户承诺这种隔离。若必须限制到此范围，先用只读链接并在电脑处理，另行设计服务端授权 |
| M2 按需读取 | 工作区文件需 `filesystem:read`，用量需 `diagnostics:read` | 缺少这些权限不影响首版。会话附件与工作区文件分别授权 |

**区分三层权限。** 分享链接限制可访问的环境和 API。`runtimeMode` 控制 Agent 在主机上如何执行任务。手机展示的入口只控制交互。现有 `orchestration:operate` 同时覆盖审批、发消息和其他会话操作。即使没有 `terminal:operate` 或 `filesystem:write`，用户的指令仍可能让主机 Agent 执行命令或改文件。配对时必须说明这层影响，不能把隐藏按钮当作服务端授权隔离。

**设备权限**　M1 使用系统照片或文件选择器，只读用户选中的资源。按平台要求说明本地网络访问用途。无需预先申请整库照片、全盘存储、相机、麦克风、通知或后台常驻权限。用户拒绝可选权限后仍可文字聊天。M2 扫码才按需请求相机，保留粘贴链接入口。

**工程落点**　客户端放在 `ice-code-mobile/` 根目录。`reference/` 不进入应用资源、构建、分析或发布包，不执行里面的安装脚本。参考代码依赖原工作区的 `client-runtime`、`contracts`、`shared` 与 Expo 原生模块。若后续复用源码，保留 [MIT 声明](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/LICENSE)，遵循[商标说明](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/TRADEMARK.md)，使用 Ice 自己的视觉资产。

<a id="part-2"></a>

## 2. 架构与责任

```mermaid
flowchart TB
  UI["Flutter 页面 · 项目 / 会话 / 审批"] --> VM["页面控制器 · 局部订阅"]
  VM --> R["按连接与环境隔离的状态仓库"]
  R --> C["连接协调器 · 会话 / 切换 / 重连"]
  R --> D["本地草稿与发送记录"]
  C --> K["系统安全存储"]
  C --> H["HTTP · 配对 / 环境 / 附件 / 快照"]
  C --> W["WebSocket · 请求 / 订阅"]
  H --> G["已配对的 Ice 入口"]
  W --> G
  G --> L["本机 Ice Server"]
  G --> U["已授权的 WSL 或远端 Ice Server"]
```

| 目录建议 | 拥有的状态与工作 | 不应承担的工作 |
| --- | --- | --- |
| `lib/app/` | 启动、路由、生命周期、主题、语言与依赖创建 | 不解码协议帧 |
| `lib/connection/` | 每个配对档案的 Cookie、当前环境、连接代次、重试与取消。前台只保持一个活动入口 | 不按页面新建套接字 |
| `lib/protocol/` | HTTP、WS 编解码、请求表、订阅表、DTO 与未知字段兼容 | 不引用 Flutter 组件或弹窗 |
| `lib/data/` | 规范化快照、索引、草稿、发送状态、内存预算与失效 | 不保存整份原始响应或凭据 |
| `lib/features/{pairing,home,chat,requests,attachments}/` | 页面、局部控制器、用户意图和展示模型 | 不持有全局连接，不把草稿当成服务端消息 |
| `lib/widgets/` | 时间线、代码块、图片、状态条、可访问控件 | 不直接修改环境与网络状态 |
| `test/fixtures/`、`integration_test/` | 合成帧、模拟时钟、故障注入、真机用例 | 不放真实配对链接或用户聊天记录 |

**依赖策略（方案）**　先用 Dart 原生 HTTP、WebSocket、JSON、Stream 和 Flutter 导航、列表、局部监听。HTTP 与 WS 共用同一套受限凭据管理。平台安全存储、SQLite、加密、文件选择和 Markdown 只按用例引入维护中的实现，审查包体、原生依赖和许可。首版不要求 Rust FFI、额外状态框架或 WebView。只有真机数据证明解析或渲染成瓶颈，才考虑迁到 isolate、原生模块或共享 Rust 库。

### 2.1 明确每个 ID 的作用域

| 标识 | 来源与生命周期 |
| --- | --- |
| `connectionId` | 本地生成，每次新配对新建。不同授权即使同一主机也不可共享缓存或 Cookie |
| `origin` | 配对入口的 scheme、host 和实际端口。始终向此入口发起网络请求 |
| `sessionId` | 服务端返回的授权会话标识。不能当作 Cookie 值使用 |
| `environmentId` | 服务端环境 UUID。显示名可以重复，不用主机名、列表位置或路径代替 |
| `generation` | 本地连接代次，每次切换、重连、退出递增。只用于隔离迟到结果，不发送给服务端 |
| `projectId / threadId` | 服务端不透明字符串。持久化键至少包含 `connectionId + environmentId + 资源 ID` |
| `runId / messageId` | 轮次 UUID / 消息字符串 ID。一轮可含多条消息。新消息由客户端生成稳定 UUID 字符串 |
| `Request.id / Chunk.requestId` | 本条 WS 连接内的请求路由键。和待审批的 `payload.requestId` 完全独立 |

所有异步结果携带创建时的 `(connectionId, environmentId, generation)`。线程请求再比较 `threadId` 和当前订阅 ID。先校验归属，再更新内存、缓存、草稿或提示。退出页面取消订阅，旧请求成功也不能清空新页面的输入。

### 2.2 同步状态机

```text
未配对 → 兑换凭据 → 校验会话 → 读取授权环境 → 连接 WS → 配置及目录同步 → 就绪
就绪 → 切换中 → 读取授权环境 → 连接 WS → 同步 → 就绪
断网 / 退后台 → 暂停写入 → 回到前台或网络恢复 → 校验会话 → 重新同步
会话过期或撤销 → 关闭连接并锁定数据 → 重新配对
协议不兼容 → 显示双方版本与升级建议，停止写入与自动重试
```

- **就绪条件**　鉴权成功，选中环境在授权列表内，配置中的环境 ID 匹配，协议受支持，Shell 初始快照已应用。对已有会话写入还需当前 Thread 快照。界面就绪不自动获得写权限。
- **切换**　串行执行，先冻结发送与审批、保存旧草稿、递增代次、停止旧订阅和上传，再请求切换。旧写请求若已发出，记为结果待核实。切换失败或响应丢失都重新读授权环境列表，按服务器实际选择恢复，禁止悄悄发向本机。
- **重连**　初始建议连接超时 10 秒，普通查询 15 秒，上传按进度超时 30 秒。前台空闲 25 秒发 Ping，10 秒未收到 Pong 则重建。退避 1、2、4、8、16、30 秒封顶并加随机抖动，提供立即重试。只允许一个重连任务。鉴权失败、版本不兼容和主动退出不循环重试。
- **生命周期**　进入后台先保存草稿、取消心跳和重试，释放订阅，允许系统关闭连接。相机、键盘、文件选择造成短暂 `inactive` 时不销毁草稿。恢复后先校验会话和环境，再同步当前页。服务端任务持续运行，手机不可用时不承诺收到通知。
- **凭据失效**　`401` 或 `authenticated:false` 时停止访问、清凭据和敏感缓存，锁住未发送内容。显式移除连接时同时销毁本地密钥及数据。离线移除需提示用户服务端授权尚未撤销，可在 Desktop 手动撤销。

<a id="part-3"></a>

## 3. 页面与交互（方案）

| 页面 | 正常操作 | 异常与边界 |
| --- | --- | --- |
| 连接 | 用户主动粘贴链接，确认主机、端口和传输安全性，兑换后显示授权范围及到期时间 | 禁止自动读取剪贴板。链接失效、地址不可达、系统拒绝本地网络权限分别提示 |
| 首页 | 顶部展示入口和环境，下拉列出已授权环境及在线状态。可筛选待处理、运行中和失败的会话，支持本地查找已加载的标题。保留项目分组和已有置顶标记 | 同名环境附 ID 短尾。暂不聚合不同环境的会话。空项目、无授权、离线与加载失败分别呈现 |
| 会话 | 顶栏显示所属环境、项目和状态。正文按可见项排序。底部依次为待处理请求、排队区、附件和输入区 | 切换会话保留各自草稿与阅读位置。另一端删除当前会话时回到列表，保留可恢复草稿，不创建占位项目 |
| 输入 | 支持中文输入法、换行、粘贴、显式发送、附件进度与取消。新建先选项目和真实可用模型 | 拼音组合期间不触发发送。只读时隐藏写操作并解释权限。上传失败留在草稿。取消审批不改正文 |
| 模型与权限 | 展示实际实例、模型、推理档位和运行权限。新建可选已配置模型，续聊保持原设置。M1 不提供提权入口 | 模型目录缺失时仍可阅读和响应有效审批。新建引导刷新或回电脑配置，不补造模型、强设 high 或提升权限 |
| 消息 | 用户原文保留换行和 `apps\web\__tf-preview.html`。长消息可展开和收起。助手支持 Markdown、代码复制、表格横滑、图片查看 | 流式更新只刷新变化项。代码和用户原文复制保留原字符。未知节点显示类型与安全摘要。公式、图表无渲染器时显示源码 |
| 审批与问答 | 展示所属环境、会话、命令、目录、原因及允许的操作。问题按 ID 收集，必答项齐全后提交 | 缺少上下文不默认批准。跨端已处理时收起卡片并提示。按返回键只收起，不发送拒绝 |
| 设置 | 本机语言、主题、字号、连接管理、脱敏诊断与清缓存 | 不让远端主题覆盖本机偏好。清缓存和删除草稿分开，执行前说明影响 |

手机纵向从会话列表进入会话，附件在当前会话内预览。宽屏可左右分栏，共用同一个会话控制器。优先支持系统字体缩放、深浅色、屏幕阅读器、键盘安全区与横竖屏切换。状态不能只靠颜色表达。触控区域至少满足对应平台规范，Android 48 dp，iOS 44 pt。

### 3.1 待处理入口

1. 从当前环境的 `threads[]` 提取 `pendingRuntimeRequest`，按线程去重。文案用“3 条会话待处理”。一条会话可以有多个请求，Shell 摘要只提供其中第一项。断线时标记“等待同步”，不能把未同步显示成零。不要为统计角标预拉所有详情或轮流切换环境。
2. `kind` 为 `command`、`file-change` 或 `mcp-elicitation` 时提示待审批。`user_input` 提示待回复。`blocking:false` 的问题可能在轮次结束后仍待回答，不应显示为任务卡住。`userOnly:true` 可能是敏感请求，只提示回电脑处理。未知类型不从摘要推断按钮。
3. 点入后核对环境、线程、原轮次与请求 ID。实际操作以最新 `runtimeRequests` 和条目共同确认为准。其他设备已处理就刷新卡片。处理第一项后仍有第二项时，保留该会话的待办标记。首版没有列表一键允许或批量审批。
4. 文件改动或外部工具请求缺少必要说明时，显示已知范围并允许留待电脑确认。不得把上一轮 Diff、同名文件或推测的影响范围当成本次审批依据。子代理待办不能借用父会话 ID 代答。

### 3.2 阅读与返回

消息面板的逐项修复、组件源码对照、折叠与展开截图及验证结果见[消息面板问题与修复说明](message-panel-repair.md)。

**滚动规则**　用户在底部时跟随回复，主动上翻后显示“回到底部”和新内容标记。以 `sourceThreadId + sourceItemId + 相对视口偏移` 记住阅读锚点。插入历史、代码折叠、图片解码和键盘开合都尽量保持锚点。切换会话或离开页面释放滚动监听与图片句柄。

<a id="part-4"></a>

## 4. HTTP 与环境选择（现有协议）

以下路径相对于配对入口，JSON 使用 UTF-8 和 `application/json`。示例地址、UUID、文字和模型均为合成数据。实际请求必须换成当前服务器返回的值。

### 4.1 连接与配对

```mermaid
sequenceDiagram
    participant P as 手机
    participant G as 分享入口
    participant S as 当前环境
    P->>G: GET /api/auth/session
    G-->>P: authenticated 与 auth
    opt 首次配对
        P->>G: POST /api/auth/browser-session
        G-->>P: Set-Cookie 及 permissions、expiresAt
    end
    P->>G: GET /api/auth/environments
    G-->>P: activeEnvironmentId、environments
    opt 选择其他环境
        P->>G: POST /api/auth/environment
        G-->>P: 确认 activeEnvironmentId
    end
    P->>G: GET /.well-known/t3/environment，携带 Cookie
    G->>S: 路由到已选环境
    S-->>P: 经入口返回环境描述与协议版本
    P->>G: Upgrade /ws，携带相同 Cookie
    P->>G: 订阅配置、Shell、选中的 Thread
    G-->>P: Chunk 初始快照及后续变更
```

1. 解析 `https://ice.example.test/pair#token=<uuid>` 或可信局域网分享链接。只接收 `http`、`https`，检查路径、主机和唯一 token。拒绝嵌入用户名密码、重复 token、跨源重定向。片段由 App 本地解析，不作为请求路径或查询串发送。手机上的 `localhost` 指手机自身。
2. 可用 `GET /health` 检查入口，`{"status":"ok"}` 仅代表服务可达。`GET /api/auth/session` 即使未认证也可能返回 200，检查 `authenticated` 和 `auth.sessionCookieName`。新配对使用空的独立 Cookie 容器。
3. 仅首次配对向 `POST /api/auth/browser-session` 提交以下请求。一次性链接在当前实现中通常有效 15 分钟，已使用或失效返回 401。请求结果不确定时先检查已保存的 Cookie，无法恢复则重新生成链接。

```json
{"credential":"10000000-0000-4000-8000-000000000001"}
```

成功响应体示例，另有 `Set-Cookie` 响应头。此例额外授予 `filesystem:read`，用来说明新旧权限字段的差异，首版不依赖该权限。

```json
{
  "authenticated": true,
  "sessionId": "20000000-0000-4000-8000-000000000001",
  "sessionMethod": "browser-session-cookie",
  "expiresAt": "2026-12-28T12:00:00Z",
  "permissions": ["orchestration:read", "orchestration:operate", "filesystem:read"],
  "scopes": ["orchestration:read", "orchestration:operate"]
}
```

4. 取服务器实际设置的 Cookie 名和值。典型名 `ice_session_<port>`，不要根据公网端口拼接。原生客户端在同源 HTTP 请求及 WS 握手带 `Cookie: <name>=<value>`，不把 `Path`、`HttpOnly`、`SameSite` 等属性拼进请求。遵守 `Secure`，禁止 TLS 降级。当前会话有效期 12 小时，按 `expiresAt` 和服务端结果处理。无静默刷新接口。
5. **权限以 `permissions` 为准。** `scopes` 是旧版子集。仅在 `permissions` 缺失时按明确存在的旧权限降级，绝不推断写权限。服务端仍做最终校验。`POST /api/auth/logout` 成功返回 `{"revoked":true}` 并清 Cookie，随后删除本地凭据。

### 4.2 多环境

`GET /api/auth/environments` 返回该会话获准访问的环境。这里的 `id` 对应环境描述里的 `environmentId`。

```json
{
  "activeEnvironmentId": "30000000-0000-4000-8000-000000000001",
  "environments": [
    {"id":"30000000-0000-4000-8000-000000000001","label":"Windows","online":true},
    {"id":"30000000-0000-4000-8000-000000000002","label":"Ubuntu","online":true}
  ]
}
```

`POST /api/auth/environment` 只传一个字段。成功返回 `{"activeEnvironmentId":"30000000-0000-4000-8000-000000000002"}`。

```json
{"environmentId":"30000000-0000-4000-8000-000000000002"}
```

- 当前环境是**该配对会话的服务端状态**。共享同一 Cookie 的连接会受切换影响。不要在多个标签里轮流切换同一授权以模拟并行环境。多个手机或浏览器应分别配对。
- 网关按选中环境转发 `/ws`、`/.well-known/t3/environment`、`/api/orchestration/` 和 `/api/assets/`。始终带入口的 Cookie，不直连 WSL 回环地址。`403` 表示不在授权内，`503` 表示目标离线或无法取得授权，保留环境选择器。
- `GET /.well-known/t3/environment` 在鉴权并选定后读取。使用 `environmentId, label, platform, serverVersion, orchestrationProtocolVersion, capabilities`。首版只处理版本 `2`。环境 ID 与配置或实际选择不符时隔离结果、重新同步，不继续写入。
- **例外**　`POST /api/auth/environments/{id}/usage` 可以不切换环境查询用量，仍需该环境授权和 `diagnostics:read`。这项能力不能推导为可跨环境发送其他命令。

### 4.3 快照与权限

| 操作 | 所需权限 | 结果 |
| --- | --- | --- |
| `GET /api/orchestration/shell` | `orchestration:read` | `ShellSnapshot` |
| `GET /api/orchestration/threads/{thread_id}` | `orchestration:read` | `{snapshotSequence, projection}` |
| `GET /api/orchestration/threads/{thread_id}/bounded` | `orchestration:read` | 上述结构另带 `historyCursor, hasMoreHistory, latestLocalTurnOrdinal` |
| 订阅配置、Shell、Thread，获取会话附件 URL | `orchestration:read` | WS 订阅或查询 |
| 新建、发送、排队、停止、审批、上传 | `orchestration:operate` | 移动端同时要求可读和已同步 |
| 工作区列表、文件预览、工作区资源 URL | `filesystem:read` | 资源 URL 还需 `orchestration:read` |
| 终端观察 / 操作（留在电脑） | `terminal:read` / `terminal:operate` | Mobile 不申请，也不为展示工具摘要创建终端连接 |
| Usage | `diagnostics:read` | 用量查询 |

前三个 HTTP 快照 GET 必须带 `x-t3-orchestration-protocol: 2`，参数逐个路径段编码。优先以 WS 初始快照同步，只有恢复、对账或诊断时才补 HTTP，避免双倍下载。当前 `/bounded` 同样构建完整投影，`historyCursor=null`、`hasMoreHistory=false`。没有可用的会话内历史分页协议。`getOlderSettledThreads` 查询的是旧会话列表。

<a id="part-5"></a>

## 5. WebSocket 消息与同步

**现有**　入口 `https → wss`、`http → ws`，同源 `GET /ws` 升级成功为 101。使用 UTF-8 JSON 文本帧。按 `_tag` 分派，不能直接交给标准 JSON-RPC 2.0 的 `method/params` 客户端。服务端对客户端输入的帧与聚合消息限制均为 262,144 字节，发送前按最终编码后的 UTF-8 字节数检查。服务器发出的会话快照可能远大于此。

以下 JSON 数组都是**测试向量**，数组每一项各发一帧。禁止将外层数组作为批请求发送。

```json
[
  {"_tag":"Request","id":"cfg-1","tag":"subscribeServerConfig","payload":{"requestCompletionMarker":true}},
  {"_tag":"Request","id":"shell-1","tag":"orchestration.subscribeShell","payload":{"requestCompletionMarker":true}},
  {"_tag":"Request","id":"thread-1","tag":"orchestration.subscribeThread","payload":{"threadId":"t-1","requestCompletionMarker":true}},
  {"_tag":"Ping"},
  {"_tag":"Interrupt","requestId":"thread-1"}
]
```

示例接收帧展示空列表、查询成功、权限失败和主动退订。各自对应独立场景。

```json
[
  {"_tag":"Chunk","requestId":"shell-1","values":[
    {"kind":"snapshot","snapshot":{"schemaVersion":1,"snapshotSequence":7,"projects":[],"threads":[],"archivedThreads":[]}},
    {"kind":"synchronized"}
  ]},
  {"_tag":"Pong"},
  {"_tag":"Exit","requestId":"send-1","exit":{"_tag":"Success","value":{"sequence":9}}},
  {"_tag":"Exit","requestId":"send-2","exit":{"_tag":"Failure","cause":[{"_tag":"Die","defect":"Permission required: orchestration:operate"}]}},
  {"_tag":"Exit","requestId":"thread-1","exit":{"_tag":"Failure","cause":[{"_tag":"Interrupt","fiberId":null}]}}
]
```

| 场景 | 客户端处理 |
| --- | --- |
| `Request` | `id` 支持字符串或无符号整数，客户端统一生成字符串，直到连接关闭都不复用。`tag` 区分大小写。保持 `isNotification` 缺省或 false，当前处理器会忽略 true |
| `Chunk` | 根据 `requestId` 找订阅，按顺序处理全部 `values[]`。初始快照和同步标记可以同帧到达，后续持续接收 |
| `Exit` | `Success.value` 用于完成请求，可能为 null。`Failure.cause[]` 逐项解码。两者都清掉该 ID 的等待者和定时器。意外结束的订阅需要重新同步 |
| `Interrupt` | 取消订阅时发送外层 `requestId`。主动取消对应的 `Failure/Interrupt` 不弹错。此操作不会停止 Agent，也不能撤回已发出的业务命令 |
| `Ping / Pong` | 应用层心跳与 WebSocket 自带控制帧分开。`Ack` 和 `Eof` 在本基线没有业务确认语义 |
| 断线 | 所有请求都有结束状态。读请求可重建，已发送的写请求标记待核实，不能把所有请求原样重放 |

### 5.1 订阅与合并规则

| 订阅 | 首帧与更新结构 | 生命周期 |
| --- | --- | --- |
| `subscribeServerConfig` | `{version:1,type:"snapshot",config}`，目录刷新可收到 `{version:1,type:"providerStatuses",payload:{providers}}` | 每个活动连接一份。仅替换对应字段，保留环境及配置 |
| `orchestration.subscribeShell` | `{kind:"snapshot",snapshot:ShellSnapshot}` | 活动连接一份，用于首页、状态、跨端删除与待审批提示 |
| `orchestration.subscribeThread` | `{kind:"snapshot",snapshotSequence,projection}` | 仅当前会话。离开后退订，禁止为列表中每条会话建立详情订阅 |

1. 对这三种订阅请求 `requestCompletionMarker:true`，首份快照后会有 `{kind:"synchronized"}`。配置内容按 `type` 识别，标记按 `kind` 识别。先应用数据再改变加载状态。
2. Shell 和不同 Thread 分别记已应用序号，比较范围是同代次、同一数据流。序号可以跳跃。拒绝回退，重复快照按稳定键覆盖，不再次追加。相同序号也可能伴随配置或内容变化。重连后重新接受新基线。
3. 订阅返回**完整投影**。同一消息从“你”变成“你好”时，替换内容为“你好”。不把后一次内容追加成“你你好”。HTTP 兜底结果只在同代、同线程、没有更新的 WS 结果时使用。
4. Shell 中删除的项要从本地索引移除。先检查 `archivedThreads`，区分归档与删除。当前线程消失时终止旧的操作与订阅，不能等待服务端主动发 Thread 删除帧。未知标识或冲突时回查一次快照。
5. 解析慢时只合并已确认属于同一订阅的完整快照。禁止丢弃 `Exit`、同步标记、问答或控制帧。无法控制积压时暂停详情订阅、提示负载并主动恢复，不许默默丢消息。

<a id="part-6"></a>

## 6. 数据 Schema

### 6.1 线上 DTO（现有字段的消费子集）

`T?` 表示可能缺失或为 null，`字段名?` 表示允许省略，`T[]` 表示数组，`Id` 是字符串，`Uuid` 是 UUID 字符串，`Time` 是 RFC 3339。以下为客户端读取约定，允许未列字段。对未知枚举保留原值并提供降级展示。身份、授权或写入目标缺失时拒绝操作。

```text
EnvironmentChoice = {id: Uuid, label: string, online: bool}
EnvironmentList   = {activeEnvironmentId: Uuid, environments: EnvironmentChoice[]}
ModelConfig       = {instanceId: Id, model: string, options?: {id: string, value: JSON}[]}
Provider          = {instanceId: Id, driver: string, displayName: string?, enabled: bool,
                     status: string, availability: string, supportedRuntimeModes: string[],
                     models: {slug: string, name: string, isDefault: bool, capabilities: object?}[]}
ShellSnapshot     = {schemaVersion: 1, snapshotSequence: int, projects: Project[],
                     threads: ThreadShell[], archivedThreads: ThreadShell[]}
Project           = {id: Id, title: string, workspaceRoot: string,
                     defaultModelSelection: ModelConfig?, archivedAt: Time?}
ThreadHeader      = {id: Id, projectId: Id, title: string, modelSelection: ModelConfig,
                     providerInstanceId: Id, runtimeMode: string, interactionMode: string}
ThreadShell       = ThreadHeader + {status: string, latestRunId: Uuid?, activeRunId: Uuid?,
                     latestRunStopRequested: bool?, pendingRuntimeRequest: PendingHint?,
                     latestVisibleMessage: object?, lastError: string?, iceLastProviderFailure: object?,
                     updatedAt: Time, archivedAt: Time?, pinnedAt: Time?, lastVisitedAt: Time?}
PendingHint       = {id: Uuid, kind: string, createdAt: Time, blocking: bool?, userOnly: bool?}
ThreadProjection  = {thread: ThreadHeader, runs: Run[], messages: Message[],
                     turnItems: Item[], visibleTurnItems: VisibleItem[], runtimeRequests: Request[],
                     subagents: object[], iceSubagents: object[]?, providerThreads: object[], updatedAt: Time}
Run               = {id: Uuid, threadId: Id, ordinal: int, status: string, userMessageId: Id,
                     queuePosition: int?, queueHeld: bool, requestedAt: Time, completedAt: Time?,
                     error: string?, iceCanRetryUnsent: bool?, iceProviderFailure: object?}
Message           = {id: Id, threadId: Id, runId: Uuid, role: string, text: string, streaming: bool,
                     attachments: Attachment[], context: JSON?, createdAt: Time, updatedAt: Time}
VisibleItem       = {position: int, visibility: string, sourceThreadId: Id, sourceItemId: Id, item: Item}
Item              = {id: Id, threadId: Id, runId: Uuid?, ordinal: int, type: string, status: string,
                     messageId: Id?, requestId: Uuid?, updatedAt: Time, ...按 type 解码}
Request           = {id: Uuid, kind: string, status: string, responseCapability: object,
                     createdAt: Time, resolvedAt: Time?}
Attachment        = {id: Uuid, type: "image" | "file", name: string, mimeType: string, sizeBytes: int}
```

**投影取数顺序**

- `visibleTurnItems` 按 `position` 构建正文，`sourceThreadId + sourceItemId` 用于行键。`turnItems` 是完整条目，`messages` 补正文、引用、附件及发送对账，`runs` 补进度、错误与队列。四组不能直接拼接。`item.id` 与 `messageId` 不同。
- `user_message / assistant_message` 读取 `text, messageId, attachments`。`reasoning, command_execution, file_change, compaction, dynamic_tool` 等按活动卡片呈现，默认折叠大输出。`secret_request / link_request` 首版只给出回 Desktop 处理的提示，不用普通输入框代收秘密。
- `queued` 的用户消息可出现在 `messages` 和 `turnItems`，不一定在 `visibleTurnItems`。以 `run.userMessageId` 查消息，按从 1 开始的 `queuePosition` 排序。`delegatedCompletion`、系统投递和子代理回报不作为可编辑的用户排队消息。
- `runtimeRequests[].id` 对应 `turnItems[].requestId`。只对仍处于 `pending` 的匹配项开放操作。`approval_request` 和 `user_input_request` 在当前投影中存在，不能因为旧版 OpenAPI 的 `TurnItem.type` 枚举不全而丢掉整帧。
- `subagent` 按来源、父轮次和子代理 ID 归属展示，子任务工具输出不混入主回复。父任务结束后仍以服务器快照更新状态，客户端不主动生成唤醒消息。上下文用量优先读取匹配的 `providerThreads[].contextUsage`，无数据时不伪造百分比。

**审批关联样例**　以下是同一份投影截取的两个数组，可作为关联逻辑的独立测试数据。将 `runtimeRequests` 改为空数组再次输入，原审批应立即失效。

```json
{
  "runtimeRequests": [{
    "id":"60000000-0000-4000-8000-000000000001",
    "kind":"command","status":"pending",
    "responseCapability":{"type":"live","providerSessionId":"80000000-0000-4000-8000-000000000001"},
    "createdAt":"2026-12-28T01:00:00Z","resolvedAt":null
  }],
  "turnItems": [{
    "id":"60000000-0000-4000-8000-000000000001",
    "requestId":"60000000-0000-4000-8000-000000000001",
    "threadId":"t-1","runId":"80000000-0000-4000-8000-000000000001",
    "ordinal":1,"type":"approval_request","requestKind":"command","status":"waiting",
    "prompt":"git status","reason":"查看测试项目的工作区状态",
    "options":[{"decision":"accept","label":"Allow once"},{"decision":"decline","label":"Decline"}],
    "updatedAt":"2026-12-28T01:00:00Z"
  }]
}
```

### 6.2 设备本地 Schema（方案）

M0 只存配对信息，M1 增加草稿和发送对账。首版不落整份聊天历史。手机端目录和消息可由订阅重建。下列 SQLite DDL 可作为第一版迁移输入，每个数据库连接开启外键。

```sql
PRAGMA foreign_keys = ON;

CREATE TABLE connections (
  connection_id TEXT PRIMARY KEY NOT NULL,
  origin TEXT NOT NULL,
  credential_ref TEXT NOT NULL UNIQUE,
  expires_at_ms INTEGER NOT NULL,
  last_environment_id TEXT
);

CREATE TABLE environments (
  connection_id TEXT NOT NULL REFERENCES connections(connection_id) ON DELETE CASCADE,
  environment_id TEXT NOT NULL,
  PRIMARY KEY (connection_id, environment_id)
);

CREATE TABLE drafts (
  connection_id TEXT NOT NULL,
  environment_id TEXT NOT NULL,
  draft_key TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision >= 0),
  payload_ciphertext BLOB NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  PRIMARY KEY (connection_id, environment_id, draft_key),
  FOREIGN KEY (connection_id, environment_id)
    REFERENCES environments(connection_id, environment_id) ON DELETE CASCADE
);

CREATE TABLE pending_sends (
  connection_id TEXT NOT NULL,
  environment_id TEXT NOT NULL,
  thread_id TEXT NOT NULL,
  message_id TEXT NOT NULL,
  draft_key TEXT NOT NULL,
  draft_revision INTEGER NOT NULL,
  phase TEXT NOT NULL CHECK (phase IN ('prepared','in_flight','uncertain','rejected')),
  payload_ciphertext BLOB NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  PRIMARY KEY (connection_id, environment_id, thread_id, message_id),
  FOREIGN KEY (connection_id, environment_id)
    REFERENCES environments(connection_id, environment_id) ON DELETE CASCADE
);

PRAGMA user_version = 1;
```

- `credential_ref` 只存系统安全存储的索引。凭据及每个连接的加密密钥由 iOS Keychain 或 Android Keystore 支持的安全存储管理。使用成熟库的认证加密，密文封装版本、随机 nonce、密文与认证标签，关联数据绑定连接、环境、记录键和版本。不可用时退化为内存草稿并提示，不回写明文。
- 草稿键区分 `thread/<id>` 与 `new/<projectId>/<draftUuid>`，ID 分段编码。草稿载荷含 `text, selection, modelSelection, runtimeMode, interactionMode, attachmentHandles, context`。只保存应用可重新读取的附件句柄。内容变化递增 `revision`，防抖落盘，切页及退后台立即保存。
- 发送前冻结目标、正文、附件引用和来源草稿版本，事务写入 `prepared`。在写网络前改为 `in_flight`。重启遇到未完成记录视为待核实。匹配投影后移除记录，仅在草稿版本仍相同时清空输入。已确认拒绝允许修改后重新提交，正文变化分配新 ID。
- `last_environment_id` 是展示偏好，恢复时仍以服务器为准。只有授权列表确认移除环境后才级联清理，临时离线不删除。普通清缓存不删草稿。退出或撤销时关闭订阅、删除本机凭据与密钥、清除缓存及附件临时文件。过期锁定的草稿不得自动转给另一次授权。
- 升级在事务中按 `user_version` 逐版执行。失败回滚，保留原数据，提供恢复提示。禁止用删库重建修复迁移错误。

<a id="part-7"></a>

## 7. 业务命令与实例

### 7.1 选模型与新建

**M1 业务写操作范围**　只接 `orchestration.launchThread`、会话附件上传，以及 `orchestration.dispatchCommand` 下的 `message.dispatch`、`run.interrupt`、`queued-run.cancel`、`queued-run.start`、`runtime-request.respond`。后文保留其余协议说明供核对。配对、切换环境、注销属于连接管理。服务端即使授予更多能力也不自动开放对应入口。

从 `config.providers` 取得 `instanceId` 和 `models[].slug`，结合项目允许的实例、可用性和当前选择过滤。`driver` 不能替代实例 ID。首版新建使用模型默认设置，续聊沿用服务端选择。M2 若需要修改推理或速度选项，再读取 `capabilities.optionDescriptors`，仅提交服务端接受的选项，例如 `reasoningEffort`、`serviceTier`、`fastMode`。

权限 `runtimeMode` 可含 `approval-required / auto-accept-edits / auto / full-access`，以该实例的 `supportedRuntimeModes` 为准。M1 新建使用 `approval-required`。实例不支持时说明原因，请用户换用支持的实例或在电脑上创建。已有会话显示并继承原模式，若启用了自动执行或完全访问，首次续聊及模式变化后须向用户明确提示影响。`interactionMode` 新建用 `default`，已有的 `plan` 模式继续保留。以下模型名为占位值。

```json
{
  "_tag":"Request","id":"launch-1","tag":"orchestration.launchThread",
  "payload":{
    "projectId":"p-1","threadId":"40000000-0000-4000-8000-000000000001",
    "title":"检查项目说明","generateTitle":true,
    "modelSelection":{"instanceId":"codex","model":"example-model","options":[]},
    "runtimeMode":"approval-required","interactionMode":"default",
    "workspaceStrategy":{"type":"root"},
    "initialMessage":{"messageId":"50000000-0000-4000-8000-000000000001","text":"请总结 README","attachments":[]}
  }
}
```

成功值为 `{threadId,projection,resumed:false,sequence}`。首版只在已有项目根目录创建。预先生成 `threadId` 用于断线核对。收到结果后定位该线程并订阅，禁止再发一遍初始消息。未收到响应先核对 Shell 和详情。

### 7.2 续聊、排队与停止

```json
{
  "_tag":"Request","id":"send-1","tag":"orchestration.dispatchCommand",
  "payload":{
    "type":"message.dispatch","threadId":"t-1",
    "messageId":"50000000-0000-4000-8000-000000000002",
    "text":"检查 apps\\web\\__tf-preview.html\n保留原有换行",
    "attachments":[],"dispatchMode":{"type":"start_immediately"}
  }
}
```

`Exit.Success.value.sequence` 表示服务器处理命令时的工作区序号，不代表 Agent 完成。投影可能比响应更早到达。客户端用 `messageId` 替换本地发送占位，状态来自 `runs`。已有线程未改变模型时可省略模型与模式以继承原配置。

| 用户意图 | `message.dispatch` 内的字段 | 注意 |
| --- | --- | --- |
| 空闲立即发送 | `dispatchMode: {"type":"start_immediately"}` | 若发送瞬间已开始另一轮，刷新状态，让用户确认，不擅自中断 |
| 运行中等待 | `dispatchMode: {"type":"queue_after_active"}` | 首版运行中和压缩中默认显式排队。服务端管理后续投递，手机不在压缩结束时重发 |
| M2 候选 · 插入当前轮 | `dispatchMode: {"type":"steer_active","targetRunId":"…"}` | 仅相同模型、目标仍活动且支持时展示 |
| 电脑端 · 中断并发送 | `dispatchMode: {"type":"restart_active","targetRunId":"…"}` | 不从手机发送，避免误中断 |
| 协议说明 · 跟随服务端偏好 | `deliveryIntent:"auto"` | 可能插入、排队或重启。与显式 `dispatchMode` 二选一，不作为“只等待”的实现 |

以下均为 `orchestration.dispatchCommand` 的 `payload.type`。除表列字段外还需 `threadId`。

| type | 其余字段 | 界面条件 |
| --- | --- | --- |
| `run.interrupt` | `runId` | 指向当前活动轮。点击后显示停止中，直到快照确认，不关闭整个会话连接 |
| M2 候选 · `queued-run.edit` | `runId, text`，可选 `attachments, context` | 保留未改的附件和引用，不把原消息混入新草稿 |
| `queued-run.cancel` | `runId` | 只取消选中的排队消息 |
| `queued-run.start` | `runId` | 无活动轮、用户明确选择立即发送。队列暂停时不自动调用 |
| M2 候选 · `queued-message.promote-to-steer` | `queuedRunId, targetRunId` | 活动轮可接受插入时才开放。失败后刷新队列 |
| M2 候选 · `message.retry-unsent` | `runId` | 仅最新失败轮且 `iceCanRetryUnsent == true`，由用户点击 |

**不确定结果的处理**　若写出后超时、断线、收到模糊错误或进程被杀，保留 `uncertain` 记录。恢复后在相同环境和线程查 `messages[].id`、队列与 `runs[].userMessageId`。已出现即对账完成。未出现时给出“尚未确认，重新检查 / 恢复为草稿”，不自动重发。服务端 `replay` 会检查部分重复消息，但附件认领、新建、审批、停止等并无统一的重试保证。`commandId` 和 WS 帧 ID 均不能充当通用幂等键。

### 7.3 审批与问答

下列两帧分别演示两个独立请求。外层 `id` 由手机生成，内层 `requestId` 必须来自当前投影。

```json
[
  {
    "_tag":"Request","id":"approval-1","tag":"orchestration.dispatchCommand",
    "payload":{"type":"runtime-request.respond","threadId":"t-1",
      "requestId":"60000000-0000-4000-8000-000000000001","decision":"decline"}
  },
  {
    "_tag":"Request","id":"question-1","tag":"orchestration.dispatchCommand",
    "payload":{"type":"runtime-request.respond","threadId":"t-1",
      "requestId":"60000000-0000-4000-8000-000000000002",
      "answers":{"target":{"answers":["Ubuntu"]}}}
  }
]
```

- `approval_request` 展示 `requestKind, prompt, reason, options`。按钮取后端 `options[].decision` 和客户端支持的 `accept`（仅允许一次）、`decline` 的交集。归属不明或缺少作出判断必需的信息时不提供批准按钮。若只有拒绝，不得补允许。`cancel` 在服务器也视作拒绝，关闭面板不能发送它。
- `user_input_request` 以 `questions[].id` 为键，支持可选题、选项与自由文本。`responseMode:"message"` 可能在原轮完成后仍有效，此时只要请求仍待处理就可答复。不要额外发 `message.dispatch`。同一次响应只能包含 `answers` 或 `decision` 之一。
- 待提交期间按该请求 ID 锁按钮。另一端抢先处理或超时后刷新投影。有新请求时不要把旧选择带过来。应用内的“待处理”可由 Shell 摘要定位，执行前必须读详情。

### 7.4 附件与资源

1. 每条消息至多 8 个附件。普通文件最多 16 MiB，同时遵守更小的 `capabilities.fileAttachments.maxUploadBytes`。图片最多 10 MiB，仅接受 PNG、JPEG、WebP、GIF。文件名只取 basename，不能含斜杠、反斜杠或冒号。无效类型、零字节与超限在上传前提示。
2. 通过入口发 `POST /api/orchestration/attachments?name=demo.png&mimeType=image%2Fpng&sizeBytes=4096&type=image`。请求体为恰好 4096 字节的示例图片原始内容，`Content-Type: application/octet-stream`。不用 multipart、Base64 或 WS。查询参数单独 URL 编码。
3. 上传返回下列引用，将返回对象原样加入 `attachments[]`。所有附件成功后才允许发送。按授权会话及环境隔离，重新配对或服务端丢失临时引用时，请用户确认重新上传，不跨环境复用。
4. 展示时先调用下例 `assets.createUrl`。返回 `{relativeUrl,expiresAt,...}`，此处到期值是 **Unix 毫秒**。同源解析 `relativeUrl` 并携带入口 Cookie 下载，防止 WSL 路由错位。过期或 404 时只重新签发一次，仍失败则显示占位和重试。签名 URL 不进入数据库、日志或外部浏览器。

```json
{"id":"70000000-0000-4000-8000-000000000001","type":"image","name":"demo.png","mimeType":"image/png","sizeBytes":4096}
```

```json
{
  "_tag":"Request","id":"asset-1","tag":"assets.createUrl",
  "payload":{"resource":{"_tag":"attachment","attachmentId":"70000000-0000-4000-8000-000000000001","disposition":"inline"}}
}
```

### 7.5 M2 候选接口（按需选用）

| 功能 | 接口 | 实现提示 |
| --- | --- | --- |
| 搜索 | `orchestration.searchThreads`，`{query,limit,projectIds?}` | 2–200 字符，limit 1–50，取消旧查询，按环境和查询代次隔离 |
| 子代理 | `orchestration.getSubagentThread`，`{threadId,path:string[]}` | 使用正确的父线程与子路径，详情关闭后恢复主会话锚点 |
| 关联文件 | `workspace.previewFile`，`{projectId,threadId,path}` | 只从会话内明确指向的文件进入，带线程 ID 解析工作树，相对路径。返回 `{text,byteLen,truncated,revision?}`，二进制或截断明确标识 |
| Diff | `orchestration.getTurnDiff`，`{threadId,fromTurnCount,toTurnCount}` | 单轮使用 `iceDiffTurnCount` 和它的前一位置，不以屏幕上的第几条消息猜测 |
| Usage | 当前环境 `server.getUsageSummary`，跨环境见 4.2 | 最小载荷 `{sinceDay,untilDay,timeZone}`，日期 YYYY-MM-DD，时区 IANA。按环境和查询条件缓存，部分失败单独标注，禁止切换活动会话或将失败当 0 |

<a id="part-8"></a>

## 8. 安全、失败与可观测性

**传输**　优先 HTTPS/WSS，使用系统证书校验。可信局域网明文连接需明确告知风险并由用户选择，Android 网络安全策略、iOS ATS 与本地网络权限分别验证。不能全局关闭 TLS 校验。Host 使用实际入口，若库主动设置 Origin，必须与入口同源。拒绝把 Cookie、凭据或签名链接转发到第三方域名。外链经用户确认后在系统浏览器打开，不传会话凭据。默认不执行远端 HTML、脚本或消息中的命令。

| 信号 | 用户可见行为 | 自动处理 |
| --- | --- | --- |
| 地址错误、证书错误、无法访问 | 显示入口及具体原因，引导核对桌面分享地址、网络和证书 | 配置错误停止循环，网络暂失才退避 |
| HTTP 400 / 413 | 提示协议版本、请求字段或附件限制 | 不原样重试，保留草稿 |
| HTTP 401 / 未认证 | 提示配对已失效，提供重新配对 | 停写并锁定旧数据，停止旧连接 |
| HTTP 403 / WS 权限拒绝 | 提示缺少的权限或环境范围 | 刷新授权和对应操作，不抹掉其他正常连接 |
| HTTP 404 | 线程已删除或资源已失效，按上下文提示 | 线程核实目录，资源只重签一次 |
| HTTP 502 / 503 / 网络超时 | 明确区分入口不可达和已选环境离线 | 读操作退避，写操作进入待核实 |
| `Exit.Failure` | 解析 `cause[]`，展示可安全显示的原因和恢复动作 | 主动退订静默，未知失败不能当成功，不靠解析英文错误决定危险重试 |
| `iceProviderFailure / iceLastProviderFailure` | 展示实例、阶段和可执行提示。模型不可选时刷新目录，认证失败引导回主机 | 未知 `code/stage` 回退脱敏的 `error/lastError`，不可擅自切模型或新增权限 |

**诊断建议**　每条记录只含时间、客户端构建号、协议版本、临时关联 ID、连接代次、操作 tag、结果分类、耗时、收发字节数、重连次数、活跃订阅数。记录解析与应用快照耗时、积压峰值、可见行数、图片缓存大小。禁止记录完整 URL、token、Cookie、正文、命令、问题回答、文件名、绝对路径、原始帧和未经筛选的异常文本。日志保存在本机，导出前让用户预览。生产包不得内置开发地址或调试密钥。

<a id="part-9"></a>

## 9. 验收清单（待执行）

**准备**　在测试项目创建两条会话，一条较长、一条可触发无害审批。准备本机 Windows、经分享入口转接的 WSL Ubuntu。有条件再接独立 Linux。分别创建仅授权本机只读、只授权 WSL、授权两环境可操作的独立链接。测试新设备时另建链接。模拟器使用合成数据，涉及真实 Provider 的命令只在隔离项目运行。记录实际权限和版本。

| 编号 | 步骤或故障注入 | 通过条件 |
| --- | --- | --- |
| P0-01 配对 | 粘贴有效链接，换另一台设备重复兑换，再试过期链接 | 首次成功，后两次明确拒绝，无账号步骤。重启后有效 Cookie 可以恢复 |
| P0-02 限权 | 分别用只读及 WSL 专属链接打开首页，尝试访问未授权环境 | 只列授权项。只读能看不能写，WSL 专属不会先展示本机历史，拒绝后不泄露数据 |
| P0-03 切换 | 使用相同项目名和线程 ID 的双环境模拟数据，A → B → A，延迟返回旧上传、旧快照和审批 | 标题、草稿、附件、待办各归其位。旧回包不改当前状态。切换中不能写 |
| P0-04 切换异常 | WS 运行时将 WSL 下线，另测切换 POST 已生效但响应丢失 | 显示离线或待确认，能重新读到实际选中环境并恢复，绝不向其他环境发送 |
| P0-05 订阅 | 首帧含快照和同步标记，随后重复、跳号、乱序、配置更新、未知类型，重连后序号更小 | 不重复、不回退、不因未知项崩溃。新连接接受新基线，退出详情不报取消错误 |
| P0-06 多端 | Desktop 新建、重命名、归档、删除当前会话，再恢复前台 | 手机列表和详情同步，删除后无残留卡片或虚假新项目，原先未发送文本可恢复 |
| P0-07 新建与续聊 | 双击发送，逐步回放流式内容，分别令回包早于和晚于快照 | 仅出现一个新线程、一条用户消息和一份流式回复。实例与权限正确 |
| P0-08 写入中断 | 请求发出后关网，分别模拟服务器收到、未收到与应用被杀。恢复后再输入下一段 | 已收到能对账，未确认不会自动重发，旧请求不能清掉下一段草稿 |
| P0-09 排队 | 运行和压缩期间各发一条，取消其中一条。另测暂停队列在没有活动轮时明确启动一条 | 顺序正确，取消只影响选中项。正常队列由服务端继续，暂停时只有用户确认才发送启动请求，客户端不重复补发 |
| P0-10 停止 | 主动退订、主动停止、切换过程中旧轮结束且新轮已启动 | 退订不停止任务。停止命令仅命中原 runId，不中断新轮 |
| P0-11 审批 | 仅含拒绝选项、允许一次、关闭面板、电脑抢先处理、手机连续点击 | 不产生额外允许。仅一个有效决定，已解决项消失，草稿保持 |
| P0-12 问答 | 多题、选填、自由输入及原轮结束后仍待回答的 message 模式 | 按题目 ID 回答，只产生一次回复，无遗漏或额外消息 |
| P0-13 文本与附件 | 中文拼音、反斜杠、多行、代码复制、长消息、WSL 图片、过期 URL、零字节及超限文件 | 原文一致，焦点可继续输入，图片同源可读。失败可恢复，拒绝第 9 个附件及超限文件 |
| P0-14 休眠与撤销 | 锁屏 10 分钟，断网恢复，服务器重启，Desktop 撤销该客户端 | 授权有效时重同步，无重复订阅。撤销后不可再读写或从旧缓存恢复敏感内容 |
| P0-15 异常与安全 | 注入协议不匹配、模型不可用、跨源资源 URL、恶意 HTML、超大文本帧 | 明确错误与下一步，保留草稿，不泄露凭据，不执行脚本，不进入无限转圈 |
| P0-16 本地数据 | 升级失败回滚，删除一条连接，检查另一条连接、临时附件与导出日志 | 数据按授权隔离，级联清理正确，日志和普通数据库无明文凭据或消息载荷 |
| P0-17 待处理 | 会话 A 放两个请求，B 放已结束轮次的非阻塞问题。处理 A 第一项后，由电脑处理第二项，延迟送达最新摘要 | 起初计两条会话，处理 A 第一项后仍计两条。打开过期提示不能重复批准，最新摘要到达后只剩 B。B 能回答且未误报为运行中 |
| P0-18 最小授权 | 用仅含读取与操作的链接跑首版路径，再用权限更广的链接重复。记录操作名与请求次数 | 两种链接均可走通。没有终端、工作区文件、管理、诊断或非首版写请求。打开页面不更改远端配置 |
| P0-19 敏感操作 | 覆盖 `userOnly:true`、未知选项、缺少命令详情、子代理与父会话请求混杂、已有完全访问会话 | 无凭据输入框、批量允许或跨会话响应。提示回电脑的原因。续聊前能辨识高权限，不自动提权 |
| P0-20 手机权限 | 不授予相机、相册整库、麦克风和通知权限，取消系统文件选择，再切换到后台并恢复 | 粘贴配对、文字、审批不受影响，原草稿保留。恢复后先同步再操作，不承诺离线提醒 |
| P1-01 关联文件与 Diff | 从同路径的不同工作树进入，测试截断文本、二进制和单轮 Diff | 读到正确工作树，显示截断标识，轮次匹配，无文件写请求。缺少文件权限仍可查看原会话 |
| P1-02 用量 | 聊天进行中查询两个环境，其中一个超时 | 在用的 WS 不变，成功与失败分别可见，失败不作为零汇总 |
| P1-03 队列增强 | 编辑排队消息时保留附件，插入前活动轮已变化，尝试重试不可重发的失败消息 | 不丢附件，不插入新轮次，未授权重试不发请求 |
| P1-04 搜索与子任务 | 搜索后迅速切环境，从父会话查看子任务再返回 | 旧结果不越界。详情归属正确，父会话位置不变，不额外唤醒父任务 |

### 自动化与人工分工

- **协议单测**　用第 4–7 节合成数据和脱敏录制帧测试编解码。对同一个 `threadId` 在两个环境放入不同内容。覆盖 WS 请求超时、主动取消、旧代次、缺少字段和帧大小边界。断言实际发出的业务命令数量。
- **组件与集成测试**　注入可控时钟和模拟网关，验证加载、离线、恢复、审批竞态、草稿版本和滚动锚点。每次合入运行 `flutter analyze`、`flutter test`。有集成套件后在指定设备执行 `flutter test integration_test -d <deviceId>`。
- **人工真机**　重点检查跨电脑同步、分享地址与系统权限、中文输入法、图片选择器、后台恢复、手势和无障碍。每个计划发布的平台至少一台真机。无法测试的平台写“未测”，不借用另一平台结论。

<a id="part-10"></a>

## 10. 性能验证与放行建议

以下是首轮**建议目标**，尚无真机基准。先记录设备型号、RAM、系统、刷新率、构建模式、网络延迟和服务端版本。以 Profile 模式查帧，Release 模式量安装体积、冷启动与进程内存。不要用 Debug 数据判定框架开销。

| 场景 | 测量方法 | 首轮目标或决策 |
| --- | --- | --- |
| 空壳与依赖 | 同一设备、同 ABI 对比 Flutter 空壳、连接版、完整 M1，记录下载大小、安装占用和空闲内存 | 列出每阶段增量与引入原因，避免以通用框架排名替代实测 |
| 冷启动 | 局域网 RTT ≤ 50 ms，250 条会话摘要，已配对冷启动至少 10 次 | 第一个可交互页面 P95 ≤ 2 秒，目录就绪 P95 ≤ 4 秒。区分网络与本地用时 |
| 长列表 | 250 条摘要，合成历史总量 140 MiB 分布于多个线程，另测单线程 2,000 项含代码和图片 | 首页只订阅配置与目录，未打开线程详情请求数为 0。进入详情后仅当前线程一份订阅 |
| 滚动与流式 | 60 Hz 真机持续滚动 60 秒并回放快照，重复 3 次，记录 UI / Raster 两段帧耗时 | 两段分别 P95 ≤ 16.7 ms，超过 33.3 ms 的帧低于 1%。阅读位置不被抢走 |
| 常驻与释放 | 预热后切换会话和开关图片 30 次，按相同空闲时间采 3 轮，观察 Dart 堆、原生及 GPU 资源 | 无持续线性增长。第 3 轮稳定内存相对第 1 轮增幅目标 ≤ 15%，离开后详情订阅和控制器回收 |
| 重连 | 已配对且上游可用，模拟断网与前后台切换 10 次 | 恢复网络后可手动立即重连。任何时刻只有一个活动入口连接，无重复写入 |
| 极端单会话 | 模拟超大完整投影，逐步放大，测峰值、解析耗时及系统内存警告 | 能安全退出或明确提示超限。出现 OOM、持续积压或无法恢复时，阻止该场景放行，提出服务端分页需求 |

**内存策略**　列表用 `ListView.builder` 或 `SliverList`，起步只渲染视口和约一屏预取区。长代码与输出按需展开。按条目版本缓存解析结果，图片按显示尺寸解码，缓存设置字节预算与 LRU 淘汰。收到内存压力先释放非可见内容。不得让每条历史消息常驻一个 Widget、控制器或完整解析树。

**服务端协作边界**　虚拟列表只能减少组件开销。完整 WS 帧的接收、解码、字符串和投影内重复内容仍会形成峰值。若测量不够，向 Server 提交原始帧大小、频率、峰值与复现步骤，讨论有上限的首屏、可续取的历史游标、增量更新和缺口重同步。以上均属于拟议增强，不得在 M1 假定已经存在。

### 交付给评审的记录模板

```text
客户端提交 / Flutter 与 Dart 版本 / 构建模式
服务端提交 / serverVersion / 协议版本
设备与系统 / 接入方式 / 已授权环境及权限
用例编号 / 操作步骤 / 预期 / 实际 / 通过、失败或未测
帧耗时 / 峰值与回落内存 / 订阅数 / 包体数据
脱敏证据位置 / 已知风险 / 责任人和复测结果
```

涉及未授权访问、跨环境写入、错误批准、重复发送、凭据泄露、数据丢失或崩溃的用例失败时停止放行。若暂缺平台设备或性能数据，明确限定已验证的范围。

<a id="part-11"></a>

## 11. 接手索引

**从这里开工**　先完成第 4 节的只读连接和第 5 节的两条常驻订阅，用空 Shell 及双环境合成快照跑通切换。随后接一个真实已有会话。先证明不会串环境，再开放写入。遇到协议差异时记录服务端版本、tag、字段路径及脱敏复现，不猜字段或要求用户开放更多权限。

| 核对点 | Ice 主仓相对路径 |
| --- | --- |
| HTTP 与 WS 操作目录 | `docs/openapi.json` 的 `paths`、`components.schemas` 和 `x-ice-websocket-rpc.operations` |
| 配对凭据、权限与转接 | `crates/server/src/auth.rs`、`crates/core/src/sharing.rs`、`crates/server/src/sharing/gateway.rs` |
| WS、快照、订阅 | `crates/server/src/rpc.rs`，重点看 `reply`、`snapshot`、`push_changes`、`serve_thread_snapshot` |
| 待处理摘要、会话投影和审批 | `crates/core/src/orchestration/conversation.rs` 中的 `Run::pending_runtime_request`、`crates/server/src/rpc/projection.rs`、`crates/server/src/rpc/projection/active.rs` |
| 新建、发送和回放 | `crates/server/src/rpc/commands.rs`、`crates/server/src/orchestration/delivery.rs` |
| 模型与附件 | `crates/core/src/provider.rs`、`crates/core/src/client.rs`、`crates/server/src/mcp/attachments.rs`、`crates/server/src/rpc/assets.rs` |
| 已有远程客户端 | `crates/desktop-client/src/remote.rs`、`crates/desktop-client/src/remote/chat.rs` |

**取得匹配版本的接口表**　在 Ice 主仓根目录读取 `docs/openapi.json`。无法访问主仓时，可请提供后端的一方用对应版本的 `ice-server --export-openapi <输出文件路径>` 导出。该命令只导出协议，不需要分享用户数据。当前接口表有些枚举与实现不同，尤其是运行时请求，回归测试应包括实际的脱敏响应。

**T3 交互参考**　从 [连接与环境缓存](https://github.com/pingdotgg/t3code/tree/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/connection/)、[会话状态优先级](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/threadListV2.ts)、[线程时间线](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadFeed.tsx)、[输入框](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadComposer.tsx)、[审批卡片](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/PendingApprovalCard.tsx) 和 [提问卡片](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/PendingUserInputCard.tsx) 入手。交互可借鉴，传输格式以匹配版本的 Ice Server 为准。

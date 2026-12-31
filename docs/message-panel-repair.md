# 消息面板问题与修复说明

2026-12-29 · ICE Code Mobile · Flutter

## 消息与操作按钮

第一轮[调整了复制键的位置](message-panel-actions.png)，但同一轮的中间回复会拆开工具组，末尾又单列耗时。第二轮对照 [T3 Code 的 Android 商店截图](https://play.google.com/store/apps/details?id=com.t3tools.t3code)、[ThreadFeed](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadFeed.tsx)、[threadActivity](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/lib/threadActivity.ts) 和 [typography](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/lib/typography.ts)，调整了[聊天页](../lib/features/chat/chat_page.dart)的分组与排版。下图是同一台 Android 14 虚拟平板上的三轮模拟对话，左侧是第一轮调整后的版本。

[![相同的三轮中文对话，左侧显示进度和多个工具组，右侧保留用时行和答复](message-panel-turns.png)](message-panel-turns.png)

- 用户气泡靠右，最多占正文区宽度的 85%。正文默认字号 16，行高 23。访客、自动任务、排队和插入等标记仍可见。
- 已完成且有答复的本地轮次，把连续的思考、命令、工具和中间回复收进「用时」行。点开可读过程，再点一次收起。缺少时间则显示「执行过程」。最终回复和标为 `final_answer` 的答复、附件、审批仍可见。失败、待处理或生成中的轮次沿用普通工具组。从搜索结果进入时，目标消息所在的组自动展开。
- 助手正文靠左。同一来源、同一轮次只在最后一条回复下显示操作，即使后面还有工具结果。运行中、排队中及流式回复暂不显示操作。缺少轮次 ID 的独立回复各自保留操作。
- 点复制键取完整原文。长按复制键或点旁边的时间，可以在用户消息中折叠本轮，在助手回复中引用原文。引用追加到当前草稿，不自动发送。只读连接隐藏引用，服务端裁剪过的预览不提供复制或引用。

## 工具组

下面两张图记录工具组的收起和展开状态，来自调整消息操作位置前的 Flutter Widget 离屏渲染。图中命令和输出属于演示数据。点击图片可查看原图。

| 默认折叠 | 展开第一组，再展开命令 |
| --- | --- |
| [![默认收起工具的时间线](message-panel-collapsed.png)](message-panel-collapsed.png) | [![命令、退出码和输出](message-panel-expanded.png)](message-panel-expanded.png) |

摘要按消息顺序出现。同一来源、同一轮次的相邻活动合并，正文、请求、压缩分隔线和子任务会切开普通工具组。单个工具也默认折叠。失败和进行中的数量在收起时仍可见。操作摘要里的集成名和读取文件数来自结构化字段，文件路径在组内去重。

## 平板图片、主题和输入框

### 工作区里的 PNG

点开普通文件链接时，旧版会调用 `workspace.previewFile` 读取文本。PNG 的文本字段为空，页面就显示了二进制提示。现在，[工作区预览](../lib/features/inspect/workspace_files_sheet.dart) 对 PNG、JPEG、WebP、GIF 和 BMP 使用 [SignedImageTile](../lib/widgets/signed_image.dart)，支持双指缩放和失败重试。其他文件仍使用原来的只读预览。

普通链接和 Markdown 内嵌图共用 [工作区路径校验](../lib/data/workspace.dart)。按 [T3 的媒体路径用例](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/lib/markdownMediaSource.test.ts)，优先使用当前会话的工作树，其次使用项目目录。只允许授权工作区内的路径，拒绝越界，保留原有同源下载与大小限制。

用本地模拟服务回放原图时，从聊天页点击链接，经过 `assets.createUrl` 签名和 HTTP 下载，Flutter 收到 565,015 字节，解码为 1424 × 1570。这个验证覆盖客户端预览流程，实际主机的权限和文件可用性仍取决于当次连接。

### 浅色聊天正文

独立聊天路由原先使用透明背景，缺少分栏外层提供的底色。现在 [ChatPage](../lib/features/chat/chat_page.dart) 使用主题底板，内部的 Material 负责绘制工具行的点击反馈。离屏截图取样得到浅色 `#FFFFFF`、深色 `#0A0A0C`。

[![浅色聊天页底部，使用模拟消息](message-panel-light.png)](message-panel-light.png)

### 单行和展开输入框

[Flutter 输入框](../lib/features/chat/thread_composer.dart) 对照了 [ThreadComposer](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadComposer.tsx)、[ComposerSurface](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/components/ComposerSurface.tsx)、[ComposerToolbar](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/components/ComposerToolbar.tsx) 和 [模型按钮](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/components/ComposerModelControl.tsx)。

手机按 344 像素宽度对齐，左右各留 12 个逻辑像素，默认高度 46。平板使用参考源码的大控件布局，默认高度 62。单行显示加号、输入区、当前模型图标和主操作。点模型图标可查看运行权限、上下文用量和可用模型参数。换行或超出单行宽度时，输入区移到工具栏上方，最多显示四行，继续输入可滚动。

运行时空草稿显示停止，有内容时默认排队。模型未改且服务支持时，可长按发送键选择插入当前轮。改动模型参数只更新草稿，不会自动提交消息或改变运行权限。

对照时使用英文和 Claude 以固定变量。实际应用跟随语言和模型设置，系统字体与图标笔画可能不同。

## 参考范围

- 上游 [T3 Code Mobile 源码](https://github.com/pingdotgg/t3code/tree/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/) 包含 React Native 版时间线、工作日志、请求和附件组件。下表逐项列出引用文件。
- 当前工作区未包含 `t3coder` 的 Desktop 源码。桌面交互参照公开上游 [T3 Code 聊天组件](https://github.com/pingdotgg/t3code/tree/main/apps/web/src/components/chat)，协议字段参照 [orchestrationV2.ts](https://github.com/pingdotgg/t3code/blob/main/packages/contracts/src/orchestrationV2.ts)。公开链接指向上游主分支，可能随版本变化。与 Ice 本地 Desktop 分支的差异尚未逐项核实。
- Flutter 端沿用 [移动端设计约束](ice-code-mobile-design.md) 和本仓已有 RPC、授权、签名资源及增量同步逻辑。审批仅开放允许一次和拒绝。会话级授权、密钥填写、执行脚本、写入工作区均未引入。

## P0　正确性和安全

### 1　跨预览边界复制了残缺代码

过去先将消息截到 1,200 个字符，再从解析出的代码块复制，可能把省略号一并写进剪贴板。

[Markdown 渲染器](../lib/widgets/markdown_body.dart) 记录围栏所在行。点击复制后，从本地完整原文匹配围栏并校验预览内容。普通顶层围栏保留 CRLF、反斜杠和行尾空格。生成中、服务端裁剪或预览无法确定完整范围时，提示用户加载完整内容，剪贴板保持原样。嵌套或带缩进的块在完整渲染时可回退到 Markdown 解析结果，换行和缩进可能按 Markdown 规则规范化。

**验收**　在一段含 Windows 路径的代码中跨过 1,200 的边界，直接复制应与完整代码相同。将同一条目标为 `iceTruncated` 后，复制操作不得用预览覆盖剪贴板。

### 2　审批上下文、来源和响应能力校验不足

此前仅有原因也可能获得批准，目录与原因混用，未知种类、裁剪内容和跨来源请求缺少统一拦截。

1. [投影解析](../lib/protocol/snapshots.dart) 关联可见行和最新运行时请求，核对来源会话、条目所属会话、请求 ID、已提供的轮次 ID、状态和响应能力。审批只识别 `command`、`file-change`、`mcp-elicitation`。缺少响应能力时不推定为可操作。
2. [请求面板](../lib/features/requests/request_cards.dart) 分开显示命令或影响说明、真实目录、原因和警告。批准需同时满足非空说明、未裁剪、允许响应，以及服务端明确提供 `accept`。仅提供拒绝时只显示拒绝。缺少目录时不猜测工作区。多请求可切换，返回键只收起面板，题目发生变化时清除不再匹配的答案。
3. [连接层](../lib/connection/connection.dart) 发送前复核当前详情及权限，重复或不匹配的请求不会发出响应。问题按 ID 校验必填、单选及允许值。其他设备抢先处理时重新核对。标有 `userOnly` 的条目只显示回电脑处理提示，运行时请求移除后仍保留该标记。

**验收**　测试原因单独存在、未知类型、仅拒绝、裁剪、跨会话、轮次不匹配、缺失能力、敏感请求以及跨端处理。绕过 UI 直接提交裁剪或跨会话审批时，模拟服务记录的命令数为零。

### 3　工具输入或输出为对象时可能中断详情解析

[条目解析](../lib/protocol/snapshots.dart) 通过 `itemFieldText` 保留原字符串，将非字符串的 JSON 输入和结果序列化。首帧、增量更新、较早历史和[单条补全](../lib/features/inspect/turn_item_page.dart) 使用同一转换规则。

**验收**　模拟动态工具输入对象、输出数组、历史页输出对象，展开后能读到结果，其他消息依然可用。这个缺陷可以导致解析失败。现有证据不足以将它认定为此前 22.6 MB 长会话退出详情的原因。

## P1　长会话阅读

### 4　每次调用一张卡片，正文被挤到屏幕外

[时间线](../lib/features/chat/chat_page.dart) 负责分组和顺序，[工作日志](../lib/features/chat/work_log.dart) 负责摘要与详情。折叠时只构建组首摘要。展开单项组直接显示详情，多项组可以逐条展开。新历史接到已有组之前时，根据旧成员保留展开状态。子任务独立成组。折叠已结束轮次时保留用户入口、失败和待处理项。

### 5　多层预览限制导致剩余内容无法读取

| 内容 | 旧问题 | 当前读取方式 |
| --- | --- | --- |
| 用户、助手和提案 | 预览 1,200，展开到 32,768 后无法继续 | 保留两级预览，超过内联长度时提供“查看完整原文” |
| 活动标题与参数 | 旧标题被截到 220，详情无法还原长命令 | 摘要取首行短预览，展开读取原始命令、参数或较长标题 |
| 命令、思考和工具详情 | 展开仍受 16,384 限制 | 终端优先显示末尾，其他内容先显示开头。超长本地字段有独立全文页与复制入口 |
| 服务端裁剪 | 预览可能被误当完整数据 | 点击“查看完整内容”才请求 `orchestration.getTurnItem`。按来源线程和条目 ID 获取，失败可单独重试，详情窗口不被替换 |

上述长度按 Dart 字符串的 UTF-16 代码单元计算。全文页按约 8,192 个单元惰性构建，优先在附近换行，避开代理对和 CRLF 中间的切点。服务端补全页以可选取的原文和结构化字段为主。加载完整条目不会改变审批权限。

### 6　高频增量引起整页重建

- [Transcript](../lib/protocol/snapshots.dart) 为纯文本追加保留布局标识、轮次索引和相关派生状态。状态变化、请求变化、历史前插及完整快照会重新计算相关信息。
- 时间线用行键索引查找位置，用 `runsById` 获取轮次。[Slice](../lib/widgets/slice.dart) 只让变化的可见行接收文本更新。Markdown 缓存按行保留最近版本，最多 240 项。当前正在变化的 Markdown 仍需重新解析，增量合并仍有映射复制开销。
- 首屏沿用有界快照。历史由用户向前加载，以 `sourceThreadId + sourceItemId` 去重。仅当前详情收到结构化 `invalid_cursor` 时局部重订阅，普通报错留在本页。无自动扫页、无接收上限改动。

**验收**　更新命令输出时，未变化的助手 Markdown 控件实例保持不变。2,000 项时间线只构建可见区域附近的行，用户上翻后流式更新不抢位置。实际平板的帧耗时和峰值内存尚未测量。

## P2　交互与视觉

| 原有缺口 | 修复与使用方式 |
| --- | --- |
| 时间开关没有生效 | [messageTimestamp](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/messageTimestamp.ts) 对应的展示逻辑已接入本地设置。用户消息优先显示起始时间，助手和提案优先显示更新时间。使用本地时区，跨日补日期，缺少时间就留空 |
| 代码块无高亮 | 参考 [MarkdownCodeBlock](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/MarkdownCodeBlock.tsx) 和 [markdownCodeHighlightState](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/markdownCodeHighlightState.ts)。保留语言标签、横向滚动、选取和源码复制。高亮范围说明见下文 |
| 图文混排丢图 | 参考 [ThreadMarkdownImage](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadMarkdownImage.tsx)。把普通段落里的文本与图片按顺序分段，工作区图片使用原有签名媒体通道，外部图片显示说明和 URL，不自动请求第三方 |
| 文件链接丢行号 | 参考 [MarkdownFileLink.logic](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/MarkdownFileLink.logic.ts)。保留 `#L12`、`:12` 和 `:12:3`，打开只读预览并定位到行。绝对路径要能归属当前工作树，拒绝越界和父目录跳转，其他来源的历史行不借用当前工作树打开 |
| 表格单元格被压成纯文本 | 参考 [MarkdownTable](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/MarkdownTable.tsx)。单元格复用正文内联渲染，保留粗体、行内代码、删除线和文件链接，宽表可横滑 |
| 审批、问答缺少处理结果 | 参考 [TimelinePendingApprovalRow](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelinePendingApprovalRow.tsx) 和 [QuestionAnswerHistory](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/QuestionAnswerHistory.tsx)。展示已知决定，按题目 ID 关联提问、选项标签、自由回答和附件。服务端未下发的答案不推断 |

### Flutter 代码高亮的选型

在 Flutter SDK 官方 API 中未找到开箱即用的多语言代码高亮控件。官方提供 [SelectableText.rich](https://api.flutter.dev/flutter/material/SelectableText/SelectableText.rich.html) 和 [TextSpan](https://api.flutter.dev/flutter/painting/TextSpan-class.html) 来显示和选择有样式的文本。[syntax_highlight](https://pub.dev/packages/syntax_highlight) 由第三方发布。

聊天里的代码块沿用 Markdown 解析器和 [code_text.dart](../lib/widgets/code_text.dart)。Dart、JS、TS、Python、JSON、Shell 等常用标签支持关键词、字符串、整数或注释的基础着色。Diff 对新增、删除和区块头分别上色，终端处理常见 ANSI 颜色。未知语言和超过 16,384 个代码单元的聊天代码块回退到等宽纯文本。

### Diff 与 Files 的代码预览

原先 Files 的直接打开和按行跳转分别使用纯文本，Diff 只给增删行加浅色背景。现在两页共用[源码解析](../lib/features/inspect/source_document.dart)与[按行渲染](../lib/features/inspect/source_view.dart)。参考 T3 的 [SourceFileSurface](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/files/SourceFileSurface.tsx) 和 [highlightReviewSelectedLines](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/review/highlightReviewSelectedLines.ts)，使用 [re_highlight](https://pub.dev/packages/re_highlight) 按文件名选择语法，在设备本地解析。两套配色跟随应用主题，复制按钮直接读取原文。

- Files 在标题栏提供复制操作，下面直接显示带行号的源码。通过聊天文件链接跳转时，目标行保留语法色并增加蓝色底纹。移动端通过 `workspace.previewFile` 读取文件，未接入编辑和保存。
- Files 和 Diff 在内容被截断时才显示警告图标，点按可查看原因。复制仅包含已获取的内容。
- Diff 分文件、分区块解析变更前后的代码。增删行以正负号和红绿底纹区分。相邻删除和新增行数量一致时，按顺序配对并加深变动部分的底色。
- 超过 8,192 个 UTF-16 代码单元的内容在 Android 后台隔离区解析。按行分批，每批上限 65,536 个代码单元，跨批的多行注释或字符串可能着色不完整。未知语言、解析失败的片段和达到批次上限的超长单行显示原文。文件预览和 Diff 的服务端大小限制保持不变。

## 17 类消息组件对照

第一列链接到本仓 Flutter 实现，另两列链接到相应参考组件。多个专用视图共用一套工作日志展开、复制和全文入口。

| 消息组件 | Desktop 上游 | Mobile 参考 | 修复后的行为 |
| --- | --- | --- | --- |
| [用户消息](../lib/features/chat/chat_page.dart) | [TimelineUserMessageRow](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineUserMessageRow.tsx) | [CollapsibleUserMessageBody](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/CollapsibleUserMessageBody.tsx) | 原文气泡保留换行，显示来源、排队或插入标记、时间及上下文引用 |
| [助手消息](../lib/features/chat/chat_page.dart) | [TimelineAssistantRows](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineAssistantRows.tsx) | [ThreadFeed](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadFeed.tsx) | Markdown、生成状态、时间、原文复制。可操作连接支持将已完成回复引用到当前草稿，不自动发送 |
| [思考](../lib/features/chat/work_log.dart) | [TimelineWorkGroupRows](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineWorkGroupRows.tsx) | [thread-work-log](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/thread-work-log.tsx) | 相邻思考纳入活动组，展开用 Markdown 展示，长内容可查看全文 |
| [命令执行](../lib/features/chat/work_log.dart) | [CommandOutputPanel](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/CommandOutputPanel.tsx) | [thread-command-output](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/thread-command-output.tsx) | 完整命令、退出码、基础终端颜色、尾部输出、复制和全文入口 |
| [文件变更](../lib/features/chat/work_log.dart) | [TimelineWorkEntryRow](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineWorkEntryRow.tsx) | [thread-work-log](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/thread-work-log.tsx) | 显示变更操作、增删计数、路径和内联 Diff。仅提供修改前后原文时分段呈现 |
| [文件搜索](../lib/features/inspect/workspace_files_sheet.dart) | [FileSearchResults](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/FileSearchResults.tsx) | [ThreadInlineFilePreview](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadInlineFilePreview.tsx) | 关键词、命中路径、行号、片段及工作区只读定位 |
| [网页搜索](../lib/features/chat/work_log.dart) | [TimelineWorkEntryRow](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineWorkEntryRow.tsx) | [thread-work-log](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/thread-work-log.tsx) | 展开后列出标题、网址和摘要，支持复制来源网址 |
| [工具调用](../lib/features/chat/work_log.dart) | [TimelineWorkEntryRow](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineWorkEntryRow.tsx) | [thread-work-log](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/thread-work-log.tsx) | 集成名称、工具名、读取路径、结构化参数和返回结果分开呈现 |
| [上下文压缩](../lib/features/chat/work_log.dart) | [TimelineSystemDivider](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineSystemDivider.tsx) | [thread-context-divider](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/thread-context-divider.tsx) | 独立分隔线显示压缩状态和失败标记，摘要可展开 |
| [子任务](../lib/features/inspect/subagent_sheet.dart) | [ThreadSubagentsPanel](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/ThreadSubagentsPanel.tsx) | [thread-subagent-group](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/thread-subagent-group.tsx) | 单项可直达详情，多项同组收起。使用子任务 ID 和中文状态 |
| [审批](../lib/features/requests/request_cards.dart) | [ComposerPendingApprovalActions](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/ComposerPendingApprovalActions.tsx) | [PendingApprovalCard](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/PendingApprovalCard.tsx) | 只展示本次可执行操作，保留风险警告和已处理决定 |
| [结构化提问](../lib/features/requests/request_cards.dart) | [ComposerPendingUserInputPanel](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/ComposerPendingUserInputPanel.tsx) | [PendingUserInputCard](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/PendingUserInputCard.tsx) | 按请求切换草稿，单选与自由输入互斥，多选和选填分别校验，历史回答按题目关联 |
| [计划提案](../lib/features/chat/chat_page.dart) | [ProposedPlanCard](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/ProposedPlanCard.tsx) | [ProposedPlanCard](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ProposedPlanCard.tsx) | 独立提案标题和 Markdown 正文，支持复制与长文展开 |
| [图片附件](../lib/widgets/signed_image.dart) | [ExpandedImageDialog](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/ExpandedImageDialog.tsx) | [messageImageGallery](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/messageImageGallery.ts) | 同条消息的多图画廊、页码、前后切换、缩放及加载重试 |
| [文件附件](../lib/features/attachments/message_attachments.dart) | [TimelineUserMessageRow](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineUserMessageRow.tsx) | [QuestionAnswerHistory](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/QuestionAnswerHistory.tsx) | 通过现有签名资源通道读取，支持 UTF-8 文本。二进制仅显示类型和大小 |
| [密钥及授权](../lib/features/chat/chat_page.dart) | [TimelineV2EventRow](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/TimelineV2EventRow.tsx) | [SecretRequestCard](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/SecretRequestCard.tsx) | 密钥、环境链接、迁移和反馈请求只提示到电脑核对，可复制定位信息 |
| [轮次结果](../lib/features/chat/chat_page.dart) | [MessagesTimeline.logic](https://github.com/pingdotgg/t3code/blob/main/apps/web/src/components/chat/MessagesTimeline.logic.ts) | [ThreadFeed](https://github.com/pingdotgg/t3code/blob/43dc7ddc9275a5761e93470ceeb4cafc6c29f3b3/apps/mobile/src/features/threads/ThreadFeed.tsx) | 从真实起止时间计算耗时，保留失败原因和本轮 Diff，只向可重试的最近轮次显示重试操作 |

## 验证记录

移动仓本地执行以下命令，静态分析未发现问题，91 项测试全部通过。

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
```

| 测试文件 | 主要验收点 |
| --- | --- |
| [source_view_test.dart](../test/source_view_test.dart) | 深浅色、跳行、按需构建、跨行注释、多文件补丁、行内差异、原始换行与超长行回退 |
| [chat_surface_test.dart](../test/chat_surface_test.dart) | 消息操作位置、末条回复判定、原文复制与引用、明暗主题、紧凑布局、首次换行、焦点、排队与插入、模型参数和工作区图片路径 |
| [message_panel_test.dart](../test/message_panel_test.dart) | 默认折叠、跨正文与来源分组、分页后保持展开、流式更新、长代码复制、长输出、提案、时间、隐私、问答历史、表格链接、搜索和子任务 |
| [m1_workflow_test.dart](../test/m1_workflow_test.dart) | 模拟服务检查越权拦截、审批提交、跨设备处理、结构化回答 |
| [thread_history_test.dart](../test/thread_history_test.dart) 和 [thread_history_widgets_test.dart](../test/thread_history_widgets_test.dart) | 历史游标错误分类、局部恢复、按需获取、前插位置及单项补全 |
| [widget_test.dart](../test/widget_test.dart) 和 [m1_m2_widgets_test.dart](../test/m1_m2_widgets_test.dart) | 长列表可见行、滚动位置、Markdown 及窄屏和宽屏布局 |

**验证边界**　主仓报告真实历史回放通过，最新首屏 75 行、195,555 字节。消息操作位置使用移动仓本地模拟服务和 x86_64 Release 包，在 Android 14 虚拟平板上检查了竖屏、横屏分栏和点击引用后的草稿。这次调整未安装到实体平板。

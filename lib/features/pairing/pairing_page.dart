import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/branding.dart';
import '../../connection/connection.dart';
import '../../protocol/session.dart';
import '../update/update_dialog.dart';
import '../update/update_service.dart';
import 'qr_scanner_page.dart';

class PairingPage extends StatefulWidget {
  const PairingPage({
    super.key,
    required this.connection,
    this.initialSharedLink,
    this.onConsumedSharedLink,
  });

  final Connection connection;
  final String? initialSharedLink;
  final VoidCallback? onConsumedSharedLink;

  @override
  State<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends State<PairingPage> {
  final _controller = TextEditingController();
  PairingLink? _link;
  String? _error;
  bool _hideToken = false;

  @override
  void initState() {
    super.initState();
    _applyIncomingShareIfPresent();
  }

  @override
  void didUpdateWidget(covariant PairingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSharedLink != oldWidget.initialSharedLink) {
      _applyIncomingShareIfPresent();
    }
  }

  void _applyIncomingShareIfPresent() {
    final shared = widget.initialSharedLink;
    if (shared == null || shared.trim().isEmpty) return;
    _controller.text = shared.trim();
    _parse(shared);
    widget.onConsumedSharedLink?.call();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _parse(String raw) {
    setState(() {
      _error = null;
      _link = null;
      if (raw.trim().isEmpty) return;
      try {
        _link = PairingLink.parse(raw);
      } on IceError catch (e) {
        _error = e.message;
      } on FormatException {
        _error = '请检查分享地址和端口';
      }
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final raw = data?.text ?? '';
    _controller.text = raw;
    _parse(raw);
    if (raw.isEmpty) setState(() => _error = '剪贴板中没有文本');
  }

  Future<void> _scanQr() async {
    FocusScope.of(context).unfocus();
    widget.connection.onAppInactive();
    final scanned = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const QrScannerPage()));
    if (!mounted || scanned == null || scanned.isEmpty) return;
    _controller.text = scanned;
    _parse(scanned);
    if (_link != null) {
      await _submit();
    }
  }

  Future<void> _submit() async {
    final link = _link;
    if (link == null) return;
    FocusScope.of(context).unfocus();
    final plain = link.origin.scheme == 'http';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(plain ? '确认局域网连接' : '确认配对'),
        scrollable: true,
        content: Text(
          '${link.origin.origin}\n\n'
          '${plain ? '此连接使用明文 HTTP，同一网络中的其他设备可能读取凭据和会话。请仅在受信任的局域网或 Tailscale 内网中继续。' : '将通过 HTTPS 加密连接。请确认这是电脑端显示的分享地址。'}\n\n'
          '配对时会向这台服务器发送设备名称或型号，方便你在授权列表里辨认设备。\n\n'
          '若分享链接包含会话操作权限（orchestration:operate），发送消息或批准操作可能让主机 Agent 执行命令或修改文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认连接'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    _controller.clear();
    _parse('');
    await widget.connection.pair(link);
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final colors = Theme.of(context).colorScheme;
    final link = _link;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.asset(
                          'assets/ice.png',
                          width: 42,
                          height: 42,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          appDisplayName,
                          style: TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ),
                      if (UpdateService.supported)
                        IconButton(
                          tooltip: '检查更新',
                          onPressed: () =>
                              showUpdateDialog(context, connection.preferences),
                          icon: const Icon(Icons.system_update_rounded),
                        ),
                    ],
                  ),
                  const SizedBox(height: 36),
                  const Text(
                    '连接你的电脑',
                    style: TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '在电脑的 Ice Code 中创建分享链接，粘贴或扫码后即可远程查看进度、处理审批与继续对话。',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.65,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    key: const ValueKey('pairing-link'),
                    controller: _controller,
                    enabled: !connection.busy,
                    onChanged: _parse,
                    obscureText: _hideToken,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    keyboardType: TextInputType.url,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      hintText: '粘贴分享链接（https://.../pair#token=...）',
                      filled: true,
                      fillColor: colors.surfaceContainer,
                      border: OutlineInputBorder(
                        borderSide: BorderSide.none,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: _hideToken ? '显示输入地址' : '遮蔽输入内容',
                            onPressed: () =>
                                setState(() => _hideToken = !_hideToken),
                            icon: Icon(
                              _hideToken
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                          IconButton(
                            tooltip: '从剪贴板粘贴',
                            onPressed: connection.busy ? null : _paste,
                            icon: const Icon(
                              Icons.content_paste_rounded,
                              size: 21,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (link != null)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            link.origin.scheme == 'https'
                                ? Icons.lock_outline_rounded
                                : Icons.lan_outlined,
                            size: 18,
                            color: link.origin.scheme == 'https'
                                ? colors.primary
                                : colors.tertiary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  link.origin.origin,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  link.origin.scheme == 'https'
                                      ? 'HTTPS 加密入口 · 令牌已识别'
                                      : '局域网 / 内网 HTTP 明文入口 · 令牌已识别',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_error != null || connection.message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        _error ?? connection.message!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: link == null || connection.busy
                              ? null
                              : _submit,
                          child: Text(connection.busy ? '正在配对…' : '连接'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        key: const ValueKey('scan-qr'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: connection.busy ? null : _scanQr,
                        icon: const Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 20,
                        ),
                        label: const Text('扫码'),
                      ),
                    ],
                  ),
                  if (connection.profiles.isNotEmpty) ...[
                    const SizedBox(height: 32),
                    Text(
                      '已配对的入口',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final key in connection.profiles)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          key.origin.scheme == 'https'
                              ? Icons.dns_rounded
                              : Icons.computer_rounded,
                          color: colors.primary,
                        ),
                        title: Text(
                          key.origin.origin,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '授权 ${key.id.substring(0, 6)} · 到期 ${key.expiresAt.toLocal().toString().substring(0, 16)}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        onTap: connection.busy
                            ? null
                            : () => connection.activate(key),
                        trailing: IconButton(
                          tooltip: '移除配对',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: connection.busy
                              ? null
                              : () => confirmRemove(context, connection, key),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> confirmRemove(
  BuildContext context,
  Connection connection,
  Credential key,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('移除此配对？'),
      content: Text(
        '将尝试撤销 ${key.origin.origin} 的授权并删除本机凭据与加密草稿。如果服务器离线，还需在电脑上撤销。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('移除'),
        ),
      ],
    ),
  );
  if (context.mounted && confirmed == true) await connection.remove(key);
}

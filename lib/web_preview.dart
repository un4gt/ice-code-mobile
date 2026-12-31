import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/branding.dart';
import 'app/layout.dart';
import 'app/theme.dart';
import 'connection/connection.dart';
import 'connection/vault.dart';
import 'data/preferences.dart';
import 'features/home/home_page.dart';
import 'protocol/gateway.dart';
import 'protocol/session.dart';
import 'protocol/snapshots.dart';
import 'protocol/ws_types_io.dart'
    if (dart.library.js_interop) 'protocol/ws_types_web.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const IceWebPreviewStudio());
}

enum _PreviewMode {
  sideBySide('同屏对照 (竖屏 + 平板)'),
  phonePortrait('手机竖屏 390×844'),
  phoneLandscape('手机横屏 844×390'),
  tabletLandscape('平板横屏 1138×712'),
  fluidWindow('自适应全窗口');

  const _PreviewMode(this.label);
  final String label;
}

class IceWebPreviewStudio extends StatefulWidget {
  const IceWebPreviewStudio({super.key});

  @override
  State<IceWebPreviewStudio> createState() => _IceWebPreviewStudioState();
}

class _IceWebPreviewStudioState extends State<IceWebPreviewStudio> {
  late final AppPreferences _sharedPrefs = AppPreferences();
  late final Connection _portraitConn = _createPreviewConnection(
    preferences: _sharedPrefs,
    preselectThreadId: null,
  );
  late final Connection _tabletConn = _createPreviewConnection(
    preferences: _sharedPrefs,
    preselectThreadId: 't-shell',
  );
  late final WorkspaceTab _initialTab = switch (Uri.base.queryParameters['tab']
      ?.toLowerCase()) {
    'usage' => WorkspaceTab.usage,
    'settings' => WorkspaceTab.settings,
    _ => WorkspaceTab.chats,
  };
  _PreviewMode _mode = _PreviewMode.sideBySide;
  bool _dark = false;

  @override
  void initState() {
    super.initState();
    final initLang = Uri.base.queryParameters['lang']?.toLowerCase();
    if (initLang == 'en' || initLang == 'zh') {
      _sharedPrefs.setLanguageCode(initLang!);
    }
    _sharedPrefs.addListener(_onPrefsChanged);
    if (Uri.base.queryParameters['range'] == '24h') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          void tap24h(Element el) {
            final w = el.widget;
            if (w is Text && w.data == '24h') {
              Element? parent;
              el.visitAncestorElements((anc) {
                if (anc.widget is GestureDetector) {
                  parent = anc;
                  return false;
                }
                return true;
              });
              final gd = parent?.widget;
              if (gd is GestureDetector && gd.onTap != null) {
                gd.onTap!();
              }
            }
            el.visitChildren(tap24h);
          }

          context.visitChildElements(tap24h);
        });
      });
    }
    if (Uri.base.queryParameters['openFilter'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final targetKey = _initialTab == WorkspaceTab.usage
              ? const ValueKey('usage-filter-button')
              : const ValueKey('chats-filter-button');
          Element? found;
          void walk(Element el) {
            if (el.widget.key == targetKey) {
              found = el;
            }
            el.visitChildren(walk);
          }
          context.visitChildElements(walk);
          final btn = found?.widget;
          if (btn is IconButton && btn.onPressed != null) {
            btn.onPressed!();
          }
        });
      });
    }
  }

  void _onPrefsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _sharedPrefs.removeListener(_onPrefsChanged);
    _portraitConn.dispose();
    _tabletConn.dispose();
    super.dispose();
  }

  void _toggleTheme() {
    setState(() => _dark = !_dark);
    final nextMode = _dark ? ThemeMode.dark : ThemeMode.light;
    _sharedPrefs.setThemeMode(nextMode);
  }

  void _toggleLanguage() {
    _sharedPrefs.setLanguageCode(
      _sharedPrefs.languageCode == 'en' ? 'zh' : 'en',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = iceTheme(_dark ? Brightness.dark : Brightness.light);
    return MaterialApp(
      title: '$appDisplayName · Responsive Shell Preview',
      debugShowCheckedModeBanner: false,
      theme: iceTheme(Brightness.light),
      darkTheme: iceTheme(Brightness.dark),
      themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
      locale: _sharedPrefs.locale,
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        backgroundColor: _dark
            ? const Color(0xFF07080A)
            : const Color(0xFFE5E7EB),
        body: Column(
          children: [
            _buildStudioToolbar(theme),
            Expanded(
              child: switch (_mode) {
                _PreviewMode.fluidWindow => _PreviewAppHost(
                  connection: _tabletConn,
                  dark: _dark,
                  initialTab: _initialTab,
                ),
                _PreviewMode.phonePortrait => Center(
                  child: _DeviceBezelFrame(
                    label: 'Portrait Phone · 390 × 844 (底部三栏 Tab)',
                    logicalSize: const Size(390, 844),
                    dark: _dark,
                    child: _PreviewAppHost(
                      connection: _portraitConn,
                      dark: _dark,
                      initialTab: _initialTab,
                    ),
                  ),
                ),
                _PreviewMode.phoneLandscape => Center(
                  child: _DeviceBezelFrame(
                    label: 'Landscape Phone · 844 × 390 (横屏紧凑侧栏 + 单栏卡片)',
                    logicalSize: const Size(844, 390),
                    dark: _dark,
                    child: _PreviewAppHost(
                      connection: _portraitConn,
                      dark: _dark,
                      initialTab: _initialTab,
                    ),
                  ),
                ),
                _PreviewMode.tabletLandscape => Center(
                  child: _DeviceBezelFrame(
                    label: 'Tablet Landscape · 1138 × 712 (左侧导航轨 + 双栏分屏)',
                    logicalSize: const Size(1138, 712),
                    dark: _dark,
                    child: _PreviewAppHost(
                      connection: _tabletConn,
                      dark: _dark,
                      initialTab: _initialTab,
                    ),
                  ),
                ),
                _PreviewMode.sideBySide => LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 920) {
                      return _PreviewAppHost(
                        connection: _portraitConn,
                        dark: _dark,
                        initialTab: _initialTab,
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 36,
                            child: Center(
                              child: _DeviceBezelFrame(
                                label:
                                    '竖屏手机 · 390 × 844（底部 Chats / Usage / Settings）',
                                logicalSize: const Size(390, 844),
                                dark: _dark,
                                child: _PreviewAppHost(
                                  connection: _portraitConn,
                                  dark: _dark,
                                  initialTab: _initialTab,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 64,
                            child: Center(
                              child: _DeviceBezelFrame(
                                label:
                                    '横屏平板 · 1120 × 720（左侧导航轨 + Chats 双栏分屏 / Usage 宽屏）',
                                logicalSize: const Size(1120, 720),
                                dark: _dark,
                                child: _PreviewAppHost(
                                  connection: _tabletConn,
                                  dark: _dark,
                                  initialTab: _initialTab,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStudioToolbar(ThemeData theme) {
    final barBg = _dark ? const Color(0xFF111318) : const Color(0xFF18181B);
    return Container(
      height: 46,
      color: barBg,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const Text(
            '$appDisplayName · 基座预览',
            style: TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFamilyFallback: kCjkFontFallback,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final m in _PreviewMode.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Material(
                        color: _mode == m
                            ? const Color(0xFF1B4ED8)
                            : const Color(0xFF27272A),
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setState(() => _mode = m),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Text(
                              m.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _mode == m
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _mode == m
                                    ? Colors.white
                                    : const Color(0xFFD4D4D8),
                                fontFamilyFallback: kCjkFontFallback,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: const Color(0xFF27272A),
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: _toggleLanguage,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.translate_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _sharedPrefs.isEnglish ? 'EN · 切中文' : '中文 · 切 EN',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFamilyFallback: kCjkFontFallback,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            onPressed: _toggleTheme,
            icon: Icon(
              _dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              size: 16,
              color: Colors.white,
            ),
            label: Text(
              _dark ? 'Light' : 'Dark',
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceBezelFrame extends StatelessWidget {
  const _DeviceBezelFrame({
    required this.label,
    required this.logicalSize,
    required this.dark,
    required this.child,
  });

  final String label;
  final Size logicalSize;
  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: dark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B),
              fontFamilyFallback: kCjkFontFallback,
            ),
          ),
        ),
        Flexible(
          child: FittedBox(
            fit: BoxFit.contain,
            child: Container(
              width: logicalSize.width + 16,
              height: logicalSize.height + 16,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF22242B) : const Color(0xFF1F2024),
                borderRadius: BorderRadius.circular(38),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    size: logicalSize,
                    padding: const EdgeInsets.only(top: 14, bottom: 10),
                  ),
                  child: SizedBox(
                    width: logicalSize.width,
                    height: logicalSize.height,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PreviewAppHost extends StatelessWidget {
  const _PreviewAppHost({
    required this.connection,
    required this.dark,
    this.initialTab = WorkspaceTab.chats,
  });

  final Connection connection;
  final bool dark;
  final WorkspaceTab initialTab;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: iceTheme(dark ? Brightness.dark : Brightness.light),
      child: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) =>
              HomePage(connection: connection, initialTab: initialTab),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Realistic Preview Seed Data & In-Memory Preview Gateway
// ---------------------------------------------------------------------------

const _envWin = '10000000-0000-4000-8000-0000003648de';
const _envWsl = '10000000-0000-4000-8000-00000091c2a4';

class _PreviewVault extends Vault {
  @override
  Future<List<Credential>> load() async => [];
  @override
  Future<void> save(Credential key) async {}
  @override
  Future<void> remove(String id) async {}
}

class _PreviewGateway implements Gateway {
  @override
  void close() {}

  @override
  Future<UsageSummaryResult> fetchEnvironmentUsage(
    Credential key,
    String environmentId, {
    required String sinceDay,
    required String untilDay,
    required String timeZone,
    String? resolution,
    String? sinceTime,
    String? untilTime,
  }) async {
    return _buildMockUsage(
      sinceDay: sinceDay,
      untilDay: untilDay,
      resolution: resolution,
      sinceTime: sinceTime,
      untilTime: untilTime,
      scale: environmentId == _envWin ? 1.0 : 0.28,
    );
  }

  @override
  Future<Transcript> fetchThreadSnapshot(
    Credential key,
    String threadId,
  ) async => _previewTranscriptFor(threadId);

  @override
  Future<Shell> fetchShellSnapshot(Credential key) async => _previewShell();

  @override
  Future<PlatformWebSocket> connect(Credential key) =>
      Future.error(const IceError('Preview mode'));

  @override
  Future<void> describe(Credential key, String environmentId) async {}
  @override
  Future<Uint8List> downloadAssetBytes(
    Credential key,
    String relativeUrl, {
    int maxBytes = 20 * 1024 * 1024,
  }) async => Uint8List(0);
  @override
  Future<Environments> environments(Credential key) async =>
      _previewEnvironments();
  @override
  Future<void> logout(Credential key) async {}
  @override
  Future<Grant> pair(PairingLink link) =>
      Future.error(const IceError('Preview mode'));
  @override
  Future<void> select(Credential key, String environmentId) async {}
  @override
  Future<AttachmentRef> uploadAttachment(
    Credential key, {
    required String name,
    required String mimeType,
    required String type,
    required Uint8List bytes,
    void Function(int sent, int total)? onProgress,
  }) => Future.error(const IceError('Preview mode'));
  @override
  Future<Grant> verify(Credential key) =>
      Future.error(const IceError('Preview mode'));
}

class _PreviewConnection extends Connection {
  _PreviewConnection({AppPreferences? preferences})
    : super(
        _PreviewVault(),
        createGateway: _PreviewGateway.new,
        preferences: preferences,
      );

  @override
  void openThread(String id, {String? targetMessageId}) {
    threadId = id;
    jumpToMessageId = targetMessageId;
    detailError = null;
    workspace.applyDetail(_previewTranscriptFor(id));
    notifyListeners();
  }

  @override
  Future<void> unarchiveThread(String targetThreadId) async {
    final dir = workspace.directory.value;
    if (dir != null) {
      dir.archivedIds.remove(targetThreadId);
      dir.archivedThreads.remove(targetThreadId);
      notifyListeners();
    }
  }

  @override
  Future<Map<String, ({UsageSummaryResult? summary, String? error})>>
  fetchUsageAcrossEnvironments({
    required String sinceDay,
    required String untilDay,
    required String timeZone,
    String? resolution,
    String? sinceTime,
    String? untilTime,
  }) async {
    return {
      _envWin: (
        summary: _buildMockUsage(
          sinceDay: sinceDay,
          untilDay: untilDay,
          resolution: resolution,
          sinceTime: sinceTime,
          untilTime: untilTime,
          scale: 1.0,
        ),
        error: null,
      ),
      _envWsl: (
        summary: _buildMockUsage(
          sinceDay: sinceDay,
          untilDay: untilDay,
          resolution: resolution,
          sinceTime: sinceTime,
          untilTime: untilTime,
          scale: 0.24,
        ),
        error: null,
      ),
    };
  }
}

Connection _createPreviewConnection({
  AppPreferences? preferences,
  String? preselectThreadId,
}) {
  final conn = _PreviewConnection(preferences: preferences);
  final cred = Credential(
    '10000000-0000-4000-8000-000000000010',
    Uri.parse('http://192.168.0.74:3774'),
    'ice_session_3774',
    '10000000-0000-4000-8000-000000000011',
    '10000000-0000-4000-8000-000000000012',
    DateTime.now().add(const Duration(hours: 12)),
  );
  conn.profiles.add(cred);
  conn.current = cred;
  conn.phase = Phase.ready;
  conn.grant = Grant.verify(cred, {
    'authenticated': true,
    'sessionMethod': 'browser-session-cookie',
    'sessionId': '10000000-0000-4000-8000-000000000012',
    'expiresAt': DateTime.now()
        .add(const Duration(hours: 12))
        .toUtc()
        .toIso8601String(),
    'permissions': const [
      'orchestration:read',
      'orchestration:operate',
      'filesystem:read',
      'diagnostics:read',
    ],
  });
  conn.environments = _previewEnvironments();
  conn.workspace.applyConfig(_previewConfiguration());
  conn.workspace.applyShell(_previewShell());
  if (preselectThreadId != null) {
    conn.openThread(preselectThreadId);
  }
  return conn;
}

Configuration _previewConfiguration() => Configuration.fromConfigJson({
  'cwd': r'E:\IceCode',
  'environment': {
    'environmentId': _envWin,
    'label': 'Demo PC',
    'serverVersion': '0.2.0',
    'orchestrationProtocolVersion': 2,
    'platform': {'os': 'windows', 'arch': 'x64', 'machine': 'desktop'},
    'capabilities': {
      'worktreeLaunch': true,
      'sideChats': true,
      'fileAttachments': {'maxUploadBytes': 16777216},
    },
  },
  'settings': {
    'defaultProjectsDirectory': r'E:\IceCode',
    'worktreeDirectory': r'C:\Users\demo\.ice-code\worktrees',
    'threadTitleModel': {'instanceId': 'codex', 'model': 'gpt-6-luna'},
    'sourceControlWritingStyle': {
      'mode': 'conventional_commits',
      'followChangeRequestTemplates': true,
    },
    'mcpServers': {
      'contextya': {'name': 'contextya', 'enabled': true},
      'figma': {'name': 'figma', 'enabled': true},
      'ice-code': {'name': 'ice-code', 'enabled': true},
    },
  },
  'providers': const [
    {
      'instanceId': 'codex',
      'driver': 'codex',
      'displayName': 'Codex',
      'enabled': true,
      'installed': true,
      'status': 'ready',
      'availability': 'available',
      'supportedRuntimeModes': ['approval-required', 'full-access'],
      'models': [
        {'slug': 'gpt-6.3-astra', 'name': 'GPT-6.3-Astra', 'isDefault': true},
        {'slug': 'gpt-6.2-sol', 'name': 'GPT-6.2-Sol'},
        {'slug': 'gpt-6-luna', 'name': 'GPT-6-Luna'},
      ],
    },
    {
      'instanceId': 'antigravity',
      'driver': 'antigravity',
      'displayName': 'Antigravity',
      'enabled': true,
      'installed': true,
      'status': 'ready',
      'availability': 'available',
      'supportedRuntimeModes': ['approval-required', 'full-access'],
      'models': [
        {
          'slug': 'gemini-4-carbon',
          'name': 'Gemini 4 Carbon',
          'isDefault': true,
        },
        {'slug': 'gemini-4-neon', 'name': 'Gemini 4 Neon'},
      ],
    },
    {
      'instanceId': 'claude',
      'driver': 'claude',
      'displayName': 'Claude',
      'enabled': true,
      'installed': true,
      'status': 'ready',
      'availability': 'available',
      'supportedRuntimeModes': ['approval-required', 'full-access'],
      'models': [
        {'slug': 'claude-opus-4.7', 'name': 'Claude Opus 4.7'},
        {'slug': 'claude-sonnet-4.6', 'name': 'Claude Sonnet 4.6'},
      ],
    },
    {
      'instanceId': 'pi',
      'driver': 'pi',
      'displayName': 'Pi',
      'enabled': true,
      'installed': true,
      'status': 'ready',
      'availability': 'available',
      'supportedRuntimeModes': ['approval-required', 'full-access'],
      'models': [
        {'slug': 'deepseek-v4', 'name': 'DeepSeek V4'},
      ],
    },
  ],
});

Environments _previewEnvironments() => Environments({
  'activeEnvironmentId': _envWin,
  'environments': const [
    {'id': _envWin, 'label': 'Demo PC', 'online': true},
    {'id': _envWsl, 'label': 'WSL · Ubuntu-24.04', 'online': true},
  ],
});

Shell _previewShell() {
  final now = DateTime.now().toUtc();
  String ago(Duration d) => now.subtract(d).toIso8601String();

  return Shell({
    'schemaVersion': 1,
    'snapshotSequence': 1,
    'projects': const [
      {'id': 'p-im', 'title': 'ice-code-mobile', 'workspaceRoot': r'E:\IceCode\ice-code-mobile', 'pinned': true},
      {'id': 'p-cg', 'title': 'codex-gate', 'workspaceRoot': r'E:\IceCode\codex-gate'},
      {'id': 'p-zw', 'title': 'zed-web', 'workspaceRoot': r'E:\IceCode\zed-web'},
      {'id': 'p-t3', 'title': 't3coder-pr3', 'workspaceRoot': r'E:\RUST_WORKSPACE\t3coder'},
      {'id': 'p-dd', 'title': 'ditto-droid', 'workspaceRoot': r'E:\IceCode\ditto-droid'},
      {'id': 'p-ap', 'title': 'agent-playground', 'workspaceRoot': r'E:\IceCode\agent-playground'},
      {'id': 'p-en', 'title': 'embedding-next', 'workspaceRoot': r'E:\IceCode\embedding-next'},
    ],
    'threads': [
      // Working section (autonomous running turns)
      {
        'id': 't-shell',
        'title': '搭建移动端三栏响应式工作区基座',
        'projectId': 'p-im',
        'status': 'running',
        'activeRunId': '11111111-0000-4000-8000-000000000001',
        'latestRunStartedAt': ago(const Duration(minutes: 4)),
        'branch': 'feat/settings-subpages',
        'providerInstanceId': 'antigravity',
        'modelSelection': {'instanceId': 'antigravity', 'model': 'gemini-4-carbon'},
        'updatedAt': ago(const Duration(minutes: 4)),
      },
      {
        'id': 't-working-2',
        'title': '查找麦麦与 AstrBot 插件讨论记录',
        'projectId': 'p-en',
        'status': 'running',
        'activeRunId': '11111111-0000-4000-8000-000000000002',
        'latestRunStartedAt': ago(const Duration(minutes: 10)),
        'providerInstanceId': 'codex',
        'modelSelection': {'instanceId': 'codex', 'model': 'gpt-6.3-astra'},
        'updatedAt': ago(const Duration(minutes: 10)),
      },
      // Active section (approvals, recent completed / unread / ready threads)
      {
        'id': 't-approve',
        'title': '审查仓库代码并修复潜在问题',
        'projectId': 'p-dd',
        'status': 'waiting',
        'providerInstanceId': 'codex',
        'pendingRuntimeRequest': {
          'id': '60000000-0000-4000-8000-000000000001',
          'kind': 'command',
        },
        'modelSelection': {'instanceId': 'codex', 'model': 'gpt-6.3-astra'},
        'updatedAt': ago(const Duration(minutes: 18)),
      },
      {
        'id': 't-pair',
        'title': '打通移动端配对与会话访问',
        'projectId': 'p-im',
        'status': 'completed',
        'providerInstanceId': 'codex',
        'modelSelection': {'instanceId': 'codex', 'model': 'gpt-6.3-astra'},
        'latestRunCompletedAt': ago(const Duration(hours: 1)),
        'lastVisitedAt': ago(const Duration(hours: 2)),
        'updatedAt': ago(const Duration(hours: 1)),
      },
      {
        'id': 't-usage',
        'title': '按渠道和模型统计 Token 用量与费用',
        'projectId': 'p-cg',
        'status': 'completed',
        'providerInstanceId': 'codex',
        'modelSelection': {'instanceId': 'codex', 'model': 'gpt-6.3-astra'},
        'updatedAt': ago(const Duration(hours: 5)),
      },
      {
        'id': 't-sync',
        'title': '摆脱 stream-json 的请求转发架构',
        'projectId': 'p-ap',
        'status': 'completed',
        'providerInstanceId': 'pi',
        'modelSelection': {'instanceId': 'pi', 'model': 'deepseek-v4'},
        'updatedAt': ago(const Duration(hours: 16)),
      },
      // Settled section (collapsed by default with `›` chevron)
      {
        'id': 't-s1',
        'title': '寻找免费重排序嵌入与决策模型',
        'projectId': 'p-en',
        'status': 'completed',
        'settledOverride': 'settled',
        'updatedAt': ago(const Duration(days: 15)),
      },
      {
        'id': 't-s2',
        'title': 'OAuth 为自部署网站提供登录',
        'projectId': 'p-en',
        'status': 'completed',
        'settledOverride': 'settled',
        'updatedAt': ago(const Duration(days: 16)),
      },
      {
        'id': 't-s3',
        'title': '整理本地代码变更与工作树同步',
        'projectId': 'p-zw',
        'status': 'completed',
        'settledOverride': 'settled',
        'updatedAt': ago(const Duration(days: 19)),
      },
      {
        'id': 't-s4',
        'title': '将主工作树完整同步到当前工作树',
        'projectId': 'p-t3',
        'status': 'completed',
        'settledOverride': 'settled',
        'updatedAt': ago(const Duration(days: 20)),
      },
    ],
    'archivedThreads': [
      {
        'id': 't-arch-1',
        'title': '旧版单页平铺 Settings 原型归档',
        'projectId': 'p-im',
        'status': 'completed',
        'providerInstanceId': 'antigravity',
        'modelSelection': {
          'instanceId': 'antigravity',
          'model': 'gemini-4-carbon',
        },
        'archivedAt': ago(const Duration(days: 3)),
        'updatedAt': ago(const Duration(days: 3)),
      },
      {
        'id': 't-arch-2',
        'title': '排查早期局域网 WebSocket 重连抖动',
        'projectId': 'p-t3',
        'status': 'completed',
        'providerInstanceId': 'codex',
        'modelSelection': {'instanceId': 'codex', 'model': 'gpt-6.3-astra'},
        'archivedAt': ago(const Duration(days: 9)),
        'updatedAt': ago(const Duration(days: 9)),
      },
    ],
  });
}

Transcript _previewTranscriptFor(String threadId) {
  final isApproval = threadId == 't-approve';
  return Transcript({
    'snapshotSequence': 1,
    'projection': {
      'thread': {
        'id': threadId,
        'projectId': isApproval ? 'p-dd' : 'p-im',
        'title': isApproval ? '审查仓库代码并修复潜在问题' : '搭建移动端三栏响应式工作区基座',
        'providerInstanceId': isApproval ? 'codex' : 'antigravity',
        'modelSelection': {
          'instanceId': isApproval ? 'codex' : 'antigravity',
          'model': isApproval ? 'gpt-6.3-astra' : 'gemini-4-carbon',
          'options': const [],
        },
        'runtimeMode': 'approval-required',
        'interactionMode': 'default',
      },
      'runs': [
        {
          'id': '11111111-0000-4000-8000-000000000001',
          'threadId': threadId,
          'ordinal': 1,
          'userMessageId': 'm1',
          'status': isApproval ? 'running' : 'completed',
          'iceDiffTurnCount': 1,
        },
      ],
      'messages': [
        {
          'id': 'm1',
          'threadId': threadId,
          'role': 'user',
          'text': '先把基座搭好：底部 Chats / Usage / Settings 三个 Tab，兼顾竖屏与平板横屏响应式。',
          'attachments': const [],
        },
        {
          'id': 'm2',
          'threadId': threadId,
          'role': 'assistant',
          'text':
              '已完成 **三栏响应式工作区基座** 搭建：\n\n'
              '- **竖屏模式 (`< 600 dp`)**：底部三栏 `Chats / Usage / Settings` + `28px` 圆角面板 + 下滑自动收窄的蓝色 `New thread` 按钮。\n'
              '- **手机横屏 (`600..759 dp` 或矮视口)**：自动转为左侧 `76 dp` 导航轨 + 单栏卡片，释放纵向阅读高度。\n'
              '- **平板横屏 (`>= 760 dp`)**：左侧 `76 dp` 导航轨（内置新建按钮，绝不遮挡右侧发送键）+ `Chats` 左右双圆角面板分屏。\n\n'
              '核心实现位于 `lib/app/shell.dart` 与 `lib/app/layout.dart`。',
          'attachments': const [],
        },
      ],
      'turnItems': [
        {
          'id': 'i1',
          'threadId': threadId,
          'messageId': 'm1',
          'type': 'user_message',
          'status': 'completed',
          'text': '先把基座搭好：底部 Chats / Usage / Settings 三个 Tab，兼顾竖屏与平板横屏响应式。',
        },
        {
          'id': 'i2',
          'threadId': threadId,
          'messageId': 'm2',
          'type': 'assistant_message',
          'status': 'completed',
          'text':
              '已完成 **三栏响应式工作区基座** 搭建：\n\n'
              '- **竖屏模式 (`< 600 dp`)**：底部三栏 `Chats / Usage / Settings` + `28px` 圆角面板 + 下滑自动收窄的蓝色 `New thread` 按钮。\n'
              '- **手机横屏 (`600..759 dp` 或矮视口)**：自动转为左侧 `76 dp` 导航轨 + 单栏卡片，释放纵向阅读高度。\n'
              '- **平板横屏 (`>= 760 dp`)**：左侧 `76 dp` 导航轨（内置新建按钮，绝不遮挡右侧发送键）+ `Chats` 左右双圆角面板分屏。\n\n'
              '核心实现位于 `lib/app/shell.dart` 与 `lib/app/layout.dart`。',
        },
        if (isApproval)
          {
            'id': '60000000-0000-4000-8000-000000000001',
            'requestId': '60000000-0000-4000-8000-000000000001',
            'threadId': threadId,
            'type': 'approval_request',
            'requestKind': 'command',
            'status': 'waiting',
            'prompt': 'flutter test --reporter compact',
            'reason': '在工作区根目录执行回归测试',
            'options': const [
              {'decision': 'accept', 'label': 'Allow once'},
              {'decision': 'decline', 'label': 'Decline'},
            ],
          },
      ],
      'visibleTurnItems': [
        {
          'position': 0,
          'sourceThreadId': threadId,
          'sourceItemId': 'i1',
          'item': {
            'id': 'i1',
            'threadId': threadId,
            'messageId': 'm1',
            'type': 'user_message',
            'status': 'completed',
            'text': '先把基座搭好：底部 Chats / Usage / Settings 三个 Tab，兼顾竖屏与平板横屏响应式。',
          },
        },
        {
          'position': 1,
          'sourceThreadId': threadId,
          'sourceItemId': 'i2',
          'item': {
            'id': 'i2',
            'threadId': threadId,
            'messageId': 'm2',
            'type': 'assistant_message',
            'status': 'completed',
            'text':
                '已完成 **三栏响应式工作区基座** 搭建：\n\n'
                '- **竖屏模式 (`< 600 dp`)**：底部三栏 `Chats / Usage / Settings` + `28px` 圆角面板 + 下滑自动收窄的蓝色 `New thread` 按钮。\n'
                '- **手机横屏 (`600..759 dp` 或矮视口)**：自动转为左侧 `76 dp` 导航轨 + 单栏卡片，释放纵向阅读高度。\n'
                '- **平板横屏 (`>= 760 dp`)**：左侧 `76 dp` 导航轨（内置新建按钮，绝不遮挡右侧发送键）+ `Chats` 左右双圆角面板分屏。\n\n'
                '核心实现位于 `lib/app/shell.dart` 与 `lib/app/layout.dart`。',
          },
        },
        if (isApproval)
          {
            'position': 2,
            'sourceThreadId': threadId,
            'sourceItemId': '60000000-0000-4000-8000-000000000001',
            'item': {
              'id': '60000000-0000-4000-8000-000000000001',
              'requestId': '60000000-0000-4000-8000-000000000001',
              'threadId': threadId,
              'type': 'approval_request',
              'requestKind': 'command',
              'status': 'waiting',
              'prompt': 'flutter test --reporter compact',
              'reason': '在工作区根目录执行回归测试',
              'options': const [
                {'decision': 'accept', 'label': 'Allow once'},
                {'decision': 'decline', 'label': 'Decline'},
              ],
            },
          },
      ],
      'runtimeRequests': [
        if (isApproval)
          {
            'id': '60000000-0000-4000-8000-000000000001',
            'kind': 'command',
            'status': 'pending',
            'responseCapability': const {
              'type': 'live',
              'providerSessionId': 's1',
            },
          },
      ],
    },
  });
}

UsageSummaryResult _buildMockUsage({
  required String sinceDay,
  required String untilDay,
  String? resolution,
  String? sinceTime,
  String? untilTime,
  required double scale,
}) {
  final buckets = <UsageBucketInfo>[];

  if (resolution == 'hour') {
    // Realistic 24-hour coding rhythm (quiet overnight + daytime/evening bursts)
    const hourlyWeights = <double>[
      0.08, 0.0, 0.0, 0.0, 0.0, 0.0, 0.04, 0.22,
      0.58, 0.84, 0.62, 0.35, 0.18, 0.74, 1.15, 0.92,
      0.66, 0.44, 0.12, 0.52, 0.96, 1.08, 0.76, 0.54,
    ];
    final nowUtc = DateTime.now().toUtc();
    final fallbackStart = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
      nowUtc.hour,
    ).subtract(const Duration(hours: 23));
    final parsedStart = sinceTime != null
        ? DateTime.tryParse(sinceTime)?.toUtc()
        : null;
    final startHour = parsedStart != null
        ? DateTime.utc(
            parsedStart.year,
            parsedStart.month,
            parsedStart.day,
            parsedStart.hour,
          )
        : fallbackStart;

    for (var h = 0; h < 24; h++) {
      final hw = hourlyWeights[h] * scale;
      if (hw <= 0) continue;
      final slotUtc = startHour.add(Duration(hours: h));
      final day =
          '${slotUtc.year.toString().padLeft(4, '0')}-'
          '${slotUtc.month.toString().padLeft(2, '0')}-'
          '${slotUtc.day.toString().padLeft(2, '0')}';
      final hourIso = slotUtc.toIso8601String();

      buckets.add(
        UsageBucketInfo(
          day: day,
          hourStart: hourIso,
          provider: 'codex',
          model: 'gpt-6.3-astra',
          uncachedInputTokens: (480000 * hw).round(),
          cachedInputTokens: (36000000 * hw).round(),
          cacheCreationTokens: 0,
          outputTokens: (160000 * hw).round(),
          reasoningTokens: (75000 * hw).round(),
          costUsd: 21.8 * hw,
          cacheSavingsUsd: 118.0 * hw,
          records: (5 * hw).ceil(),
          sessions: 1,
        ),
      );

      if (h >= 7) {
        buckets.add(
          UsageBucketInfo(
            day: day,
            hourStart: hourIso,
            provider: 'antigravity',
            model: 'gemini-4-carbon-high',
            uncachedInputTokens: (290000 * hw).round(),
            cachedInputTokens: (14500000 * hw).round(),
            cacheCreationTokens: 0,
            outputTokens: (95000 * hw).round(),
            reasoningTokens: (45000 * hw).round(),
            costUsd: 7.4 * hw,
            cacheSavingsUsd: 38.0 * hw,
            records: (3 * hw).ceil(),
            sessions: 1,
          ),
        );
      }

      if (h == 10 || h == 14 || h == 15 || h == 21) {
        buckets.add(
          UsageBucketInfo(
            day: day,
            hourStart: hourIso,
            provider: 'claude',
            model: 'claude-sonnet-4-6',
            uncachedInputTokens: (220000 * hw).round(),
            cachedInputTokens: (2400000 * hw).round(),
            cacheCreationTokens: 0,
            outputTokens: (85000 * hw).round(),
            reasoningTokens: 0,
            costUsd: 2.8 * hw,
            cacheSavingsUsd: 6.4 * hw,
            records: 2,
            sessions: 1,
          ),
        );
      }

      if (h == 9 || h == 16 || h == 20 || h == 22) {
        buckets.add(
          UsageBucketInfo(
            day: day,
            hourStart: hourIso,
            provider: 'pi',
            model: 'deepseek-v4',
            uncachedInputTokens: (140000 * hw).round(),
            cachedInputTokens: (1500000 * hw).round(),
            cacheCreationTokens: 0,
            outputTokens: (55000 * hw).round(),
            reasoningTokens: 0,
            costUsd: 0.12 * hw,
            cacheSavingsUsd: 0.45 * hw,
            records: 2,
            sessions: 1,
          ),
        );
      }
    }

    return UsageSummaryResult(
      sinceDay: sinceDay,
      untilDay: untilDay,
      timeZone: 'UTC',
      buckets: buckets,
      pricingStatus: 'ready',
      scanDurationMs: 6,
    );
  }

  const weights = <double>[
    0.22, 0.54, 0.41, 0.36, 0.62, 0.19, 0.38, 0.72, 0.34, 0.78,
    0.15, 0.11, 0.45, 0.39, 1.25, 0.48, 0.66, 0.17, 0.31, 0.58,
    0.64, 0.69, 0.53, 0.28, 0.41, 0.82, 0.85, 0.71, 0.60, 0.66,
  ];
  final end = DateTime.tryParse(untilDay) ?? DateTime.utc(2026, 12, 28);
  final start = DateTime.tryParse(sinceDay) ?? end.subtract(const Duration(days: 29));
  final spanDays = end.difference(start).inDays.clamp(0, 89) + 1;

  for (var i = 0; i < spanDays; i++) {
    final dt = start.add(Duration(days: i));
    final day =
        '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
    final w = weights[i % weights.length] * scale;

    final codexCached = (185000000 * w).round();
    final codexUncached = (4200000 * w).round();
    final codexOut = (1400000 * w).round();
    buckets.add(
      UsageBucketInfo(
        day: day,
        provider: 'codex',
        model: 'gpt-6.3-astra',
        uncachedInputTokens: codexUncached,
        cachedInputTokens: codexCached,
        cacheCreationTokens: 0,
        outputTokens: codexOut,
        reasoningTokens: (600000 * w).round(),
        costUsd: 128.4 * w,
        cacheSavingsUsd: 410.0 * w,
        records: 18,
        sessions: (3 * w).ceil(),
      ),
    );

    final agCached = (98000000 * w).round();
    final agUncached = (3100000 * w).round();
    final agOut = (950000 * w).round();
    buckets.add(
      UsageBucketInfo(
        day: day,
        provider: 'antigravity',
        model: 'gemini-4-carbon-high',
        uncachedInputTokens: agUncached,
        cachedInputTokens: agCached,
        cacheCreationTokens: 0,
        outputTokens: agOut,
        reasoningTokens: (420000 * w).round(),
        costUsd: 46.2 * w,
        cacheSavingsUsd: 155.0 * w,
        records: 11,
        sessions: (3 * w).ceil(),
      ),
    );

    if (i % 3 == 0) {
      buckets.add(
        UsageBucketInfo(
          day: day,
          provider: 'claude',
          model: 'claude-sonnet-4-6',
          uncachedInputTokens: (1800000 * w).round(),
          cachedInputTokens: (12000000 * w).round(),
          cacheCreationTokens: 0,
          outputTokens: (500000 * w).round(),
          reasoningTokens: 0,
          costUsd: 14.5 * w,
          cacheSavingsUsd: 32.0 * w,
          records: 4,
          sessions: 1,
        ),
      );
    }

    if (i % 4 == 0) {
      buckets.add(
        UsageBucketInfo(
          day: day,
          provider: 'pi',
          model: 'deepseek-v4',
          uncachedInputTokens: (950000 * w).round(),
          cachedInputTokens: (6400000 * w).round(),
          cacheCreationTokens: 0,
          outputTokens: (320000 * w).round(),
          reasoningTokens: 0,
          costUsd: 0.42 * w,
          cacheSavingsUsd: 1.8 * w,
          records: 3,
          sessions: 1,
        ),
      );
    }
  }

  return UsageSummaryResult(
    sinceDay: sinceDay,
    untilDay: untilDay,
    timeZone: 'UTC',
    buckets: buckets,
    pricingStatus: 'ready',
    scanDurationMs: 8,
  );
}

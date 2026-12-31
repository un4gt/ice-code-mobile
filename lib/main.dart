import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/branding.dart';
import 'app/i18n.dart';
import 'app/theme.dart';
import 'connection/connection.dart';
import 'connection/vault.dart';
import 'features/home/home_page.dart';
import 'features/pairing/pairing_page.dart';
import 'features/update/update_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(IceApp(connection: Connection(SecureVault())));
}

class IceApp extends StatefulWidget {
  const IceApp({super.key, required this.connection});
  final Connection connection;

  @override
  State<IceApp> createState() => _IceAppState();
}

class _IceAppState extends State<IceApp> {
  static const _shareChannel = MethodChannel('dev.icecode.mobile/share');
  late final AppLifecycleListener _lifecycle;
  String? _incomingSharedLink;

  @override
  void initState() {
    super.initState();
    final connection = widget.connection;
    _lifecycle = AppLifecycleListener(
      onInactive: connection.onAppInactive,
      onPause: connection.scheduleBackgroundPause,
      onResume: connection.resume,
    );
    _initIncomingShareBridge();
    connection.start();
  }

  Future<void> _initIncomingShareBridge() async {
    _shareChannel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedText' && call.arguments is String) {
        final raw = (call.arguments as String).trim();
        if (raw.isNotEmpty && mounted) {
          setState(() => _incomingSharedLink = raw);
        }
      }
    });
    try {
      final initial = await _shareChannel.invokeMethod<String>(
        'consumeInitialShare',
      );
      if (initial != null && initial.trim().isNotEmpty && mounted) {
        setState(() => _incomingSharedLink = initial.trim());
      }
    } on MissingPluginException {
      // Non-Android / unit test environment without native channel.
    } catch (_) {}
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.connection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final prefs = connection.preferences;
    return ListenableBuilder(
      listenable: Listenable.merge([connection, prefs]),
      builder: (context, _) {
        return MaterialApp(
          title: appDisplayName,
          debugShowCheckedModeBanner: false,
          theme: iceTheme(Brightness.light),
          darkTheme: iceTheme(Brightness.dark),
          themeMode: prefs.themeMode,
          locale: prefs.locale,
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            final systemScaler = mq.textScaler;
            final combinedScale =
                (systemScaler.scale(16) / 16) * prefs.textScale;
            return IceLocaleScope(
              languageCode: prefs.languageCode,
              child: MediaQuery(
                data: mq.copyWith(
                  textScaler: TextScaler.linear(combinedScale.clamp(0.85, 1.8)),
                ),
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          home: connection.phase == Phase.boot
              ? const Scaffold(body: SizedBox.expand())
              : UpdateOnLaunch(
                  preferences: prefs,
                  child: connection.current == null
                      ? PairingPage(
                          connection: connection,
                          initialSharedLink: _incomingSharedLink,
                          onConsumedSharedLink: () =>
                              setState(() => _incomingSharedLink = null),
                        )
                      : HomePage(
                          connection: connection,
                          key: ValueKey((
                            connection.current!.id,
                            connection.environments?.active,
                          )),
                        ),
                ),
        );
      },
    );
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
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
import 'protocol/gateway.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final connection = Connection(
    SecureVault(),
    createGateway: () => HttpGateway(readDeviceName: _deviceName),
  );
  runApp(IceApp(connection: connection));
}

Future<String?> _deviceName() async {
  const channel = MethodChannel('dev.icecode.mobile/device');
  try {
    return await channel
        .invokeMethod<String>('deviceName')
        .timeout(const Duration(seconds: 1));
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  } on TimeoutException {
    return null;
  }
}

class IceApp extends StatefulWidget {
  const IceApp({super.key, required this.connection});
  final Connection connection;

  @override
  State<IceApp> createState() => _IceAppState();
}

class _IceAppState extends State<IceApp> with WidgetsBindingObserver {
  static const _shareChannel = MethodChannel('dev.icecode.mobile/share');
  static const _clock = MethodChannel('dev.icecode.mobile/lifecycle');
  int _visibilityChange = 0;
  int _imageRevision = 0;
  late final AppLifecycleListener _lifecycle;
  String? _incomingSharedLink;

  @override
  void initState() {
    super.initState();
    final connection = widget.connection;
    WidgetsBinding.instance.addObserver(this);
    connection.addListener(_releaseDecodedImages);
    _lifecycle = AppLifecycleListener(
      onInactive: connection.onAppInactive,
      onHide: _enterBackground,
      onPause: _enterBackground,
      onResume: _resume,
    );
    _initIncomingShareBridge();
    connection.start();
  }

  void _enterBackground() {
    _visibilityChange++;
    widget.connection.scheduleBackgroundPause();
  }

  Future<void> _resume() async {
    if (!widget.connection.inBackground) return;
    final change = ++_visibilityChange;
    int? elapsed;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        elapsed = await _clock
            .invokeMethod<int>('consumeBackgroundDuration')
            .timeout(const Duration(seconds: 1));
      } on MissingPluginException {
        // Widget tests have no Android Activity.
      } on PlatformException {
        // Fall back to the Dart timestamp if the Activity was recreated.
      } on TimeoutException {
        // The lifecycle must resume even if the platform channel stalls.
      }
    }
    if (!mounted || change != _visibilityChange) return;
    widget.connection.resume(
      elapsed: elapsed == null ? null : Duration(milliseconds: elapsed),
    );
  }

  @override
  void didHaveMemoryPressure() => widget.connection.onMemoryPressure();

  void _releaseDecodedImages() {
    if (_imageRevision == widget.connection.imageRevision) return;
    _imageRevision = widget.connection.imageRevision;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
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
    WidgetsBinding.instance.removeObserver(this);
    widget.connection.removeListener(_releaseDecodedImages);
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
          key: ValueKey(connection.privacyRevision),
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
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: connection.viewLocked,
                      child: ExcludeFocus(
                        excluding: connection.viewLocked,
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                    if (connection.viewLocked)
                      Material(
                        child: Center(
                          child: connection.phase == Phase.retrying
                              ? TextButton(
                                  onPressed: connection.retry,
                                  child: Text(
                                    prefs.languageCode == 'en' ? 'Retry' : '重试',
                                  ),
                                )
                              : const CircularProgressIndicator.adaptive(),
                        ),
                      ),
                  ],
                ),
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

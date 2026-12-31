// Benchmark entry point only. Run the regular UI against an already paired
// synthetic server. Nothing in this file is imported by the shipping app.
import 'dart:async';
import 'dart:ui';
import 'package:flutter/widgets.dart';

import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/connection/vault.dart';
import 'package:ice_code_mobile/main.dart';

void main() {
  final clock = Stopwatch()..start();
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final connection = Connection(SecureVault());
  var first = true;
  var measuring = false;
  final frames = <FrameTiming>[];
  binding.addTimingsCallback((batch) {
    if (measuring) frames.addAll(batch);
  });
  connection.addListener(() {
    if (connection.ready && first) {
      first = false;
      binding.addPostFrameCallback((_) {
        debugPrint('M0_READY ms=${clock.elapsedMilliseconds}');
      });
    }
    if (connection.threadId == null || measuring) return;
    measuring = true;
    Timer(const Duration(seconds: 4), () {
      frames.clear();
      var round = 0;
      Timer.periodic(const Duration(seconds: 60), (timer) {
        round++;
        final ui = frames.map((f) => f.buildDuration.inMicroseconds).toList()
          ..sort();
        final raster =
            frames.map((f) => f.rasterDuration.inMicroseconds).toList()..sort();
        final slow = frames
            .where(
              (f) =>
                  f.buildDuration.inMicroseconds > 33300 ||
                  f.rasterDuration.inMicroseconds > 33300,
            )
            .length;
        final i = (frames.length * .95).ceil() - 1;
        if (i >= 0) {
          debugPrint(
            'M0_SCROLL round=$round frames=${frames.length} uiP95us=${ui[i]} rasterP95us=${raster[i]} slow=$slow',
          );
        }
        frames.clear();
        if (round == 3) {
          timer.cancel();
          measuring = false;
        }
      });
    });
  });
  runApp(IceApp(connection: connection));
}

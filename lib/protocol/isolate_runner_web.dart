Future<R> runOffMainThread<R>(R Function() computation) async => computation();

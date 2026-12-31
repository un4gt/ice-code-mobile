import 'dart:async';

abstract interface class PlatformWebSocket implements Stream<dynamic> {
  void add(dynamic data);
  Future<dynamic> close([int? code, String? reason]);
}

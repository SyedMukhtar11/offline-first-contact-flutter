import 'dart:async';

import 'package:contacts_manager/core/network/connectivity_service.dart';

/// Controllable connectivity for tests.
class FakeConnectivityService implements ConnectivityService {
  FakeConnectivityService({bool online = true}) : _online = online;

  bool _online;
  final StreamController<bool> _controller = StreamController<bool>.broadcast();

  @override
  Future<bool> get isOnline async => _online;

  @override
  Stream<bool> get onStatusChanged => _controller.stream;

  void setOnline(bool value) {
    _online = value;
    _controller.add(value);
  }
}

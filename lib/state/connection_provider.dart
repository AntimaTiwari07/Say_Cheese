import 'package:flutter/material.dart';

enum ConnectionStatus { disconnected, connecting, connected }

/// Tracks whether the app is connected to the Python detection backend.
/// Every feature screen reads this to decide whether to run in
/// "Preview Mode" (UI-only, no real detection) or fully live.
class ConnectionProvider extends ChangeNotifier {
  ConnectionStatus _status = ConnectionStatus.disconnected;
  ConnectionStatus get status => _status;

  bool get isConnected => _status == ConnectionStatus.connected;

  Future<void> connect() async {
    _status = ConnectionStatus.connecting;
    notifyListeners();
    // TODO(integration): replace with real handshake to the FastAPI/Flask
    // wrapper around the Python OpenCV + MediaPipe pipeline.
    await Future.delayed(const Duration(milliseconds: 600));
    _status = ConnectionStatus.disconnected; // stays offline until wired
    notifyListeners();
  }

  void setConnected(bool value) {
    _status = value ? ConnectionStatus.connected : ConnectionStatus.disconnected;
    notifyListeners();
  }
}

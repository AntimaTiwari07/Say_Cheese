import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/settings_model.dart';

class SettingsProvider extends ChangeNotifier {
  static const _prefsKey = 'say_cheese_settings';

  SettingsModel _settings = const SettingsModel();
  SettingsModel get settings => _settings;

  bool _loaded = false;
  bool get loaded => _loaded;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null) {
      _settings = SettingsModel.fromJson(jsonDecode(raw));
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(_settings.toJson()));
  }

  Future<void> update(SettingsModel Function(SettingsModel) updater) async {
    _settings = updater(_settings);
    notifyListeners();
    await _persist();
  }
}

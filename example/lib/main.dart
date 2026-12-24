import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'demo.dart';

class _PreferenceStorage implements DemoStorage {
  _PreferenceStorage(this.prefs);
  final SharedPreferences prefs;
  @override
  String? getString(String key) => prefs.getString(key);
  @override
  bool? getBool(String key) => prefs.getBool(key);
  @override
  Future<bool> setString(String key, String value) =>
      prefs.setString(key, value);
  @override
  Future<bool> setBool(String key, bool value) => prefs.setBool(key, value);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(Demo(prefs: _PreferenceStorage(prefs)));
}

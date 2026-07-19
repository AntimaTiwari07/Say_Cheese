import 'package:flutter/material.dart';
import 'app.dart';
import 'services/app_config.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.load();
  runApp(const SayCheeseApp());
}

import 'dart:async';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:material_ui/material_ui.dart';
import 'app.dart';
import 'core/constants/api_constants.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Warm up liquid glass GPU shaders in the background without blocking startup.
  unawaited(LiquidGlass.precache());

  // A release build without API_BASE_URL would send requests to the device
  // itself; fail immediately instead of shipping a broken app.
  ApiConstants.assertConfiguredForRelease();

  // Bound decoded image memory to keep feed scrolling fluid on mid-range devices.
  PaintingBinding.instance.imageCache
    ..maximumSize = 120
    ..maximumSizeBytes = 80 * 1024 * 1024;

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  runApp(const GoGettersApp());
}

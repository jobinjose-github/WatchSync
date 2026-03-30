import 'dart:async';

import 'package:flutter/material.dart';

import 'app/watch_sync_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WatchSyncApp());
}

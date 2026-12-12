import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'features/sync/mesh_bridge.dart';

void main() {
  runApp(const ProviderScope(child: ConnectedReliefApp()));
  // Restores the Bluetooth mesh role and resumes relaying a pending SOS.
  unawaited(MeshBridge.instance.resume());
}

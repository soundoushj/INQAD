import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';

void main() => runApp(const ConnectedReliefApp());

class ConnectedReliefApp extends StatelessWidget {
  const ConnectedReliefApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Connected Relief',
      theme: ThemeData(colorSchemeSeed: Colors.red, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

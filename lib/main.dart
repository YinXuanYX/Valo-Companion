import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/shell.dart';

void main() => runApp(const ProviderScope(child: ValoApp()));

class ValoApp extends StatelessWidget {
  const ValoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Valo Companion',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF4655), brightness: Brightness.dark),
      ),
      home: const Shell(),
    );
  }
}

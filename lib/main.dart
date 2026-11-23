import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/shell.dart';
import 'catalog/providers.dart';
import 'catalog/store.dart';
import 'platform.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 20)));
  final store = CatalogStore(Directory('${await filesDir()}/catalog'), dio);
  runApp(ProviderScope(
    overrides: [catalogStoreProvider.overrideWithValue(store)],
    child: const ValoApp(),
  ));
}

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

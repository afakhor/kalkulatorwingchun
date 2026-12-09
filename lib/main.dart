import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'core/theme.dart';
import 'core/router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  runApp(const ProviderScope(child: PoKalkulatorApp()));
}

class PoKalkulatorApp extends ConsumerWidget {
  const PoKalkulatorApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'BSKRO.WINGCUN',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      // FIX TEMA: selalu pakai tema TERANG, walau HP sedang Mode Gelap.
      // Warna tombol & latar di aplikasi ini ditulis manual (terang),
      // jadi kalau ikut Mode Gelap, tulisannya berubah putih dan tabrakan.
      themeMode: ThemeMode.light,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}

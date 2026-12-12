import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ui/theme.dart';
import 'ui/wizard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: NeonColors.bg,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: NeonColors.surface,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  final rawCfg = await rootBundle.loadString('assets/config.json');
  final baseCfg = jsonDecode(rawCfg) as Map<String, dynamic>;

  runApp(NeonSniperApp(baseCfg: baseCfg));
}

class NeonSniperApp extends StatelessWidget {
  final Map<String, dynamic> baseCfg;

  const NeonSniperApp({super.key, required this.baseCfg});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'N3ON SNIPER',
      debugShowCheckedModeBanner: false,
      theme: buildNeonTheme(),
      home: WizardScreen(baseCfg: baseCfg),
    );
  }
}

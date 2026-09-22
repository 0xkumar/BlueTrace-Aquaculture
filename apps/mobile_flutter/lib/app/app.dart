import 'package:flutter/material.dart';
import 'router.dart';
import 'theme.dart';

class AquaLedgerApp extends StatelessWidget {
  const AquaLedgerApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp.router(
    debugShowCheckedModeBanner: false,
    title: 'BlueTrace',
    theme: AquaTheme.light,
    routerConfig: appRouter,
  );
}

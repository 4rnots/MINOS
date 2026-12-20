import 'package:material_ui/material_ui.dart';

import 'router.dart';

class MinosApp extends StatelessWidget {
  const MinosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'MINOS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF276561)),
        useMaterial3: true,
      ),
      routerConfig: appRouter,
    );
  }
}

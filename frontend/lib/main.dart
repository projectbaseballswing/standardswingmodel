import 'package:flutter/material.dart';

import 'data/session.dart';
import 'router.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 저장된 로그인을 먼저 복원해, 토큰이 유효하면 로그인 화면을 건너뛴다.
  Session.instance.store = SecureSessionStore();
  await Session.instance.restore();
  runApp(const SwingAnalysisApp());
}

class SwingAnalysisApp extends StatelessWidget {
  const SwingAnalysisApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Swing Lab',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: router,
    );
  }
}

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'data/local_store.dart';
import 'ui/home_screen.dart';
import 'ui/lock_screen.dart';
import 'ui/setup_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = LocalStore();
  await store.init();
  final state = AppState(store);
  await state.init();
  runApp(RenqingApp(state: state));
}

class RenqingApp extends StatelessWidget {
  final AppState state;

  const RenqingApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: '人情簿',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const <Locale>[Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const _RootGate(),
      ),
    );
  }
}

class _RootGate extends StatelessWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    switch (app.phase) {
      case AppPhase.loading:
        return const Scaffold(
          body: Center(child: CircularProgressIndicator(color: AppColors.red)),
        );
      case AppPhase.setup:
        return const SetupScreen();
      case AppPhase.locked:
        return const LockScreen();
      case AppPhase.ready:
        return const HomeScreen();
    }
  }
}

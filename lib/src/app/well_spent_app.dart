import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app_shell.dart';
import '../features/lock/lock_gate.dart';
import '../features/manage/payment_methods_screen.dart';
import '../features/manage/backup_screen.dart';
import '../features/manage/category_budget_screen.dart';
import '../features/manage/recently_deleted_screen.dart';
import '../features/manage/security_screen.dart';
import '../features/manage/templates_screen.dart';
import 'theme/app_theme.dart';
import '../application/providers.dart';

final _router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (context, state) => const AppShell()),
    GoRoute(
      path: '/manage/category-budget',
      builder: (context, state) => const CategoryBudgetScreen(),
    ),
    GoRoute(
      path: '/manage/payment-methods',
      builder: (context, state) => const PaymentMethodsScreen(),
    ),
    GoRoute(
      path: '/manage/templates',
      builder: (context, state) => const TemplatesScreen(),
    ),
    GoRoute(
      path: '/manage/backup',
      builder: (context, state) => const BackupScreen(),
    ),
    GoRoute(
      path: '/manage/recently-deleted',
      builder: (context, state) => const RecentlyDeletedScreen(),
    ),
    GoRoute(
      path: '/manage/security',
      builder: (context, state) => const SecurityScreen(),
    ),
  ],
);

class WellSpentApp extends ConsumerWidget {
  const WellSpentApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: '잘쓸결심',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('ko', 'KR'), Locale('en', 'US')],
      routerConfig: _router,
      builder: (context, child) =>
          LockGate(child: child ?? const SizedBox.shrink()),
    );
  }
}

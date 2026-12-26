import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../shared/widgets/category_icon_badge.dart';
import '../onboarding/onboarding_screen.dart';

// Keep in sync with pubspec.yaml (version: 1.0.0+22).
const _version = '잘쓸결심 1.0.0 (22)';

final _autoBackupProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(settingsStoreProvider).getAutoBackupEnabled(),
);

final _lockStatusProvider = FutureProvider.autoDispose((ref) async {
  final settings = ref.watch(settingsStoreProvider);
  final pin = await ref.watch(lockServiceProvider).hasPin();
  return (
    pin: pin,
    biometric: pin && await settings.getBiometricUnlockEnabled(),
  );
});

class ManageScreen extends ConsumerStatefulWidget {
  const ManageScreen({super.key, this.visible = true});
  final bool visible;

  @override
  ConsumerState<ManageScreen> createState() => _ManageScreenState();
}

class _ManageScreenState extends ConsumerState<ManageScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void didUpdateWidget(ManageScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !oldWidget.visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted || !widget.visible) return;
    ref.invalidate(lastBackupAtProvider);
    ref.invalidate(_autoBackupProvider);
    ref.invalidate(_lockStatusProvider);
  }

  Future<void> _openSettings(String route) async {
    await context.push<void>(route);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final categories = ref.watch(categoriesProvider).asData?.value;
    final alerts = ref.watch(budgetAlertsEnabledProvider).value == true;
    final count = categories?.where((item) => item.alertsEnabled).length;
    final backup = ref.watch(lastBackupAtProvider);
    final date = backup.value?.toLocal();
    final auto = ref.watch(_autoBackupProvider).value;
    final ready = backup.hasValue && auto != null;
    final history = date == null
        ? '아직 백업한 적이 없어요'
        : '마지막 백업 ${date.month}/${date.day}';
    final lock = ref.watch(_lockStatusProvider).value;
    final neutral = colors.onSurface.withValues(alpha: 0.75);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 144),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('관리', style: theme.textTheme.headlineMedium),
          _Group('예산과 기록', [
            _ManageTile(
              icon: Icons.category_outlined,
              title: '카테고리와 예산',
              value: categories == null ? null : '${categories.length}개',
              subtitle: '예산기간, 카테고리, 금액',
              onTap: () => context.push('/manage/category-budget'),
            ),
            _ManageTile(
              icon: Icons.account_balance_outlined,
              title: '결제수단',
              subtitle: '내가 쓰는 결제수단 이름 관리',
              onTap: () => context.push('/manage/payment-methods'),
            ),
            _ManageTile(
              icon: Icons.bookmarks_outlined,
              title: '빠른 기록 템플릿',
              subtitle: '자주 쓰는 지출 저장',
              onTap: () => context.push('/manage/templates'),
            ),
            _ManageTile(
              icon: Icons.restore_from_trash_outlined,
              title: '최근 삭제한 내역',
              subtitle: '삭제한 내역을 다시 복원할 수 있어요',
              onTap: () => context.push('/manage/recently-deleted'),
            ),
          ]),
          _Group('알림', [
            _BudgetAlertsTile(visible: widget.visible),
            if (alerts)
              _ManageTile(
                icon: Icons.tune,
                tone: _Tone.alert,
                title: '카테고리별 알림',
                subtitle: '카테고리마다 따로 설정',
                value: categories == null
                    ? null
                    : '${categories.length}개 중 $count개',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const _CategoryAlertsScreen(),
                  ),
                ),
              ),
          ]),
          _Group('데이터와 보안', [
            _ManageTile(
              icon: Icons.cloud_outlined,
              tone: _Tone.security,
              title: '백업과 내보내기',
              subtitle: ready
                  ? '$history · 자동 백업 ${auto ? "켜짐" : "꺼짐"}'
                  : 'JSON 복원, CSV 내보내기',
              value: ready ? (date == null ? '미설정' : '정상') : null,
              active: date != null,
              onTap: () => _openSettings('/manage/backup'),
            ),
            _ManageTile(
              icon: Icons.lock_outline,
              tone: _Tone.security,
              title: '앱 잠금',
              subtitle: lock == null
                  ? '숫자 PIN 설정'
                  : lock.pin
                  ? 'PIN 사용 중 · 지문으로 열기 ${lock.biometric ? "켜짐" : "꺼짐"}'
                  : '사용 안 함',
              value: lock == null
                  ? null
                  : lock.pin
                  ? '켜짐'
                  : '꺼짐',
              active: lock?.pin,
              onTap: () => _openSettings('/manage/security'),
            ),
          ]),
          _Group('화면과 안내', [
            const _ThemeModeTile(),
            _ManageTile(
              icon: Icons.school_outlined,
              tone: _Tone.display,
              title: '온보딩 다시 보기',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (routeContext) => OnboardingScreen(
                    replay: true,
                    onFinished: () => Navigator.pop(routeContext),
                  ),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 24),
          Text(
            _version,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: neutral),
          ),
        ],
      ),
    );
  }
}

class _BudgetAlertsTile extends ConsumerStatefulWidget {
  const _BudgetAlertsTile({required this.visible});

  final bool visible;

  @override
  ConsumerState<_BudgetAlertsTile> createState() => _BudgetAlertsTileState();
}

class _BudgetAlertsTileState extends ConsumerState<_BudgetAlertsTile> {
  late final AppLifecycleListener _lifecycle;
  Future<bool>? _permission;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshPermission);
    if (widget.visible) _refreshPermission();
  }

  @override
  void didUpdateWidget(covariant _BudgetAlertsTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !oldWidget.visible) _refreshPermission();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refreshPermission() {
    if (!widget.visible) return;
    setState(() {
      _permission = ref.read(notificationServiceProvider).hasPermission();
    });
  }

  Future<void> _setEnabled(bool enabled) async {
    setState(() => _busy = true);
    try {
      await ref.read(settingsStoreProvider).setBudgetAlertsEnabled(enabled);
      if (!mounted) return;
      ref.invalidate(budgetAlertsEnabledProvider);
      if (enabled) {
        await ref.read(notificationServiceProvider).requestPermission();
      }
    } catch (_) {
      if (mounted) _showError('예산 알림 설정을 변경하지 못했어요.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _refreshPermission();
      }
    }
  }

  Future<void> _openSettings() async {
    try {
      await ref.read(notificationServiceProvider).openNotificationSettings();
    } catch (_) {
      if (mounted) _showError('휴대전화 설정에서 이 앱의 알림을 켜 주세요.');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(budgetAlertsEnabledProvider);
    return FutureBuilder<bool>(
      future: _permission,
      builder: (context, permission) {
        final needsPermission =
            enabled.value == true &&
            (permission.hasError || permission.data == false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SwitchListTile(
              secondary: const _Badge(
                Icons.notifications_outlined,
                _Tone.alert,
              ),
              title: const Text('예산 알림'),
              subtitle: Text(
                needsPermission ? '알림 권한이 꺼져 있어요' : '50% · 80% · 100%에 알려드려요',
              ),
              value: enabled.value ?? false,
              onChanged: _busy || !enabled.hasValue ? null : _setEnabled,
            ),
            if (needsPermission &&
                ref
                    .watch(notificationServiceProvider)
                    .canOpenNotificationSettings)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: TextButton(
                  onPressed: _busy ? null : _openSettings,
                  child: const Text('설정 열기'),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CategoryAlertsScreen extends ConsumerStatefulWidget {
  const _CategoryAlertsScreen();

  @override
  ConsumerState<_CategoryAlertsScreen> createState() =>
      _CategoryAlertsScreenState();
}

class _CategoryAlertsScreenState extends ConsumerState<_CategoryAlertsScreen> {
  bool _saving = false;

  Future<void> _setEnabled(bool enabled, {int? categoryId}) async {
    setState(() => _saving = true);
    try {
      await ref
          .read(financeRepositoryProvider)
          .setCategoryAlertsEnabled(enabled, categoryId: categoryId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('카테고리별 알림 설정을 변경하지 못했어요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('카테고리별 알림')),
      body: categories.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(categoriesProvider),
            child: const Text('다시 시도'),
          ),
        ),
        data: (items) => ListView(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed:
                        _saving || items.every((item) => item.alertsEnabled)
                        ? null
                        : () => _setEnabled(true),
                    child: const Text('모두 켜기'),
                  ),
                  TextButton(
                    onPressed:
                        _saving || items.every((item) => !item.alertsEnabled)
                        ? null
                        : () => _setEnabled(false),
                    child: const Text('모두 끄기'),
                  ),
                ],
              ),
            ),
            for (final category in items)
              SwitchListTile(
                secondary: CategoryIconBadge(
                  name: category.name,
                  colorHex: category.colorHex,
                  size: 28,
                ),
                title: Text(category.name),
                value: category.alertsEnabled,
                onChanged: _saving
                    ? null
                    : (value) => _setEnabled(value, categoryId: category.id),
              ),
          ],
        ),
      ),
    );
  }
}

class _ThemeModeTile extends ConsumerWidget {
  const _ThemeModeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return _ManageTile(
      icon: _themeModeIcon(mode),
      tone: _Tone.display,
      title: '화면 모드',
      value: _themeModeLabel(mode),
      onTap: () => _showThemeModeSheet(context, ref, mode),
    );
  }

  Future<void> _showThemeModeSheet(
    BuildContext context,
    WidgetRef ref,
    ThemeMode selectedMode,
  ) async {
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Text(
                  '화면 모드',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final mode in ThemeMode.values)
                ListTile(
                  leading: Icon(_themeModeIcon(mode)),
                  title: Text(_themeModeLabel(mode)),
                  subtitle: mode == ThemeMode.system
                      ? const Text('휴대전화의 밝기 설정을 따라요')
                      : null,
                  trailing: selectedMode == mode
                      ? const Icon(Icons.check_rounded)
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onTap: () => Navigator.pop(context, mode),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) {
      await ref.read(themeModeProvider.notifier).setMode(selected);
    }
  }
}

String _themeModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => '시스템 설정',
  ThemeMode.light => '라이트 모드',
  ThemeMode.dark => '다크 모드',
};

IconData _themeModeIcon(ThemeMode mode) => switch (mode) {
  ThemeMode.system => Icons.brightness_auto_outlined,
  ThemeMode.light => Icons.light_mode_outlined,
  ThemeMode.dark => Icons.dark_mode_outlined,
};

class _Group extends StatelessWidget {
  const _Group(this.label, this.rows);
  final String label;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: Column(
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0)
                  Divider(indent: 64, height: 1, color: colors.outlineVariant),
                row,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

enum _Tone { budget, alert, security, display }

class _Badge extends StatelessWidget {
  const _Badge(this.icon, this.tone);
  final IconData icon;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = switch (tone) {
      _Tone.budget => (colors.secondaryContainer, colors.secondary),
      _Tone.alert => (colors.primary, colors.onPrimary),
      _Tone.security => (colors.secondary, colors.onSecondary),
      _Tone.display => (
        colors.onSurface.withValues(alpha: 0.08),
        colors.onSurface.withValues(alpha: 0.75),
      ),
    };
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 21, color: foreground),
    );
  }
}

class _ManageTile extends StatelessWidget {
  const _ManageTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.active,
    this.tone = _Tone.budget,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final bool? active;
  final _Tone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final positive = active == true;
    final detail = Text(
      value ?? '',
      style: theme.textTheme.labelMedium?.copyWith(
        color: positive ? colors.onPrimary : colors.onSurfaceVariant,
      ),
    );
    final status = active == null
        ? detail
        : DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: positive
                  ? colors.primary
                  : colors.onSurface.withValues(alpha: 0.09),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: detail,
            ),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < MediaQuery.textScalerOf(context).scale(320);
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
          minTileHeight: 68,
          leading: _Badge(icon, tone),
          title: Text(title),
          subtitle: stacked && value != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (subtitle != null) Text(subtitle!),
                    const SizedBox(height: 4),
                    status,
                  ],
                )
              : subtitle == null
              ? null
              : Text(subtitle!),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!stacked && value != null) status,
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: onTap,
        );
      },
    );
  }
}

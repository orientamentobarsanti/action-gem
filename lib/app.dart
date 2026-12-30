import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/layout/adaptive_scaffold.dart';
import 'core/storage/secure_secrets_store.dart';
import 'core/theme/app_theme.dart';
import 'features/commit_review/presentation/commit_review_drawer.dart';
import 'features/fix_chat/presentation/fix_chat_panel.dart';
import 'features/github_repo/presentation/repo_explorer_view.dart';
import 'features/settings/presentation/settings_page.dart';

final secureSecretsStoreProvider = Provider<SecureSecretsStore>((ref) {
  return SecureSecretsStore();
});

class SelectedTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void set(int value) => state = value;
}

final selectedTabProvider =
    NotifierProvider<SelectedTabNotifier, int>(SelectedTabNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void set(ThemeMode value) => state = value;
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ActionGemApp extends ConsumerWidget {
  const ActionGemApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedIndex = ref.watch(selectedTabProvider);
    final themeMode = ref.watch(themeModeProvider);
    final pendingChangesCount = ref.watch(
      commitReviewControllerProvider.select((s) => s.selectedCount),
    );

    final navItems = <AdaptiveNavItem>[
      AdaptiveNavItem(
        label: 'Repo',
        icon: Icons.account_tree_outlined,
        selectedIcon: Icons.account_tree,
        builder: (_) => const RepoExplorerView(),
      ),
      AdaptiveNavItem(
        label: 'Fix Chat',
        icon: Icons.chat_bubble_outline,
        selectedIcon: Icons.chat_bubble,
        builder: (_) => FixChatPanel(
          onOpenCommitReview: () =>
              ref.read(selectedTabProvider.notifier).set(2),
        ),
      ),
      AdaptiveNavItem(
        label: pendingChangesCount > 0
            ? 'Commit ($pendingChangesCount)'
            : 'Commit',
        icon: Icons.publish_outlined,
        selectedIcon: Icons.publish,
        builder: (_) => const CommitReviewDrawer(),
      ),
      AdaptiveNavItem(
        label: 'Impostazioni',
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
        builder: (_) => const SettingsPage(),
      ),
    ];

    return MaterialApp(
      title: 'Action Gem',
      debugShowCheckedModeBanner: false,
      theme: ActionGemTheme.light(),
      darkTheme: ActionGemTheme.dark(),
      themeMode: themeMode,
      home: AdaptiveScaffold(
        title: 'Action Gem',
        items: navItems,
        selectedIndex: selectedIndex,
        onSelectIndex: (idx) => ref.read(selectedTabProvider.notifier).set(idx),
        trailingFooter: const Icon(Icons.devices, size: 20),
      ),
    );
  }
}

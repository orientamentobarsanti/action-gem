import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/layout/adaptive_scaffold.dart';
import 'core/storage/secure_secrets_store.dart';
import 'core/theme/app_theme.dart';
import 'features/commit_review/presentation/commit_review_drawer.dart';
import 'features/editor/presentation/editor_page.dart';
import 'features/fix_chat/presentation/fix_chat_panel.dart';
import 'features/github_repo/presentation/repo_explorer_view.dart';
import 'features/settings/presentation/settings_page.dart';

final secureSecretsStoreProvider = Provider<SecureSecretsStore>((ref) {
  return SecureSecretsStore();
});

class AppTabIndex {
  const AppTabIndex._();

  static const int repo = 0;
  static const int editor = 1;
  static const int fixChat = 2;
  static const int commit = 3;
  static const int settings = 4;
}

class SelectedTabNotifier extends Notifier<int> {
  @override
  int build() => AppTabIndex.repo;

  void set(int value) {
    final previous = state;
    if (previous == AppTabIndex.repo && value != AppTabIndex.repo) {
      ref.read(repoExplorerControllerProvider.notifier).clearBranchBanner();
    }
    state = value;
  }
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
      commitReviewControllerProvider.select((s) => s.changes.length),
    );

    final navItems = <AdaptiveNavItem>[
      AdaptiveNavItem(
        label: 'Repo',
        icon: Icons.account_tree_outlined,
        selectedIcon: Icons.account_tree,
        builder: (_) => const RepoExplorerView(),
      ),
      AdaptiveNavItem(
        label: 'Editor',
        icon: Icons.edit_note_outlined,
        selectedIcon: Icons.edit_note,
        builder: (_) => const EditorPage(),
      ),
      AdaptiveNavItem(
        label: 'Fix Chat',
        icon: Icons.chat_bubble_outline,
        selectedIcon: Icons.chat_bubble,
        builder: (_) => FixChatPanel(
          onOpenCommitReview: () =>
              ref.read(selectedTabProvider.notifier).set(AppTabIndex.commit),
        ),
      ),
      AdaptiveNavItem(
        label: 'Commit',
        icon: Icons.publish_outlined,
        selectedIcon: Icons.publish,
        badgeCount: pendingChangesCount,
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

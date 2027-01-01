import 'package:flutter/material.dart';

class AdaptiveNavItem {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int? badgeCount;
  final WidgetBuilder builder;

  const AdaptiveNavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.badgeCount,
    required this.builder,
  });

  Widget _buildIcon(IconData iconData) {
    final count = badgeCount;
    final iconWidget = Icon(iconData);
    if (count == null || count <= 0) return iconWidget;
    return Badge(
      label: Text(count > 99 ? '99+' : '$count'),
      child: iconWidget,
    );
  }
}

class AdaptiveScaffold extends StatelessWidget {
  final String title;
  final List<AdaptiveNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;
  final List<Widget>? actions;
  final Widget? trailingFooter;

  const AdaptiveScaffold({
    super.key,
    required this.title,
    required this.items,
    required this.selectedIndex,
    required this.onSelectIndex,
    this.actions,
    this.trailingFooter,
  });

  static const double desktopBreakpoint = 900;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktopOrWide = width >= desktopBreakpoint;
    final currentPage = items[selectedIndex].builder(context);

    if (isDesktopOrWide) {
      return Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: actions,
        ),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: selectedIndex,
              onDestinationSelected: onSelectIndex,
              labelType: NavigationRailLabelType.all,
              destinations: items
                  .map(
                    (item) => NavigationRailDestination(
                      icon: item._buildIcon(item.icon),
                      selectedIcon: item._buildIcon(item.selectedIcon),
                      label: Text(item.label),
                    ),
                  )
                  .toList(),
              trailing: trailingFooter == null
                  ? null
                  : Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: trailingFooter,
                        ),
                      ),
                    ),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: currentPage),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: actions,
      ),
      body: currentPage,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelectIndex,
        destinations: items
            .map(
              (item) => NavigationDestination(
                icon: item._buildIcon(item.icon),
                selectedIcon: item._buildIcon(item.selectedIcon),
                label: item.label,
              ),
            )
            .toList(),
      ),
    );
  }
}

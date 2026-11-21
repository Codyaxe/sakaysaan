import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_strings.dart';
import 'core/providers/app_providers.dart';
import 'core/theme/app_theme.dart';
import 'features/bookmarks/bookmarks_screen.dart';
import 'features/explore/explore_screen.dart';
import 'features/settings/settings_screen.dart';

class SakaySaanApp extends ConsumerWidget {
  const SakaySaanApp({super.key});

  static const PageTransitionsTheme _pageTransitions = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: _SakaySaanPageTransitionsBuilder(),
      TargetPlatform.iOS: _SakaySaanPageTransitionsBuilder(),
      TargetPlatform.windows: _SakaySaanPageTransitionsBuilder(),
      TargetPlatform.macOS: _SakaySaanPageTransitionsBuilder(),
      TargetPlatform.linux: _SakaySaanPageTransitionsBuilder(),
    },
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: AppStrings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light.copyWith(pageTransitionsTheme: _pageTransitions),
      darkTheme: AppTheme.dark.copyWith(pageTransitionsTheme: _pageTransitions),
      themeMode: themeMode,
      home: const HomeShell(),
    );
  }
}

class _SakaySaanPageTransitionsBuilder extends PageTransitionsBuilder {
  const _SakaySaanPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    if (reduceMotion) {
      return FadeTransition(opacity: curved, child: child);
    }

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.06, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with SingleTickerProviderStateMixin {
  static const _screens = <Widget>[
    ExploreScreen(),
    BookmarksScreen(),
    SettingsScreen(),
  ];

  late final AnimationController _tabFadeController;
  int _lastIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabFadeController = AnimationController(
      vsync: this,
      duration: kThemeAnimationDuration,
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _tabFadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex =
        ref.watch(selectedTabProvider).clamp(0, _screens.length - 1);
    if (selectedIndex != _lastIndex) {
      _lastIndex = selectedIndex;
      _tabFadeController.forward(from: 0.0);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final footerBg = isDark ? AppColors.darkBackground : AppColors.background;
    final borderColor = isDark ? AppColors.darkStroke : AppColors.stroke;
    final inactiveColor =
        isDark ? AppColors.darkDimmerText : AppColors.textSecondary65;

    return Scaffold(
      backgroundColor: footerBg,
      body: FadeTransition(
        opacity: CurvedAnimation(
          parent: _tabFadeController,
          curve: Curves.easeOutCubic,
        ),
        child: IndexedStack(
          index: selectedIndex,
          children: _screens,
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: footerBg,
          border: Border(top: BorderSide(color: borderColor)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 78,
            child: Row(
              children: [
                _NavTabItem(
                  label: 'Explore',
                  icon: Icons.explore_outlined,
                  selectedIcon: Icons.explore_outlined,
                  selected: selectedIndex == 0,
                  inactiveColor: inactiveColor,
                  onTap: () =>
                      ref.read(selectedTabProvider.notifier).setTab(0),
                ),
                _NavTabItem(
                  label: 'Bookmarks',
                  icon: Icons.bookmark_outline_rounded,
                  selectedIcon: Icons.bookmark_outline_rounded,
                  selected: selectedIndex == 1,
                  inactiveColor: inactiveColor,
                  onTap: () =>
                      ref.read(selectedTabProvider.notifier).setTab(1),
                ),
                _NavTabItem(
                  label: 'Settings',
                  icon: Icons.settings_outlined,
                  selectedIcon: Icons.settings_outlined,
                  selected: selectedIndex == 2,
                  inactiveColor: inactiveColor,
                  onTap: () =>
                      ref.read(selectedTabProvider.notifier).setTab(2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  const _NavTabItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.inactiveColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : inactiveColor;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? selectedIcon : icon, size: 30, color: color),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                height: 20 / 14,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

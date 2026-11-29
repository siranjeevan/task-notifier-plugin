import 'package:flutter/material.dart';
import 'providers/notifier_provider.dart';
import 'screens/dashboard_screen.dart';
import 'screens/diagnostics_screen.dart';
import 'screens/history_screen.dart';
import 'screens/settings_screen.dart';
import 'services/native_bridge.dart';
import 'theme/app_theme.dart';
import 'widgets/sidebar_nav.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = NotifierController(MethodChannelNotifierBridge());
  controller.initialize();
  runApp(AntigravityNotifierApp(controller: controller));
}

class AntigravityNotifierApp extends StatelessWidget {
  const AntigravityNotifierApp({
    super.key,
    required this.controller,
  });

  final NotifierController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Antigravity Task Notifier',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: NotifierShell(controller: controller),
    );
  }
}

class NotifierShell extends StatelessWidget {
  const NotifierShell({
    super.key,
    required this.controller,
  });

  final NotifierController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Scaffold(
          body: Row(
            children: [
              SidebarNav(
                activeSection: controller.activeSection,
                snapshot: controller.snapshot,
                onSelectSection: controller.setActiveSection,
              ),
              Expanded(
                child: Column(
                  children: [
                    if (controller.statusBanner != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
                        decoration: const BoxDecoration(
                          color: AppColors.bgElevated,
                          border: Border(
                            bottom: BorderSide(color: AppColors.borderSubtle),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded,
                                size: 15, color: AppColors.violetSoft),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                controller.statusBanner!,
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                              ),
                            ),
                            IconButton(
                              onPressed: controller.clearBanner,
                              icon: const Icon(Icons.close_rounded, size: 15),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        child: switch (controller.activeSection) {
                          AppSection.dashboard => DashboardScreen(
                              key: const ValueKey('dashboard'),
                              controller: controller,
                            ),
                          AppSection.history => HistoryScreen(
                              key: const ValueKey('history'),
                              controller: controller,
                            ),
                          AppSection.settings => SettingsScreen(
                              key: const ValueKey('settings'),
                              controller: controller,
                            ),
                          AppSection.diagnostics => DiagnosticsScreen(
                              key: const ValueKey('diagnostics'),
                              controller: controller,
                            ),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

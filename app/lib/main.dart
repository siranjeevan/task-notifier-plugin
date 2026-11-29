import 'package:flutter/material.dart';
import 'providers/notifier_provider.dart';
import 'screens/home_screen.dart';
import 'services/native_bridge.dart';
import 'theme/app_theme.dart';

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
          body: Column(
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
                      const Icon(Icons.info_outline_rounded, size: 15, color: AppColors.violetSoft),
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
                child: HomeScreen(controller: controller),
              ),
            ],
          ),
        );
      },
    );
  }
}

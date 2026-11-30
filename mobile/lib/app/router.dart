import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/features/camera/camera_page.dart';
import 'package:geocheck/features/camera/photo_draft_controller.dart';
import 'package:geocheck/features/camera/photo_preview_page.dart';
import 'package:geocheck/features/dashboard/dashboard_page.dart';
import 'package:geocheck/features/history/history_detail_page.dart';
import 'package:geocheck/features/history/history_page.dart';
import 'package:geocheck/features/laboratory/lab_page.dart';
import 'package:geocheck/features/report/report_page.dart';
import 'package:geocheck/features/settings/server_settings_page.dart';
import 'package:geocheck/features/settings/settings_page.dart';
import 'package:go_router/go_router.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const DashboardPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/lab',
                builder: (context, state) => const LabPage(),
                routes: [
                  GoRoute(
                    path: 'result/:id',
                    builder: (context, state) =>
                        ReportPage(experimentId: state.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/camera',
                builder: (context, state) => const CameraPage(),
                routes: [
                  GoRoute(
                    path: 'preview',
                    redirect: (context, state) {
                      // A preview without an in-memory draft must not exist.
                      if (ref.read(photoDraftControllerProvider) == null) {
                        return '/camera';
                      }
                      return null;
                    },
                    builder: (context, state) => const PhotoPreviewPage(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/history',
                builder: (context, state) => const HistoryPage(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (context, state) => HistoryDetailPage(
                      experimentId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsPage(),
      ),
      GoRoute(
        path: '/settings/server',
        builder: (context, state) => const ServerSettingsPage(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

final class AppShell extends StatelessWidget {
  const AppShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (index) {
          shell.goBranch(index, initialLocation: index == shell.currentIndex);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.science_outlined),
            selectedIcon: Icon(Icons.science),
            label: '实验',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_camera_outlined),
            selectedIcon: Icon(Icons.photo_camera),
            label: '相机',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: '记录',
          ),
        ],
      ),
    );
  }
}

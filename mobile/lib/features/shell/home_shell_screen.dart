import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_tokens.dart';
import '../alerts/alerts_controller.dart';
import '../alerts/alerts_tab_screen.dart';
import '../auth/auth_controller.dart';
import '../cleanups/cleanups_controller.dart';
import '../cleanups/cleanups_tab_screen.dart';
import '../cleanups/ngo_actions_sheet.dart';
import '../map/map_controller.dart';
import '../map/map_tab_screen.dart';
import '../profile/profile_controller.dart';
import '../profile/profile_dashboard_controller.dart';
import '../profile/profile_screen.dart';
import '../report/report_controller.dart';
import '../report/report_tab_screen.dart';

/// Authenticated 5-destination shell (`Map`, `Report`, `Cleanups`, `Alerts`, `Profile`).
class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({
    super.key,
    required this.authController,
    required this.profileController,
    this.dashboardController,
    this.reportController,
    this.mapController,
    this.cleanupsController,
    this.alertsController,
    this.mapTileUrlTemplate = AppConfig.defaultMapTileUrlTemplate,
  });

  final AuthController authController;
  final ProfileController profileController;
  final ProfileDashboardController? dashboardController;
  final ReportController? reportController;
  final MapController? mapController;
  final CleanupsController? cleanupsController;
  final AlertsController? alertsController;
  final String mapTileUrlTemplate;

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  late int _selectedIndex;

  static const _titles = ['Map', 'Report', 'Cleanups', 'Alerts', 'Profile'];

  @override
  void initState() {
    super.initState();
    _selectedIndex = (widget.reportController?.hasRecoveredDraft ?? false)
        ? 1
        : 0;
    final mapCtrl = widget.mapController;
    if (mapCtrl != null && !mapCtrl.hasInitializedLocation) {
      mapCtrl.initialize();
    }
    widget.cleanupsController?.initialize();
    widget.alertsController?.initialize();
    widget.dashboardController?.initialize();
  }

  @override
  Widget build(BuildContext context) {
    final cleanupsCtrl = widget.cleanupsController;
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_selectedIndex]),
        actions: [
          if (_selectedIndex == 2 && cleanupsCtrl != null)
            IconButton(
              key: const Key('appbar_ngo_actions_button'),
              tooltip: 'NGO / Reviewer Actions',
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () => showNgoActionsSheet(
                context: context,
                controller: cleanupsCtrl,
              ),
            ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          if (widget.mapController != null)
            MapTabScreen(
              controller: widget.mapController!,
              tileUrlTemplate: widget.mapTileUrlTemplate,
            )
          else
            const _PlaceholderTab(
              icon: Icons.map_outlined,
              title: 'Environmental Risk Map',
              description:
                  'Live community hazard markers and inferred risk zones will appear here in TASK-008.',
            ),
          if (widget.reportController != null)
            ReportTabScreen(
              controller: widget.reportController!,
              dashboardController: widget.dashboardController,
            )
          else
            const _PlaceholderTab(
              icon: Icons.add_a_photo_outlined,
              title: 'Capture Hazard Report',
              description:
                  'In-app camera capture and AI observation review will appear here in TASK-007.',
            ),
          if (widget.cleanupsController != null)
            CleanupsTabScreen(
              controller: widget.cleanupsController!,
              dashboardController: widget.dashboardController,
            )
          else
            const _PlaceholderTab(
              icon: Icons.volunteer_activism_outlined,
              title: 'Community Cleanups',
              description:
                  'NGO-led verified cleanup projects and volunteer shifts appear here.',
            ),
          if (widget.alertsController != null)
            AlertsTabScreen(controller: widget.alertsController!)
          else
            const _PlaceholderTab(
              icon: Icons.notifications_outlined,
              title: 'Local Alerts',
              description:
                  'Your opt-in neighborhood environmental alerts and preferences will appear here in TASK-008.',
            ),
          ProfileScreen(
            profileController: widget.profileController,
            authController: widget.authController,
            dashboardController: widget.dashboardController,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'Map',
          ),
          const NavigationDestination(
            icon: Icon(Icons.add_a_photo_outlined),
            selectedIcon: Icon(Icons.add_a_photo),
            label: 'Report',
          ),
          const NavigationDestination(
            icon: Icon(Icons.volunteer_activism_outlined),
            selectedIcon: Icon(Icons.volunteer_activism),
            label: 'Cleanups',
          ),
          NavigationDestination(
            icon: _AlertsNavIcon(
              alertsController: widget.alertsController,
              selected: false,
            ),
            selectedIcon: _AlertsNavIcon(
              alertsController: widget.alertsController,
              selected: true,
            ),
            label: 'Alerts',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class _AlertsNavIcon extends StatelessWidget {
  const _AlertsNavIcon({
    required this.alertsController,
    required this.selected,
  });

  final AlertsController? alertsController;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      selected ? Icons.notifications : Icons.notifications_outlined,
    );
    final ctrl = alertsController;
    if (ctrl == null) return icon;

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final count = ctrl.unreadCount;
        return Badge.count(
          key: Key(
            selected ? 'alerts_nav_badge_selected' : 'alerts_nav_badge',
          ),
          count: count,
          isLabelVisible: count > 0,
          child: icon,
        );
      },
    );
  }
}

class _PlaceholderTab extends StatelessWidget {
  const _PlaceholderTab({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.maxContentWidth,
            ),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(AppRadii.input),
                      ),
                      child: Icon(icon, color: colors.primaryAccent, size: 24),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      title,
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      description,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

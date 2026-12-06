import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../auth/auth_controller.dart';
import '../profile/profile_controller.dart';
import '../profile/profile_screen.dart';

/// Authenticated 4-destination shell (`Map`, `Report`, `Alerts`, `Profile`).
class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({
    super.key,
    required this.authController,
    required this.profileController,
  });

  final AuthController authController;
  final ProfileController profileController;

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  int _selectedIndex = 0;

  static const _titles = ['Map', 'Report', 'Alerts', 'Profile'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_selectedIndex])),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          const _PlaceholderTab(
            icon: Icons.map_outlined,
            title: 'Environmental Risk Map',
            description:
                'Live community hazard markers and inferred risk zones will appear here in TASK-008.',
          ),
          const _PlaceholderTab(
            icon: Icons.add_a_photo_outlined,
            title: 'Capture Hazard Report',
            description:
                'In-app camera capture and AI observation review will appear here in TASK-007.',
          ),
          const _PlaceholderTab(
            icon: Icons.notifications_outlined,
            title: 'Local Alerts',
            description:
                'Your opt-in neighborhood environmental alerts and preferences will appear here in TASK-008.',
          ),
          ProfileScreen(
            profileController: widget.profileController,
            authController: widget.authController,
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
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_a_photo_outlined),
            selectedIcon: Icon(Icons.add_a_photo),
            label: 'Report',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications),
            label: 'Alerts',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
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

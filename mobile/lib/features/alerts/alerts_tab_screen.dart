import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import '../map/risk_priority.dart';
import '../report/hazard_category.dart';
import 'alerts_controller.dart';

/// In-app proximity alerts inbox and opt-in preferences trigger.
class AlertsTabScreen extends StatelessWidget {
  const AlertsTabScreen({super.key, required this.controller});

  final AlertsController controller;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final unread = controller.unreadCount;
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                border: Border(bottom: BorderSide(color: colors.borderSubtle)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      unread > 0
                          ? '$unread unread ${unread == 1 ? 'alert' : 'alerts'}'
                          : 'All caught up',
                      style: textTheme.titleSmall,
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('alerts_preferences_button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                    onPressed: () => _openPreferencesSheet(context),
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Text('Preferences'),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildBody(context, colors, textTheme)),
          ],
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppColors colors,
    TextTheme textTheme,
  ) {
    if (controller.isLoading && controller.alerts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (controller.errorMessage != null && controller.alerts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined, size: 40, color: colors.errorText),
              const SizedBox(height: AppSpacing.sm),
              Text(
                controller.errorMessage!,
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const Key('alerts_retry_button'),
                onPressed: controller.refresh,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (controller.alerts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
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
                    Icon(
                      Icons.notifications_none_outlined,
                      size: 40,
                      color: colors.onSurfaceMuted,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text('No Alerts Yet', style: textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Enable proximity alerts in Preferences to receive updates when nearby environmental hazards are detected.',
                      style: textTheme.bodySmall?.copyWith(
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
      );
    }

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView.separated(
        itemCount: controller.alerts.length,
        separatorBuilder: (context, index) =>
            Divider(height: 1, thickness: 1, color: colors.borderSubtle),
        itemBuilder: (context, index) {
          final alert = controller.alerts[index];
          return _AlertRow(
            alert: alert,
            onTap: () => controller.markAsRead(alert.id),
          );
        },
      ),
    );
  }

  Future<void> _openPreferencesSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (context) => AlertPreferencesSheet(controller: controller),
    );
  }
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({required this.alert, required this.onTap});

  final AlertItem alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final parsedPriority = _parsePriorityFromText('${alert.title} ${alert.body}');

    return InkWell(
      key: Key('alert_row_${alert.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, right: AppSpacing.sm),
              child: Container(
                key: Key('alert_unread_dot_${alert.id}'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: alert.isUnread ? colors.primary : Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          alert.title,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: alert.isUnread
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        _formatAlertTime(alert.createdAt),
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.hintText,
                        ),
                      ),
                    ],
                  ),
                  if (parsedPriority != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: parsedPriority.fillColor(colors),
                        borderRadius: BorderRadius.circular(AppRadii.badge),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            parsedPriority.icon,
                            size: 14,
                            color: parsedPriority.textColor(colors),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            parsedPriority.label,
                            style: textTheme.labelSmall?.copyWith(
                              color: parsedPriority.textColor(colors),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    alert.body,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Modal bottom sheet for editing opt-in proximity alert preferences.
class AlertPreferencesSheet extends StatefulWidget {
  const AlertPreferencesSheet({super.key, required this.controller});

  final AlertsController controller;

  @override
  State<AlertPreferencesSheet> createState() => _AlertPreferencesSheetState();
}

class _AlertPreferencesSheetState extends State<AlertPreferencesSheet> {
  late bool _alertsEnabled;
  late double _radiusM;
  late Set<String> _categories;
  double? _homeLat;
  double? _homeLng;
  bool _capturingGps = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final prefs = widget.controller.preferences;
    _alertsEnabled = prefs?.alertsEnabled ?? false;
    _radiusM = (prefs?.radiusM ?? 2000).clamp(500, 10000).toDouble();
    _categories = Set<String>.from(prefs?.categories ?? const <String>[]);
    _homeLat = prefs?.homeLocationApprox?.latitude;
    _homeLng = prefs?.homeLocationApprox?.longitude;
  }

  bool get _hasCoordinates => _homeLat != null && _homeLng != null;

  Future<void> _useCurrentGps() async {
    setState(() {
      _capturingGps = true;
      _validationError = null;
    });
    final fix = await widget.controller.captureCurrentLocation();
    if (!mounted) return;
    if (fix == null) {
      setState(() {
        _capturingGps = false;
        _validationError =
            'Unable to capture GPS location. Check location permissions and try again.';
      });
      return;
    }
    setState(() {
      _homeLat = fix.latitude;
      _homeLng = fix.longitude;
      _capturingGps = false;
      _validationError = null;
    });
  }

  void _onToggleEnabled(bool value) {
    if (value && !_hasCoordinates) {
      setState(() {
        _alertsEnabled = false;
        _validationError =
            'Capture your current GPS location first to enable proximity alerts.';
      });
      return;
    }
    setState(() {
      _alertsEnabled = value;
      _validationError = null;
    });
  }

  Future<void> _save() async {
    if (_alertsEnabled && !_hasCoordinates) {
      setState(() {
        _validationError =
            'Capture your current GPS location first to enable proximity alerts.';
      });
      return;
    }
    final ok = await widget.controller.savePreferences(
      alertsEnabled: _alertsEnabled,
      homeLatitude: _homeLat,
      homeLongitude: _homeLng,
      radiusM: _radiusM.round(),
      categories: _categories.toList(growable: false),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _validationError = widget.controller.preferencesError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.lg + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.borderSubtle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text('Alert Preferences', style: textTheme.headlineSmall),
              const SizedBox(height: AppSpacing.sm),
              SwitchListTile(
                key: const Key('alerts_enabled_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable Proximity Alerts'),
                subtitle: const Text(
                  'Receive in-app notifications for risk zones near your area',
                ),
                value: _alertsEnabled,
                onChanged: _onToggleEnabled,
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadii.input),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Home Area (Generalized)', style: textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      _hasCoordinates
                          ? 'Approx. ${_homeLat!.toStringAsFixed(2)}, ${_homeLng!.toStringAsFixed(2)}'
                          : 'No home area set yet',
                      key: const Key('alerts_home_coords_text'),
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    OutlinedButton.icon(
                      key: const Key('alerts_use_gps_button'),
                      onPressed: _capturingGps ? null : _useCurrentGps,
                      icon: _capturingGps
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location, size: 18),
                      label: const Text('Use Current GPS'),
                    ),
                  ],
                ),
              ),
              if (_validationError != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  key: const Key('alerts_preferences_error'),
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: colors.errorFill,
                    borderRadius: BorderRadius.circular(AppRadii.badge),
                  ),
                  child: Text(
                    _validationError!,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.errorText,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Alert Radius', style: textTheme.titleSmall),
                  Text(
                    '${(_radiusM / 1000).toStringAsFixed(1)} km (${_radiusM.round()} m)',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ],
              ),
              Slider(
                key: const Key('alerts_radius_slider'),
                min: 500,
                max: 10000,
                divisions: 19,
                value: _radiusM,
                label: '${_radiusM.round()} m',
                onChanged: (v) => setState(() => _radiusM = v),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('Hazard Categories', style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final cat in HazardCategory.values)
                    FilterChip(
                      key: Key('alerts_pref_cat_${cat.value}'),
                      label: Text(cat.label),
                      selected: _categories.contains(cat.value),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _categories.add(cat.value);
                          } else {
                            _categories.remove(cat.value);
                          }
                        });
                      },
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.badge),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  final saving = widget.controller.isSavingPreferences;
                  return FilledButton(
                    key: const Key('alerts_save_preferences_button'),
                    onPressed: saving ? null : _save,
                    child: saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.onPrimary,
                            ),
                          )
                        : const Text('Save Preferences'),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

RiskPriority? _parsePriorityFromText(String text) {
  final lower = text.toLowerCase();
  if (lower.contains('high')) return RiskPriority.high;
  if (lower.contains('moderate')) return RiskPriority.moderate;
  if (lower.contains('insufficient')) return RiskPriority.insufficientEvidence;
  if (lower.contains('low')) return RiskPriority.low;
  return null;
}

String _formatAlertTime(DateTime dt) {
  final local = dt.toLocal();
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$m/$d $hh:$mm';
}

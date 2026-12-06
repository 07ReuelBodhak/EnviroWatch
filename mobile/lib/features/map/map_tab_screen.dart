import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:latlong2/latlong.dart';

import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import '../report/hazard_category.dart';
import 'hotspot_detail_sheet.dart';
import 'map_controller.dart';
import 'risk_priority.dart';

/// Interactive India-wide environmental risk map using OpenStreetMap tiles.
class MapTabScreen extends StatefulWidget {
  const MapTabScreen({
    super.key,
    required this.controller,
    this.tileUrlTemplate = AppConfig.defaultMapTileUrlTemplate,
    this.tileProvider,
  });

  final MapController controller;
  final String tileUrlTemplate;
  final fm.TileProvider? tileProvider;

  @override
  State<MapTabScreen> createState() => _MapTabScreenState();
}

class _MapTabScreenState extends State<MapTabScreen> {
  final fm.MapController _mapController = fm.MapController();
  bool _mapReady = false;
  bool _movedToInitialLocation = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant MapTabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _mapController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (_mapReady &&
        !_movedToInitialLocation &&
        widget.controller.hasInitializedLocation) {
      _movedToInitialLocation = true;
      _mapController.move(
        widget.controller.initialCenter,
        widget.controller.initialZoom,
      );
      _syncViewportBounds();
    }
  }

  void _syncViewportBounds() {
    if (!_mapReady) return;
    final bounds = _mapController.camera.visibleBounds;
    widget.controller.onViewportChanged(
      minLat: bounds.south,
      minLng: bounds.west,
      maxLat: bounds.north,
      maxLng: bounds.east,
    );
  }

  Future<void> _centerOnUser() async {
    final target = await widget.controller.centerOnUserLocation();
    if (!mounted) return;
    if (target != null) {
      _mapController.move(target, MapController.userZoom);
      _syncViewportBounds();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Location unavailable. Showing India regional map instead.',
          ),
        ),
      );
    }
  }

  void _zoomIn() {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    final stepped = (camera.zoom + 2.0).clamp(3.0, 18.0);
    final nextZoom = widget.controller.requiresZoomIn && stepped < 7.5
        ? 7.5
        : stepped;
    _mapController.move(camera.center, nextZoom);
    _syncViewportBounds();
  }

  void _zoomOut() {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    final nextZoom = (camera.zoom - 1.5).clamp(3.0, 18.0);
    _mapController.move(camera.center, nextZoom);
    _syncViewportBounds();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Column(
          children: [
            _FilterBar(controller: ctrl, colors: colors),
            if (ctrl.isLoading)
              LinearProgressIndicator(
                minHeight: 2,
                color: colors.primary,
                backgroundColor: colors.surfaceSubtle,
              ),
            Expanded(
              child: Stack(
                children: [
                  fm.FlutterMap(
                    mapController: _mapController,
                    options: fm.MapOptions(
                      initialCenter: ctrl.initialCenter,
                      initialZoom: ctrl.initialZoom,
                      minZoom: 3.0,
                      maxZoom: 18.0,
                      onMapReady: () {
                        _mapReady = true;
                        if (ctrl.hasInitializedLocation) {
                          _movedToInitialLocation = true;
                        }
                        _syncViewportBounds();
                      },
                      onPositionChanged: (camera, hasGesture) {
                        if (!_mapReady) return;
                        final bounds = camera.visibleBounds;
                        ctrl.onViewportChanged(
                          minLat: bounds.south,
                          minLng: bounds.west,
                          maxLat: bounds.north,
                          maxLng: bounds.east,
                        );
                      },
                    ),
                    children: [
                      fm.TileLayer(
                        urlTemplate: widget.tileUrlTemplate,
                        userAgentPackageName: 'com.envirowatch.envirowatch',
                        tileProvider: widget.tileProvider,
                        errorTileCallback: (_, _, _) => ctrl.reportTileError(),
                      ),
                      if (ctrl.userLocation != null &&
                          (ctrl.userLocationAccuracyM ?? 0) > 0)
                        fm.CircleLayer(
                          circles: [
                            fm.CircleMarker(
                              point: ctrl.userLocation!,
                              radius: ctrl.userLocationAccuracyM!.clamp(
                                15.0,
                                500.0,
                              ),
                              useRadiusInMeter: true,
                              color: colors.infoFill.withValues(alpha: 0.45),
                              borderColor: colors.infoText.withValues(
                                alpha: 0.65,
                              ),
                              borderStrokeWidth: 1.5,
                            ),
                          ],
                        ),
                      if (ctrl.hotspots.isNotEmpty)
                        fm.CircleLayer(
                          circles: ctrl.hotspots
                              .map((h) => _buildHotspotCircle(h, colors))
                              .toList(growable: false),
                        ),
                      if (ctrl.reports.isNotEmpty)
                        fm.MarkerLayer(
                          markers: ctrl.reports
                              .map(
                                (r) => _buildReportMarker(
                                  context,
                                  ctrl,
                                  r,
                                  colors,
                                ),
                              )
                              .toList(growable: false),
                        ),
                      if (ctrl.hotspots.isNotEmpty)
                        fm.MarkerLayer(
                          markers: ctrl.hotspots
                              .map(
                                (h) => _buildHotspotBadge(
                                  context,
                                  ctrl,
                                  h,
                                  colors,
                                  textTheme,
                                ),
                              )
                              .toList(growable: false),
                        ),
                      if (ctrl.userLocation != null)
                        fm.MarkerLayer(
                          markers: [
                            _buildUserLocationMarker(
                              ctrl.userLocation!,
                              colors,
                            ),
                          ],
                        ),
                      const SizedBox.shrink(),
                    ],
                  ),
                  if (ctrl.requiresZoomIn)
                    Positioned(
                      top: AppSpacing.sm,
                      left: AppSpacing.md,
                      right: AppSpacing.md,
                      child: _MapStatusBanner(
                        key: const Key('map_zoom_in_banner'),
                        icon: Icons.zoom_in,
                        message:
                            'Zoom in to load regional reports & risk zones',
                        actionLabel: 'Zoom In',
                        onAction: _zoomIn,
                        fillColor: colors.infoFill,
                        textColor: colors.infoText,
                        borderColor: colors.borderSubtle,
                      ),
                    )
                  else if (ctrl.errorMessage != null)
                    Positioned(
                      top: AppSpacing.sm,
                      left: AppSpacing.md,
                      right: AppSpacing.md,
                      child: _MapStatusBanner(
                        key: const Key('map_error_banner'),
                        icon: Icons.cloud_off_outlined,
                        message: ctrl.errorMessage!,
                        actionLabel: 'Retry',
                        onAction: ctrl.retry,
                        fillColor: colors.errorFill,
                        textColor: colors.errorText,
                        borderColor: colors.errorText.withValues(alpha: 0.4),
                      ),
                    )
                  else if (ctrl.isEmpty)
                    Positioned(
                      top: AppSpacing.sm,
                      left: AppSpacing.md,
                      right: AppSpacing.md,
                      child: Center(
                        child: Container(
                          key: const Key('map_empty_pill'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceCard,
                            borderRadius: BorderRadius.circular(
                              AppRadii.badge,
                            ),
                            border: Border.all(color: colors.borderSubtle),
                          ),
                          child: Text(
                            'No reports or risk zones in this area',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (ctrl.tileErrorMessage != null)
                    Positioned(
                      bottom: 84,
                      left: AppSpacing.md,
                      right: 72,
                      child: _MapStatusBanner(
                        key: const Key('map_tile_error_banner'),
                        icon: Icons.layers_clear_outlined,
                        message: ctrl.tileErrorMessage!,
                        actionLabel: 'Dismiss',
                        onAction: ctrl.clearTileError,
                        fillColor: colors.moderateFill,
                        textColor: colors.moderateText,
                        borderColor: colors.moderateText.withValues(alpha: 0.4),
                      ),
                    ),
                  Positioned(
                    left: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: _RiskLegendCard(
                      colors: colors,
                      textTheme: textTheme,
                    ),
                  ),
                  Positioned(
                    right: AppSpacing.md,
                    bottom: 44,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FloatingActionButton.small(
                          key: const Key('map_zoom_in_button'),
                          heroTag: 'map_zoom_in_fab',
                          tooltip: 'Zoom in',
                          backgroundColor: colors.surfaceCard,
                          foregroundColor: colors.onSurface,
                          onPressed: _zoomIn,
                          child: const Icon(Icons.add),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        FloatingActionButton.small(
                          key: const Key('map_zoom_out_button'),
                          heroTag: 'map_zoom_out_fab',
                          tooltip: 'Zoom out',
                          backgroundColor: colors.surfaceCard,
                          foregroundColor: colors.onSurface,
                          onPressed: _zoomOut,
                          child: const Icon(Icons.remove),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        FloatingActionButton.small(
                          key: const Key('map_my_location_button'),
                          heroTag: 'map_my_location_fab',
                          tooltip: ctrl.locationUnavailable
                              ? 'Location unavailable — tap to retry'
                              : 'Center on my location',
                          backgroundColor: colors.surfaceCard,
                          foregroundColor: ctrl.userLocation != null
                              ? colors.infoText
                              : colors.primaryAccent,
                          onPressed: ctrl.isLocating ? null : _centerOnUser,
                          child: ctrl.isLocating
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  ctrl.locationUnavailable
                                      ? Icons.location_searching
                                      : Icons.my_location,
                                ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: Container(
                      key: const Key('osm_attribution_pill'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceCard.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(AppRadii.badge),
                        border: Border.all(color: colors.borderSubtle),
                      ),
                      child: Text(
                        '© OpenStreetMap contributors',
                        style: textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  fm.CircleMarker _buildHotspotCircle(
    MapHotspotFeature hotspot,
    AppColors colors,
  ) {
    final priority = RiskPriority.fromValue(hotspot.priority);
    return fm.CircleMarker(
      point: LatLng(
        hotspot.publicLocation.latitude,
        hotspot.publicLocation.longitude,
      ),
      radius: hotspot.extentRadiusM.toDouble(),
      useRadiusInMeter: true,
      color: priority.fillColor(colors).withValues(alpha: 0.35),
      borderColor: priority.textColor(colors),
      borderStrokeWidth: 2,
    );
  }

  fm.Marker _buildHotspotBadge(
    BuildContext context,
    MapController ctrl,
    MapHotspotFeature hotspot,
    AppColors colors,
    TextTheme textTheme,
  ) {
    final priority = RiskPriority.fromValue(hotspot.priority);
    final fillColor = priority.fillColor(colors);
    final textColor = priority.textColor(colors);

    return fm.Marker(
      point: LatLng(
        hotspot.publicLocation.latitude,
        hotspot.publicLocation.longitude,
      ),
      width: 64,
      height: 32,
      child: GestureDetector(
        key: Key('hotspot_marker_${hotspot.id}'),
        onTap: () => showHotspotDetailSheet(
          context: context,
          controller: ctrl,
          hotspotId: hotspot.id,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(AppRadii.badge),
            border: Border.all(color: textColor, width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(priority.icon, size: 14, color: textColor),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '${hotspot.reportCount}',
                style: textTheme.labelMedium?.copyWith(color: textColor),
              ),
            ],
          ),
        ),
      ),
    );
  }

  fm.Marker _buildUserLocationMarker(LatLng point, AppColors colors) {
    return fm.Marker(
      point: point,
      width: 24,
      height: 24,
      child: Container(
        key: const Key('map_user_location_marker'),
        decoration: BoxDecoration(
          color: colors.infoText,
          shape: BoxShape.circle,
          border: Border.all(color: colors.surfaceCard, width: 3),
          boxShadow: [
            BoxShadow(
              color: colors.infoText.withValues(alpha: 0.35),
              blurRadius: 8,
              spreadRadius: 2,
            ),
          ],
        ),
      ),
    );
  }

  fm.Marker _buildReportMarker(
    BuildContext context,
    MapController ctrl,
    MapReportFeature report,
    AppColors colors,
  ) {
    final category = HazardCategory.fromValue(report.category);
    return fm.Marker(
      point: LatLng(
        report.publicLocation.latitude,
        report.publicLocation.longitude,
      ),
      width: 28,
      height: 28,
      child: GestureDetector(
        key: Key('report_marker_${report.id}'),
        onTap: () => showReportSummarySheet(
          context: context,
          controller: ctrl,
          report: report,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            shape: BoxShape.circle,
            border: Border.all(color: colors.primaryAccent, width: 1.5),
          ),
          child: Icon(category.icon, size: 16, color: colors.primaryAccent),
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.controller, required this.colors});

  final MapController controller;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final hasFilters =
        controller.selectedCategories.isNotEmpty ||
        controller.selectedPriorities.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        border: Border(bottom: BorderSide(color: colors.borderSubtle)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (hasFilters) ...[
              ActionChip(
                label: const Text('Clear'),
                onPressed: controller.clearFilters,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.badge),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            for (final priority in RiskPriority.values) ...[
              FilterChip(
                key: Key('filter_priority_${priority.value}'),
                avatar: Icon(
                  priority.icon,
                  size: 16,
                  color: priority.textColor(colors),
                ),
                label: Text(priority.label),
                selected: controller.selectedPriorities.contains(
                  priority.value,
                ),
                onSelected: (_) => controller.togglePriority(priority.value),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.badge),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            for (final category in HazardCategory.values) ...[
              FilterChip(
                key: Key('filter_category_${category.value}'),
                avatar: Icon(
                  category.icon,
                  size: 16,
                  color: colors.primaryAccent,
                ),
                label: Text(category.label),
                selected: controller.selectedCategories.contains(
                  category.value,
                ),
                onSelected: (_) => controller.toggleCategory(category.value),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.badge),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
          ],
        ),
      ),
    );
  }
}

class _MapStatusBanner extends StatelessWidget {
  const _MapStatusBanner({
    super.key,
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.fillColor,
    required this.textColor,
    required this.borderColor,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final Color fillColor;
  final Color textColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(AppRadii.badge),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: textColor),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: textColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: onAction,
            child: Text(actionLabel, style: TextStyle(color: textColor)),
          ),
        ],
      ),
    );
  }
}

class _RiskLegendCard extends StatelessWidget {
  const _RiskLegendCard({required this.colors, required this.textTheme});

  final AppColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('map_risk_legend'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceCard.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(AppRadii.badge),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: 2,
            children: [
              for (final priority in RiskPriority.values)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: priority.fillColor(colors),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: priority.textColor(colors),
                          width: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      priority.label.replaceAll(' Risk', ''),
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Unmarked areas have no verified reports',
            style: textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceMuted,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// Canonical hazard categories shared with FastAPI and Supabase (`DATA_MODEL.md`).
enum HazardCategory {
  garbageAccumulation(
    value: 'garbage_accumulation',
    label: 'Garbage Accumulation',
    classificationLabel: 'Waste Hazard',
    icon: Icons.delete_outline,
  ),
  deadAnimal(
    value: 'dead_animal',
    label: 'Dead Animal',
    classificationLabel: 'Biohazard',
    icon: Icons.pets_outlined,
  ),
  stagnantWater(
    value: 'stagnant_water',
    label: 'Stagnant Water',
    classificationLabel: 'Water Hazard',
    icon: Icons.water_drop_outlined,
  ),
  openSewage(
    value: 'open_sewage',
    label: 'Open Sewage',
    classificationLabel: 'Sanitation Hazard',
    icon: Icons.plumbing_outlined,
  ),
  openWasteBurning(
    value: 'open_waste_burning',
    label: 'Open Waste Burning',
    classificationLabel: 'Air & Smoke Hazard',
    icon: Icons.local_fire_department_outlined,
  ),
  otherUncertain(
    value: 'other_uncertain',
    label: 'Other / Uncertain',
    classificationLabel: 'Unclassified Observation',
    icon: Icons.help_outline,
  );

  const HazardCategory({
    required this.value,
    required this.label,
    required this.classificationLabel,
    required this.icon,
  });

  final String value;
  final String label;
  final String classificationLabel;
  final IconData icon;

  static HazardCategory fromValue(String? raw) {
    return HazardCategory.values.firstWhere(
      (c) => c.value == raw,
      orElse: () => HazardCategory.otherUncertain,
    );
  }
}

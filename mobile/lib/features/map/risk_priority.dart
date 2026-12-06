import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';

/// Canonical environmental risk priority levels (`API_CONTRACTS.md`, `DESIGN_TOKENS.md`).
enum RiskPriority {
  low(
    value: 'low',
    label: 'Low Risk',
    icon: Icons.check_circle_outline,
  ),
  moderate(
    value: 'moderate',
    label: 'Moderate Risk',
    icon: Icons.warning_amber_rounded,
  ),
  high(
    value: 'high',
    label: 'High Risk',
    icon: Icons.error_outline,
  ),
  insufficientEvidence(
    value: 'insufficient_evidence',
    label: 'Insufficient Data',
    icon: Icons.help_outline,
  );

  const RiskPriority({
    required this.value,
    required this.label,
    required this.icon,
  });

  final String value;
  final String label;
  final IconData icon;

  /// Maps any unknown or null backend value to [insufficientEvidence] (`Insufficient Data`).
  static RiskPriority fromValue(String? raw) {
    switch (raw) {
      case 'low':
        return RiskPriority.low;
      case 'moderate':
        return RiskPriority.moderate;
      case 'high':
        return RiskPriority.high;
      case 'insufficient_evidence':
      default:
        return RiskPriority.insufficientEvidence;
    }
  }

  Color fillColor(AppColors colors) {
    switch (this) {
      case RiskPriority.low:
        return colors.lowFill;
      case RiskPriority.moderate:
        return colors.moderateFill;
      case RiskPriority.high:
        return colors.highFill;
      case RiskPriority.insufficientEvidence:
        return colors.infoFill;
    }
  }

  Color textColor(AppColors colors) {
    switch (this) {
      case RiskPriority.low:
        return colors.lowText;
      case RiskPriority.moderate:
        return colors.moderateText;
      case RiskPriority.high:
        return colors.highText;
      case RiskPriority.insufficientEvidence:
        return colors.infoText;
    }
  }
}

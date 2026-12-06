import 'package:envirowatch/core/theme/app_tokens.dart';
import 'package:envirowatch/features/map/risk_priority.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RiskPriority', () {
    test('maps insufficient_evidence, null, and unknown to Insufficient Data', () {
      for (final raw in ['insufficient_evidence', null, '', 'unknown_value']) {
        final priority = RiskPriority.fromValue(raw);
        expect(priority, RiskPriority.insufficientEvidence);
        expect(priority.label, 'Insufficient Data');
        expect(priority.label, isNot('Low Risk'));
      }
    });

    test('maps low, moderate, and high with semantic light/dark tokens', () {
      expect(RiskPriority.fromValue('low').label, 'Low Risk');
      expect(RiskPriority.fromValue('moderate').label, 'Moderate Risk');
      expect(RiskPriority.fromValue('high').label, 'High Risk');

      expect(
        RiskPriority.insufficientEvidence.fillColor(AppColors.light),
        AppColors.light.infoFill,
      );
      expect(
        RiskPriority.insufficientEvidence.textColor(AppColors.dark),
        AppColors.dark.infoText,
      );
      expect(
        RiskPriority.high.fillColor(AppColors.light),
        AppColors.light.highFill,
      );
      expect(
        RiskPriority.high.textColor(AppColors.dark),
        AppColors.dark.highText,
      );
    });
  });
}

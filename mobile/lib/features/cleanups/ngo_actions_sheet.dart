import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import 'cleanups_controller.dart';

/// Opens the NGO / Reviewer Actions modal bottom sheet (`20dp` top radius).
Future<void> showNgoActionsSheet({
  required BuildContext context,
  required CleanupsController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
    ),
    builder: (context) => _NgoActionsSheet(controller: controller),
  );
}

enum _NgoActionType {
  verifyReport('Verify Report'),
  proposeCleanup('Propose Cleanup'),
  approveFunding('Approve Funding'),
  recordAttendance('Record Attendance'),
  completeCleanup('Complete Cleanup');

  const _NgoActionType(this.label);
  final String label;
}

class _NgoActionsSheet extends StatefulWidget {
  const _NgoActionsSheet({required this.controller});

  final CleanupsController controller;

  @override
  State<_NgoActionsSheet> createState() => _NgoActionsSheetState();
}

class _NgoActionsSheetState extends State<_NgoActionsSheet> {
  _NgoActionType _action = _NgoActionType.approveFunding;
  bool _isSubmitting = false;
  String? _error;
  String? _successMessage;

  final _reportIdCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _ngoIdCtrl = TextEditingController();
  String _decision = 'verified';

  final _clusterIdCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _safetyCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController(text: '0');

  final _projectIdCtrl = TextEditingController();
  final _applicationIdCtrl = TextEditingController();
  final _hoursCtrl = TextEditingController(text: '4');
  final _payoutCtrl = TextEditingController(text: '0');
  final _payoutRefCtrl = TextEditingController();
  bool _trainingCompleted = true;
  bool _certificateIssued = true;
  String _compensationStatus = 'not_applicable';

  final _completionNotesCtrl = TextEditingController();
  final _wasteHandoverCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final projects = widget.controller.projects;
    if (projects.isNotEmpty) {
      _projectIdCtrl.text = projects.first.id;
    }
  }

  @override
  void dispose() {
    _reportIdCtrl.dispose();
    _notesCtrl.dispose();
    _ngoIdCtrl.dispose();
    _clusterIdCtrl.dispose();
    _titleCtrl.dispose();
    _safetyCtrl.dispose();
    _budgetCtrl.dispose();
    _projectIdCtrl.dispose();
    _applicationIdCtrl.dispose();
    _hoursCtrl.dispose();
    _payoutCtrl.dispose();
    _payoutRefCtrl.dispose();
    _completionNotesCtrl.dispose();
    _wasteHandoverCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _isSubmitting = true;
      _error = null;
      _successMessage = null;
    });

    try {
      String message;
      switch (_action) {
        case _NgoActionType.verifyReport:
          final reportId = _reportIdCtrl.text.trim();
          if (reportId.isEmpty) {
            throw const _ValidationException('Report ID is required.');
          }
          final result = await widget.controller.verifyReport(
            reportId: reportId,
            decision: _decision,
            inspectionNotes: _notesCtrl.text,
            ngoId: _ngoIdCtrl.text,
          );
          message =
              'Report ${result.reportId} marked ${result.decision} (${result.status}).';
        case _NgoActionType.proposeCleanup:
          final clusterId = _clusterIdCtrl.text.trim();
          final ngoId = _ngoIdCtrl.text.trim();
          final title = _titleCtrl.text.trim();
          final safety = _safetyCtrl.text.trim();
          final budget = double.tryParse(_budgetCtrl.text.trim()) ?? -1;
          if (clusterId.isEmpty ||
              ngoId.isEmpty ||
              title.isEmpty ||
              safety.isEmpty ||
              budget < 0) {
            throw const _ValidationException(
              'Cluster ID, NGO ID, title, safety requirements, and valid budget are required.',
            );
          }
          final start = DateTime.now().toUtc().add(const Duration(days: 1));
          final end = start.add(const Duration(hours: 4));
          final created = await widget.controller.createProject(
            clusterId: clusterId,
            ngoId: ngoId,
            title: title,
            scheduledStart: start,
            scheduledEnd: end,
            safetyRequirements: safety,
            budgetInr: budget,
          );
          message = 'Cleanup project "${created.title}" proposed.';
        case _NgoActionType.approveFunding:
          final projectId = _projectIdCtrl.text.trim();
          if (projectId.isEmpty) {
            throw const _ValidationException('Project ID is required.');
          }
          final updated = await widget.controller.approveFunding(projectId);
          message =
              'Funding ${updated.fundingStatus} for "${updated.title}".';
        case _NgoActionType.recordAttendance:
          final projectId = _projectIdCtrl.text.trim();
          final appId = _applicationIdCtrl.text.trim();
          final hours = double.tryParse(_hoursCtrl.text.trim()) ?? -1;
          final payout = double.tryParse(_payoutCtrl.text.trim()) ?? -1;
          if (projectId.isEmpty || appId.isEmpty || hours < 0 || payout < 0) {
            throw const _ValidationException(
              'Project ID, application ID, verified hours, and payout amount are required.',
            );
          }
          final attendance = await widget.controller.recordAttendance(
            projectId: projectId,
            applicationId: appId,
            verifiedHours: hours,
            trainingCompleted: _trainingCompleted,
            certificateIssued: _certificateIssued,
            compensationStatus: _compensationStatus,
            payoutAmountInr: payout,
            payoutReference: _payoutRefCtrl.text,
          );
          message =
              'Attendance recorded (${attendance.verifiedHours}h, ${attendance.compensationStatus}).';
        case _NgoActionType.completeCleanup:
          final projectId = _projectIdCtrl.text.trim();
          final notes = _completionNotesCtrl.text.trim();
          final handover = _wasteHandoverCtrl.text.trim();
          if (projectId.isEmpty || notes.isEmpty || handover.isEmpty) {
            throw const _ValidationException(
              'Project ID, completion notes, and waste handover summary are required.',
            );
          }
          final completed = await widget.controller.completeProject(
            projectId: projectId,
            completionNotes: notes,
            wasteHandoverSummary: handover,
          );
          message =
              'Cleanup completed (${completed.remediationStatus}); reassessment required: ${completed.requiresReassessment}.';
      }

      if (!mounted) return;
      setState(() {
        _successMessage = message;
        _isSubmitting = false;
      });
    } on _ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isSubmitting = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isSubmitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Action failed. Verify your role permissions and inputs.';
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.lg + bottomInset,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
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
                Text('NGO / Reviewer Actions', style: textTheme.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Authorized verification, funding approval, attendance, and remediation handover.',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<_NgoActionType>(
                  key: const Key('ngo_action_selector'),
                  initialValue: _action,
                  decoration: const InputDecoration(labelText: 'Action'),
                  items: _NgoActionType.values
                      .map(
                        (t) => DropdownMenuItem<_NgoActionType>(
                          value: t,
                          child: Text(t.label),
                        ),
                      )
                      .toList(),
                  onChanged: _isSubmitting
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() {
                              _action = value;
                              _error = null;
                              _successMessage = null;
                            });
                          }
                        },
                ),
                const SizedBox(height: AppSpacing.md),
                ..._buildFieldsForAction(),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error!,
                    style: textTheme.bodySmall?.copyWith(color: colors.errorText),
                  ),
                ],
                if (_successMessage != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    key: const Key('ngo_action_success'),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colors.lowFill,
                      borderRadius: BorderRadius.circular(AppRadii.input),
                    ),
                    child: Text(
                      _successMessage!,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.lowText,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                FilledButton(
                  key: const Key('ngo_action_submit_button'),
                  onPressed: _isSubmitting ? null : _submit,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text('Submit ${_action.label}'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildFieldsForAction() {
    switch (_action) {
      case _NgoActionType.verifyReport:
        return [
          TextField(
            controller: _reportIdCtrl,
            decoration: const InputDecoration(labelText: 'Report ID'),
          ),
          const SizedBox(height: AppSpacing.sm),
          DropdownButtonFormField<String>(
            initialValue: _decision,
            decoration: const InputDecoration(labelText: 'Decision'),
            items: const [
              DropdownMenuItem(value: 'verified', child: Text('Verified')),
              DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
              DropdownMenuItem(
                value: 'needs_more_info',
                child: Text('Needs More Info'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _decision = v);
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _ngoIdCtrl,
            decoration: const InputDecoration(
              labelText: 'NGO ID (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _notesCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Inspection Notes (optional)',
            ),
          ),
        ];
      case _NgoActionType.proposeCleanup:
        return [
          TextField(
            controller: _clusterIdCtrl,
            decoration: const InputDecoration(labelText: 'Verified Cluster ID'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _ngoIdCtrl,
            decoration: const InputDecoration(labelText: 'Approved NGO ID'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: 'Project Title'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _safetyCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Safety Requirements',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _budgetCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Budget (INR)'),
          ),
        ];
      case _NgoActionType.approveFunding:
        return [
          TextField(
            key: const Key('ngo_project_id_field'),
            controller: _projectIdCtrl,
            decoration: const InputDecoration(labelText: 'Cleanup Project ID'),
          ),
        ];
      case _NgoActionType.recordAttendance:
        return [
          TextField(
            key: const Key('ngo_project_id_field'),
            controller: _projectIdCtrl,
            decoration: const InputDecoration(labelText: 'Cleanup Project ID'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _applicationIdCtrl,
            decoration: const InputDecoration(labelText: 'Application ID'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _hoursCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Verified Hours'),
          ),
          const SizedBox(height: AppSpacing.sm),
          DropdownButtonFormField<String>(
            initialValue: _compensationStatus,
            decoration: const InputDecoration(labelText: 'Compensation Status'),
            items: const [
              DropdownMenuItem(
                value: 'not_applicable',
                child: Text('Not Applicable (Unpaid Volunteer)'),
              ),
              DropdownMenuItem(
                value: 'pending_payout',
                child: Text('Pending Payout'),
              ),
              DropdownMenuItem(
                value: 'paid_verified',
                child: Text('Paid Verified'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _compensationStatus = v);
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _payoutCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Payout Amount (INR)'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _payoutRefCtrl,
            decoration: const InputDecoration(
              labelText: 'Payout Reference (optional)',
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Safety Training Completed'),
            value: _trainingCompleted,
            onChanged: (v) => setState(() => _trainingCompleted = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Certificate Issued'),
            value: _certificateIssued,
            onChanged: (v) => setState(() => _certificateIssued = v),
          ),
        ];
      case _NgoActionType.completeCleanup:
        return [
          TextField(
            key: const Key('ngo_project_id_field'),
            controller: _projectIdCtrl,
            decoration: const InputDecoration(labelText: 'Cleanup Project ID'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _completionNotesCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Completion Notes'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _wasteHandoverCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Waste Handover Summary',
            ),
          ),
        ];
    }
  }
}

class _ValidationException implements Exception {
  const _ValidationException(this.message);
  final String message;
}

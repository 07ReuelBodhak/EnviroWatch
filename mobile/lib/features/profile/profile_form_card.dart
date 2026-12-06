import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import 'profile_controller.dart';

/// Shared form card used by both onboarding setup and profile editing.
class ProfileFormCard extends StatefulWidget {
  const ProfileFormCard({
    super.key,
    required this.controller,
    required this.submitLabel,
    this.initialUsername = '',
    this.initialDisplayName = '',
    this.onSaved,
  });

  final ProfileController controller;
  final String submitLabel;
  final String initialUsername;
  final String initialDisplayName;
  final VoidCallback? onSaved;

  @override
  State<ProfileFormCard> createState() => _ProfileFormCardState();
}

class _ProfileFormCardState extends State<ProfileFormCard> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _usernameController;
  late final TextEditingController _displayNameController;

  @override
  void initState() {
    super.initState();
    _usernameController = TextEditingController(text: widget.initialUsername);
    _displayNameController = TextEditingController(
      text: widget.initialDisplayName,
    );
  }

  @override
  void didUpdateWidget(covariant ProfileFormCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialUsername != widget.initialUsername &&
        _usernameController.text.isEmpty) {
      _usernameController.text = widget.initialUsername;
    }
    if (oldWidget.initialDisplayName != widget.initialDisplayName &&
        _displayNameController.text.isEmpty) {
      _displayNameController.text = widget.initialDisplayName;
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    widget.controller.clearErrors();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final saved = await widget.controller.saveProfile(
      username: _usernameController.text,
      displayName: _displayNameController.text,
    );
    if (saved && mounted) {
      widget.onSaved?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.controller.generalError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.errorFill,
                        borderRadius: BorderRadius.circular(AppRadii.badge),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 18,
                            color: colors.errorText,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              widget.controller.generalError!,
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.errorText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  Text('Username', style: textTheme.labelMedium),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    key: const Key('profile_username_field'),
                    controller: _usernameController,
                    enabled: !widget.controller.isSaving,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => widget.controller.clearErrors(),
                    decoration: InputDecoration(
                      hintText: 'e.g. priya_nair',
                      helperText:
                          '3-32 characters: letters, numbers, _, ., or -',
                      errorText: widget.controller.usernameError,
                      prefixIcon: const Icon(Icons.alternate_email, size: 20),
                    ),
                    validator: ProfileController.validateUsername,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('Display Name (optional)', style: textTheme.labelMedium),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    key: const Key('profile_display_name_field'),
                    controller: _displayNameController,
                    enabled: !widget.controller.isSaving,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                      hintText: 'How neighbors see your name',
                      prefixIcon: Icon(Icons.person_outline, size: 20),
                    ),
                    validator: ProfileController.validateDisplayName,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton(
                    key: const Key('profile_save_button'),
                    onPressed: widget.controller.isSaving ? null : _submit,
                    child: widget.controller.isSaving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.onPrimary,
                            ),
                          )
                        : Text(widget.submitLabel),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

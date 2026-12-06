import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import 'auth_controller.dart';

enum _AuthMode { signIn, createAccount }

/// Email/password authentication screen matching the Stitch Login & Registration design.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.controller});

  final AuthController controller;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  _AuthMode _mode = _AuthMode.signIn;
  bool _obscurePassword = true;

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _switchMode(_AuthMode mode) {
    if (_mode == mode) return;
    widget.controller.clearError();
    _formKey.currentState?.reset();
    setState(() {
      _mode = mode;
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (_mode == _AuthMode.signIn) {
      await widget.controller.signIn(email: email, password: password);
    } else {
      await widget.controller.signUp(email: email, password: password);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.maxContentWidth,
              ),
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  if (widget.controller.status ==
                      AuthStatus.awaitingEmailConfirmation) {
                    return _EmailConfirmationCard(
                      email: widget.controller.pendingEmail,
                      onBackToSignIn: widget.controller.returnToSignIn,
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _BrandHeader(colors: colors, textTheme: textTheme),
                      const SizedBox(height: AppSpacing.lg),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _AuthModeSegmentedControl(
                                  mode: _mode,
                                  enabled: !widget.controller.isBusy,
                                  onChanged: _switchMode,
                                ),
                                const SizedBox(height: AppSpacing.md),
                                if (widget.controller.errorMessage != null) ...[
                                  _ErrorBanner(
                                    message: widget.controller.errorMessage!,
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                ],
                                Text(
                                  'Email',
                                  style: textTheme.labelMedium,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                TextFormField(
                                  key: const Key('auth_email_field'),
                                  controller: _emailController,
                                  enabled: !widget.controller.isBusy,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  autofillHints: const [AutofillHints.email],
                                  decoration: const InputDecoration(
                                    hintText: 'you@example.com',
                                    prefixIcon: Icon(
                                      Icons.mail_outline,
                                      size: 20,
                                    ),
                                  ),
                                  validator: (value) {
                                    final trimmed = value?.trim() ?? '';
                                    if (trimmed.isEmpty) {
                                      return 'Please enter your email address.';
                                    }
                                    if (!_emailRegex.hasMatch(trimmed)) {
                                      return 'Enter a valid email address.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: AppSpacing.md),
                                Text(
                                  'Password',
                                  style: textTheme.labelMedium,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                TextFormField(
                                  key: const Key('auth_password_field'),
                                  controller: _passwordController,
                                  enabled: !widget.controller.isBusy,
                                  obscureText: _obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _submit(),
                                  autofillHints: _mode == _AuthMode.signIn
                                      ? const [AutofillHints.password]
                                      : const [AutofillHints.newPassword],
                                  decoration: InputDecoration(
                                    hintText: _mode == _AuthMode.signIn
                                        ? 'Enter your password'
                                        : 'At least 6 characters',
                                    prefixIcon: const Icon(
                                      Icons.lock_outline,
                                      size: 20,
                                    ),
                                    suffixIcon: IconButton(
                                      key: const Key('auth_password_toggle'),
                                      tooltip: _obscurePassword
                                          ? 'Show password'
                                          : 'Hide password',
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        size: 20,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _obscurePassword = !_obscurePassword;
                                        });
                                      },
                                    ),
                                  ),
                                  validator: (value) {
                                    final text = value ?? '';
                                    if (text.isEmpty) {
                                      return 'Please enter your password.';
                                    }
                                    if (_mode == _AuthMode.createAccount &&
                                        text.length < 6) {
                                      return 'Password must be at least 6 characters.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: AppSpacing.lg),
                                FilledButton(
                                  key: const Key('auth_submit_button'),
                                  onPressed: widget.controller.isBusy
                                      ? null
                                      : _submit,
                                  child: widget.controller.isBusy
                                      ? SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: colors.onPrimary,
                                          ),
                                        )
                                      : Text(
                                          _mode == _AuthMode.signIn
                                              ? 'Sign In'
                                              : 'Create Account',
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.colors, required this.textTheme});

  final AppColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colors.secondaryFill,
            borderRadius: BorderRadius.circular(AppRadii.card),
          ),
          child: Icon(
            Icons.eco_outlined,
            size: 28,
            color: colors.primaryAccent,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'EnviroWatch',
          style: textTheme.headlineLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Community environmental hazard reporting & risk awareness',
          style: textTheme.bodyMedium?.copyWith(color: colors.onSurfaceMuted),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _AuthModeSegmentedControl extends StatelessWidget {
  const _AuthModeSegmentedControl({
    required this.mode,
    required this.enabled,
    required this.onChanged,
  });

  final _AuthMode mode;
  final bool enabled;
  final ValueChanged<_AuthMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    Widget buildSegment({
      required Key key,
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: GestureDetector(
          key: key,
          onTap: enabled ? onTap : null,
          child: Container(
            height: AppSizes.segmentHeight - 8,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.surfaceCard : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.segment),
              border: selected
                  ? Border.all(color: colors.borderSubtle, width: 1)
                  : null,
            ),
            child: Text(
              label,
              style: textTheme.labelMedium?.copyWith(
                color: selected ? colors.onSurface : colors.onSurfaceMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: AppSizes.segmentHeight,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadii.input),
        border: Border.all(color: colors.borderSubtle, width: 1),
      ),
      child: Row(
        children: [
          buildSegment(
            key: const Key('auth_tab_sign_in'),
            label: 'Sign In',
            selected: mode == _AuthMode.signIn,
            onTap: () => onChanged(_AuthMode.signIn),
          ),
          const SizedBox(width: 4),
          buildSegment(
            key: const Key('auth_tab_create_account'),
            label: 'Create Account',
            selected: mode == _AuthMode.createAccount,
            onTap: () => onChanged(_AuthMode.createAccount),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorFill,
        borderRadius: BorderRadius.circular(AppRadii.badge),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: colors.errorText),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(
                color: colors.errorText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmailConfirmationCard extends StatelessWidget {
  const _EmailConfirmationCard({
    required this.email,
    required this.onBackToSignIn,
  });

  final String? email;
  final VoidCallback onBackToSignIn;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.mark_email_read_outlined,
              size: 40,
              color: colors.primaryAccent,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Check your email',
              style: textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              email == null || email!.isEmpty
                  ? 'We sent a confirmation link to your email address. Verify your account, then sign in.'
                  : 'We sent a confirmation link to $email. Verify your account, then sign in.',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceMuted,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              key: const Key('auth_back_to_sign_in_button'),
              onPressed: onBackToSignIn,
              child: const Text('Back to Sign In'),
            ),
          ],
        ),
      ),
    );
  }
}

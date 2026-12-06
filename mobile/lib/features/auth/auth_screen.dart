import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/widgets/envirowatch_logo.dart';
import 'auth_controller.dart';

enum _AuthMode { signIn, createAccount }

enum PasswordStrength { none, weak, medium, strong }

/// Evaluates password strength using length and character-class diversity.
PasswordStrength evaluatePasswordStrength(String password) {
  if (password.isEmpty) return PasswordStrength.none;

  var classes = 0;
  if (RegExp(r'[a-z]').hasMatch(password)) classes++;
  if (RegExp(r'[A-Z]').hasMatch(password)) classes++;
  if (RegExp(r'[0-9]').hasMatch(password)) classes++;
  if (RegExp(r'[^a-zA-Z0-9]').hasMatch(password)) classes++;

  if (password.length >= 10 && classes >= 3) {
    return PasswordStrength.strong;
  }
  if (password.length >= 8 && classes >= 2) {
    return PasswordStrength.medium;
  }
  return PasswordStrength.weak;
}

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
  final _confirmPasswordController = TextEditingController();

  _AuthMode _mode = _AuthMode.signIn;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  AuthStatus? _lastAuthStatus;

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    _lastAuthStatus = widget.controller.status;
    widget.controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    final current = widget.controller.status;
    if (_lastAuthStatus != current &&
        current == AuthStatus.unauthenticated &&
        (_lastAuthStatus == AuthStatus.authenticatedReady ||
            _lastAuthStatus == AuthStatus.authenticatedNeedsProfile ||
            _lastAuthStatus == AuthStatus.profileCheckFailed)) {
      _clearPasswordFields();
    }
    _lastAuthStatus = current;
  }

  void _clearPasswordFields() {
    _passwordController.clear();
    _confirmPasswordController.clear();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _switchMode(_AuthMode mode) {
    if (_mode == mode) return;
    widget.controller.clearError();
    _clearPasswordFields();
    _formKey.currentState?.reset();
    setState(() {
      _mode = mode;
      _obscurePassword = true;
      _obscureConfirmPassword = true;
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    final ok = _mode == _AuthMode.signIn
        ? await widget.controller.signIn(email: email, password: password)
        : await widget.controller.signUp(email: email, password: password);

    if (!mounted) return;
    final needsEmailConfirm =
        widget.controller.errorMessage?.contains('email confirmation') ?? false;
    if (ok || needsEmailConfirm) {
      _clearPasswordFields();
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
                                  textInputAction: _mode == _AuthMode.signIn
                                      ? TextInputAction.done
                                      : TextInputAction.next,
                                  onFieldSubmitted: _mode == _AuthMode.signIn
                                      ? (_) => _submit()
                                      : null,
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
                                if (_mode == _AuthMode.createAccount) ...[
                                  ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: _passwordController,
                                    builder: (context, value, _) {
                                      final strength = evaluatePasswordStrength(
                                        value.text,
                                      );
                                      if (strength == PasswordStrength.none) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          top: AppSpacing.sm,
                                        ),
                                        child: _PasswordStrengthMeter(
                                          strength: strength,
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  Text(
                                    'Confirm Password',
                                    style: textTheme.labelMedium,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  TextFormField(
                                    key: const Key(
                                      'auth_confirm_password_field',
                                    ),
                                    controller: _confirmPasswordController,
                                    enabled: !widget.controller.isBusy,
                                    obscureText: _obscureConfirmPassword,
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) => _submit(),
                                    autofillHints: const [
                                      AutofillHints.newPassword,
                                    ],
                                    decoration: InputDecoration(
                                      hintText: 'Re-enter your password',
                                      prefixIcon: const Icon(
                                        Icons.lock_outline,
                                        size: 20,
                                      ),
                                      suffixIcon: IconButton(
                                        key: const Key(
                                          'auth_confirm_password_toggle',
                                        ),
                                        tooltip: _obscureConfirmPassword
                                            ? 'Show confirm password'
                                            : 'Hide confirm password',
                                        icon: Icon(
                                          _obscureConfirmPassword
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _obscureConfirmPassword =
                                                !_obscureConfirmPassword;
                                          });
                                        },
                                      ),
                                    ),
                                    validator: (value) {
                                      final text = value ?? '';
                                      if (text.isEmpty) {
                                        return 'Please confirm your password.';
                                      }
                                      if (text != _passwordController.text) {
                                        return 'Passwords do not match.';
                                      }
                                      return null;
                                    },
                                  ),
                                ],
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
        const EnviroWatchLogo(size: 64),
        const SizedBox(height: AppSpacing.md),
        Text(
          'EnviroWatch',
          style: textTheme.headlineLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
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

class _PasswordStrengthMeter extends StatelessWidget {
  const _PasswordStrengthMeter({required this.strength});

  final PasswordStrength strength;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    final (activeCount, label, color) = switch (strength) {
      PasswordStrength.weak => (1, 'Weak', colors.highText),
      PasswordStrength.medium => (2, 'Medium', colors.moderateText),
      PasswordStrength.strong => (3, 'Strong', colors.lowText),
      PasswordStrength.none => (0, '', colors.borderSubtle),
    };

    return Row(
      key: const Key('auth_password_strength_meter'),
      children: [
        Expanded(
          child: Row(
            children: List.generate(3, (index) {
              final isActive = index < activeCount;
              return Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: index < 2 ? 4 : 0),
                  decoration: BoxDecoration(
                    color: isActive ? color : colors.borderSubtle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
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



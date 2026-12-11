import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_text_field.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/password_strength_meter.dart';

/// Screen 4: Sign Up Screen with real-time validation, password strength meter,
/// and 3-item password requirements checklist.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _nameError;
  String? _emailError;
  String? _statusMessage;
  bool _statusIsError = false;
  PasswordStrengthResult _strength = NeoValidators.evaluatePassword('');

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onNameChanged(String value) {
    setState(() {
      _nameError =
          value.isEmpty ? null : NeoValidators.validateFullName(value);
    });
  }

  void _onEmailChanged(String value) {
    setState(() {
      _emailError = value.isEmpty ? null : NeoValidators.validateEmail(value);
    });
  }

  void _onPasswordChanged(String value) {
    setState(() {
      _strength = NeoValidators.evaluatePassword(value);
    });
  }

  Future<void> _handleCreateAccount() async {
    final String? nameErr =
        NeoValidators.validateFullName(_nameController.text);
    final String? emailErr = NeoValidators.validateEmail(_emailController.text);
    final PasswordStrengthResult pwd =
        NeoValidators.evaluatePassword(_passwordController.text);

    setState(() {
      _nameError = nameErr;
      _emailError = emailErr;
      _strength = pwd;
      _statusMessage = null;
    });

    if (nameErr != null || emailErr != null || !pwd.meetsMinimum) {
      if (!pwd.meetsMinimum) {
        setState(() {
          _statusMessage =
              'Password must include at least 8 characters, an uppercase letter, and a number.';
          _statusIsError = true;
        });
      }
      return;
    }

    setState(() => _isLoading = true);
    final AuthApiResult result = await ref.read(authServiceProvider).signup(
          fullName: _nameController.text.trim(),
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
    if (!mounted) {
      return;
    }

    setState(() {
      _isLoading = false;
      _statusMessage = result.message;
      _statusIsError = !result.success;
    });

    if (result.success) {
      context.go(AppRoutes.chat);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      padding: const EdgeInsets.symmetric(
        horizontal: NeoConstants.pageMargin,
        vertical: NeoConstants.gutterMd,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SizedBox(
                        height: 44,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            Align(
                              alignment: Alignment.centerLeft,
                              child: NeoCircleIconButton(
                                icon: Icons.arrow_back_rounded,
                                tooltip: 'Go back',
                                onPressed: () => context.go(AppRoutes.voiceOrb),
                              ),
                            ),
                            const NeoBrandPill(),
                          ],
                        ),
                      ),
                      const SizedBox(height: NeoConstants.gutterSm),
                      const Center(
                        child: NeoEmblemView(size: 68, glowIntensity: 0.24),
                      ),
                      const SizedBox(height: NeoConstants.gutterSm),
                      Text.rich(
                        TextSpan(
                          text: 'Create your ',
                          style: textTheme.headlineMedium,
                          children: <InlineSpan>[
                            TextSpan(
                              text: 'NEO AI',
                              style: textTheme.headlineMedium?.copyWith(
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w500,
                                color: accentText,
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: NeoConstants.gutterXs),
                      Text(
                        'Set up your profile to unlock smart chat, voice, and wallet tools.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall,
                      ),
                      if (_statusMessage != null) ...<Widget>[
                        const SizedBox(height: NeoConstants.gutterMd),
                        AuthStatusBanner(
                          message: _statusMessage!,
                          isError: _statusIsError,
                        ),
                      ],
                      const SizedBox(height: NeoConstants.gutterMd),
                      NeoTextField(
                        label: 'Full name',
                        hintText: 'Alex Mercer',
                        prefixIcon: Icons.person_outline_rounded,
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        errorText: _nameError,
                        onChanged: _onNameChanged,
                      ),
                      const SizedBox(height: NeoConstants.gutterMd),
                      NeoTextField(
                        label: 'Email address',
                        hintText: 'alex.mercer@studio.ai',
                        prefixIcon: Icons.mail_outline_rounded,
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        errorText: _emailError,
                        showValidBadge:
                            NeoValidators.isValidEmail(_emailController.text),
                        onChanged: _onEmailChanged,
                      ),
                      const SizedBox(height: NeoConstants.gutterMd),
                      NeoTextField(
                        label: 'Create password',
                        hintText: 'At least 8 characters',
                        prefixIcon: Icons.lock_outline_rounded,
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onChanged: _onPasswordChanged,
                        suffixWidget: IconButton(
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          onPressed: () {
                            setState(
                              () => _obscurePassword = !_obscurePassword,
                            );
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: NeoConstants.gutterSm),
                      PasswordStrengthMeter(strength: _strength),
                      const SizedBox(height: NeoConstants.gutterMd),
                      NeoPrimaryPillButton(
                        label: 'Create Account',
                        height: 56,
                        isLoading: _isLoading,
                        onPressed: _handleCreateAccount,
                      ),
                      const SizedBox(height: NeoConstants.gutterMd),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Divider(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'or sign up with',
                              style: textTheme.labelMedium,
                            ),
                          ),
                          Expanded(
                            child: Divider(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: NeoConstants.gutterMd),
                      NeoSecondaryPillButton(
                        label: 'Continue with Google',
                        leadingIcon: const GoogleLogoMark(size: 20),
                        onPressed: () {
                          setState(() {
                            _statusMessage =
                                'Google OAuth sign-in is not enabled yet. Please use Full name, Email, and Password above to create your account.';
                            _statusIsError = true;
                          });
                        },
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(
                      top: NeoConstants.gutterMd,
                      bottom: NeoConstants.gutterSm,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text('Already have an account?', style: textTheme.bodySmall),
                        TextButton(
                          onPressed: () => context.go(AppRoutes.login),
                          child: Text(
                            'Sign In',
                            style: textTheme.labelLarge?.copyWith(
                              color: accentText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

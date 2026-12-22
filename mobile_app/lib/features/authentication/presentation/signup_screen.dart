import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_text_field.dart';
import '../../../shared/widgets/neo_tunnel_dialog.dart';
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
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  bool _submittedOnce = false;
  String? _nameError;
  String? _emailError;
  String? _passwordError;
  String? _statusMessage;
  bool _statusIsError = false;
  PasswordStrengthResult _strength = NeoValidators.evaluatePassword('');

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _requestFocusSafely(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.canRequestFocus && node.context != null) {
        node.requestFocus();
      }
    });
  }

  void _onNameChanged(String value) {
    setState(() {
      _statusMessage = null;
      _nameError = (value.isEmpty && !_submittedOnce)
          ? null
          : NeoValidators.validateFullName(value);
    });
  }

  void _onEmailChanged(String value) {
    setState(() {
      _statusMessage = null;
      _emailError = (value.isEmpty && !_submittedOnce)
          ? null
          : NeoValidators.validateEmail(value);
    });
  }

  void _onPasswordChanged(String value) {
    setState(() {
      _statusMessage = null;
      _strength = NeoValidators.evaluatePassword(value);
      _passwordError = (value.isEmpty && !_submittedOnce)
          ? null
          : NeoValidators.validateSignUpPassword(value);
    });
  }

  Future<void> _handleCreateAccount() async {
    FocusScope.of(context).unfocus();
    final String? nameErr = NeoValidators.validateFullName(
      _nameController.text,
    );
    final String? emailErr = NeoValidators.validateEmail(_emailController.text);
    final String? passErr = NeoValidators.validateSignUpPassword(
      _passwordController.text,
    );
    final PasswordStrengthResult pwd = NeoValidators.evaluatePassword(
      _passwordController.text,
    );

    setState(() {
      _submittedOnce = true;
      _nameError = nameErr;
      _emailError = emailErr;
      _passwordError = passErr;
      _strength = pwd;
      _statusMessage = null;
    });

    if (nameErr != null || emailErr != null || passErr != null) {
      return;
    }

    setState(() => _isLoading = true);
    final String trimmedName = _nameController.text.trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final String normalizedEmail = _emailController.text.trim().toLowerCase();
    final AuthApiResult result = await ref
        .read(authServiceProvider)
        .signup(
          fullName: trimmedName,
          email: normalizedEmail,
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
      await ref.read(startupStateProvider.notifier).onAuthenticated();
      if (!mounted) {
        return;
      }
      if (result.user != null && result.token != null) {
        ref
            .read(authSessionProvider.notifier)
            .setSession(user: result.user!, token: result.token!);
      }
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
          final bool isLaptop = constraints.maxWidth >= 820;

          final Widget emblemHero = NeoEntranceFadeSlide(
            delay: const Duration(milliseconds: 40),
            child: Column(
              children: <Widget>[
                NeoEmblemView(
                  size: isLaptop ? 144 : 104,
                  imageScale: 1.0,
                  glowIntensity: 0.28,
                  showBorder: false,
                  featherEdges: false,
                  animateEntrance: true,
                  animatePulse: true,
                  levitate: true,
                ),
                const SizedBox(height: NeoConstants.gutterSm),
                Text.rich(
                  TextSpan(
                    text: 'Create your ',
                    style: textTheme.headlineMedium?.copyWith(
                      fontSize: isLaptop ? 30 : null,
                    ),
                    children: <InlineSpan>[
                      TextSpan(
                        text: 'NEO AI',
                        style: textTheme.headlineMedium?.copyWith(
                          fontSize: isLaptop ? 30 : null,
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
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(
                    'Set up your profile to unlock smart chat, voice, and wallet tools.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          );

          final Widget formBody = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_statusMessage != null) ...<Widget>[
                AuthStatusBanner(
                  message: _statusMessage!,
                  isError: _statusIsError,
                ),
                if (_statusIsError &&
                    _statusMessage!.contains('PHP backend')) ...<Widget>[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _isLoading
                          ? null
                          : () async {
                              final bool ok =
                                  await showUpdateServerUrlDialog(context, ref);
                              if (ok && mounted) {
                                setState(() {
                                  _statusMessage = null;
                                  _statusIsError = false;
                                });
                              }
                            },
                      icon: const Icon(Icons.dns_rounded, size: 16),
                      label: const Text('Change Server URL'),
                    ),
                  ),
                ],
                const SizedBox(height: NeoConstants.gutterMd),
              ],
              AutofillGroup(
                child: Column(
                  children: <Widget>[
                    NeoTextField(
                      label: 'Full name',
                      hintText: 'Your full name',
                      prefixIcon: Icons.person_outline_rounded,
                      controller: _nameController,
                      focusNode: _nameFocus,
                      enabled: !_isLoading,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      autofillHints: const <String>[AutofillHints.name],
                      errorText: _nameError,
                      showValidBadge: NeoValidators.isValidFullName(
                        _nameController.text,
                      ),
                      onChanged: _onNameChanged,
                      onSubmitted: (_) => _requestFocusSafely(_emailFocus),
                    ),
                    const SizedBox(height: NeoConstants.gutterMd),
                    NeoTextField(
                      label: 'Email address',
                      hintText: 'you@example.com',
                      prefixIcon: Icons.mail_outline_rounded,
                      controller: _emailController,
                      focusNode: _emailFocus,
                      enabled: !_isLoading,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const <String>[AutofillHints.email],
                      errorText: _emailError,
                      showValidBadge: NeoValidators.isValidEmail(
                        _emailController.text,
                      ),
                      onChanged: _onEmailChanged,
                      onSubmitted: (_) => _requestFocusSafely(_passwordFocus),
                    ),
                    const SizedBox(height: NeoConstants.gutterMd),
                    NeoTextField(
                      label: 'Create password',
                      hintText: 'At least 8 characters',
                      prefixIcon: Icons.lock_outline_rounded,
                      controller: _passwordController,
                      focusNode: _passwordFocus,
                      enabled: !_isLoading,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const <String>[AutofillHints.newPassword],
                      errorText: _passwordError,
                      onChanged: _onPasswordChanged,
                      onSubmitted: (_) => _handleCreateAccount(),
                      suffixWidget: IconButton(
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        onPressed: () {
                          setState(() => _obscurePassword = !_obscurePassword);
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
                  ],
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
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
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
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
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
                    _statusMessage = 'Google OAuth sign-in is not enabled yet. Please use Full name, Email, and Password above to create your account.';
                    _statusIsError = true;
                  });
                },
              ),
            ],
          );

          final Widget footerLink = Padding(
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
                  onPressed: () => context.pushReplacement(AppRoutes.login),
                  child: Text(
                    'Sign In',
                    style: textTheme.labelLarge?.copyWith(color: accentText),
                  ),
                ),
              ],
            ),
          );

          return SingleChildScrollView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: isLaptop
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        const NeoBackHeader(
                          fallbackRoute: AppRoutes.welcome,
                          showBrandPill: false,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 16,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: <Widget>[
                              Expanded(flex: 5, child: emblemHero),
                              const SizedBox(width: 36),
                              Expanded(
                                flex: 6,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 440,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.all(24),
                                      decoration: BoxDecoration(
                                        color: colorScheme.surface.withValues(
                                          alpha: 0.72,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          NeoConstants.radiusXl,
                                        ),
                                        border: Border.all(
                                          color: colorScheme.outlineVariant
                                              .withValues(alpha: 0.55),
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          formBody,
                                          footerLink,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const NeoBackHeader(
                              fallbackRoute: AppRoutes.welcome,
                              showBrandPill: false,
                            ),
                            const SizedBox(height: NeoConstants.gutterSm),
                            emblemHero,
                            const SizedBox(height: NeoConstants.gutterMd),
                            formBody,
                          ],
                        ),
                        footerLink,
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}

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

/// Screen 3: Login Screen matching the Stitch NEO AI Obsidian Amber design.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _emailError;
  String? _passwordError;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _validateEmailLive(String value) {
    setState(() {
      _statusMessage = null;
      _emailError = value.isEmpty ? null : NeoValidators.validateEmail(value);
    });
  }

  void _validatePasswordLive(String value) {
    setState(() {
      _statusMessage = null;
      _passwordError = value.isEmpty
          ? null
          : NeoValidators.validateLoginPassword(value);
    });
  }

  Future<void> _handleSignIn() async {
    FocusScope.of(context).unfocus();
    final String? emailErr = NeoValidators.validateEmail(_emailController.text);
    final String? passErr = NeoValidators.validateLoginPassword(
      _passwordController.text,
    );

    setState(() {
      _emailError = emailErr;
      _passwordError = passErr;
      _statusMessage = null;
    });

    if (emailErr != null || passErr != null) {
      return;
    }

    setState(() => _isLoading = true);
    final String trimmedEmail = _emailController.text.trim().toLowerCase();
    final AuthApiResult result = await ref
        .read(authServiceProvider)
        .login(email: trimmedEmail, password: _passwordController.text);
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

  void _requestFocusSafely(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.canRequestFocus && node.context != null) {
        node.requestFocus();
      }
    });
  }

  Future<void> _showForgotPasswordDialog() async {
    final String? submittedEmail = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _ForgotPasswordDialog(
          initialEmail: _emailController.text.trim(),
        );
      },
    );

    if (submittedEmail == null || !mounted) {
      return;
    }

    setState(() => _isLoading = true);
    final AuthApiResult res = await ref
        .read(authServiceProvider)
        .forgotPassword(email: submittedEmail);
    if (!mounted) {
      return;
    }
    setState(() {
      _isLoading = false;
      _statusMessage = res.message;
      _statusIsError = !res.success;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final String? notice = ref.read(startupStateProvider).startupNotice;
      if (notice != null && notice.isNotEmpty) {
        setState(() {
          _statusMessage = notice;
          _statusIsError = true;
        });
        ref.read(startupStateProvider.notifier).clearNotice();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);
    final bool emailValid = NeoValidators.isValidEmail(_emailController.text);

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
                  size: isLaptop ? 148 : 112,
                  imageScale: 1.0,
                  glowIntensity: 0.28,
                  showBorder: false,
                  featherEdges: false,
                  animateEntrance: true,
                  animatePulse: true,
                  levitate: true,
                ),
                const SizedBox(height: NeoConstants.gutterMd),
                Text.rich(
                  TextSpan(
                    text: 'Welcome back to ',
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
                    'Sign in to continue your chats, voice sessions, and smart wallet.',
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
                      showValidBadge: emailValid,
                      onChanged: _validateEmailLive,
                      onSubmitted: (_) => _requestFocusSafely(_passwordFocus),
                    ),
                    const SizedBox(height: NeoConstants.gutterMd),
                    NeoTextField(
                      label: 'Password',
                      hintText: 'Enter your password',
                      prefixIcon: Icons.lock_outline_rounded,
                      controller: _passwordController,
                      focusNode: _passwordFocus,
                      enabled: !_isLoading,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const <String>[AutofillHints.password],
                      errorText: _passwordError,
                      onChanged: _validatePasswordLive,
                      onSubmitted: (_) => _handleSignIn(),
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
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _isLoading ? null : _showForgotPasswordDialog,
                  child: Text(
                    'Forgot password?',
                    style: textTheme.labelMedium?.copyWith(color: accentText),
                  ),
                ),
              ),
              const SizedBox(height: NeoConstants.gutterXs),
              NeoPrimaryPillButton(
                label: 'Sign In',
                height: 56,
                isLoading: _isLoading,
                onPressed: _handleSignIn,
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
                      'or continue with',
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
                    _statusMessage = 'Google OAuth sign-in is not enabled yet. Please sign in with your Email and Password above.';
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
                Text('New to NEO AI?', style: textTheme.bodySmall),
                TextButton(
                  onPressed: () => context.pushReplacement(AppRoutes.signup),
                  child: Text(
                    'Sign Up',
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
                            const SizedBox(height: NeoConstants.gutterMd),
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

class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({required this.initialEmail});

  final String initialEmail;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final TextEditingController _resetController;
  final FocusNode _resetFocusNode = FocusNode();
  String? _resetError;

  @override
  void initState() {
    super.initState();
    _resetController = TextEditingController(text: widget.initialEmail);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _resetFocusNode.canRequestFocus &&
          _resetFocusNode.context != null) {
        _resetFocusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _resetFocusNode.dispose();
    _resetController.dispose();
    super.dispose();
  }

  void _submit() {
    final String? err = NeoValidators.validateEmail(_resetController.text);
    if (err != null) {
      setState(() => _resetError = err);
      return;
    }
    Navigator.pop(context, _resetController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reset Password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Enter your registered email address to request a password reset.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _resetController,
            focusNode: _resetFocusNode,
            keyboardType: TextInputType.emailAddress,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'you@example.com',
              errorText: _resetError,
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Send Reset'),
        ),
      ],
    );
  }
}

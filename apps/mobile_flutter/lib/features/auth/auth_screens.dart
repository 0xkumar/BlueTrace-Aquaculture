import '../../core/data/farm_workspace.dart';
import '../../core/data/seed_repository.dart';
import '../../core/widgets/session_draft.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../farmer/compact_record_controls.dart';
import '../farmer/record_form_focus.dart';
import '../../core/widgets/page_navigation.dart';
import '../../core/config/app_config.dart';
import '../../core/auth/email_otp_controller.dart';
import '../../core/data/buyer_join_repository.dart';
import '../../core/domain/mobile_number.dart';
import '../../core/data/app_repository.dart';
import '../../core/data/hatchery_join_repository.dart';
import 'startup_screen.dart';
import '../../core/widgets/form_control_design.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.emailOtpController,
    this.onAuthenticated,
    this.authStateChanges,
    this.showStartup = false,
  });

  final EmailOtpController? emailOtpController;
  final Future<void> Function()? onAuthenticated;
  final Stream<AuthState>? authStateChanges;
  final bool showStartup;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

enum _LoginMethod { email, phone }

const _demoAccountPhoneKey = 'aqualedger.demo.account-phone.v1';
const _demoFarmKey = 'aqualedger.demo.farm.v1';

const demoLoginPhones = <String>{
  '+919912744675',
  '+919949323142',
  '+918465914511',
  '+919912345678',
};

bool isDemoLoginPhone(String value) {
  try {
    return demoLoginPhones.contains(normalizeMobile(value));
  } on FormatException {
    return false;
  }
}

String _demoRoleKey(String phone) =>
    "aqualedger.demo.role.${phone.substring(1)}.v1";

class _LoginScreenState extends State<LoginScreen>
    with SessionDraftMixin<LoginScreen> {
  @override
  String get sessionDraftKey => 'login/contact';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'phone': phone,
    'email': email,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<_LoginMethod>(
      'loginMethod',
      () => loginMethod,
      (value) => loginMethod = value,
    ),
  ];

  final phone = TextEditingController(text: '+91 ');
  final email = TextEditingController();
  final otpCode = TextEditingController();
  final emailCode = TextEditingController();
  final emailFocus = FocusNode();
  final emailCodeFocus = FocusNode();
  EmailOtpController? emailLogin;
  bool ownsEmailController = false;
  bool sessionVerified = false;
  bool authenticationHandled = false;
  late _LoginMethod loginMethod;
  StreamSubscription<AuthState>? authSubscription;
  Timer? startupTimer;
  bool otpSent = false;
  bool get emailCodeSent => emailLogin?.codeSent ?? false;
  bool get emailAvailable => emailLogin != null;
  bool get demoLogin => !AppConfig.hasSupabase && !emailAvailable;
  bool get isBusy => busy || (emailLogin?.busy ?? false) || routingAfterSignIn;
  bool busy = false;
  bool routingAfterSignIn = false;
  bool showingStartup = false;
  String? error;

  String get normalizedPhone =>
      phone.text.replaceAll(RegExp(r'\s+'), '').trim();

  @override
  void initState() {
    super.initState();
    showingStartup = widget.showStartup;
    emailLogin = widget.emailOtpController;
    if (emailLogin == null && AppConfig.hasSupabase) {
      ownsEmailController = true;
      emailLogin = EmailOtpController(
        gateway: SupabaseEmailOtpGateway(
          Supabase.instance.client,
          redirectTo: kIsWeb ? null : AppConfig.authRedirectUrl,
        ),
      );
    }
    emailLogin?.addListener(_emailStateChanged);
    loginMethod = emailAvailable ? _LoginMethod.email : _LoginMethod.phone;
    final events =
        widget.authStateChanges ??
        (AppConfig.hasSupabase
            ? Supabase.instance.client.auth.onAuthStateChange
            : null);
    authSubscription = events?.listen((state) {
      if (showingStartup && state.event == AuthChangeEvent.signedOut) {
        if (mounted) setState(() => sessionVerified = false);
        return;
      }
      if (state.session != null &&
          (state.event == AuthChangeEvent.signedIn ||
              state.event == AuthChangeEvent.initialSession)) {
        if (mounted) setState(() => sessionVerified = true);
        if (!showingStartup) unawaited(_continueAfterAuthentication());
      }
    });
    if (showingStartup) {
      startupTimer = Timer(
        const Duration(milliseconds: 1200),
        () => unawaited(_restoreStartupSession()),
      );
    }
  }

  Future<void> _restoreStartupSession() async {
    if (!mounted) return;
    try {
      final hasSession = AppConfig.hasSupabase
          ? Supabase.instance.client.auth.currentSession != null
          : sessionVerified;
      if (hasSession) {
        setState(() => sessionVerified = true);
        await _continueAfterAuthentication();
      }
    } finally {
      // A successful context.go still awaits the router's access checks.
      // Keep startup visible until its route is replaced, including a redirect
      // to /login when the saved account no longer has workspace access.
      if (mounted && !authenticationHandled) {
        setState(() => showingStartup = false);
      }
    }
  }

  void _emailStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    startupTimer?.cancel();
    authSubscription?.cancel();
    emailLogin?.removeListener(_emailStateChanged);
    if (ownsEmailController) emailLogin?.dispose();
    emailCode.dispose();
    emailFocus.dispose();
    emailCodeFocus.dispose();
    phone.dispose();
    email.dispose();
    otpCode.dispose();
    super.dispose();
  }

  void _chooseMethod(_LoginMethod value) {
    setState(() {
      loginMethod = value;
      otpSent = false;
      emailLogin?.changeEmail();
      emailCode.clear();
      otpCode.clear();
      error = null;
    });
  }

  Future<void> _requestEmailCode() async {
    if (isBusy || emailLogin == null) return;
    setState(() => error = null);
    FocusScope.of(context).unfocus();
    final sent = await emailLogin!.request(email.text);
    if (!mounted || !sent) return;
    emailCode.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && emailCodeSent && !sessionVerified) {
        emailCodeFocus.requestFocus();
      }
    });
  }

  Future<void> _resendEmailCode() async {
    if (isBusy || !(emailLogin?.canResend ?? false)) return;
    setState(() => error = null);
    final sent = await emailLogin!.resend();
    if (!mounted || !sent) return;
    emailCode.clear();
    emailCodeFocus.requestFocus();
  }

  void _changeEmailAddress() {
    if (routingAfterSignIn || !(emailLogin?.changeEmail() ?? false)) return;
    setState(() {
      error = null;
      emailCode.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) emailFocus.requestFocus();
    });
  }

  Future<void> _verifyEmailCode() async {
    if (isBusy || emailLogin == null) return;
    setState(() => error = null);
    FocusScope.of(context).unfocus();
    final verified = await emailLogin!.verify(emailCode.text);
    if (!mounted || !verified) return;
    emailCode.clear();
    setState(() => sessionVerified = true);
    await _continueAfterAuthentication();
  }

  Widget _emailCodeFields() {
    final controller = emailLogin!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AquaColors.successSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFB9E2D1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Code sent to',
                style: TextStyle(color: AquaColors.muted),
              ),
              const SizedBox(height: 4),
              Text(
                controller.sentEmail!,
                key: const ValueKey('email-code-recipient'),
                style: const TextStyle(
                  color: AquaColors.brandStrong,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              const Text('Check your email on any device.'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          style: FormControlDesign.value,
          key: const ValueKey('email-otp-code'),
          controller: emailCode,
          focusNode: emailCodeFocus,
          enabled: !isBusy,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 10,
          onChanged: (_) => setState(() {}),
          onSubmitted: isBusy ? null : (_) => _verifyEmailCode(),
          decoration: InputDecoration(
            labelText: 'Email code',
            hintText: 'Enter the code from your email',
            counterText: '',
            errorText: controller.error,
            errorMaxLines: 4,
            prefixIcon: const Icon(Icons.password_rounded),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          key: const ValueKey('email-verify-code'),
          onPressed:
              isBusy ||
                  !RegExp(r'^[0-9]{6,10}$').hasMatch(emailCode.text.trim())
              ? null
              : _verifyEmailCode,
          icon: controller.verifying || routingAfterSignIn
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.verified_user_outlined),
          label: Text(
            controller.verifying ? 'Verifying…' : 'Verify & continue',
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('email-resend-code'),
          onPressed: isBusy || !controller.canResend ? null : _resendEmailCode,
          child: Text(
            controller.sending
                ? 'Sending code…'
                : controller.resendSeconds > 0
                ? 'Resend code in ${controller.resendSeconds}s'
                : 'Resend code',
          ),
        ),
        TextButton.icon(
          key: const ValueKey('email-change-address'),
          onPressed: controller.verifying || routingAfterSignIn
              ? null
              : _changeEmailAddress,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Use another email'),
        ),
      ],
    );
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : AppConfig.authRedirectUrl,
        authScreenLaunchMode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
      );
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Google sign-in could not start. Check that Google is enabled for this project.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendOtp() async {
    try {
      normalizeMobile(normalizedPhone);
    } on FormatException {
      setState(
        () => error = 'Enter a valid mobile number including country code.',
      );
      return;
    }
    final verifiedPhone = normalizeMobile(normalizedPhone);
    if (!AppConfig.hasSupabase && !demoLoginPhones.contains(verifiedPhone)) {
      setState(
        () => error = 'Use one of the approved BlueTrace test mobile numbers.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (AppConfig.hasSupabase) {
        await Supabase.instance.client.auth.signInWithOtp(phone: verifiedPhone);
      }
      if (mounted) setState(() => otpSent = true);
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not send the code. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (otpCode.text.trim().length != 6) {
      setState(() => error = 'Enter the 6-digit code sent to your phone.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final verifiedPhone = normalizeMobile(normalizedPhone);
      if (AppConfig.hasSupabase) {
        await Supabase.instance.client.auth.verifyOTP(
          phone: verifiedPhone,
          token: otpCode.text.trim(),
          type: OtpType.sms,
        );
      } else if (!demoLoginPhones.contains(verifiedPhone)) {
        throw const AuthException(
          'Use one of the approved BlueTrace test mobile numbers.',
        );
      } else if (otpCode.text.trim() != '123456') {
        throw const AuthException('Demo code is 123456.');
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_demoAccountPhoneKey, verifiedPhone);
        if (mounted) SessionDraftScope.endSession(context);
      }
      await _continueAfterAuthentication();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'The code could not be verified. Request a new code and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _continueAfterAuthentication() async {
    if (!mounted || routingAfterSignIn || authenticationHandled) return;
    setState(() {
      routingAfterSignIn = true;
      error = null;
    });
    try {
      if (widget.onAuthenticated != null) {
        await widget.onAuthenticated!();
        authenticationHandled = true;
        return;
      }
      if (!AppConfig.hasSupabase) {
        final prefs = await SharedPreferences.getInstance();
        final phone = prefs.getString(_demoAccountPhoneKey);
        final savedFarm = prefs.getString(_demoFarmKey)?.trim();
        final savedRole = phone == null
            ? null
            : prefs.getString(_demoRoleKey(phone));
        final role =
            savedRole ??
            (phone == '+919912744675' &&
                    savedFarm != null &&
                    savedFarm.isNotEmpty
                ? 'FARMER'
                : null);
        if (phone != null && savedRole == null && role != null) {
          await prefs.setString(_demoRoleKey(phone), role);
        }
        final destination = switch (role) {
          'FARMER' =>
            savedFarm != null && savedFarm.isNotEmpty
                ? '/farmer/home'
                : '/farmer/onboarding',
          'BUYER' => '/buyer/application',
          'HATCHERY' => '/hatchery/application',
          'TECHNICIAN' => '/technician/questions',
          _ => '/role',
        };
        if (mounted) _openDestination(destination);
        return;
      }
      final db = Supabase.instance.client;
      final uid = db.auth.currentUser?.id;
      if (uid == null) return;
      final profile = await db
          .from('profiles')
          .select('user_type')
          .eq('id', uid)
          .maybeSingle();
      final role = profile?['user_type'] as String?;
      if (role == null) {
        if (mounted) _openDestination('/role');
        return;
      }
      if (role == 'TECHNICIAN' || role == 'ADMIN') {
        if (mounted) _openDestination('/technician/questions');
        return;
      }
      if (role == 'FARMER') {
        final ownsFarm =
            (await db
                        .from('farms')
                        .select('id')
                        .eq('owner_user_id', uid)
                        .limit(1)
                    as List)
                .isNotEmpty;
        final belongsToFarm =
            (await db
                        .from('farm_members')
                        .select('id')
                        .eq('user_id', uid)
                        .eq('status', 'ACTIVE')
                        .limit(1)
                    as List)
                .isNotEmpty;
        if (mounted) {
          _openDestination(
            ownsFarm || belongsToFarm ? '/farmer/home' : '/role',
          );
        }
        return;
      }
      if (role == 'BUYER') {
        final application = await BuyerJoinRepository().current();
        if (mounted) {
          _openDestination(
            application == null
                ? '/buyer/onboarding'
                : application.approved
                ? '/buyer/home'
                : '/buyer/application',
          );
        }
        return;
      }
      if (role == 'HATCHERY') {
        final approved =
            (await db
                        .from('hatchery_profiles')
                        .select('id')
                        .eq('user_id', uid)
                        .eq('verification_status', 'VERIFIED')
                        .limit(1)
                    as List)
                .isNotEmpty;
        if (approved) {
          if (mounted) _openDestination('/hatchery/home');
          return;
        }
        final applications = await db
            .from('hatchery_join_requests')
            .select('id')
            .eq('applicant_user_id', uid)
            .limit(1);
        if (mounted) {
          _openDestination(
            (applications as List).isEmpty
                ? '/hatchery/onboarding'
                : '/hatchery/application',
          );
        }
        return;
      }
      if (mounted) _openDestination('/role');
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Your account was verified, but we could not open the workspace. Try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => routingAfterSignIn = false);
      } else {
        routingAfterSignIn = false;
      }
    }
  }

  void _openDestination(String destination) {
    if (!mounted) return;
    authenticationHandled = true;
    context.go(destination, extra: showingStartup ? startupHandoff : null);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showStartup) return _buildSignIn(context);
    return ColoredBox(
      color: AquaColors.brand,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : startupTransitionDuration,
        switchInCurve: Curves.easeInOut,
        switchOutCurve: Curves.easeInOut,
        child: showingStartup
            ? const BlueTraceStartupScreen()
            : _buildSignIn(context),
      ),
    );
  }

  Widget _buildSignIn(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        return Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AquaColors.brandSoft,
                      AquaColors.background,
                      AquaColors.surfaceHigh,
                    ],
                  ),
                ),
              ),
            ),
            const Positioned(
              top: -120,
              right: -90,
              child: _LoginBackdropOrb(size: 310, opacity: 0.10),
            ),
            const Positioned(
              bottom: -100,
              left: -80,
              child: _LoginBackdropOrb(size: 250, opacity: 0.07),
            ),
            SafeArea(
              child: wide
                  ? Row(
                      children: [
                        const Expanded(
                          flex: 11,
                          child: Padding(
                            padding: EdgeInsets.all(48),
                            child: _LoginBrand(compact: false),
                          ),
                        ),
                        Expanded(
                          flex: 9,
                          child: Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(
                                30,
                                32,
                                48,
                                32,
                              ),
                              child: _buildLoginCard(context),
                            ),
                          ),
                        ),
                      ],
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
                      child: Column(
                        children: [
                          _LoginBrand(
                            compact: true,
                            showIntro: !emailCodeSent && !sessionVerified,
                          ),
                          const SizedBox(height: 22),
                          _buildLoginCard(context),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    ),
  );

  Widget _buildLoginCard(BuildContext context) {
    final title = sessionVerified
        ? 'Account verified'
        : emailCodeSent
        ? 'Enter code'
        : otpSent
        ? 'Enter your security code'
        : 'Welcome back';
    final detail = sessionVerified
        ? 'Your account is verified. Continue to your workspace.'
        : emailCodeSent
        ? 'Use the latest code from your email.'
        : otpSent
        ? 'Use the six-digit code sent to your mobile number.'
        : loginMethod == _LoginMethod.email
        ? 'Use your BlueTrace email to access your existing account.'
        : 'Sign in securely to continue to your BlueTrace workspace.';

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 470),
      child: Container(
        key: const ValueKey('login-card'),
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 360 ? 20 : 28,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: AquaColors.shadow,
              blurRadius: 36,
              offset: Offset(0, 18),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AquaColors.brandSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.lock_outline_rounded,
                    color: AquaColors.brandStrong,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 11),
                const Expanded(
                  child: Text(
                    'SECURE ACCOUNT ACCESS',
                    style: TextStyle(
                      color: AquaColors.brand,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text(title, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 7),
            Text(
              detail,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontSize: 14.5),
            ),
            if (demoLogin) ...[
              const SizedBox(height: 16),
              Container(
                key: const ValueKey('demo-data-notice'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AquaColors.brandSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'Demo mode: records here stay on this device. Open the original BlueTrace app to check your existing farm data.',
                ),
              ),
            ],
            const SizedBox(height: 24),
            if (sessionVerified)
              FilledButton(
                key: const ValueKey('email-open-workspace'),
                onPressed: isBusy || authenticationHandled
                    ? null
                    : _continueAfterAuthentication,
                child: Text(
                  routingAfterSignIn ? 'Opening workspace…' : 'Open workspace',
                ),
              )
            else if (emailCodeSent)
              _emailCodeFields()
            else if (loginMethod == _LoginMethod.email) ...[
              TextField(
                style: FormControlDesign.value,
                key: const ValueKey('email-address'),
                controller: email,
                focusNode: emailFocus,
                enabled: !isBusy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.email],
                onSubmitted: isBusy ? null : (_) => _requestEmailCode(),
                decoration: const InputDecoration(
                  labelText: 'Email address',
                  hintText: 'name@example.com',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('email-send-code'),
                onPressed: isBusy ? null : _requestEmailCode,
                icon: isBusy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.arrow_forward_rounded),
                label: Text(isBusy ? 'Sending code…' : 'Continue with email'),
              ),
            ] else ...[
              if (!otpSent)
                TextField(
                  style: FormControlDesign.value,
                  controller: phone,
                  enabled: !isBusy,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  onSubmitted: isBusy ? null : (_) => _sendOtp(),
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    hintText: '+91 98765 43210',
                    prefixIcon: Icon(Icons.phone_iphone_rounded),
                  ),
                )
              else ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AquaColors.brandSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.sms_outlined, color: AquaColors.brand),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Code sent to $normalizedPhone')),
                      TextButton(
                        onPressed: isBusy
                            ? null
                            : () => setState(() => otpSent = false),
                        child: const Text('Change'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  style: FormControlDesign.value,
                  controller: otpCode,
                  enabled: !isBusy,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  maxLength: 6,
                  onSubmitted: isBusy ? null : (_) => _verifyOtp(),
                  decoration: const InputDecoration(
                    labelText: '6-digit OTP',
                    hintText: '123456',
                    counterText: '',
                    prefixIcon: Icon(Icons.password_rounded),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: isBusy ? null : (otpSent ? _verifyOtp : _sendOtp),
                icon: isBusy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        otpSent
                            ? Icons.verified_user_outlined
                            : Icons.arrow_forward_rounded,
                      ),
                label: Text(
                  isBusy
                      ? 'Please wait…'
                      : (otpSent ? 'Verify & continue' : 'Send OTP'),
                ),
              ),
              if (otpSent)
                TextButton(
                  onPressed: isBusy ? null : _sendOtp,
                  child: const Text('Resend code'),
                ),
            ],
            if ((emailLogin?.error ?? error) != null &&
                (!emailCodeSent || sessionVerified)) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: AquaColors.dangerSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFF1BEC2)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AquaColors.danger,
                      size: 20,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        (emailLogin?.error ?? error)!,
                        style: const TextStyle(
                          color: AquaColors.danger,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (emailAvailable && !emailCodeSent && !sessionVerified) ...[
              const SizedBox(height: 20),
              const _LoginDivider(),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: isBusy ? null : _signInWithGoogle,
                icon: const Text(
                  'G',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF4285F4),
                  ),
                ),
                label: const Text('Continue with Google'),
              ),
              const SizedBox(height: 9),
              TextButton.icon(
                onPressed: isBusy
                    ? null
                    : () => _chooseMethod(
                        loginMethod == _LoginMethod.email
                            ? _LoginMethod.phone
                            : _LoginMethod.email,
                      ),
                icon: Icon(
                  loginMethod == _LoginMethod.email
                      ? Icons.phone_iphone_rounded
                      : Icons.mail_outline_rounded,
                ),
                label: Text(
                  loginMethod == _LoginMethod.email
                      ? 'Use mobile OTP instead'
                      : 'Use email code instead',
                ),
              ),
            ],
            if (demoLogin) ...[
              const SizedBox(height: 12),
              const Text(
                'Demo mode: use OTP 123456',
                textAlign: TextAlign.center,
                style: TextStyle(color: AquaColors.muted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 18),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.shield_outlined, size: 15, color: AquaColors.muted),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Protected access for farmers, hatcheries and buyers',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AquaColors.muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LoginBackdropOrb extends StatelessWidget {
  const _LoginBackdropOrb({required this.size, required this.opacity});
  final double size, opacity;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AquaColors.brand.withValues(alpha: opacity),
      ),
    ),
  );
}

class _LoginBrand extends StatelessWidget {
  const _LoginBrand({required this.compact, this.showIntro = true});
  final bool compact;
  final bool showIntro;

  @override
  Widget build(BuildContext context) => Align(
    alignment: compact ? Alignment.centerLeft : Alignment.center,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 570),
      child: Container(
        padding: EdgeInsets.all(compact ? 4 : 42),
        decoration: compact
            ? null
            : BoxDecoration(
                gradient: AquaColors.lagoonGradient,
                borderRadius: BorderRadius.circular(38),
                boxShadow: const [
                  BoxShadow(
                    color: AquaColors.shadow,
                    blurRadius: 44,
                    offset: Offset(0, 22),
                  ),
                ],
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: compact ? 52 : 62,
                  height: compact ? 52 : 62,
                  decoration: BoxDecoration(
                    color: compact
                        ? AquaColors.brand
                        : Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(compact ? 17 : 20),
                    border: compact
                        ? null
                        : Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                  ),
                  child: const Icon(
                    Icons.water_drop_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 14),
                Flexible(
                  child: Text(
                    'BlueTrace',
                    style: TextStyle(
                      color: compact ? AquaColors.brandStrong : Colors.white,
                      fontSize: compact ? 22 : 25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
              ],
            ),
            if (showIntro) ...[
              SizedBox(height: compact ? 19 : 42),
              Text(
                'Welcome to BlueTrace',
                style: TextStyle(
                  color: compact ? AquaColors.ink : Colors.white,
                  fontSize: compact ? 30 : 44,
                  height: 1.05,
                  fontWeight: FontWeight.w700,
                  letterSpacing: compact ? -0.8 : -1.4,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Clear records. Trusted PL. Better farm decisions.',
                style: TextStyle(
                  color: compact
                      ? AquaColors.muted
                      : Colors.white.withValues(alpha: 0.82),
                  fontSize: compact ? 15 : 18,
                  height: 1.45,
                ),
              ),
              SizedBox(height: compact ? 15 : 32),
              if (compact)
                const Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _LoginTrustBadge(
                      icon: Icons.verified_outlined,
                      label: 'Verified trade',
                    ),
                    _LoginTrustBadge(
                      icon: Icons.water_outlined,
                      label: 'Farm records',
                    ),
                    _LoginTrustBadge(
                      icon: Icons.egg_alt_outlined,
                      label: 'PL traceability',
                    ),
                  ],
                )
              else
                const Column(
                  children: [
                    _LoginBrandFeature(
                      icon: Icons.egg_alt_outlined,
                      title: 'Trace every PL purchase',
                      detail: 'From verified hatchery to the farmers pond.',
                    ),
                    SizedBox(height: 18),
                    _LoginBrandFeature(
                      icon: Icons.insights_outlined,
                      title: 'Understand the business',
                      detail:
                          'Availability, sales and farm activity in one view.',
                    ),
                    SizedBox(height: 18),
                    _LoginBrandFeature(
                      icon: Icons.verified_user_outlined,
                      title: 'Work with confidence',
                      detail: 'Role-based access keeps each workspace private.',
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _LoginTrustBadge extends StatelessWidget {
  const _LoginTrustBadge({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: AquaColors.line),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: AquaColors.brand),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              color: AquaColors.brandStrong,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _LoginBrandFeature extends StatelessWidget {
  const _LoginBrandFeature({
    required this.icon,
    required this.title,
    required this.detail,
  });
  final IconData icon;
  final String title, detail;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              detail,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _LoginDivider extends StatelessWidget {
  const _LoginDivider();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Expanded(child: Divider()),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          'or',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AquaColors.muted),
        ),
      ),
      const Expanded(child: Divider()),
    ],
  );
}

class RoleSelectScreen extends StatelessWidget {
  const RoleSelectScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: pageBackButton(context),
      title: const Text('Choose your role'),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 20),
          Text(
            'How will you use BlueTrace?',
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'You can only access business data authorized for your account.',
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: AquaColors.muted),
          ),
          const SizedBox(height: 24),
          _RoleCard(
            title: 'Farmer / Farm Owner',
            detail: 'Ponds, feed, applications, insights, buyers and harvests.',
            icon: Icons.water_rounded,
            onTap: () => _choose(context, 'FARMER', '/farmer/onboarding'),
          ),
          _RoleCard(
            title: 'Buyer',
            detail:
                'Apply for approval, receive harvest invitations and quote privately.',
            icon: Icons.storefront_rounded,
            onTap: () => _choose(context, 'BUYER', '/buyer/onboarding'),
          ),
          _RoleCard(
            title: 'Hatchery',
            detail: 'Update PL availability and confirm farmer purchases.',
            icon: Icons.egg_alt_outlined,
            onTap: () => _choose(context, 'HATCHERY', '/hatchery/onboarding'),
          ),
          if (AppConfig.demoMode)
            _RoleCard(
              title: 'Technician demo',
              detail: 'Preview the questions and answers workspace.',
              icon: Icons.forum_outlined,
              onTap: () =>
                  _choose(context, 'TECHNICIAN', '/technician/questions'),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => context.push('/join-farm'),
            icon: const Icon(Icons.group_add_outlined),
            label: const Text('Join a farm with invitation code'),
          ),
        ],
      ),
    ),
  );
}

Future<void> _choose(BuildContext context, String role, String route) async {
  try {
    if (AppConfig.hasSupabase) {
      await Supabase.instance.client.rpc(
        'set_initial_user_type',
        params: {'p_type': role},
      );
    } else {
      final prefs = await SharedPreferences.getInstance();
      final phone = prefs.getString(_demoAccountPhoneKey);
      if (phone != null) {
        await prefs.setString(_demoRoleKey(phone), role);
      }
    }
    if (context.mounted) {
      if (role == 'TECHNICIAN') {
        context.go(route);
      } else {
        context.push(route);
      }
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Your role could not be updated. If setup was already completed, sign in to the existing workspace.',
          ),
        ),
      );
    }
  }
}

class FarmerOnboardingScreen extends ConsumerStatefulWidget {
  const FarmerOnboardingScreen({super.key});
  @override
  ConsumerState<FarmerOnboardingScreen> createState() =>
      _FarmerOnboardingScreenState();
}

class _FarmerOnboardingScreenState extends ConsumerState<FarmerOnboardingScreen>
    with SessionDraftMixin<FarmerOnboardingScreen> {
  @override
  String get sessionDraftKey => 'farm/create';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'name': name,
    'farm': farm,
    'location': location,
  };

  final name = TextEditingController();
  final farm = TextEditingController();
  final location = TextEditingController();
  bool busy = false;

  Future<void> finish() async {
    if (name.text.trim().isEmpty ||
        farm.text.trim().isEmpty ||
        location.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter the farm name, farm location and admin name.'),
        ),
      );
      return;
    }
    setState(() => busy = true);
    try {
      if (AppConfig.hasSupabase) {
        final db = Supabase.instance.client;
        final uid = db.auth.currentUser!.id;
        await db
            .from('profiles')
            .update({
              'full_name': name.text.trim().isEmpty
                  ? 'Farm Owner'
                  : name.text.trim(),
            })
            .eq('id', uid);
        await db.from('farms').insert({
          'owner_user_id': uid,
          'name': farm.text.trim(),
          'location_text': location.text.trim(),
        });
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('aqualedger.demo.farm.v1', farm.text.trim());
        await prefs.setString(
          'aqualedger.demo.farm-location.v1',
          location.text.trim(),
        );
        await prefs.setString(
          'aqualedger.demo.farmer-name.v1',
          name.text.trim(),
        );
      }
      clearSessionDraft();
      ref.invalidate(seedFarmsProvider);
      ref.invalidate(activeFarmProvider);
      if (mounted) context.go('/farmer/home');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Setup could not be completed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    farm.dispose();
    location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: pageBackButton(context),
      title: const Text('Create Farm'),
    ),
    body: RecordFormFocus(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                children: [
                  field('Farm Name', 'farm-name', farm),
                  field('Farm Location', 'farm-location', location),
                  field('Admin Name', 'farm-admin-name', name, last: true),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: FilledButton(
                key: const ValueKey('create-farm'),
                style: CompactRecordControls.save,
                onPressed: busy ? null : finish,
                child: Text(busy ? 'Creating…' : 'Create Farm'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget field(
    String label,
    String key,
    TextEditingController controller, {
    bool last = false,
  }) => CompactRecordLabel(
    label,
    TextField(
      key: ValueKey(key),
      controller: controller,
      enabled: !busy,
      textCapitalization: TextCapitalization.words,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      style: CompactRecordControls.value,
      decoration: CompactRecordControls.input('Enter ${label.toLowerCase()}'),
    ),
  );
}

class BuyerOnboardingScreen extends ConsumerStatefulWidget {
  const BuyerOnboardingScreen({super.key});
  @override
  ConsumerState<BuyerOnboardingScreen> createState() =>
      _BuyerOnboardingScreenState();
}

class _BuyerOnboardingScreenState extends ConsumerState<BuyerOnboardingScreen>
    with SessionDraftMixin<BuyerOnboardingScreen> {
  @override
  String get sessionDraftKey => 'buyer/application';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'company': company,
    'contact': contact,
    'mobile': mobile,
    'location': location,
    'address': address,
    'registration': registration,
    'notes': notes,
  };

  final company = TextEditingController(),
      contact = TextEditingController(),
      mobile = TextEditingController(),
      location = TextEditingController(),
      address = TextEditingController(),
      registration = TextEditingController(),
      notes = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    company.dispose();
    contact.dispose();
    mobile.dispose();
    location.dispose();
    address.dispose();
    registration.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> finish() async {
    setState(() => busy = true);
    try {
      await submitSessionDraft(
        () => ref
            .read(buyerJoinRepositoryProvider)
            .submit(
              buyerName: company.text,
              contactPerson: contact.text,
              mobile: mobile.text,
              location: location.text,
              fullAddress: address.text,
              registrationNumber: registration.text,
              vannamei: true,
              tiger: false,
              notes: notes.text,
            ),
      );
      ref.invalidate(myBuyerJoinRequestProvider);
      clearSessionDraft();
      if (mounted) context.go('/buyer/application');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Setup could not be completed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SetupScaffold(
    title: 'Apply to join BlueTrace',
    step: 0,
    count: 1,
    busy: busy,
    onNext: finish,
    nextLabel: 'Submit for admin review',
    body: _SetupFields(
      title: 'Buyer application',
      detail:
          'Submit your details for BlueTrace admin review. You can receive private harvest invitations only after approval. Farmers will not see your contact details.',
      children: [
        TextField(
          style: FormControlDesign.value,
          controller: company,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Company name'),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: contact,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Contact person'),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: mobile,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Business mobile'),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: location,
          decoration: const InputDecoration(
            labelText: 'Place / town',
            hintText: 'Example: Gudivada, Andhra Pradesh',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: address,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Full address (optional)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: registration,
          decoration: const InputDecoration(
            labelText: 'Registration / licence number (optional)',
          ),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Species'),
          subtitle: Text('Vannamei shrimp'),
        ),
        const SizedBox(height: 8),
        TextField(
          style: FormControlDesign.value,
          controller: notes,
          maxLines: 3,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'Notes for admin (optional)',
          ),
        ),
      ],
    ),
  );
}

class BuyerApplicationScreen extends ConsumerWidget {
  const BuyerApplicationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = ref.watch(myBuyerJoinRequestProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Buyer application'),
        leading: pageBackButton(context),
        actions: [
          IconButton(
            tooltip: 'Refresh status',
            onPressed: () => ref.invalidate(myBuyerJoinRequestProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: request.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Could not load status: $e')),
          data: (application) {
            if (application == null) {
              return Center(
                child: FilledButton(
                  onPressed: () => context.go('/buyer/onboarding'),
                  child: const Text('Start application'),
                ),
              );
            }
            final pending = application.status == 'PENDING';
            final color = application.approved
                ? AquaColors.success
                : application.rejected
                ? AquaColors.danger
                : AquaColors.warning;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: color.withValues(alpha: .28)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        application.approved
                            ? Icons.verified_rounded
                            : application.rejected
                            ? Icons.info_outline_rounded
                            : Icons.hourglass_top_rounded,
                        color: color,
                        size: 36,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        application.approved
                            ? 'Approved by BlueTrace'
                            : application.rejected
                            ? 'Application needs changes'
                            : 'Waiting for admin review',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        application.approved
                            ? 'You can now view harvest invitations and send private quotes to BlueTrace.'
                            : application.rejected
                            ? (application.reviewNote ??
                                  'Review the details and submit again.')
                            : 'You can receive harvest invitations only after BlueTrace approves this application.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      children: [
                        _ApplicationLine('Buyer', application.buyerName),
                        _ApplicationLine('Contact', application.contactPerson),
                        _ApplicationLine('Mobile', application.mobile),
                        _ApplicationLine('Place', application.location),
                        _ApplicationLine('Status', application.status),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (application.approved)
                  FilledButton.icon(
                    onPressed: () => context.go('/buyer/home'),
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('View harvest opportunities'),
                  )
                else if (application.rejected)
                  FilledButton.icon(
                    onPressed: () => context.go('/buyer/onboarding'),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Correct and resubmit'),
                  )
                else if (pending && AppConfig.demoMode) ...[
                  const Text(
                    'DEMO ONLY · Use this to preview what happens after the super admin approves the request.',
                    style: TextStyle(color: AquaColors.muted),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await ref
                          .read(buyerJoinRepositoryProvider)
                          .demoReview(true);
                      ref.invalidate(myBuyerJoinRequestProvider);
                    },
                    icon: const Icon(Icons.admin_panel_settings_outlined),
                    label: const Text('Demo: admin approves'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class HatcheryOnboardingScreen extends ConsumerStatefulWidget {
  const HatcheryOnboardingScreen({super.key});
  @override
  ConsumerState<HatcheryOnboardingScreen> createState() =>
      _HatcheryOnboardingScreenState();
}

class _HatcheryOnboardingScreenState
    extends ConsumerState<HatcheryOnboardingScreen>
    with SessionDraftMixin<HatcheryOnboardingScreen> {
  @override
  String get sessionDraftKey => 'hatchery/application';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'company': company,
    'contact': contact,
    'mobile': mobile,
    'location': location,
    'address': address,
    'registration': registration,
    'notes': notes,
  };

  final company = TextEditingController(),
      contact = TextEditingController(),
      mobile = TextEditingController(),
      location = TextEditingController(),
      address = TextEditingController(),
      registration = TextEditingController(),
      notes = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    company.dispose();
    contact.dispose();
    mobile.dispose();
    location.dispose();
    address.dispose();
    registration.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> finish() async {
    setState(() => busy = true);
    try {
      await submitSessionDraft(
        () => ref
            .read(hatcheryJoinRepositoryProvider)
            .submit(
              hatcheryName: company.text,
              contactPerson: contact.text,
              mobile: mobile.text,
              location: location.text,
              fullAddress: address.text,
              registrationNumber: registration.text,
              vannamei: true,
              tiger: false,
              notes: notes.text,
            ),
      );
      ref.invalidate(myHatcheryJoinRequestProvider);
      clearSessionDraft();
      if (mounted) context.go('/hatchery/application');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Setup could not be completed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SetupScaffold(
    title: 'Apply to join BlueTrace',
    step: 0,
    count: 1,
    busy: busy,
    onNext: finish,
    nextLabel: 'Submit for admin review',
    body: _SetupFields(
      title: 'Hatchery application',
      detail:
          'Submit your details for BlueTrace admin review. Your hatchery will appear to farmers after approval.',
      children: [
        TextField(
          style: FormControlDesign.value,
          controller: company,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Hatchery name'),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: contact,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Contact person'),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: mobile,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Business mobile'),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: location,
          decoration: const InputDecoration(
            labelText: 'Place / town',
            hintText: 'Example: Gudivada, Andhra Pradesh',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: address,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Full address (optional)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          style: FormControlDesign.value,
          controller: registration,
          decoration: const InputDecoration(
            labelText: 'Registration / licence number (optional)',
          ),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Species'),
          subtitle: Text('Vannamei shrimp'),
        ),
        const SizedBox(height: 8),
        TextField(
          style: FormControlDesign.value,
          controller: notes,
          maxLines: 3,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'Notes for admin (optional)',
          ),
        ),
      ],
    ),
  );
}

class HatcheryApplicationScreen extends ConsumerWidget {
  const HatcheryApplicationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = ref.watch(myHatcheryJoinRequestProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hatchery application'),
        leading: pageBackButton(context),
        actions: [
          IconButton(
            tooltip: 'Refresh status',
            onPressed: () => ref.invalidate(myHatcheryJoinRequestProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: request.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Could not load status: $e')),
          data: (application) {
            if (application == null) {
              return Center(
                child: FilledButton(
                  onPressed: () => context.go('/hatchery/onboarding'),
                  child: const Text('Start application'),
                ),
              );
            }
            final pending = application.status == 'PENDING';
            final color = application.approved
                ? AquaColors.success
                : application.rejected
                ? AquaColors.danger
                : AquaColors.warning;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: color.withValues(alpha: .28)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        application.approved
                            ? Icons.verified_rounded
                            : application.rejected
                            ? Icons.info_outline_rounded
                            : Icons.hourglass_top_rounded,
                        color: color,
                        size: 36,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        application.approved
                            ? 'Approved and listed'
                            : application.rejected
                            ? 'Application needs changes'
                            : 'Waiting for admin review',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        application.approved
                            ? 'Farmers can now find your hatchery and send purchase confirmations.'
                            : application.rejected
                            ? (application.reviewNote ??
                                  'Review the details and submit again.')
                            : 'You will become visible to farmers only after the super admin approves this application.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      children: [
                        _ApplicationLine('Hatchery', application.hatcheryName),
                        _ApplicationLine('Contact', application.contactPerson),
                        _ApplicationLine('Mobile', application.mobile),
                        _ApplicationLine('Place', application.location),
                        _ApplicationLine('Status', application.status),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (application.approved)
                  FilledButton.icon(
                    onPressed: () => context.go('/hatchery/home'),
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Open hatchery workspace'),
                  )
                else if (application.rejected)
                  FilledButton.icon(
                    onPressed: () => context.go('/hatchery/onboarding'),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Correct and resubmit'),
                  )
                else if (pending && AppConfig.demoMode) ...[
                  const Text(
                    'DEMO ONLY · Use this to preview what happens after the super admin approves the request.',
                    style: TextStyle(color: AquaColors.muted),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await ref
                          .read(hatcheryJoinRepositoryProvider)
                          .demoReview(true);
                      ref.invalidate(myHatcheryJoinRequestProvider);
                    },
                    icon: const Icon(Icons.admin_panel_settings_outlined),
                    label: const Text('Demo: admin approves'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ApplicationLine extends StatelessWidget {
  const _ApplicationLine(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 86,
          child: Text(label, style: const TextStyle(color: AquaColors.muted)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _SetupScaffold extends StatelessWidget {
  const _SetupScaffold({
    required this.title,
    required this.step,
    required this.count,
    required this.body,
    required this.onNext,
    this.busy = false,
    this.nextLabel,
  });
  final String title;
  final int step, count;
  final Widget body;
  final VoidCallback onNext;
  final bool busy;
  final String? nextLabel;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(count == 1 ? title : 'Step ${step + 1} of $count'),
      leading: pageBackButton(context),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: (step + 1) / count),
          const SizedBox(height: 24),
          body,
          const SizedBox(height: 24),
          FilledButton(
            onPressed: busy ? null : onNext,
            child: Text(
              busy
                  ? 'Saving…'
                  : (nextLabel ??
                        (step == count - 1 ? 'Finish setup' : 'Continue')),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SetupFields extends StatelessWidget {
  const _SetupFields({
    required this.title,
    required this.detail,
    required this.children,
  });
  final String title, detail;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 5),
      Text(
        detail,
        style: Theme.of(
          context,
        ).textTheme.bodyLarge?.copyWith(color: AquaColors.muted),
      ),
      const SizedBox(height: 20),
      ...children,
    ],
  );
}

class JoinFarmScreen extends ConsumerStatefulWidget {
  const JoinFarmScreen({super.key});
  @override
  ConsumerState<JoinFarmScreen> createState() => _JoinFarmScreenState();
}

class _JoinFarmScreenState extends ConsumerState<JoinFarmScreen>
    with SessionDraftMixin<JoinFarmScreen> {
  @override
  String get sessionDraftKey => 'farm/join';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'name': name,
    'code': code,
  };

  final name = TextEditingController();
  final code = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> claim() async {
    if (name.text.trim().isEmpty || code.text.trim().isEmpty) {
      setState(() => error = 'Enter your name and invitation code.');
      return;
    }
    setState(() => busy = true);
    try {
      final repository = ref.read(appRepositoryProvider);
      await repository.updateProfileName(name.text);
      await submitSessionDraft(
        () => repository.claimFarmInvitation(code: code.text.trim()),
      );
      clearSessionDraft();
      ref.invalidate(seedFarmsProvider);
      ref.invalidate(activeFarmProvider);
      if (mounted) context.go('/farmer/home');
    } catch (e) {
      if (mounted) {
        setState(() => error = 'Invitation could not be claimed: $e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: pageBackButton(context),
      title: const Text('Join farm'),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Join your farm team',
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'Use the invitation code created by the farm owner. Your signed-in mobile number must match the invitation.',
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: AquaColors.muted),
          ),
          const SizedBox(height: 24),
          TextField(
            style: FormControlDesign.value,
            controller: name,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            decoration: const InputDecoration(labelText: 'Your name'),
          ),
          const SizedBox(height: 12),
          TextField(
            style: FormControlDesign.value,
            controller: code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Invitation code'),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(
              error!,
              style: const TextStyle(
                color: AquaColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy ? null : claim,
            child: Text(busy ? 'Joining…' : 'Join farm'),
          ),
        ],
      ),
    ),
  );
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.detail,
    required this.icon,
    required this.onTap,
  });
  final String title, detail;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AquaColors.brandSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: AquaColors.brand),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(detail, style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    ),
  );
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';
import '../../core/config/app_config.dart';
import '../../core/data/buyer_join_repository.dart';
import '../../core/domain/mobile_number.dart';
import '../../core/data/app_repository.dart';
import '../../core/data/hatchery_join_repository.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

enum _LoginMethod { email, phone }

const _demoAccountPhoneKey = 'aqualedger.demo.account-phone.v1';
const _demoFarmKey = 'aqualedger.demo.farm.v1';

class _LoginScreenState extends State<LoginScreen> {
  final phone = TextEditingController(text: '+91 ');
  final email = TextEditingController();
  final otpCode = TextEditingController();
  late _LoginMethod loginMethod;
  StreamSubscription<AuthState>? authSubscription;
  bool otpSent = false;
  bool emailLinkSent = false;
  bool busy = false;
  bool routingAfterSignIn = false;
  String? error;

  String get normalizedPhone =>
      phone.text.replaceAll(RegExp(r'\s+'), '').trim();

  @override
  void initState() {
    super.initState();
    // The existing no-config APK remains a simple mobile-OTP demo. A real
    // Supabase build opens with the free email option instead.
    loginMethod = AppConfig.hasSupabase
        ? _LoginMethod.email
        : _LoginMethod.phone;
    if (AppConfig.hasSupabase) {
      authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen(
        (state) {
          final hasSession = state.session != null;
          if (hasSession &&
              (state.event == AuthChangeEvent.signedIn ||
                  state.event == AuthChangeEvent.initialSession)) {
            unawaited(_continueAfterAuthentication());
          }
        },
      );
    }
  }

  @override
  void dispose() {
    authSubscription?.cancel();
    phone.dispose();
    email.dispose();
    otpCode.dispose();
    super.dispose();
  }

  void _chooseMethod(_LoginMethod value) {
    setState(() {
      loginMethod = value;
      otpSent = false;
      emailLinkSent = false;
      otpCode.clear();
      error = null;
    });
  }

  Future<void> _sendEmailLink() async {
    final address = email.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      setState(() => error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithOtp(
        email: address,
        emailRedirectTo: kIsWeb ? null : AppConfig.authRedirectUrl,
      );
      if (mounted) setState(() => emailLinkSent = true);
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not send the sign-in link. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (AppConfig.hasSupabase) {
        await Supabase.instance.client.auth.signInWithOtp(
          phone: normalizeMobile(normalizedPhone),
        );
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
      } else if (otpCode.text.trim() != '123456') {
        throw const AuthException('Demo code is 123456.');
      } else {
        final prefs = await SharedPreferences.getInstance();
        final savedPhone = prefs.getString(_demoAccountPhoneKey);
        if (savedPhone != null && savedPhone != verifiedPhone) {
          throw const AuthException(
            'This on-device demo workspace belongs to another mobile number. Sign in with the same number to restore its data.',
          );
        }
        await prefs.setString(_demoAccountPhoneKey, verifiedPhone);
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
    if (!mounted || routingAfterSignIn) return;
    routingAfterSignIn = true;
    try {
      if (!AppConfig.hasSupabase) {
        final prefs = await SharedPreferences.getInstance();
        final savedFarm = prefs.getString(_demoFarmKey)?.trim();
        if (mounted) {
          context.go(
            savedFarm != null && savedFarm.isNotEmpty
                ? '/farmer/home'
                : '/role',
          );
        }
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
        if (mounted) context.go('/role');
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
          context.go(ownsFarm || belongsToFarm ? '/farmer/home' : '/role');
        }
        return;
      }
      if (role == 'BUYER') {
        final application = await BuyerJoinRepository().current();
        if (mounted) {
          context.go(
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
          if (mounted) context.go('/hatchery/home');
          return;
        }
        final applications = await db
            .from('hatchery_join_requests')
            .select('id')
            .eq('applicant_user_id', uid)
            .limit(1);
        if (mounted) {
          context.go(
            (applications as List).isEmpty
                ? '/hatchery/onboarding'
                : '/hatchery/application',
          );
        }
        return;
      }
      if (mounted) context.go('/role');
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
      routingAfterSignIn = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AquaColors.brand,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(
                      Icons.water_drop_rounded,
                      color: Colors.white,
                      size: 32,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Welcome to BlueTrace',
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  'Your ponds, daily records and PL purchases—all in one place.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(color: AquaColors.muted),
                ),
                const SizedBox(height: 30),
                Text(
                  emailLinkSent
                      ? 'Check your email'
                      : otpSent
                      ? 'Verify your number'
                      : loginMethod == _LoginMethod.email
                      ? 'Sign in with email'
                      : 'Sign in with mobile',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                if (AppConfig.hasSupabase && !otpSent && !emailLinkSent) ...[
                  _LoginMethodPicker(
                    value: loginMethod,
                    onChanged: busy ? null : _chooseMethod,
                  ),
                  const SizedBox(height: 16),
                ],
                if (emailLinkSent)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AquaColors.brandSoft,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.mark_email_read_outlined,
                              color: AquaColors.brand,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Secure sign-in link sent',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Open the email sent to ${email.text.trim()} on this device. BlueTrace will open automatically.',
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => emailLinkSent = false),
                            child: const Text('Use another email'),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (loginMethod == _LoginMethod.email)
                  TextField(
                    controller: email,
                    enabled: !busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email address',
                      hintText: 'farmer01@gmail.com',
                    ),
                  )
                else if (!otpSent)
                  TextField(
                    controller: phone,
                    enabled: !busy,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(
                      labelText: 'Mobile number',
                      hintText: '+91 98765 43210',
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
                          onPressed: busy
                              ? null
                              : () => setState(() => otpSent = false),
                          child: const Text('Change'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: otpCode,
                    enabled: !busy,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: '6-digit OTP',
                      hintText: '123456',
                      counterText: '',
                    ),
                  ),
                ],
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
                if (!emailLinkSent)
                  FilledButton(
                    onPressed: busy
                        ? null
                        : loginMethod == _LoginMethod.email
                        ? _sendEmailLink
                        : (otpSent ? _verifyOtp : _sendOtp),
                    child: Text(
                      busy
                          ? 'Please wait…'
                          : loginMethod == _LoginMethod.email
                          ? 'Email me a sign-in link'
                          : (otpSent ? 'Verify & continue' : 'Send OTP'),
                    ),
                  ),
                if (otpSent)
                  TextButton(
                    onPressed: busy ? null : _sendOtp,
                    child: const Text('Resend code'),
                  ),
                if (AppConfig.hasSupabase && !otpSent && !emailLinkSent) ...[
                  const SizedBox(height: 18),
                  const _LoginDivider(),
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: busy ? null : _signInWithGoogle,
                    icon: const Icon(Icons.g_mobiledata_rounded, size: 28),
                    label: const Text('Continue with Google'),
                  ),
                ],
                if (AppConfig.demoMode) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Demo mode · use OTP 123456',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AquaColors.muted, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _LoginMethodPicker extends StatelessWidget {
  const _LoginMethodPicker({required this.value, required this.onChanged});
  final _LoginMethod value;
  final ValueChanged<_LoginMethod>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ChoiceChip(
          label: const Text('Email'),
          selected: value == _LoginMethod.email,
          onSelected: onChanged == null
              ? null
              : (_) => onChanged!(_LoginMethod.email),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: ChoiceChip(
          label: const Text('Mobile OTP'),
          selected: value == _LoginMethod.phone,
          onSelected: onChanged == null
              ? null
              : (_) => onChanged!(_LoginMethod.phone),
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
    }
    if (context.mounted) context.push(route);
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

class FarmerOnboardingScreen extends StatefulWidget {
  const FarmerOnboardingScreen({super.key});
  @override
  State<FarmerOnboardingScreen> createState() => _FarmerOnboardingScreenState();
}

class _FarmerOnboardingScreenState extends State<FarmerOnboardingScreen> {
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
          content: Text('Enter your name, farm name and location.'),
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
          'aqualedger.demo.farmer-name.v1',
          name.text.trim(),
        );
      }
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
  Widget build(BuildContext context) {
    return _SetupScaffold(
      title: 'Set up your farm',
      step: 0,
      count: 1,
      body: _SetupFields(
        title: 'Farm details',
        detail:
            'Add the basics first. You can create ponds from your dashboard next.',
        children: [
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Your name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: farm,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Farm name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: location,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Farm location'),
          ),
        ],
      ),
      busy: busy,
      onNext: finish,
    );
  }
}

class BuyerOnboardingScreen extends ConsumerStatefulWidget {
  const BuyerOnboardingScreen({super.key});
  @override
  ConsumerState<BuyerOnboardingScreen> createState() =>
      _BuyerOnboardingScreenState();
}

class _BuyerOnboardingScreenState extends ConsumerState<BuyerOnboardingScreen> {
  final company = TextEditingController(),
      contact = TextEditingController(),
      mobile = TextEditingController(),
      location = TextEditingController(),
      address = TextEditingController(),
      registration = TextEditingController(),
      notes = TextEditingController();
  bool vannamei = true, tiger = false, busy = false;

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
      await ref
          .read(buyerJoinRepositoryProvider)
          .submit(
            buyerName: company.text,
            contactPerson: contact.text,
            mobile: mobile.text,
            location: location.text,
            fullAddress: address.text,
            registrationNumber: registration.text,
            vannamei: vannamei,
            tiger: tiger,
            notes: notes.text,
          );
      ref.invalidate(myBuyerJoinRequestProvider);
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
          controller: company,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Company name'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: contact,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Contact person'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: mobile,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Business mobile'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: location,
          decoration: const InputDecoration(
            labelText: 'Place / town',
            hintText: 'Example: Gudivada, Andhra Pradesh',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: address,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Full address (optional)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: registration,
          decoration: const InputDecoration(
            labelText: 'Registration / licence number (optional)',
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Buy Vannamei'),
          value: vannamei,
          onChanged: (v) => setState(() => vannamei = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Buy Tiger'),
          value: tiger,
          onChanged: (v) => setState(() => tiger = v),
        ),
        const SizedBox(height: 8),
        TextField(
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
                    borderRadius: BorderRadius.circular(24),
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
    extends ConsumerState<HatcheryOnboardingScreen> {
  final company = TextEditingController(),
      contact = TextEditingController(),
      mobile = TextEditingController(),
      location = TextEditingController(),
      address = TextEditingController(),
      registration = TextEditingController(),
      notes = TextEditingController();
  bool vannamei = true, tiger = false, busy = false;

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
      await ref
          .read(hatcheryJoinRepositoryProvider)
          .submit(
            hatcheryName: company.text,
            contactPerson: contact.text,
            mobile: mobile.text,
            location: location.text,
            fullAddress: address.text,
            registrationNumber: registration.text,
            vannamei: vannamei,
            tiger: tiger,
            notes: notes.text,
          );
      ref.invalidate(myHatcheryJoinRequestProvider);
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
          controller: company,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Hatchery name'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: contact,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Contact person'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: mobile,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Business mobile'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: location,
          decoration: const InputDecoration(
            labelText: 'Place / town',
            hintText: 'Example: Gudivada, Andhra Pradesh',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: address,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Full address (optional)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: registration,
          decoration: const InputDecoration(
            labelText: 'Registration / licence number (optional)',
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Vannamei available'),
          value: vannamei,
          onChanged: (v) => setState(() => vannamei = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Tiger available'),
          value: tiger,
          onChanged: (v) => setState(() => tiger = v),
        ),
        const SizedBox(height: 8),
        TextField(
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
                    borderRadius: BorderRadius.circular(24),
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

class _JoinFarmScreenState extends ConsumerState<JoinFarmScreen> {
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
      await repository.claimFarmInvitation(code: code.text.trim());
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
            controller: name,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            decoration: const InputDecoration(labelText: 'Your name'),
          ),
          const SizedBox(height: 12),
          TextField(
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
        borderRadius: BorderRadius.circular(22),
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

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/account/presentation/account_access_layout.dart';
import 'corrective_widgets.dart';

final _campusEmail = RegExp(
  r'^[^@\s]+@(student\.)?tarc\.edu\.my$',
  caseSensitive: false,
);
bool isCorrectiveCampusEmail(String email) => _campusEmail.hasMatch(email);
const correctiveGuestEmailKey = 'uni360.corrective.guest_email';
final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _campusId = RegExp(r'^[A-Z0-9-]{3,40}$');
const _recoveryFlag = 'uni360_recovery';
const _confirmationFlag = 'uni360_confirm';

Uri get correctiveRecoveryUri => _authCallback(_recoveryFlag);
Uri get correctiveConfirmationUri => _authCallback(_confirmationFlag);

Uri _authCallback(String flag) => kIsWeb
    ? Uri(
        scheme: Uri.base.scheme,
        host: Uri.base.host,
        port: Uri.base.port,
        path: Uri.base.path,
        queryParameters: {flag: '1'},
      )
    : Uri.parse('com.example.uni360://auth/callback?$flag=1');

bool isCorrectiveRecoveryUri(Uri uri) =>
    _matchesAuthCallback(uri, _recoveryFlag);
bool isCorrectiveConfirmationUri(Uri uri) =>
    _matchesAuthCallback(uri, _confirmationFlag);

bool _matchesAuthCallback(Uri uri, String flag) {
  final expected = _authCallback(flag);
  return uri.scheme == expected.scheme &&
      uri.host == expected.host &&
      uri.port == expected.port &&
      uri.path == expected.path &&
      uri.queryParameters[flag] == '1';
}

class CorrectiveAccessScreen extends StatefulWidget {
  const CorrectiveAccessScreen({
    super.key,
    required this.client,
    required this.register,
    required this.darkAppearance,
    this.initialEmail,
  });
  final SupabaseClient client;
  final bool register;
  final ValueNotifier<bool> darkAppearance;
  final String? initialEmail;

  @override
  State<CorrectiveAccessScreen> createState() => _CorrectiveAccessScreenState();
}

class _CorrectiveAccessScreenState extends State<CorrectiveAccessScreen> {
  final _form = GlobalKey<FormState>();
  late final _emailField = TextEditingController(text: widget.initialEmail);
  final _name = TextEditingController();
  final _id = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  bool _obscureConfirmation = true;
  String? _notice;

  @override
  void dispose() {
    _emailField.dispose();
    _name.dispose();
    _id.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final email = _emailField.text.trim().toLowerCase();
      if (widget.register) {
        final response = await widget.client.auth.signUp(
          email: email,
          password: _password.text,
          emailRedirectTo: correctiveConfirmationUri.toString(),
          data: {
            'uni360_role': 'reporter',
            'campus_id': _id.text.trim().toUpperCase(),
            'full_name': _name.text.trim(),
          },
        );
        if (response.session != null) {
          await widget.client.auth.signOut(scope: SignOutScope.local);
        }
        if (mounted) {
          setState(
            () => _notice = 'Check your campus email for confirmation, then return to sign in.',
          );
        }
      } else {
        await widget.client.auth.resetPasswordForEmail(
          email,
          redirectTo: correctiveRecoveryUri.toString(),
        );
        if (mounted) {
          setState(
            () => _notice = 'If this email has an account, open its recovery link on this device.',
          );
        }
      }
    } on AuthException catch (error) {
      if (mounted) {
        setState(
          () => _notice = switch (error.code) {
            'weak_password' => 'Choose a stronger password.',
            'over_email_send_rate_limit' =>
              'An email was requested recently. Try again later.',
            'signup_disabled' =>
              'Reporter registration is temporarily unavailable.',
            _ => 'The request could not be completed. Check your details and try again.',
          },
        );
      }
    } on Exception {
      if (mounted) {
        setState(
          () => _notice = 'The request could not be completed. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountAccessLayout(
    page: widget.register
        ? AccountAccessPage.signUp
        : AccountAccessPage.recoverPassword,
    darkAppearance: widget.darkAppearance,
    onBack: () => Navigator.maybePop(context),
    builder: (_, style) => _accessForm(style),
  );

  Widget _accessForm(AccountAccessStyle style) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.register) ...[
          style.fieldSurface(
            TextFormField(
              controller: _name,
              enabled: !_busy,
              maxLength: 120,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: style
                  .fieldDecoration('Full name', Icons.person_outline_rounded)
                  .copyWith(counterText: ''),
              validator: (value) =>
                  (value?.trim().length ?? 0) < 2 ? 'Enter your name.' : null,
            ),
          ),
          const SizedBox(height: 10),
          style.fieldSurface(
            TextFormField(
              controller: _id,
              enabled: !_busy,
              maxLength: 40,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              decoration: style
                  .fieldDecoration('Student or staff ID', Icons.badge_outlined)
                  .copyWith(counterText: ''),
              validator: (value) =>
                  _campusId.hasMatch(value?.trim().toUpperCase() ?? '')
                  ? null
                  : 'Enter a valid campus ID.',
            ),
          ),
          const SizedBox(height: 10),
        ],
        style.fieldSurface(
          _emailInput(
            style.fieldDecoration(
              widget.register ? 'TAR UMT email' : 'Email',
              Icons.mail_outline_rounded,
            ),
          ),
        ),
        if (widget.register) ...[
          const SizedBox(height: 10),
          style.fieldSurface(
            TextFormField(
              controller: _password,
              enabled: !_busy,
              obscureText: _obscure,
              maxLength: 72,
              textInputAction: TextInputAction.next,
              decoration: style
                  .fieldDecoration('Password', Icons.lock_outline_rounded)
                  .copyWith(
                    counterText: '',
                    suffixIcon: style.passwordToggle(
                      obscured: _obscure,
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
              validator: (value) => (value?.length ?? 0) < 8
                  ? 'Use at least eight characters.'
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          style.fieldSurface(
            TextFormField(
              enabled: !_busy,
              obscureText: _obscureConfirmation,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: style
                  .fieldDecoration(
                    'Confirm Password',
                    Icons.lock_outline_rounded,
                  )
                  .copyWith(
                    suffixIcon: style.passwordToggle(
                      obscured: _obscureConfirmation,
                      onPressed: () => setState(
                        () => _obscureConfirmation = !_obscureConfirmation,
                      ),
                    ),
                  ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Confirm your password.';
                }
                return value == _password.text
                    ? null
                    : 'The passwords must match.';
              },
            ),
          ),
        ],
        const SizedBox(height: 18),
        AccountAccessButton(
          onPressed: _busy ? null : _submit,
          label: widget.register ? 'Create account' : 'Send recovery link',
        ),
        if (_notice case final notice?) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: style.secondarySurface(
              Padding(padding: const EdgeInsets.all(14), child: Text(notice)),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _emailInput(InputDecoration decoration) => TextFormField(
    controller: _emailField,
    enabled: !_busy,
    keyboardType: TextInputType.emailAddress,
    textInputAction: widget.register ? TextInputAction.next : null,
    decoration: decoration,
    validator: (value) =>
        (widget.register ? _campusEmail : _email).hasMatch(value?.trim() ?? '')
        ? null
        : (widget.register ? 'Enter your TAR UMT email.' : 'Enter your email.'),
  );
}

class CorrectivePasswordResetScreen extends StatefulWidget {
  const CorrectivePasswordResetScreen({
    super.key,
    required this.client,
    required this.onDone,
  });
  final SupabaseClient client;
  final VoidCallback onDone;

  @override
  State<CorrectivePasswordResetScreen> createState() =>
      _CorrectivePasswordResetScreenState();
}

class _CorrectivePasswordResetScreenState
    extends State<CorrectivePasswordResetScreen> {
  final _key = GlobalKey<FormState>();
  final _new = TextEditingController();
  bool _busy = false;
  String? _notice;

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_key.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await widget.client.auth.updateUser(UserAttributes(password: _new.text));
      await widget.client.auth.signOut(scope: SignOutScope.local);
      if (mounted) widget.onDone();
    } on Exception {
      if (mounted) {
        setState(() {
          _notice = 'The password could not be updated. Open a fresh recovery link if this one has expired.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Set a new password')),
    body: SafeArea(
      child: Form(
        key: _key,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: _new,
              enabled: !_busy,
              obscureText: true,
              maxLength: 72,
              decoration: const InputDecoration(labelText: 'New password'),
              validator: (value) => (value?.length ?? 0) < 8
                  ? 'Use at least eight characters.'
                  : null,
            ),
            TextFormField(
              enabled: !_busy,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Repeat new password',
              ),
              validator: (value) =>
                  value == _new.text ? null : 'The passwords must match.',
            ),
            correctiveGap(),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving' : 'Update password'),
            ),
            if (_notice case final notice?) ...[
              correctiveGap(),
              CorrectiveMessage(notice),
            ],
          ],
        ),
      ),
    ),
  );
}

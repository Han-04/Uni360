import 'package:flutter/material.dart';

import '../../../core/widgets/common.dart';
import '../account_controller.dart';
import '../account_repository.dart';
import 'account_access_layout.dart';
import 'admin_portal_button.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.controller,
    required this.darkAppearance,
    this.openAccess,
    this.openGuestReport,
    this.onFailedLogin,
    this.initialSignIn = false,
  });

  final AccountController controller;
  final ValueNotifier<bool> darkAppearance;
  final bool initialSignIn;
  final void Function(BuildContext context, bool register)? openAccess;
  final void Function(BuildContext context)? openGuestReport;
  final Future<void> Function(BuildContext context, String email)?
  onFailedLogin;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  late bool _signInForm = widget.initialSignIn;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (widget.controller.busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    try {
      await widget.controller.signIn(_email.text, _password.text);
    } on AccountException catch (error) {
      if (mounted) setState(() => _error = error.message);
      if (mounted) {
        await widget.onFailedLogin?.call(
          context,
          _email.text.trim().toLowerCase(),
        );
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _error = 'Could not load your account. Try again or contact your administrator.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final open = widget.openAccess;
      final welcome = open != null && !_signInForm;
      final busy = widget.controller.busy;
      final message = _error ?? widget.controller.sessionMessage;
      return AccountAccessLayout(
        page: welcome ? AccountAccessPage.welcome : AccountAccessPage.signIn,
        darkAppearance: widget.darkAppearance,
        onBack: open != null && !welcome ? _returnToWelcome : null,
        builder: (context, style) => welcome
            ? _welcomeActions(context, open, message, style)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _loginForm(context, busy, message, style),
                  const SizedBox(height: 23),
                  Center(
                    child: style.secondarySurface(
                      AdminPortalButton(style: style.secondaryButtonStyle),
                    ),
                  ),
                ],
              ),
      );
    },
  );

  void _returnToWelcome() {
    if (widget.controller.busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _password.clear();
      _obscure = true;
      _error = null;
      _signInForm = false;
    });
  }

  Widget _welcomeActions(
    BuildContext context,
    void Function(BuildContext, bool) open,
    String? message,
    AccountAccessStyle style,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (message != null) ...[
        InfoBanner(message, warning: true),
        const SizedBox(height: 12),
      ],
      AccountAccessButton(onPressed: () => setState(() => _signInForm = true)),
      const SizedBox(height: 16),
      style.secondarySurface(
        OutlinedButton.icon(
          style: style.secondaryButtonStyle,
          onPressed: () => open(context, true),
          icon: const Icon(Icons.person_add_alt_outlined, size: 20),
          label: const Text('Sign Up'),
        ),
      ),
      if (widget.openGuestReport case final openReport?) ...[
        const SizedBox(height: 32),
        style.secondarySurface(
          OutlinedButton.icon(
            style: style.secondaryButtonStyle.copyWith(
              side: WidgetStatePropertyAll(
                BorderSide(color: style.link, width: 1.5),
              ),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
            onPressed: () => openReport(context),
            icon: const Icon(Icons.qr_code_scanner),
            label: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 3,
              children: [
                const Text(
                  'Report an incident',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Tap to scan a Reporting QR',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: style.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  Widget _loginForm(
    BuildContext context,
    bool busy,
    String? message,
    AccountAccessStyle style,
  ) => AutofillGroup(
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          style.fieldSurface(
            TextFormField(
              controller: _email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              autocorrect: false,
              decoration: style.fieldDecoration(
                'Email',
                Icons.person_outline_rounded,
              ),
              validator: (value) =>
                  RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                      .hasMatch(value?.trim() ?? '')
                  ? null
                  : 'Enter a valid email address.',
            ),
          ),
          const SizedBox(height: 10),
          style.fieldSurface(
            TextFormField(
              controller: _password,
              enabled: !busy,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _login(),
              decoration: style
                  .fieldDecoration('Password', Icons.lock_outline_rounded)
                  .copyWith(
                    suffixIcon: style.passwordToggle(
                      obscured: _obscure,
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
              validator: (value) => value == null || value.isEmpty
                  ? 'Enter your password.'
                  : null,
            ),
          ),
          if (widget.openAccess case final open?)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: busy ? null : () => open(context, false),
                style: TextButton.styleFrom(foregroundColor: style.link),
                child: const Text('Forgot password'),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Forgot your password? Contact your administrator.',
                textAlign: TextAlign.center,
                style: TextStyle(color: style.muted),
              ),
            ),
          if (message != null) ...[
            InfoBanner(message, warning: true),
            const SizedBox(height: 12),
          ],
          AccountAccessButton(onPressed: busy ? null : _login),
        ],
      ),
    ),
  );
}

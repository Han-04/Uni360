import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/curved_back_button.dart';
import '../account_controller.dart';
import '../account_repository.dart';
import 'admin_portal_button.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.controller, this.openAccess});

  final AccountController controller;
  final void Function(BuildContext context, bool register)? openAccess;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _signInForm = false;
  bool _darkAppearance = false;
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
    } on Exception {
      if (mounted) {
        setState(() {
          _error = 'Could not load your account. Try again or contact your administrator.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: buildWorkerTheme(Theme.of(context)),
    child: ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _accessScreen(context),
    ),
  );

  Widget _accessScreen(BuildContext context) {
    final open = widget.openAccess;
    final welcome = open != null && !_signInForm;
    final busy = widget.controller.busy;
    final message = _error ?? widget.controller.sessionMessage;
    final base = Theme.of(context);
    final palette = _SignInPalette(_darkAppearance);
    return Theme(
      data: base.copyWith(
        colorScheme: _darkAppearance
            ? ColorScheme.fromSeed(
                seedColor: WorkerColors.blue,
                brightness: Brightness.dark,
              )
            : base.colorScheme,
        textTheme: base.textTheme.apply(
          bodyColor: palette.ink,
          displayColor: palette.ink,
        ),
        iconTheme: IconThemeData(color: palette.ink),
      ),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            _SignInBackdrop(palette: palette),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, viewport) {
                  final width = viewport.maxWidth.clamp(0.0, 460.0);
                  final topGap = welcome
                      ? ((viewport.maxHeight - 530) / 2).clamp(0.0, 115.0)
                      : ((viewport.maxHeight - 700) * .28).clamp(0.0, 70.0);
                  return SingleChildScrollView(
                    key: ValueKey(welcome),
                    child: Center(
                      child: SizedBox(
                        width: width,
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 8, 16, 0),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  if (open != null && !welcome)
                                    CurvedBackButton(
                                      onPressed: _returnToWelcome,
                                    )
                                  else
                                    const SizedBox(width: 48),
                                  DecoratedBox(
                                    decoration: palette.raised(16),
                                    child: IconButton(
                                      tooltip: _darkAppearance
                                          ? 'Use light appearance'
                                          : 'Use dark appearance',
                                      icon: Icon(
                                        _darkAppearance
                                            ? Icons.light_mode_rounded
                                            : Icons.dark_mode_rounded,
                                        size: 21,
                                      ),
                                      onPressed: () => setState(() {
                                        _darkAppearance = !_darkAppearance;
                                      }),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(height: topGap + 2),
                            _SignInMark(size: width * .40, palette: palette),
                            SizedBox(height: width * .047),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Text(
                                welcome ? 'Welcome to Uni360' : 'Welcome Back',
                                textAlign: TextAlign.center,
                                style: base.textTheme.headlineMedium?.copyWith(
                                  fontSize: (width * .072).clamp(23.0, 33.0),
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                  color: palette.ink,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: width * .118,
                              ),
                              child: Text(
                                welcome
                                    ? 'Report campus faults, follow repairs and manage maintenance work.'
                                    : 'Sign in to continue',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: welcome ? 14 : 11,
                                  fontWeight: FontWeight.w500,
                                  height: welcome ? 1.45 : null,
                                  letterSpacing: welcome ? null : 2.5,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                width * .118,
                                21,
                                width * .118,
                                32,
                              ),
                              child: welcome
                                  ? _welcomeActions(
                                      context,
                                      open,
                                      message,
                                      palette,
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _loginForm(
                                          context,
                                          busy,
                                          message,
                                          palette,
                                        ),
                                        const SizedBox(height: 23),
                                        Center(
                                          child: DecoratedBox(
                                            decoration: palette.raised(
                                              _secondaryButtonRadius,
                                            ),
                                            child: AdminPortalButton(
                                              style:
                                                  palette.secondaryButtonStyle,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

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
    _SignInPalette palette,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (message != null) ...[
        InfoBanner(message, warning: true),
        const SizedBox(height: 12),
      ],
      _SignInButton(onPressed: () => setState(() => _signInForm = true)),
      const SizedBox(height: 16),
      DecoratedBox(
        decoration: palette.raised(_secondaryButtonRadius),
        child: OutlinedButton.icon(
          style: palette.secondaryButtonStyle,
          onPressed: () => open(context, true),
          icon: const Icon(Icons.person_add_alt_outlined, size: 20),
          label: const Text('Sign Up'),
        ),
      ),
    ],
  );

  Widget _loginForm(
    BuildContext context,
    bool busy,
    String? message,
    _SignInPalette palette,
  ) => AutofillGroup(
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: palette.raised(_fieldRadius),
            child: TextFormField(
              controller: _email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              autocorrect: false,
              decoration: _signInField(
                'Email',
                Icons.person_outline_rounded,
                palette,
              ),
              validator: (value) =>
                  RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                      .hasMatch(value?.trim() ?? '')
                  ? null
                  : 'Enter a valid email address.',
            ),
          ),
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: palette.raised(_fieldRadius),
            child: TextFormField(
              controller: _password,
              enabled: !busy,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _login(),
              decoration:
                  _signInField(
                    'Password',
                    Icons.lock_outline_rounded,
                    palette,
                  ).copyWith(
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Show password' : 'Hide password',
                      color: palette.muted,
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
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
                style: TextButton.styleFrom(foregroundColor: palette.link),
                child: const Text('Forgot password'),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Forgot your password? Contact your administrator.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.muted),
              ),
            ),
          if (message != null) ...[
            InfoBanner(message, warning: true),
            const SizedBox(height: 12),
          ],
          _SignInButton(onPressed: busy ? null : _login),
        ],
      ),
    ),
  );
}

const _fieldRadius = 17.0;
const _secondaryButtonRadius = 16.0;

InputDecoration _signInField(
  String label,
  IconData icon,
  _SignInPalette palette,
) {
  const radius = BorderRadius.all(Radius.circular(_fieldRadius));
  return InputDecoration(
    labelText: label,
    floatingLabelBehavior: FloatingLabelBehavior.never,
    labelStyle: TextStyle(color: palette.muted, fontSize: 13),
    prefixIcon: Icon(icon, color: palette.muted, size: 22),
    filled: false,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
    focusedBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: palette.link, width: 1.4),
    ),
  );
}

class _SignInPalette {
  const _SignInPalette(this.dark);

  final bool dark;

  Color get ink => dark ? const Color(0xFFF4F7FF) : const Color(0xFF091634);
  Color get muted => dark ? const Color(0xFFBACAF0) : const Color(0xFF4C6086);
  Color get link => dark ? const Color(0xFFA5C3FF) : const Color(0xFF074BCD);

  ButtonStyle get secondaryButtonStyle => OutlinedButton.styleFrom(
    foregroundColor: link,
    side: BorderSide.none,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(_secondaryButtonRadius)),
    ),
  );

  BoxDecoration raised(double radius, {bool prominent = false}) =>
      BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: dark ? const Color(0xFF455C88) : const Color(0xEFFFFFFF),
          width: prominent ? 1.8 : 1.25,
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF344969), Color(0xFF283A5B), Color(0xFF213254)]
              : const [Color(0xFFF5F8FE), Color(0xFFE5ECFA), Color(0xFFD6E2FA)],
          stops: const [0, .34, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x403C578C) : const Color(0xDFFFFFFF),
            blurRadius: prominent ? 20 : 8,
            offset: const Offset(-3, -4),
          ),
          BoxShadow(
            color: dark ? const Color(0x990D1427) : const Color(0x6686A2D1),
            blurRadius: prominent ? 27 : 15,
            offset: Offset(4, prominent ? 13 : 8),
          ),
        ],
      );
}

class _SignInButton extends StatelessWidget {
  const _SignInButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    const shape = StadiumBorder();
    return DecoratedBox(
      decoration: onPressed == null
          ? const ShapeDecoration(shape: shape)
          : const ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(color: Color(0xC098D7FF), width: 1.1),
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF339EFA),
                  Color(0xFF0960E4),
                  Color(0xFF1E47CB),
                  Color(0xFF3F3DE7),
                ],
                stops: [0, .25, .72, 1],
              ),
              shadows: [
                BoxShadow(
                  color: Color(0x693A50EB),
                  blurRadius: 22,
                  offset: Offset(0, 11),
                ),
                BoxShadow(
                  color: Color(0x503697FF),
                  blurRadius: 12,
                  offset: Offset(0, 3),
                ),
              ],
            ),
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 38),
              child: Text(
                onPressed == null ? 'Please wait…' : 'Login',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (onPressed != null)
              const Align(
                alignment: AlignmentDirectional.centerEnd,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0x8F7FB8FF), Color(0x55425EF5)],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.arrow_forward_rounded, size: 19),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SignInMark extends StatelessWidget {
  const _SignInMark({required this.size, required this.palette});

  final double size;
  final _SignInPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: palette.raised(size * .30, prominent: true),
    padding: const EdgeInsets.all(4),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .275),
        gradient: RadialGradient(
          center: const Alignment(.10, -.16),
          radius: .74,
          colors: palette.dark
              ? const [Color(0xFF223352), Color(0x003B4E71)]
              : const [Color(0xFFCCD9F0), Color(0x00F5FAFF)],
        ),
      ),
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFC5E9FF),
                  Color(0xFF4B9FFF),
                  Color(0xFF0649D7),
                  Color(0xFF132BA3),
                ],
                stops: [0, .34, .68, 1],
              ).createShader(bounds),
              child: Icon(Icons.shield_rounded, size: size * .70),
            ),
            Icon(
              Icons.shield_outlined,
              size: size * .45,
              color: const Color(0xFFF1F8FF),
              shadows: const [
                Shadow(
                  color: Color(0x8F06337F),
                  blurRadius: 5,
                  offset: Offset(0, 2),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _SignInBackdrop extends StatelessWidget {
  const _SignInBackdrop({required this.palette});

  final _SignInPalette palette;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(.15, -.21),
        radius: 1.12,
        colors: palette.dark
            ? const [Color(0xFF293A5A), Color(0xFF192641), Color(0xFF121B33)]
            : const [Color(0xFFF0F4FD), Color(0xFFE0E9F9), Color(0xFFD5E2F9)],
      ),
    ),
    child: LayoutBuilder(
      builder: (context, viewport) {
        final width = viewport.maxWidth.clamp(0.0, 460.0);
        return Stack(
          children: [
            Positioned(
              top: -width * .38,
              left: -width * .36,
              child: _EdgeDisc(size: width * .68, dark: palette.dark, rim: .08),
            ),
            Positioned(
              top: width * .33,
              right: -width * .10,
              child: _EdgeDisc(size: width * .26, dark: palette.dark),
            ),
            Positioned(
              bottom: -width * .41,
              left: -width * .27,
              child: _EdgeDisc(size: width * .62, dark: palette.dark, rim: .06),
            ),
            Positioned(
              bottom: -width * .55,
              right: -width * .44,
              child: _EdgeDisc(size: width * .85, dark: palette.dark, rim: .05),
            ),
          ],
        );
      },
    ),
  );
}

class _EdgeDisc extends StatelessWidget {
  const _EdgeDisc({required this.size, required this.dark, this.rim = 0});

  final double size;
  final double rim;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size * rim),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const [Color(0xFF29477B), Color(0xFF526FA9), Color(0xFF253F79)]
            : const [Color(0xFFEAF4FF), Color(0xFFD5E7FF), Color(0xFF80ACFC)],
      ),
      border: Border.all(color: dark ? const Color(0xFF5980BC) : Colors.white),
      boxShadow: [
        BoxShadow(
          color: dark ? const Color(0x99101C34) : const Color(0x6384A0D4),
          blurRadius: 23,
          offset: const Offset(5, 9),
        ),
      ],
    ),
    child: rim == 0
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: dark ? const Color(0xFF7092CF) : Colors.white,
                width: 1.5,
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? const [Color(0xFF213455), Color(0xFF344E7D)]
                    : const [Color(0xFFF1F6FD), Color(0xFFCEDDF8)],
              ),
              boxShadow: [
                BoxShadow(
                  color: dark
                      ? const Color(0xAA17244E)
                      : const Color(0x685180EC),
                  blurRadius: 13,
                  offset: const Offset(3, 6),
                ),
              ],
            ),
          ),
  );
}

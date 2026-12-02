import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/neomorphic_theme.dart';
import '../../../core/widgets/curved_back_button.dart';

enum AccountAccessPage {
  welcome(
    'Welcome to Uni360',
    'Report campus faults, follow repairs and manage maintenance work.',
  ),
  signIn('Welcome Back', 'Sign in to continue'),
  signUp(
    'Create a reporter account',
    'Use your TAR UMT email to register as a campus reporter.',
  ),
  recoverPassword(
    'Recover your account',
    'Enter the email associated with your Uni360 account.',
  );

  const AccountAccessPage(this.title, this.subtitle);

  final String title;
  final String subtitle;
}

class AccountAccessLayout extends StatelessWidget {
  const AccountAccessLayout({
    super.key,
    required this.page,
    required this.darkAppearance,
    required this.builder,
    this.onBack,
  });

  final AccountAccessPage page;
  final ValueNotifier<bool> darkAppearance;
  final Widget Function(BuildContext, AccountAccessStyle) builder;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: darkAppearance,
    builder: (context, dark, _) {
      final base = buildWorkerTheme(Theme.of(context));
      final style = AccountAccessStyle(dark);
      return Theme(
        data: style.applyTo(base),
        child: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              NeomorphicBackdrop(palette: style),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, viewport) {
                    final width = viewport.maxWidth.clamp(0.0, 460.0);
                    final topGap = switch (page) {
                      AccountAccessPage.welcome ||
                      AccountAccessPage.recoverPassword =>
                        ((viewport.maxHeight - 530) / 2).clamp(0.0, 115.0),
                      AccountAccessPage.signIn =>
                        ((viewport.maxHeight - 700) * .28).clamp(0.0, 70.0),
                      AccountAccessPage.signUp => 10.0,
                    };
                    final signingIn = page == AccountAccessPage.signIn;
                    return SingleChildScrollView(
                      key: ValueKey(page),
                      child: Center(
                        child: SizedBox(
                          width: width,
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  8,
                                  16,
                                  0,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    if (onBack != null)
                                      CurvedBackButton(onPressed: onBack)
                                    else
                                      const SizedBox(width: 48),
                                    NeomorphicAppearanceButton(
                                      darkAppearance: darkAppearance,
                                      palette: style,
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(height: topGap + 2),
                              _SignInMark(
                                size:
                                    width *
                                    (page == AccountAccessPage.signUp
                                        ? .29
                                        : .40),
                                palette: style,
                              ),
                              SizedBox(height: width * .047),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Text(
                                  page.title,
                                  textAlign: TextAlign.center,
                                  style: base.textTheme.headlineMedium
                                      ?.copyWith(
                                        fontSize: (width * .072).clamp(
                                          23.0,
                                          33.0,
                                        ),
                                        height: 1.15,
                                        fontWeight: FontWeight.w700,
                                        color: style.ink,
                                      ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: width * .118,
                                ),
                                child: Text(
                                  page.subtitle,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: style.muted,
                                    fontSize: signingIn ? 11 : 14,
                                    fontWeight: FontWeight.w500,
                                    height: signingIn ? null : 1.45,
                                    letterSpacing: signingIn ? 2.5 : null,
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
                                child: builder(context, style),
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
    },
  );
}

const _fieldRadius = 17.0;
const _secondaryButtonRadius = 16.0;

class AccountAccessStyle extends NeomorphicPalette {
  const AccountAccessStyle(super.dark);

  Widget fieldSurface(Widget child) =>
      DecoratedBox(decoration: raised(_fieldRadius), child: child);

  Widget secondarySurface(Widget child) =>
      DecoratedBox(decoration: raised(_secondaryButtonRadius), child: child);

  InputDecoration fieldDecoration(String label, IconData icon) {
    const outline = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(_fieldRadius)),
      borderSide: BorderSide.none,
    );
    return InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      labelStyle: TextStyle(color: muted, fontSize: 13),
      prefixIcon: Icon(icon, color: muted, size: 22),
      filled: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      border: outline,
      enabledBorder: outline,
      disabledBorder: outline,
      errorBorder: outline,
      focusedErrorBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: BorderSide(color: link, width: 1.4),
      ),
    );
  }

  Widget passwordToggle({
    required bool obscured,
    required VoidCallback onPressed,
  }) => IconButton(
    tooltip: obscured ? 'Show password' : 'Hide password',
    color: muted,
    onPressed: onPressed,
    icon: Icon(
      obscured ? Icons.visibility_off_outlined : Icons.visibility_outlined,
    ),
  );

  ButtonStyle get secondaryButtonStyle => OutlinedButton.styleFrom(
    foregroundColor: link,
    side: BorderSide.none,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(_secondaryButtonRadius)),
    ),
  );
}

class AccountAccessButton extends StatelessWidget {
  const AccountAccessButton({
    super.key,
    required this.onPressed,
    this.label = 'Login',
  });

  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => NeomorphicPrimaryButton(
    onPressed: onPressed,
    label: onPressed == null ? 'Please wait…' : label,
  );
}

class _SignInMark extends StatelessWidget {
  const _SignInMark({required this.size, required this.palette});

  final double size;
  final AccountAccessStyle palette;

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

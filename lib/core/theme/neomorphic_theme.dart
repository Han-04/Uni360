import 'dart:ui';

import 'package:flutter/material.dart';

import '../widgets/curved_back_button.dart';
import 'app_theme.dart';

class NeomorphicPalette {
  const NeomorphicPalette(this.dark);

  final bool dark;

  Color get ink => dark ? const Color(0xFFF4F7FF) : const Color(0xFF091634);
  Color get muted => dark ? const Color(0xFFBACAF0) : const Color(0xFF4C6086);
  Color get link => dark ? const Color(0xFFA5C3FF) : const Color(0xFF074BCD);

  static const blueGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF339EFA),
      Color(0xFF0960E4),
      Color(0xFF1E47CB),
      Color(0xFF3F3DE7),
    ],
    stops: [0, .25, .72, 1],
  );

  ThemeData applyTo(ThemeData workerTheme) => workerTheme.copyWith(
    colorScheme: dark
        ? ColorScheme.fromSeed(
            seedColor: WorkerColors.blue,
            brightness: Brightness.dark,
          )
        : workerTheme.colorScheme,
    textTheme: workerTheme.textTheme.apply(bodyColor: ink, displayColor: ink),
    iconTheme: IconThemeData(color: ink),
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

class NeomorphicGlassHeaderBackground extends StatelessWidget {
  const NeomorphicGlassHeaderBackground({super.key, required this.palette});

  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) {
    final dark = palette.dark;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? [
                      const Color(0xFF1F2F4D).withValues(alpha: 0.72),
                      const Color(0xFF142139).withValues(alpha: 0.56),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.68),
                      const Color(0xFFE6EEFC).withValues(alpha: 0.44),
                    ],
            ),
            border: Border(
              bottom: BorderSide(
                color: dark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.white.withValues(alpha: 0.8),
                width: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NeomorphicGlassIconSlot extends StatelessWidget {
  const NeomorphicGlassIconSlot({
    super.key,
    required this.palette,
    required this.child,
  });

  final NeomorphicPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = palette.dark;
    return Center(
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: dark
              ? Colors.white.withValues(alpha: 0.09)
              : Colors.white.withValues(alpha: 0.68),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.92),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: dark
                  ? const Color(0x40060B18)
                  : const Color(0x1F4C6FA8),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class NeomorphicAppearanceButton extends StatelessWidget {
  const NeomorphicAppearanceButton({
    super.key,
    required this.darkAppearance,
    required this.palette,
  });

  final ValueNotifier<bool> darkAppearance;
  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) => NeomorphicGlassIconSlot(
    palette: palette,
    child: IconButton(
      padding: EdgeInsets.zero,
      tooltip: palette.dark ? 'Use light appearance' : 'Use dark appearance',
      icon: Icon(
        palette.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
        size: 19,
        color: palette.dark ? const Color(0xFFFCD34D) : palette.link,
      ),
      onPressed: () => darkAppearance.value = !palette.dark,
    ),
  );
}

class NeomorphicPage extends StatelessWidget {
  const NeomorphicPage({
    super.key,
    required this.title,
    required this.builder,
    this.titleStyle,
    this.darkAppearance,
    this.actions = const [],
    this.bottomNavigationBar,
  });

  final String title;
  final TextStyle? titleStyle;
  final Widget Function(BuildContext, NeomorphicPalette) builder;
  final ValueNotifier<bool>? darkAppearance;
  final List<Widget> actions;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) {
    final appearance = darkAppearance;
    if (appearance == null) {
      return _page(context, Theme.of(context).brightness == Brightness.dark);
    }
    return ValueListenableBuilder<bool>(
      valueListenable: appearance,
      builder: (context, dark, _) => _page(context, dark),
    );
  }

  Widget _page(BuildContext context, bool dark) {
    final palette = NeomorphicPalette(dark);
    final theme = palette.applyTo(buildWorkerTheme(Theme.of(context)));
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: dark
            ? theme.colorScheme.surface
            : theme.scaffoldBackgroundColor,
        appBarTheme: dark
            ? theme.appBarTheme.copyWith(
                backgroundColor: theme.colorScheme.surface,
                foregroundColor: palette.ink,
              )
            : theme.appBarTheme,
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          fillColor: dark ? const Color(0xFF283A5B) : const Color(0xFFE9F0FC),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: palette.muted.withValues(alpha: .45)),
          ),
        ),
      ),
      child: Scaffold(
        bottomNavigationBar: bottomNavigationBar,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          toolbarHeight: 60,
          scrolledUnderElevation: 0,
          elevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: palette.ink,
          flexibleSpace: NeomorphicGlassHeaderBackground(palette: palette),
          leading: switch (CurvedBackButton.forRoute(context)) {
            final button? => Padding(
              padding: const EdgeInsets.only(left: 12),
              child: NeomorphicGlassIconSlot(palette: palette, child: button),
            ),
            null => null,
          },
          title: Text(
            title,
            style:
                titleStyle ??
                TextStyle(
                  color: palette.ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
          ),
          actions: [
            if (darkAppearance case final appearance?)
              NeomorphicAppearanceButton(
                darkAppearance: appearance,
                palette: palette,
              ),
            for (final action in actions) ...[
              const SizedBox(width: 8),
              NeomorphicGlassIconSlot(palette: palette, child: action),
            ],
            const SizedBox(width: 14),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            NeomorphicBackdrop(palette: palette),
            SafeArea(
              child: Builder(builder: (context) => builder(context, palette)),
            ),
          ],
        ),
      ),
    );
  }
}

class NeomorphicPanel extends StatelessWidget {
  const NeomorphicPanel({
    super.key,
    required this.palette,
    required this.child,
    this.onTap,
    this.prominent = false,
    this.padding = const EdgeInsets.all(16),
  });

  final NeomorphicPalette palette;
  final Widget child;
  final VoidCallback? onTap;
  final bool prominent;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: palette.raised(20, prominent: prominent),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : InkWell(
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            ),
    ),
  );
}

class NeomorphicPrimaryButton extends StatelessWidget {
  const NeomorphicPrimaryButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon = Icons.arrow_forward_rounded,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData icon;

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
              gradient: NeomorphicPalette.blueGradient,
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
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (onPressed != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0x8F7FB8FF), Color(0x55425EF5)],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(icon, size: 19),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class NeomorphicIconTile extends StatelessWidget {
  const NeomorphicIconTile(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: NeomorphicPalette.blueGradient,
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(
          color: Color(0x503697FF),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Icon(icon, color: Colors.white, size: 22),
    ),
  );
}

class NeomorphicBackdrop extends StatelessWidget {
  const NeomorphicBackdrop({super.key, required this.palette});

  final NeomorphicPalette palette;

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

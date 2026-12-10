import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/neomorphic_theme.dart';
import '../../../core/utils/photo_upload.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/curved_back_button.dart';
import '../../../features/workforce/worker_profile_repository.dart';
import '../../../features/workforce/worker_profile_section.dart';
import '../account.dart';
import '../account_controller.dart';
import '../account_repository.dart';
import '../supabase_account_repository.dart';
import 'account_access_layout.dart' show AccountAccessButton;
import 'profile_avatar.dart';

class AccountProfileScreen extends StatelessWidget {
  const AccountProfileScreen({
    super.key,
    required this.controller,
    this.darkAppearance,
    this.workforceDetails,
    this.loadWorkerProfile,
    this.workerStatus,
  });
  final AccountController controller;
  final ValueNotifier<bool>? darkAppearance;
  final Widget? workforceDetails;
  final WorkerProfileLoader? loadWorkerProfile;
  final Widget? workerStatus;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final profile = controller.account;
      if (profile == null) return const SizedBox.shrink();
      if (profile.role == AccountRole.worker ||
          profile.role == AccountRole.reporter) {
        if (darkAppearance != null) {
          final palette = NeomorphicPalette(
            Theme.of(context).brightness == Brightness.dark,
          );
          return _workerProfile(context, profile, palette);
        }
        return Theme(
          data: buildWorkerTheme(Theme.of(context)),
          child: Builder(
            builder: (context) => _workerProfile(
              context,
              profile,
              const NeomorphicPalette(false),
            ),
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: AccountAvatar(controller: controller, profile: profile),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              profile.name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 21),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  profile.role.label,
                  style: const TextStyle(color: AppColors.muted),
                ),
                ?workerStatus,
              ],
            ),
          ),
          const SectionHeading('Personal details'),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ReadOnly(label: 'FULL NAME', value: profile.name),
                const SizedBox(height: 16),
                _ReadOnly(
                  label: 'PHONE NUMBER',
                  value: profile.phone.isEmpty ? 'Not added' : profile.phone,
                ),
                const SizedBox(height: 16),
                _ReadOnly(label: 'EMPLOYEE ID', value: profile.employeeId),
                const SizedBox(height: 16),
                _ReadOnly(label: 'EMAIL', value: profile.email),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => _edit(context, profile),
                  child: const Text('Update Profile'),
                ),
              ],
            ),
          ),
          ?workforceDetails,
          const SectionHeading('Account'),
          OutlinedButton.icon(
            onPressed: () => _changePassword(context),
            icon: const Icon(Icons.lock_outline),
            label: const Text('Change password'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _confirmSignOut(
              context,
              dark: Theme.of(context).brightness == Brightness.dark,
            ),
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
        ],
      );
    },
  );

  Future<void> _edit(BuildContext context, Account profile) async {
    final theme = Theme.of(context);
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: theme,
          child: _EditProfile(
            controller: controller,
            original: profile,
            darkAppearance: darkAppearance,
          ),
        ),
      ),
    );
    if (changed == true && context.mounted) {
      showMessage(context, 'Profile updated.');
    }
  }

  void _changePassword(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _PasswordScreen(
          controller: controller,
          darkAppearance: darkAppearance,
        ),
      ),
    );
  }

  Future<void> _confirmSignOut(
    BuildContext context, {
    required bool dark,
  }) async {
    final palette = NeomorphicPalette(dark);
    final profile = controller.account;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.white.withValues(alpha: 0.62);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.9);
    const danger = Color(0xFFEF4444);

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: dark ? 0.62 : 0.36),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: NeomorphicPanel(
            palette: palette,
            prominent: true,
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top-right close pill
                Align(
                  alignment: Alignment.topRight,
                  child: Material(
                    color: innerBg,
                    shape: CircleBorder(side: BorderSide(color: innerBorder)),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.pop(dialogContext, false),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: palette.muted,
                        ),
                      ),
                    ),
                  ),
                ),

                // Layered glowing logout icon badge
                Center(
                  child: Container(
                    width: 68,
                    height: 68,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: danger.withValues(alpha: dark ? 0.18 : 0.12),
                      border: Border.all(
                        color: danger.withValues(alpha: dark ? 0.35 : 0.24),
                        width: 1.5,
                      ),
                    ),
                    child: Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFF43F5E), Color(0xFFDC2626)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x4DEF4444),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.logout_rounded,
                        size: 26,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  'Sign out of Uni360?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'You’ll need to sign in again to access your tasks, attendance, and leave requests.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),

                if (profile != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: innerBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: innerBorder),
                    ),
                    child: Row(
                      children: [
                        AccountAvatar(
                          controller: controller,
                          profile: profile,
                          dimension: 36,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                profile.email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),

                // Primary destructive pill CTA
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFF43F5E), Color(0xFFDC2626)],
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4DEF4444),
                        blurRadius: 14,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => Navigator.pop(dialogContext, true),
                      child: const SizedBox(
                        height: 48,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.logout_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Sign out',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Secondary frosted cancel pill
                Material(
                  color: innerBg,
                  shape: StadiumBorder(side: BorderSide(color: innerBorder)),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => Navigator.pop(dialogContext, false),
                    child: SizedBox(
                      height: 46,
                      child: Center(
                        child: Text(
                          'Stay signed in',
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed == true) {
      await controller.signOut();
    }
  }

  Widget _workerProfile(
    BuildContext context,
    Account profile,
    NeomorphicPalette palette,
  ) {
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final dividerColor = palette.muted.withValues(alpha: dark ? 0.18 : 0.14);
    const danger = Color(0xFFEF4444);

    Widget detailTile({
      required IconData icon,
      required String label,
      required String value,
    }) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: innerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: innerBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: palette.link.withValues(alpha: dark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: palette.link),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    Widget accountActionRow({
      required IconData icon,
      required String title,
      required String subtitle,
      required Color accentColor,
      required VoidCallback onTap,
      bool destructive = false,
    }) => InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: dark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 19, color: accentColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: destructive
                          ? (dark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFDC2626))
                          : palette.ink,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: innerBg,
                shape: BoxShape.circle,
                border: Border.all(color: innerBorder),
              ),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: accentColor,
              ),
            ),
          ],
        ),
      ),
    );

    return ListTileTheme(
      iconColor: palette.link,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          10,
          18,
          104 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // Frosted Profile Hero Card
          NeomorphicPanel(
            palette: palette,
            prominent: true,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: Material(
                    color: innerBg,
                    shape: CircleBorder(side: BorderSide(color: innerBorder)),
                    child: IconButton(
                      tooltip: 'Edit profile',
                      visualDensity: VisualDensity.compact,
                      color: palette.link,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _edit(context, profile),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => _edit(context, profile),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: palette.link.withValues(alpha: 0.38),
                        width: 2.2,
                      ),
                    ),
                    child: AccountAvatar(
                      controller: controller,
                      profile: profile,
                      dimension: 74,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  profile.name,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  profile.email,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.link.withValues(
                          alpha: dark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: palette.link.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Text(
                        profile.role.label,
                        style: TextStyle(
                          color: palette.link,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    ?workerStatus,
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Personal Details & Credentials
          WorkerProfileSection(
            workerId: profile.id,
            showCredentials: profile.role == AccountRole.worker,
            load: loadWorkerProfile,
            palette: palette,
            darkAppearance: darkAppearance,
            details: (jobRole) => NeomorphicPanel(
              palette: palette,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'PERSONAL DETAILS',
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 12),
                  detailTile(
                    icon: Icons.badge_outlined,
                    label: profile.role == AccountRole.reporter
                        ? 'Campus ID'
                        : 'Employee ID',
                    value: profile.employeeId,
                  ),
                  const SizedBox(height: 8),
                  detailTile(
                    icon: Icons.phone_outlined,
                    label: 'Phone number',
                    value: profile.phone.isEmpty ? 'Not added' : profile.phone,
                  ),
                  const SizedBox(height: 8),
                  if (profile.role == AccountRole.worker)
                    detailTile(
                      icon: Icons.work_outline_rounded,
                      label: 'Job role',
                      value: jobRole,
                    ),
                  if (profile.role == AccountRole.reporter)
                    detailTile(
                      icon: Icons.mail_outline,
                      label: 'Email',
                      value: profile.email,
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 44,
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.link.withValues(
                          alpha: dark ? 0.22 : 0.12,
                        ),
                        foregroundColor: palette.link,
                        side: BorderSide(
                          color: palette.link.withValues(alpha: 0.3),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: () => _edit(context, profile),
                      icon: const Icon(
                        Icons.manage_accounts_outlined,
                        size: 18,
                      ),
                      label: const Text('Update Profile'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Attendance & Leave card
          ?workforceDetails,

          // Account section
          const SizedBox(height: 14),
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                  child: Text(
                    'Account',
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                accountActionRow(
                  icon: Icons.lock_outline_rounded,
                  title: 'Change password',
                  subtitle: 'Update your sign-in password',
                  accentColor: palette.link,
                  onTap: () => _changePassword(context),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Divider(height: 1, color: dividerColor),
                ),
                accountActionRow(
                  icon: Icons.logout_rounded,
                  title: 'Sign out',
                  subtitle: 'Sign out of Uni360 on this device',
                  accentColor: danger,
                  destructive: true,
                  onTap: () => _confirmSignOut(context, dark: dark),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AccountAvatar extends StatefulWidget {
  const AccountAvatar({
    super.key,
    required this.controller,
    required this.profile,
    this.preview,
    this.dimension = 76,
  });
  final AccountController controller;
  final Account profile;
  final Uint8List? preview;
  final double dimension;

  @override
  State<AccountAvatar> createState() => _AccountAvatarState();
}

class _AccountAvatarState extends State<AccountAvatar> {
  late var _photo = widget.controller.profilePhoto(widget.profile);

  @override
  void didUpdateWidget(AccountAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.photoPath != widget.profile.photoPath ||
        oldWidget.profile.id != widget.profile.id ||
        oldWidget.controller != widget.controller) {
      _photo = widget.controller.profilePhoto(widget.profile);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    key: ValueKey((
      widget.controller,
      widget.profile.id,
      widget.profile.photoPath,
    )),
    future: _photo,
    builder: (context, snapshot) {
      if (widget.preview == null &&
          widget.profile.photoPath != null &&
          snapshot.connectionState == ConnectionState.waiting) {
        return SizedBox.square(
          dimension: widget.dimension,
          child: const Center(
            child: CircularProgressIndicator.adaptive(
              semanticsLabel: 'Loading profile photo',
            ),
          ),
        );
      }
      return ProfileAvatar(
        name: widget.profile.name,
        dimension: widget.dimension,
        preview: widget.preview ?? snapshot.data,
      );
    },
  );
}

class _EditProfile extends StatefulWidget {
  const _EditProfile({
    required this.controller,
    required this.original,
    this.darkAppearance,
  });
  final AccountController controller;
  final Account original;
  final ValueNotifier<bool>? darkAppearance;

  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.original.name);
  late final _phone = TextEditingController(text: widget.original.phone);
  Uint8List? _photo;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (picked == null || !mounted) return;
      if (await picked.length() > SupabaseAccountRepository.maxPhotoBytes) {
        throw const FormatException('Choose a photo up to 5 MB.');
      }
      final bytes = await picked.readAsBytes();
      photoUploadType(bytes);
      if (mounted) setState(() => _photo = bytes);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not open the photo. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.updateProfile(
        _name.text,
        _phone.text,
        photo: _photo,
      );
      if (mounted) Navigator.pop(context, true);
    } on AccountException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not update your profile. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appearance = widget.darkAppearance;
    return PopScope(
      canPop: !_busy,
      child: appearance == null
          ? Scaffold(
              appBar: AppBar(
                leading: widget.original.role == AccountRole.worker
                    ? CurvedBackButton.forRoute(context)
                    : null,
                title: const Text('Edit profile'),
              ),
              body: SafeArea(child: _formBody()),
            )
          : NeomorphicPage(
              title: 'Edit profile',
              darkAppearance: appearance,
              builder: (_, palette) => _formBody(palette),
            ),
    );
  }

  InputDecoration _profileInputDecoration({
    required String label,
    required String hint,
    required IconData icon,
    required bool dark,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
    ),
    hintStyle: TextStyle(
      fontSize: 13.5,
      color: dark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
    ),
    prefixIcon: Icon(
      icon,
      size: 20,
      color: dark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
    ),
    filled: true,
    fillColor: dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.62),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    counterText: '',
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: dark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.9),
      ),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: dark
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFD5E1F6),
      ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
        width: 1.6,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFEF4444)),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.6),
    ),
  );

  Widget _formBody([NeomorphicPalette? palette]) {
    final dark = palette?.dark ?? false;
    final cardBg = dark ? const Color(0xFF172235) : Colors.white;
    final cardBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : const Color(0xFFE2E8F0);
    final subtleBg = palette != null
        ? (dark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.white.withValues(alpha: 0.56))
        : (dark
              ? Colors.white.withValues(alpha: 0.05)
              : const Color(0xFFF8FAFC));
    final innerBorder = palette != null
        ? (dark
              ? Colors.white.withValues(alpha: 0.1)
              : Colors.white.withValues(alpha: 0.85))
        : cardBorder;
    final ink = palette?.ink ?? const Color(0xFF0F172A);
    final muted = palette?.muted ?? const Color(0xFF64748B);
    final accent = dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    final accentSoft = dark ? const Color(0x333B82F6) : const Color(0xFFEFF6FF);

    Widget surfaceCard({
      required EdgeInsets padding,
      required Widget child,
      bool prominent = false,
    }) {
      if (palette != null) {
        return NeomorphicPanel(
          palette: palette,
          prominent: prominent,
          padding: padding,
          child: child,
        );
      }
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: cardBorder),
          boxShadow: dark
              ? const []
              : const [
                  BoxShadow(
                    color: Color(0x120F172A),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
        ),
        child: child,
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Elevated Profile Photo Hero Card (frosted NeomorphicPanel)
                  surfaceCard(
                    prominent: true,
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                    child: Column(
                      children: [
                        GestureDetector(
                          onTap: _busy ? null : _choosePhoto,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.35),
                                    width: 2.5,
                                  ),
                                ),
                                child: AccountAvatar(
                                  controller: widget.controller,
                                  profile: widget.original,
                                  preview: _photo,
                                  dimension: 96,
                                ),
                              ),
                              Positioned(
                                right: -2,
                                bottom: 2,
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF2563EB),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: cardBg,
                                      width: 2.5,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x332563EB),
                                        blurRadius: 8,
                                        offset: Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.camera_alt_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          widget.original.name,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: accentSoft,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                widget.original.role.label,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ),
                            if (_photo != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: dark
                                      ? const Color(0x3310B981)
                                      : const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  'New photo selected',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: dark
                                        ? const Color(0xFF6EE7B7)
                                        : const Color(0xFF059669),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: accentSoft,
                                foregroundColor: accent,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 11,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _busy ? null : _choosePhoto,
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                              label: Text(
                                _photo == null
                                    ? 'Choose profile photo'
                                    : 'Change photo',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (_photo != null)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: muted,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => setState(() => _photo = null),
                                icon: const Icon(Icons.undo_rounded, size: 17),
                                label: const Text(
                                  'Reset',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'JPG or PNG · up to 5 MB',
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Elevated Personal Details Form Card (frosted NeomorphicPanel)
                  surfaceCard(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: accentSoft,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                Icons.person_outline_rounded,
                                size: 17,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'PERSONAL DETAILS',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _name,
                          enabled: !_busy,
                          maxLength: 120,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                          decoration: _profileInputDecoration(
                            label: 'Full name',
                            hint: 'Enter your full name',
                            icon: Icons.badge_outlined,
                            dark: dark,
                          ),
                          textCapitalization: TextCapitalization.words,
                          validator: (value) => (value?.trim().length ?? 0) < 2
                              ? 'Enter your full name.'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _phone,
                          enabled: !_busy,
                          keyboardType: TextInputType.phone,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                          decoration: _profileInputDecoration(
                            label: 'Phone number',
                            hint: 'e.g. +(60)10-4136998',
                            icon: Icons.phone_outlined,
                            dark: dark,
                          ),
                          validator: (value) {
                            final phone = value?.trim() ?? '';
                            return phone.isEmpty ||
                                    RegExp(r'^\+?[0-9 ()-]{8,20}$')
                                        .hasMatch(phone)
                                ? null
                                : 'Enter a valid phone number.';
                          },
                        ),
                        const SizedBox(height: 16),
                        // Read-only Account Email Summary
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: subtleBg,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: innerBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.mail_outline_rounded,
                                size: 18,
                                color: muted,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'EMAIL ADDRESS',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.7,
                                        color: muted,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      widget.original.email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 16,
                                color: muted.withValues(alpha: 0.7),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (_error case final error?) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: dark
                            ? const Color(0x33EF4444)
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: dark
                              ? const Color(0x66EF4444)
                              : const Color(0xFFFECACA),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 19,
                            color: Color(0xFFEF4444),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              error,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: dark
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Keep existing Update Profile button design
                  if (palette == null)
                    FilledButton(
                      onPressed: _busy ? null : _save,
                      child: Text(_busy ? 'Please wait…' : 'Update Profile'),
                    )
                  else
                    AccountAccessButton(
                      onPressed: _busy ? null : _save,
                      label: _busy ? 'Updating…' : 'Update Profile',
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadOnly extends StatelessWidget {
  const _ReadOnly({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 6),
        Text(value, style: const TextStyle(fontSize: 14)),
      ],
    ),
  );
}

class _PasswordScreen extends StatefulWidget {
  const _PasswordScreen({required this.controller, this.darkAppearance});
  final AccountController controller;
  final ValueNotifier<bool>? darkAppearance;
  @override
  State<_PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<_PasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController(),
      _next = TextEditingController(),
      _confirm = TextEditingController();
  String? _error;
  bool _saving = false;
  bool _obscureCurrent = true;
  bool _obscureNext = true;
  bool _obscureConfirm = true;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  InputDecoration _passwordInputDecoration({
    required String label,
    required String hint,
    required IconData icon,
    required bool dark,
    required bool obscure,
    required VoidCallback onToggleObscure,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
    ),
    hintStyle: TextStyle(
      fontSize: 13.5,
      color: dark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
    ),
    prefixIcon: Icon(
      icon,
      size: 20,
      color: dark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
    ),
    suffixIcon: IconButton(
      tooltip: obscure ? 'Show password' : 'Hide password',
      onPressed: onToggleObscure,
      icon: Icon(
        obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        size: 20,
        color: dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
      ),
    ),
    filled: true,
    fillColor: dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.62),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: dark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.9),
      ),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: dark
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFD5E1F6),
      ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
        width: 1.6,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFEF4444)),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.6),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: NeomorphicPage(
        title: 'Change password',
        darkAppearance: widget.darkAppearance,
        builder: (context, palette) => _formBody(context, palette),
      ),
    );
  }

  Widget _formBody(BuildContext context, NeomorphicPalette palette) {
    final dark = palette.dark;
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final dividerColor = palette.muted.withValues(alpha: dark ? 0.2 : 0.16);
    final subtleBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final ink = palette.ink;
    final muted = palette.muted;
    final accent = dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    final accentSoft = dark ? const Color(0x2B3B82F6) : const Color(0xFFEFF6FF);
    final accentBorder = dark
        ? const Color(0x4D60A5FA)
        : const Color(0xFFBFDBFE);
    final nextText = _next.text;
    final confirmText = _confirm.text;
    final hasLength = nextText.length >= 8;
    final hasMix =
        RegExp(r'[A-Za-z]').hasMatch(nextText) &&
        RegExp(r'[0-9]').hasMatch(nextText);
    final matchesConfirm = confirmText.isNotEmpty && confirmText == nextText;

    Widget checkRow(bool met, String text) {
      final color = met
          ? (dark ? const Color(0xFF34D399) : const Color(0xFF059669))
          : muted;
      return Row(
        children: [
          Icon(
            met
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: met ? FontWeight.w700 : FontWeight.w500,
                color: met ? ink : muted,
              ),
            ),
          ),
        ],
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Security Hero Header Card (frosted NeomorphicPanel)
                  NeomorphicPanel(
                    palette: palette,
                    prominent: true,
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: accentSoft,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: accentBorder),
                          ),
                          child: Icon(
                            Icons.lock_reset_rounded,
                            size: 26,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Keep your account secure',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.2,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Use at least 8 characters and avoid reusing passwords from other apps.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Password Fields Card (frosted NeomorphicPanel)
                  NeomorphicPanel(
                    palette: palette,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: accentSoft,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                Icons.key_rounded,
                                size: 17,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'PASSWORD CREDENTIALS',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _current,
                          enabled: !_saving,
                          autofillHints: const [AutofillHints.password],
                          obscureText: _obscureCurrent,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                          decoration: _passwordInputDecoration(
                            label: 'Current password',
                            hint: 'Enter your current password',
                            icon: Icons.lock_outline_rounded,
                            dark: dark,
                            obscure: _obscureCurrent,
                            onToggleObscure: () => setState(
                              () => _obscureCurrent = !_obscureCurrent,
                            ),
                          ),
                          validator: (v) => v == null || v.isEmpty
                              ? 'Enter your current password.'
                              : null,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Divider(height: 1, color: dividerColor),
                        ),
                        TextFormField(
                          controller: _next,
                          enabled: !_saving,
                          autofillHints: const [AutofillHints.newPassword],
                          obscureText: _obscureNext,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                          decoration: _passwordInputDecoration(
                            label: 'New password',
                            hint: 'At least 8 characters',
                            icon: Icons.vpn_key_outlined,
                            dark: dark,
                            obscure: _obscureNext,
                            onToggleObscure: () =>
                                setState(() => _obscureNext = !_obscureNext),
                          ),
                          validator: (v) => (v?.length ?? 0) < 8
                              ? 'Use at least 8 characters.'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _confirm,
                          enabled: !_saving,
                          obscureText: _obscureConfirm,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                          decoration: _passwordInputDecoration(
                            label: 'Confirm new password',
                            hint: 'Re-enter your new password',
                            icon: Icons.verified_user_outlined,
                            dark: dark,
                            obscure: _obscureConfirm,
                            onToggleObscure: () => setState(
                              () => _obscureConfirm = !_obscureConfirm,
                            ),
                          ),
                          validator: (v) => v != _next.text
                              ? 'Passwords do not match.'
                              : null,
                        ),
                        const SizedBox(height: 16),

                        // Live password checklist
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: subtleBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: innerBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'PASSWORD CHECKLIST',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                  color: muted,
                                ),
                              ),
                              const SizedBox(height: 10),
                              checkRow(hasLength, 'At least 8 characters'),
                              const SizedBox(height: 7),
                              checkRow(
                                hasMix,
                                'Recommended: mix of letters and numbers',
                              ),
                              const SizedBox(height: 7),
                              checkRow(
                                matchesConfirm,
                                'Matches confirmation password',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  if (_error case final error?) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: dark
                            ? const Color(0x33EF4444)
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: dark
                              ? const Color(0x66EF4444)
                              : const Color(0xFFFECACA),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 19,
                            color: Color(0xFFEF4444),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              error,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: dark
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Keep existing Update password button design
                  AccountAccessButton(
                    onPressed: _saving ? null : () => _updatePassword(context),
                    label: _saving ? 'Updating…' : 'Update password',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPasswordUpdatedDialog() async {
    final palette = NeomorphicPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final emerald = dark
        ? const Color(0xFF34D399)
        : const Color(0xFF059669);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 66,
                  height: 66,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: emerald.withValues(alpha: dark ? 0.16 : 0.12),
                    border: Border.all(
                      color: emerald.withValues(alpha: dark ? 0.35 : 0.25),
                      width: 1.5,
                    ),
                  ),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF34D399), Color(0xFF059669)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x4D10B981),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 30,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Password updated',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your sign-in password has been changed successfully. Use your new password next time you sign in.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: innerBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: innerBorder),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 17,
                        color: emerald,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Account security updated',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                NeomorphicPrimaryButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  label: 'Done',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _updatePassword(BuildContext context) async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.changePassword(_current.text, _next.text);
      if (mounted) {
        await _showPasswordUpdatedDialog();
        if (mounted) Navigator.pop(this.context);
      }
    } on AccountException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not update your password. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

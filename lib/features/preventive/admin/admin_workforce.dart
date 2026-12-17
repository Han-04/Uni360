import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/link.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/account/presentation/profile_avatar.dart';
import 'admin_availability.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_widgets.dart';
import 'admin_worker_schedule_fields.dart';

({Color fg, Color bg, Color border}) _roleBadgeStyle(String? role) {
  final lower = (role ?? '').trim().toLowerCase();
  if (lower.contains('guard') || lower.contains('security')) {
    return (
      fg: const Color(0xFF6D28D9),
      bg: const Color(0xFFF5F3FF),
      border: const Color(0xFFDDD6FE),
    );
  }
  if (lower.contains('clean')) {
    return (
      fg: const Color(0xFF0369A1),
      bg: const Color(0xFFF0F9FF),
      border: const Color(0xFFBAE6FD),
    );
  }
  if (lower.contains('tech') || lower.contains('maint')) {
    return (
      fg: ModernAdminPalette.amberDark,
      bg: ModernAdminPalette.amberSoft,
      border: ModernAdminPalette.amberBorder,
    );
  }
  return (
    fg: ModernAdminPalette.indigoDark,
    bg: ModernAdminPalette.indigoSoft,
    border: ModernAdminPalette.indigoBorder,
  );
}

class AdminWorkforce extends StatefulWidget {
  const AdminWorkforce({super.key, required this.data});
  final AdminData data;

  @override
  State<AdminWorkforce> createState() => _AdminWorkforceState();
}

class _AdminWorkforceState extends State<AdminWorkforce> {
  static const _pageSize = 15;

  final _searchController = TextEditingController();
  AdminData get data => widget.data;
  int page = 0;
  String search = '';
  String? jobRole;
  late var listing = load();
  late var roles = data.workerJobRoles();
  AdminRow? worker;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<({List<AdminRow> rows, bool hasNext})> load() async {
    final rows = await data.workers(
      search: search,
      page: page,
      jobRole: jobRole,
      pageSize: _pageSize,
    );
    final pageRows = rows.take(_pageSize).toList();
    if (pageRows.isEmpty) return (rows: pageRows, hasNext: false);
    final (withPhotos, profiles) = await (
      data.withWorkerPhotoUrls(pageRows),
      data
          .table('worker_profile')
          .select('worker_id,fixed_shift,fixed_workdays')
          .inFilter(
        'worker_id',
        [for (final row in pageRows) row['worker_id']],
      ),
    ).wait;
    final profileByWorker = {
      for (final profile in profiles) profile['worker_id']: profile,
    };
    return (
      rows: [
        for (final row in withPhotos)
          {
            ...row,
            'fixed_shift': profileByWorker[row['worker_id']]?['fixed_shift'],
            'fixed_workdays':
                profileByWorker[row['worker_id']]?['fixed_workdays'],
          },
      ],
      hasNext: rows.length > _pageSize,
    );
  }

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  void _applySearch(String value) {
    search = value.trim();
    page = 0;
    reload();
  }

  @override
  Widget build(BuildContext context) {
    if (worker case final selected?) {
      return _WorkerProfile(
        data: data,
        worker: selected,
        back: () => setState(() {
          worker = null;
          roles = data.workerJobRoles();
          listing = load();
        }),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Modern Hero Header
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Workforce Management',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Manage worker profiles, job roles, skills, certifications, fixed shifts, and availability.',
                      style: TextStyle(
                        fontSize: 14,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ModernAdminPalette.ink,
                  backgroundColor: ModernAdminPalette.surface,
                  side: const BorderSide(color: ModernAdminPalette.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: reload,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text(
                  'Refresh',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Main Elevated Workforce Directory Card
          Container(
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Search & Role Filter Toolbar
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 260,
                          maxWidth: 400,
                        ),
                        child: TextField(
                          controller: _searchController,
                          onSubmitted: _applySearch,
                          decoration: InputDecoration(
                            hintText: 'Search by name or employee ID…',
                            hintStyle: const TextStyle(
                              color: ModernAdminPalette.inkFaint,
                              fontSize: 13.5,
                            ),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 20,
                              color: ModernAdminPalette.inkMuted,
                            ),
                            suffixIcon: _searchController.text.isNotEmpty ||
                                    search.isNotEmpty
                                ? IconButton(
                                    tooltip: 'Clear search',
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: ModernAdminPalette.inkMuted,
                                    ),
                                    onPressed: () {
                                      _searchController.clear();
                                      _applySearch('');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: ModernAdminPalette.subtle,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: ModernAdminPalette.border,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: ModernAdminPalette.border,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: ModernAdminPalette.indigo,
                                width: 1.5,
                              ),
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigoSoft,
                          foregroundColor: ModernAdminPalette.indigoDark,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: () => _applySearch(_searchController.text),
                        icon: const Icon(Icons.search_rounded, size: 17),
                        label: const Text(
                          'Search',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      AdminLoad(
                        roles,
                        (options) {
                          final allRoles = {...options, ?jobRole}.toList()
                            ..sort();
                          final active = jobRole != null && jobRole!.isNotEmpty;
                          return Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: active
                                  ? ModernAdminPalette.indigoSoft
                                  : ModernAdminPalette.surface,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: active
                                    ? ModernAdminPalette.indigoBorder
                                    : ModernAdminPalette.border,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: jobRole ?? '',
                                dropdownColor: ModernAdminPalette.surface,
                                borderRadius: BorderRadius.circular(12),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 18,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? ModernAdminPalette.indigoDark
                                      : ModernAdminPalette.inkSecondary,
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.badge_outlined,
                                          size: 16,
                                          color: ModernAdminPalette.inkMuted,
                                        ),
                                        SizedBox(width: 8),
                                        Text('All job roles'),
                                      ],
                                    ),
                                  ),
                                  for (final r in allRoles)
                                    DropdownMenuItem(value: r, child: Text(r)),
                                ],
                                onChanged: (value) {
                                  jobRole = (value == null || value.isEmpty)
                                      ? null
                                      : value;
                                  page = 0;
                                  reload();
                                },
                              ),
                            ),
                          );
                        },
                        retry: () =>
                            setState(() => roles = data.workerJobRoles()),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: ModernAdminPalette.border),
                AdminLoad(
                  listing,
                  (result) {
                    if (result.rows.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 44,
                        ),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.groups_outlined,
                                size: 34,
                                color: ModernAdminPalette.inkFaint,
                              ),
                              SizedBox(height: 10),
                              Text(
                                'No matching workers',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: ModernAdminPalette.ink,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Try adjusting your search or job role filter.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          color: ModernAdminPalette.canvas,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 11,
                          ),
                          child: const Row(
                            children: [
                              Expanded(flex: 3, child: _WfHeader('WORKER')),
                              Expanded(
                                flex: 2,
                                child: _WfHeader('EMPLOYEE ID'),
                              ),
                              Expanded(flex: 2, child: _WfHeader('JOB ROLE')),
                              Expanded(
                                flex: 3,
                                child: _WfHeader('FIXED SHIFT'),
                              ),
                              SizedBox(
                                width: 164,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: _WfHeader('ACTIONS'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(
                          height: 1,
                          color: ModernAdminPalette.border,
                        ),
                        for (var i = 0; i < result.rows.length; i++) ...[
                          _buildWorkerRow(result.rows[i]),
                          if (i < result.rows.length - 1)
                            const Divider(
                              height: 1,
                              color: ModernAdminPalette.subtle,
                            ),
                        ],
                        if (page > 0 || result.hasNext) ...[
                          const Divider(
                            height: 1,
                            color: ModernAdminPalette.border,
                          ),
                          Container(
                            color: ModernAdminPalette.canvas,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Text(
                                  'Page ${page + 1}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  tooltip: 'Previous page',
                                  onPressed: page > 0
                                      ? () {
                                          page -= 1;
                                          reload();
                                        }
                                      : null,
                                  icon: const Icon(
                                    Icons.chevron_left_rounded,
                                    size: 20,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Next page',
                                  onPressed: result.hasNext
                                      ? () {
                                          page += 1;
                                          reload();
                                        }
                                      : null,
                                  icon: const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                  retry: reload,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkerRow(AdminRow row) {
    final name = (row['full_name'] ?? '').toString();
    final role = row['job_role']?.toString();
    final roleStyle = _roleBadgeStyle(role);
    final shift = formatWorkerFixedShift(
      row['fixed_shift']?.toString(),
      jobRole: role,
    );

    return InkWell(
      onTap: () => setState(() => worker = row),
      hoverColor: ModernAdminPalette.canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  ProfileAvatar(
                    name: name,
                    dimension: 36,
                    photoUrl: row['profile_photo_url'] as String?,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    (row['employee_id'] ?? '—').toString(),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: role != null && role.isNotEmpty
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: roleStyle.bg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: roleStyle.border),
                        ),
                        child: Text(
                          role,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: roleStyle.fg,
                          ),
                        ),
                      )
                    : const Text(
                        '—',
                        style: TextStyle(color: ModernAdminPalette.inkFaint),
                      ),
              ),
            ),
            Expanded(
              flex: 3,
              child: Align(
                alignment: Alignment.centerLeft,
                child: shift != null
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.subtle,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          shift,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: ModernAdminPalette.inkSecondary,
                          ),
                        ),
                      )
                    : const Text(
                        '—',
                        style: TextStyle(color: ModernAdminPalette.inkFaint),
                      ),
              ),
            ),
            SizedBox(
              width: 164,
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.indigoSoft,
                    foregroundColor: ModernAdminPalette.indigoDark,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => setState(() => worker = row),
                  icon: const Icon(Icons.account_circle_outlined, size: 17),
                  label: const Text(
                    'Open profile',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkerProfile extends StatefulWidget {
  const _WorkerProfile({
    required this.data,
    required this.worker,
    required this.back,
  });
  final AdminData data;
  final AdminRow worker;
  final VoidCallback back;

  @override
  State<_WorkerProfile> createState() => _WorkerProfileState();
}

class _WorkerProfileState extends State<_WorkerProfile> {
  AdminData get data => widget.data;
  String get workerId => widget.worker['worker_id'] as String;
  late var details = load();
  int _availabilityVersion = 0;
  late final photo = data.workerPhotoUrl(
    widget.worker['profile_photo_path'] as String?,
  );

  Future<(AdminRow, List<AdminRow>, List<AdminRow>)> load() async {
    final (profile, skills, certificates) = await (
      data
          .table('worker_profile')
          .select(
'worker_id,job_role,fixed_shift,fixed_workdays,employment_status,current_workload,daily_work_limit_minutes',
          )
          .eq('worker_id', workerId)
          .single(),
      data
          .table('worker_skill')
          .select('worker_skill_id,skill(skill_name)')
          .eq('worker_id', workerId),
      data
          .table('worker_certification')
          .select(
            'certification_id,certification_name,certification_no,document_path',
          )
          .eq('worker_id', workerId)
          .order('certification_name', ascending: true)
          .order('certification_id'),
    ).wait;
    skills.sort(
      (a, b) => '${a['skill']?['skill_name']}'.compareTo(
        '${b['skill']?['skill_name']}',
      ),
    );
    return (profile, skills, certificates);
  }

  void reload() {
    final next = load();
    setState(() {
      details = next;
      _availabilityVersion++;
    });
  }

  Future<void> editProfile(AdminRow profile) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditWorkerProfileDialog(
        data: data,
        workerName: workerName,
        profile: profile,
        onSave: (values) async {
          await data.write(
            data
                .table('worker_profile')
                .update(values)
                .eq('worker_id', workerId),
            'worker_id',
          );
        },
      ),
    );
    if (saved == true && mounted) {
      reload();
      adminMessage(context, 'Worker profile saved.');
    }
  }

  String get workerName =>
      (widget.worker['full_name'] ?? 'this worker').toString();

  Future<void> addSkill() async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddSkillDialog(
        workerName: workerName,
        onSave: (name) async {
          await data.client.rpc(
            'add_worker_skill',
            params: {'target_worker': workerId, 'name': name},
          );
        },
      ),
    );
    if (saved == true && mounted) {
      reload();
      adminMessage(context, 'Skill added.');
    }
  }

  Future<void> editSkill(AdminRow row) async {
    final oldName = (row['skill']?['skill_name'] ?? '').toString().trim();
    final oldId = row['worker_skill_id'] as String?;
    if (oldId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddSkillDialog(
        workerName: workerName,
        initialName: oldName,
        onSave: (name) async {
          if (name.trim().toLowerCase() == oldName.toLowerCase()) return;
          await data.client.rpc(
            'add_worker_skill',
            params: {'target_worker': workerId, 'name': name},
          );
          await data
              .table('worker_skill')
              .delete()
              .eq('worker_skill_id', oldId)
              .eq('worker_id', workerId);
        },
      ),
    );
    if (saved == true && mounted) {
      reload();
      adminMessage(context, 'Skill updated.');
    }
  }

  Future<void> deleteSkill(AdminRow row) async {
    final skillName = (row['skill']?['skill_name'] ?? 'this skill').toString();
    final id = row['worker_skill_id'] as String?;
    if (id == null) return;
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeleteConfirmDialog(
        title: 'Delete skill?',
        message: 'Remove "$skillName" from $workerName\'s profile?',
        onConfirm: () async {
          await data
              .table('worker_skill')
              .delete()
              .eq('worker_skill_id', id)
              .eq('worker_id', workerId);
        },
      ),
    );
    if (deleted == true && mounted) {
      reload();
      adminMessage(context, 'Skill removed.');
    }
  }

  Future<void> deleteCertificate(AdminRow row) async {
    final certName = (row['certification_name'] ?? 'this certification')
        .toString();
    final id = row['certification_id'] as String?;
    final docPath = row['document_path'] as String?;
    if (id == null) return;
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeleteConfirmDialog(
        title: 'Delete certification?',
        message:
            'Remove "$certName" from $workerName\'s profile? This cannot be undone.',
        onConfirm: () async {
          await data
              .table('worker_certification')
              .delete()
              .eq('certification_id', id)
              .eq('worker_id', workerId);
          if (docPath != null && docPath.isNotEmpty) {
            try {
              await documents.remove([docPath]);
            } catch (_) {
              // Storage cleanup is best-effort once the DB record is deleted.
            }
          }
        },
      ),
    );
    if (deleted == true && mounted) {
      reload();
      adminMessage(context, 'Certification removed.');
    }
  }

  static const _mime = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'pdf': 'application/pdf',
  };
  static const _uuid = Uuid();
  StorageFileApi get documents =>
      data.client.storage.from('worker-certificates');

  Future<void> editCertificate([AdminRow? row]) async {
    final id = (row?['certification_id'] as String?) ?? _uuid.v4();
    final oldPath = row?['document_path'] as String?;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CertificationDialog(
        workerName: workerName,
        isEditing: row != null,
        initialName: (row?['certification_name'] ?? '').toString(),
        initialNo: (row?['certification_no'] ?? '').toString(),
        hasExistingDocument: oldPath != null,
        allowedExtensions: _mime.keys.toList(),
        allowedMimeTypes: _mime.values.toSet().toList(),
        onSave: (certName, certNo, file) async {
          String? path = oldPath;
          if (file != null) {
            final ext = file.name.split('.').last.toLowerCase();
            final type = _mime[ext];
            final size = await file.length();
            if (type == null || size == 0 || size > 10485760) {
              throw const FormatException(
                'Choose a JPG, PNG, WebP or PDF file up to 10 MB.',
              );
            }
            path =
                '$workerId/$id/${_uuid.v4()}.${ext == "jpeg" ? "jpg" : ext}';
            await documents.uploadBinary(
              path,
              await file.readAsBytes(),
              fileOptions: FileOptions(contentType: type, cacheControl: '0'),
            );
          }
          final payload = {
            'certification_name': certName,
            'certification_no': certNo.isEmpty ? null : certNo,
            'document_path': path,
          };
          final table = data.table('worker_certification');
          try {
            await data.write(
              row == null
                  ? table.insert({
                      ...payload,
                      'worker_id': workerId,
                      'certification_id': id,
                    })
                  : table
                        .update(payload)
                        .eq('worker_id', workerId)
                        .eq('certification_id', id),
              'certification_id',
            );
          } on PostgrestException {
            if (path != null && path != oldPath) await removeDocument(path);
            rethrow;
          }
          if (oldPath != null && oldPath != path) {
            await removeDocument(oldPath);
          }
        },
      ),
    );
    if (saved == true && mounted) {
      reload();
      adminMessage(context, 'Certification saved.');
    }
  }

  Future<void> removeDocument(String path) async {
    try {
      await documents.remove([path]);
    } on StorageException {
      // A failed cleanup does not undo the saved certificate.
    }
  }

  void viewCertificate(AdminRow row) {
    final path = row['document_path'] as String;
    final certName = (row['certification_name'] ?? 'Certificate').toString();
    final certNo = (row['certification_no'] ?? '').toString().trim();
    final isPdf = path.toLowerCase().endsWith('.pdf');
    final ext = path.split('.').last.toUpperCase();
    Future<String> getUrl() => documents.createSignedUrl(path, 300);
    var future = getUrl();

    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: ModernAdminPalette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: StatefulBuilder(
              builder: (context, render) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.emeraldSoft,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: ModernAdminPalette.emeraldBorder,
                          ),
                        ),
                        child: Icon(
                          isPdf
                              ? Icons.picture_as_pdf_rounded
                              : Icons.verified_outlined,
                          color: ModernAdminPalette.emeraldDark,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              certName,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: ModernAdminPalette.ink,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  workerName,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                                if (certNo.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ModernAdminPalette.canvas,
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: ModernAdminPalette.border,
                                      ),
                                    ),
                                    child: Text(
                                      'ID: $certNo',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: ModernAdminPalette.inkSecondary,
                                      ),
                                    ),
                                  ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.indigoSoft,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: ModernAdminPalette.indigoBorder,
                                    ),
                                  ),
                                  child: Text(
                                    ext,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: ModernAdminPalette.indigoDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Preview content & footer actions
                  AdminLoad(
                    future,
                    (url) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isPdf)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 34,
                            ),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.canvas,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: ModernAdminPalette.border,
                              ),
                            ),
                            child: Column(
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.indigoSoft,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: ModernAdminPalette.indigoBorder,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.picture_as_pdf_rounded,
                                    size: 28,
                                    color: ModernAdminPalette.indigo,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                const Text(
                                  'PDF document ready',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: ModernAdminPalette.ink,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Open this certificate in a new browser tab to inspect or download it.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Container(
                            constraints: const BoxConstraints(maxHeight: 420),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.canvas,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: ModernAdminPalette.border,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InteractiveViewer(
                              minScale: 0.8,
                              maxScale: 4,
                              child: Image.network(
                                url,
                                fit: BoxFit.contain,
                                loadingBuilder: (context, child, progress) {
                                  if (progress == null) return child;
                                  return const SizedBox(
                                    height: 240,
                                    child: Center(
                                      child: CircularProgressIndicator(
                                        color: ModernAdminPalette.indigo,
                                      ),
                                    ),
                                  );
                                },
                                errorBuilder: (_, _, _) => const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 40,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.broken_image_outlined,
                                        size: 32,
                                        color: ModernAdminPalette.inkFaint,
                                      ),
                                      SizedBox(height: 10),
                                      Text(
                                        'Could not preview this certificate.',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: ModernAdminPalette.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 20),

                        // Footer actions
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor:
                                    ModernAdminPalette.inkSecondary,
                                side: const BorderSide(
                                  color: ModernAdminPalette.border,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('Close'),
                            ),
                            const SizedBox(width: 10),
                            Link(
                              uri: Uri.parse(url),
                              target: LinkTarget.blank,
                              builder: (context, open) => FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: ModernAdminPalette.indigo,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                onPressed: open,
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 17,
                                ),
                                label: const Text('Open document'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    retry: () {
                      final next = getUrl();
                      render(() {
                        future = next;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Modern Back Breadcrumb Pill
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: widget.back,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ModernAdminPalette.border),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.arrow_back_rounded,
                  size: 16,
                  color: ModernAdminPalette.inkSecondary,
                ),
                SizedBox(width: 6),
                Text(
                  'All workers',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ModernAdminPalette.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        AdminLoad(details, (result) {
          final (profile, skills, certificates) = result;
          final role = profile['job_role']?.toString();
          final roleStyle = _roleBadgeStyle(role);
          final empStatus = (profile['employment_status'] ?? 'active')
              .toString();
          final isActive = empStatus.toLowerCase() == 'active';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Worker Hero Card
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ModernAdminPalette.border),
                  boxShadow: ModernAdminPalette.cardShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 16,
                      runSpacing: 14,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ExcludeSemantics(
                              child: FutureBuilder(
                                future: photo,
                                builder: (context, snapshot) => ProfileAvatar(
                                  name: widget.worker['full_name'] as String,
                                  dimension: 62,
                                  photoUrl: snapshot.data,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.worker['full_name'] as String,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    color: ModernAdminPalette.ink,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ModernAdminPalette.subtle,
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        widget.worker['employee_id'] as String,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color:
                                              ModernAdminPalette.inkSecondary,
                                        ),
                                      ),
                                    ),
                                    if (role != null && role.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: roleStyle.bg,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(
                                            color: roleStyle.border,
                                          ),
                                        ),
                                        child: Text(
                                          role,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: roleStyle.fg,
                                          ),
                                        ),
                                      ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isActive
                                            ? ModernAdminPalette.emeraldSoft
                                            : ModernAdminPalette.subtle,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: isActive
                                              ? ModernAdminPalette.emeraldBorder
                                              : ModernAdminPalette.border,
                                        ),
                                      ),
                                      child: Text(
                                        empStatus,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: isActive
                                              ? ModernAdminPalette.emeraldDark
                                              : ModernAdminPalette.inkMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ModernAdminPalette.indigo,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 13,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: () => editProfile(profile),
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          label: const Text(
                            'Edit profile',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Divider(height: 1, color: ModernAdminPalette.subtle),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      children: [
                        _ProfileStatTile(
                          icon: Icons.badge_outlined,
                          label: 'Job role',
                          value: role?.isNotEmpty == true ? role! : 'Unassigned',
                        ),
                        _ProfileStatTile(
                          icon: Icons.schedule_rounded,
                          label: 'Fixed shift',
                          value:
                              formatWorkerFixedShift(
                                profile['fixed_shift']?.toString(),
                                jobRole: role,
                              ) ??
                              'Standard / Roster',
                        ),
                        _ProfileStatTile(
                          icon: Icons.calendar_today_outlined,
                          label: 'Repeating workdays',
                          value: formatWorkdaysMask(
                            (profile['fixed_workdays'] as num?)?.toInt(),
                          ),
                        ),
                        _ProfileStatTile(
                          icon: Icons.work_outline_rounded,
                          label: 'Current workload',
                          value: '${profile['current_workload'] ?? 0}',
                        ),
                        _ProfileStatTile(
                          icon: Icons.timer_outlined,
                          label: 'Daily work limit',
                          value: '${profile['daily_work_limit_minutes']} min',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Skills Card
              Container(
                decoration: BoxDecoration(
                  color: ModernAdminPalette.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ModernAdminPalette.border),
                  boxShadow: ModernAdminPalette.cardShadow,
                ),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.workspace_premium_outlined,
                            color: ModernAdminPalette.indigo,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Skills',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ModernAdminPalette.indigoSoft,
                            foregroundColor: ModernAdminPalette.indigoDark,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: addSkill,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text(
                            'Add skill',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (skills.isEmpty)
                      const Text(
                        'No skills added yet.',
                        style: TextStyle(
                          fontSize: 13,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final row in skills)
                            if (row['skill']?['skill_name'] case final String s)
                              Container(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  5,
                                  6,
                                  5,
                                ),
                                decoration: BoxDecoration(
                                  color: ModernAdminPalette.indigoSoft,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: ModernAdminPalette.indigoBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      s,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: ModernAdminPalette.indigoDark,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Tooltip(
                                      message: 'Edit skill',
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => editSkill(row),
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.edit_outlined,
                                            size: 14,
                                            color: ModernAdminPalette.indigo,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Tooltip(
                                      message: 'Delete skill',
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => deleteSkill(row),
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 14,
                                            color: ModernAdminPalette.roseDark,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Certifications Card
              Container(
                decoration: BoxDecoration(
                  color: ModernAdminPalette.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ModernAdminPalette.border),
                  boxShadow: ModernAdminPalette.cardShadow,
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.emeraldSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.verified_outlined,
                              color: ModernAdminPalette.emerald,
                              size: 19,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Certifications',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: ModernAdminPalette.ink,
                              ),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              backgroundColor: ModernAdminPalette.indigoSoft,
                              foregroundColor: ModernAdminPalette.indigoDark,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: editCertificate,
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text(
                              'Add certification',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: ModernAdminPalette.border),
                    if (certificates.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(22),
                        child: Text(
                          'No certifications added yet.',
                          style: TextStyle(
                            fontSize: 13,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      )
                    else ...[
                      Container(
                        color: ModernAdminPalette.canvas,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        child: const Row(
                          children: [
                            Expanded(flex: 3, child: _WfHeader('NAME')),
                            Expanded(
                              flex: 2,
                              child: _WfHeader('CERTIFICATE ID'),
                            ),
                            SizedBox(
                              width: 216,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: _WfHeader('ACTIONS'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(
                        height: 1,
                        color: ModernAdminPalette.border,
                      ),
                      for (var i = 0; i < certificates.length; i++) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  (certificates[i]['certification_name'] ?? '')
                                      .toString(),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: ModernAdminPalette.ink,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Row(
                                  children: [
                                    Text(
                                      (certificates[i]['certification_no'] ??
                                              '—')
                                          .toString(),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: ModernAdminPalette.inkSecondary,
                                      ),
                                    ),
                                    if (certificates[i]['document_path'] !=
                                        null)
                                      IconButton(
                                        onPressed: () =>
                                            viewCertificate(certificates[i]),
                                        icon: const Icon(
                                          Icons.description_outlined,
                                          size: 18,
                                          color: ModernAdminPalette.indigo,
                                        ),
                                        tooltip: 'View certificate document',
                                      ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: 216,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    FilledButton.tonalIcon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            ModernAdminPalette.indigoSoft,
                                        foregroundColor:
                                            ModernAdminPalette.indigoDark,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          editCertificate(certificates[i]),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Edit',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            ModernAdminPalette.roseDark,
                                        backgroundColor:
                                            ModernAdminPalette.roseSoft,
                                        side: const BorderSide(
                                          color: ModernAdminPalette.roseBorder,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          deleteCertificate(certificates[i]),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Delete',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (i < certificates.length - 1)
                          const Divider(
                            height: 1,
                            color: ModernAdminPalette.subtle,
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          );
        }, retry: reload),
        const SizedBox(height: 22),
        AdminAvailability(
          key: ValueKey('$workerId-$_availabilityVersion'),
          data: data,
          workerId: workerId,
          workerName: widget.worker['full_name'] as String,
        ),
      ],
    ),
  );
}

class _ProfileStatTile extends StatelessWidget {
  const _ProfileStatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 180),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: ModernAdminPalette.canvas,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: ModernAdminPalette.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: ModernAdminPalette.indigo),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: ModernAdminPalette.inkMuted,
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: ModernAdminPalette.ink,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _WfHeader extends StatelessWidget {
  const _WfHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.7,
      color: ModernAdminPalette.inkMuted,
    ),
  );
}

InputDecoration _wfDialogInputDecoration(String hintText) => InputDecoration(
  hintText: hintText,
  hintStyle: const TextStyle(
    color: ModernAdminPalette.inkFaint,
    fontSize: 13.5,
  ),
  filled: true,
  fillColor: ModernAdminPalette.canvas,
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
  counterText: '',
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: ModernAdminPalette.border),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: ModernAdminPalette.border),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: ModernAdminPalette.indigo, width: 1.6),
  ),
  errorBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: ModernAdminPalette.rose),
  ),
  focusedErrorBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: ModernAdminPalette.rose, width: 1.6),
  ),
);

Widget _wfDialogErrorBanner(String message) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
  decoration: BoxDecoration(
    color: ModernAdminPalette.roseSoft,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(color: ModernAdminPalette.roseBorder),
  ),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(
        Icons.error_outline_rounded,
        size: 18,
        color: ModernAdminPalette.roseDark,
      ),
      const SizedBox(width: 9),
      Expanded(
        child: Text(
          message,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: ModernAdminPalette.roseDark,
            height: 1.35,
          ),
        ),
      ),
    ],
  ),
);

class _AddSkillDialog extends StatefulWidget {
  const _AddSkillDialog({
    required this.workerName,
    required this.onSave,
    this.initialName,
  });

  final String workerName;
  final String? initialName;
  final Future<void> Function(String name) onSave;

  @override
  State<_AddSkillDialog> createState() => _AddSkillDialogState();
}

class _AddSkillDialogState extends State<_AddSkillDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName ?? '');
  bool _saving = false;
  String? _error;

  bool get _isEditing => (widget.initialName ?? '').isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_name.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message.isNotEmpty
              ? error.message
              : 'Could not save skill. Try again.';
        });
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save skill. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_outlined,
                      color: ModernAdminPalette.indigo,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEditing ? 'Edit skill' : 'Add skill',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _isEditing
                              ? 'Update this skill for ${widget.workerName}.'
                              : 'Add a verified skill to ${widget.workerName}.',
                          style: const TextStyle(
                            fontSize: 13,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, false),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              const _WfHeader('SKILL NAME *'),
              const SizedBox(height: 8),
              TextFormField(
                controller: _name,
                enabled: !_saving,
                autofocus: true,
                maxLength: 120,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: ModernAdminPalette.ink,
                ),
                decoration: _wfDialogInputDecoration(
                  'e.g. Deep Sanitization, Lift Inspection, First Aid',
                ),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Enter a skill name.'
                    : null,
              ),

              if (_error case final error?) ...[
                const SizedBox(height: 14),
                _wfDialogErrorBanner(error),
              ],
              const SizedBox(height: 22),

              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkSecondary,
                      side: const BorderSide(color: ModernAdminPalette.border),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: _saving ? null : _submit,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _isEditing
                                ? Icons.check_rounded
                                : Icons.add_rounded,
                            size: 18,
                          ),
                    label: Text(
                      _saving
                          ? (_isEditing ? 'Saving…' : 'Adding…')
                          : (_isEditing ? 'Save skill' : 'Add skill'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DeleteConfirmDialog extends StatefulWidget {
  const _DeleteConfirmDialog({
    required this.title,
    required this.message,
    required this.onConfirm,
  });

  final String title;
  final String message;
  final Future<void> Function() onConfirm;

  @override
  State<_DeleteConfirmDialog> createState() => _DeleteConfirmDialogState();
}

class _DeleteConfirmDialogState extends State<_DeleteConfirmDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    color: ModernAdminPalette.rose,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              widget.message,
              style: const TextStyle(
                fontSize: 13.5,
                color: ModernAdminPalette.inkSecondary,
                height: 1.45,
              ),
            ),
            if (_error case final msg?) ...[
              const SizedBox(height: 12),
              _wfDialogErrorBanner(msg),
            ],
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkSecondary,
                    side: const BorderSide(color: ModernAdminPalette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _busy ? null : () => Navigator.pop(context, false),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.rose,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _busy ? null : _confirm,
                  icon: _busy
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text(
                    _busy ? 'Deleting…' : 'Delete',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _CertificationDialog extends StatefulWidget {
  const _CertificationDialog({
    required this.workerName,
    required this.isEditing,
    required this.initialName,
    required this.initialNo,
    required this.hasExistingDocument,
    required this.allowedExtensions,
    required this.allowedMimeTypes,
    required this.onSave,
  });

  final String workerName;
  final bool isEditing;
  final String initialName;
  final String initialNo;
  final bool hasExistingDocument;
  final List<String> allowedExtensions;
  final List<String> allowedMimeTypes;
  final Future<void> Function(String name, String certNo, XFile? file) onSave;

  @override
  State<_CertificationDialog> createState() => _CertificationDialogState();
}

class _CertificationDialogState extends State<_CertificationDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName);
  late final _certNo = TextEditingController(text: widget.initialNo);
  XFile? _file;
  int? _fileSize;
  bool _picking = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _certNo.dispose();
    super.dispose();
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).ceil()} KB';
  }

  Future<void> _pickFile() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'Certificate files',
            extensions: widget.allowedExtensions,
            mimeTypes: widget.allowedMimeTypes,
          ),
        ],
      );
      if (file != null && mounted) {
        final size = await file.length();
        if (mounted) {
          setState(() {
            _file = file;
            _fileSize = size;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the file picker.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_saving || _picking || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_name.text.trim(), _certNo.text.trim(), _file);
      if (mounted) Navigator.pop(context, true);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message.isNotEmpty
              ? error.message
              : 'Could not save certification. Try again.';
        });
      }
    } on StorageException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message.isNotEmpty
              ? error.message
              : 'Could not upload certificate document.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save certification. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isEditing ? 'Edit certification' : 'Add certification';
    final submitLabel = widget.isEditing ? 'Save changes' : 'Add certification';

    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.emeraldSoft,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: ModernAdminPalette.emeraldBorder,
                        ),
                      ),
                      child: const Icon(
                        Icons.verified_outlined,
                        color: ModernAdminPalette.emeraldDark,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Record certification details and supporting proof for ${widget.workerName}.',
                            style: const TextStyle(
                              fontSize: 13,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Certification name
                const _WfHeader('CERTIFICATION NAME *'),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _name,
                  enabled: !_saving,
                  autofocus: !widget.isEditing,
                  maxLength: 160,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: ModernAdminPalette.ink,
                  ),
                  decoration: _wfDialogInputDecoration(
                    'e.g. CIDB Green Card, Safety & Health Officer',
                  ),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'Enter a certification name.'
                      : null,
                ),
                const SizedBox(height: 16),

                // Certificate ID
                const _WfHeader('CERTIFICATE ID (OPTIONAL)'),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _certNo,
                  enabled: !_saving,
                  maxLength: 120,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: ModernAdminPalette.ink,
                  ),
                  decoration: _wfDialogInputDecoration(
                    'e.g. CERT-2026-00418',
                  ),
                ),
                const SizedBox(height: 16),

                // Supporting document upload
                const _WfHeader('CERTIFICATE DOCUMENT (OPTIONAL)'),
                const SizedBox(height: 8),
                if (_file case final file?)
                  Container(
                    padding: const EdgeInsets.fromLTRB(13, 11, 8, 11),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft.withValues(
                        alpha: 0.55,
                      ),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: ModernAdminPalette.indigoBorder,
                            ),
                          ),
                          child: Icon(
                            file.name.toLowerCase().endsWith('.pdf')
                                ? Icons.picture_as_pdf_rounded
                                : Icons.image_outlined,
                            size: 20,
                            color: ModernAdminPalette.indigo,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                file.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: ModernAdminPalette.ink,
                                ),
                              ),
                              if (_fileSize case final size?) ...[
                                const SizedBox(height: 2),
                                Text(
                                  _formatSize(size),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _saving || _picking ? null : _pickFile,
                          child: const Text(
                            'Change',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove selected file',
                          onPressed: _saving || _picking
                              ? null
                              : () => setState(() {
                                  _file = null;
                                  _fileSize = null;
                                }),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  if (widget.hasExistingDocument) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.emeraldSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: ModernAdminPalette.emeraldBorder,
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.check_circle_outline_rounded,
                            size: 16,
                            color: ModernAdminPalette.emeraldDark,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'A certificate document is already attached. Upload a new file below to replace it.',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: ModernAdminPalette.emeraldDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Material(
                    color: ModernAdminPalette.canvas,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: _saving || _picking ? null : _pickFile,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: ModernAdminPalette.indigoBorder,
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(
                                color: ModernAdminPalette.indigoSoft,
                                shape: BoxShape.circle,
                              ),
                              child: _picking
                                  ? const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: ModernAdminPalette.indigo,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.upload_file_rounded,
                                      size: 20,
                                      color: ModernAdminPalette.indigo,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.hasExistingDocument
                                        ? 'Replace document'
                                        : 'Upload certificate',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: ModernAdminPalette.indigoDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Text(
                                    'JPG, PNG, WebP or PDF · Up to 10 MB',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: ModernAdminPalette.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: ModernAdminPalette.indigo,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],

                if (_error case final error?) ...[
                  const SizedBox(height: 14),
                  _wfDialogErrorBanner(error),
                ],
                const SizedBox(height: 22),

                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ModernAdminPalette.inkSecondary,
                        side: const BorderSide(
                          color: ModernAdminPalette.border,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _saving || _picking ? null : _submit,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              widget.isEditing
                                  ? Icons.check_rounded
                                  : Icons.add_rounded,
                              size: 18,
                            ),
                      label: Text(_saving ? 'Saving…' : submitLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditWorkerProfileDialog extends StatefulWidget {
  const _EditWorkerProfileDialog({
    required this.data,
    required this.workerName,
    required this.profile,
    required this.onSave,
  });

  final AdminData data;
  final String workerName;
  final AdminRow profile;
  final Future<void> Function(AdminRow values) onSave;

  @override
  State<_EditWorkerProfileDialog> createState() =>
      _EditWorkerProfileDialogState();
}

class _EditWorkerProfileDialogState extends State<_EditWorkerProfileDialog> {
  final _form = GlobalKey<FormState>();
  late String? _jobRole = () {
    final v = (widget.profile['job_role'] ?? '').toString().trim();
    return v.isEmpty ? null : v;
  }();
  late String _fixedShift = () {
    final v = (widget.profile['fixed_shift'] ?? '').toString().trim();
    if (v == 'morning' || v == 'afternoon') return v;
    if (v == 'overnight' && isSecurityGuardRole(_jobRole)) return v;
    return 'morning';
  }();
  late int _fixedWorkdays =
      (widget.profile['fixed_workdays'] as num?)?.toInt() ?? 31;
  late final _workload = TextEditingController(
    text: (widget.profile['current_workload'] ?? 0).toString(),
  );
  late final _employmentStatus = TextEditingController(
    text: (widget.profile['employment_status'] ?? 'unconfigured').toString(),
  );
  late final _dailyLimit = TextEditingController(
    text: (widget.profile['daily_work_limit_minutes'] ?? 480).toString(),
  );

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _workload.dispose();
    _employmentStatus.dispose();
    _dailyLimit.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
    String? hint,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: const TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: ModernAdminPalette.inkMuted,
    ),
    hintStyle: const TextStyle(
      fontSize: 13,
      color: ModernAdminPalette.inkFaint,
    ),
    prefixIcon: Icon(icon, size: 19, color: ModernAdminPalette.inkMuted),
    filled: true,
    fillColor: ModernAdminPalette.subtle,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(
        color: ModernAdminPalette.indigo,
        width: 1.6,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.rose),
    ),
  );

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    final roleText = (_jobRole ?? '').trim();
    if (roleText.length < 2) {
      setState(() => _error = 'Select a job role for this worker.');
      return;
    }
    if (_fixedWorkdays == 0) {
      setState(() => _error = 'Choose at least one repeating workday.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final effectiveShift =
          !isSecurityGuardRole(roleText) && _fixedShift == 'overnight'
          ? 'morning'
          : _fixedShift;
      await widget.onSave({
        'job_role': roleText,
        'fixed_shift': effectiveShift,
        'fixed_workdays': _fixedWorkdays,
        'current_workload': int.parse(_workload.text.trim()),
        'daily_work_limit_minutes': int.parse(_dailyLimit.text.trim()),
        'employment_status': _employmentStatus.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = adminError(failure);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 760),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: const Icon(
                        Icons.manage_accounts_outlined,
                        color: ModernAdminPalette.indigo,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Edit worker profile',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Update role, fixed shift, workdays, workload, and employment settings for ${widget.workerName}.'
                            style: const TextStyle(
                              fontSize: 13,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Divider(height: 1, color: ModernAdminPalette.border),
                const SizedBox(height: 18),
                AdminWorkerScheduleFields(
                  data: widget.data,
                  selectedRole: _jobRole,
                  selectedShift: _fixedShift,
                  selectedWorkdays: _fixedWorkdays,
                  enabled: !_saving,
                  onRoleChanged: (role) => setState(() {
                    _jobRole = role;
                    _error = null;
                  }),
                  onShiftChanged: (shift) => setState(() {
                    _fixedShift = shift;
                    _error = null;
                  }),
                  onWorkdaysChanged: (days) => setState(() {
                    _fixedWorkdays = days;
                    _error = null;
                  }),
                ),
                if (_isCleaner) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _fixedShiftLabels.containsKey(_fixedShift)
                        ? _fixedShift
                        : '',
                    decoration: _inputDecoration(
                      label: 'Fixed shift',
                      icon: Icons.schedule_rounded,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('No fixed shift'),
                      ),
                      for (final entry in _fixedShiftLabels.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _fixedShift = value ?? ''),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _employmentStatus,
                  enabled: !_saving,
                  maxLength: 60,
                  decoration: _inputDecoration(
                    label: 'Employment status',
                    hint: 'e.g. active, unconfigured',
                    icon: Icons.badge_outlined,
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Employment status is required.'
                      : null,
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _workload,
                        enabled: !_saving,
                        keyboardType: TextInputType.number,
                        decoration: _inputDecoration(
                          label: 'Current workload',
                          icon: Icons.assignment_outlined,
                        ),
                        validator: (value) {
                          final n = int.tryParse((value ?? '').trim());
                          if (n == null || n < 0 || n > 2147483647) {
                            return 'Enter 0 or more.';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _dailyLimit,
                        enabled: !_saving,
                        keyboardType: TextInputType.number,
                        decoration: _inputDecoration(
                          label: 'Daily limit (min)',
                          icon: Icons.timer_outlined,
                        ),
                        validator: (value) {
                          final n = int.tryParse((value ?? '').trim());
                          if (n == null || n < 1 || n > 1440) {
                            return 'Enter 1–1440.';
                          }
                          return null;
                        },
                      ),
                    ),
                  ]
                ),
                if (_error case final msg?) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.roseSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ModernAdminPalette.roseBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: ModernAdminPalette.rose,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            msg,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.roseDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                const Divider(height: 1, color: ModernAdminPalette.border),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: ModernAdminPalette.inkSecondary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 13,
                        ),
                      ),
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _saving ? null : _submit,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 18),
                      label: Text(_saving ? 'Saving…' : 'Save changes'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

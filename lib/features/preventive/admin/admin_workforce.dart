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

const _fixedShiftLabels = {
  'morning': 'Morning · 8:00 AM–4:00 PM',
  'afternoon': 'Afternoon · 2:00 PM–10:00 PM',
};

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
      data.table('worker_profile').select('worker_id,fixed_shift').inFilter(
        'worker_id',
        [for (final row in pageRows) row['worker_id']],
      ),
    ).wait;
    final shiftByWorker = {
      for (final profile in profiles)
        profile['worker_id']: profile['fixed_shift'],
    };
    return (
      rows: [
        for (final row in withPhotos)
          {...row, 'fixed_shift': shiftByWorker[row['worker_id']]},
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
    final shift = _fixedShiftLabels[row['fixed_shift']];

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
  late final photo = data.workerPhotoUrl(
    widget.worker['profile_photo_path'] as String?,
  );

  Future<(AdminRow, List<AdminRow>, List<AdminRow>)> load() async {
    final (profile, skills, certificates) = await (
      data
          .table('worker_profile')
          .select(
            'worker_id,job_role,fixed_shift,employment_status,current_workload,daily_work_limit_minutes',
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
    });
  }

  Future<void> editProfile(AdminRow profile) async {
    final saved = await adminForm(
      context,
      'Edit worker profile',
      {...profile, 'fixed_shift': profile['fixed_shift'] ?? ''},
      (values, refresh) => [
        adminText(values, 'job_role', 'Job role', max: 120, refresh: refresh),
        if (optionalField(values, 'job_role')?.toLowerCase() == 'cleaner')
          adminSelect(values, 'fixed_shift', 'Fixed shift', {
            '': 'No fixed shift',
            ..._fixedShiftLabels,
          }, refresh),
        adminText(
          values,
          'employment_status',
          'Employment status',
          required: true,
          max: 60,
        ),
        adminText(
          values,
          'current_workload',
          'Current workload',
          required: true,
          minimumNumber: 0,
          maximumNumber: 2147483647,
        ),
        adminText(
          values,
          'daily_work_limit_minutes',
          'Daily work limit (minutes)',
          required: true,
          minimumNumber: 1,
          maximumNumber: 1440,
        ),
      ],
      (values) async {
        await data.write(
          data
              .table('worker_profile')
              .update({
                'job_role': optionalField(values, 'job_role'),
                'fixed_shift':
                    optionalField(values, 'job_role')?.toLowerCase() ==
                        'cleaner'
                    ? optionalField(values, 'fixed_shift')
                    : null,
                'employment_status': fieldText(values, 'employment_status'),
                'current_workload': int.parse(
                  fieldText(values, 'current_workload'),
                ),
                'daily_work_limit_minutes': int.parse(
                  fieldText(values, 'daily_work_limit_minutes'),
                ),
              })
              .eq('worker_id', workerId),
          'worker_id',
        );
      },
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (saved && mounted) {
      reload();
      adminMessage(context, 'Worker profile saved.');
    }
  }

  Future<void> addSkill() async {
    final saved = await adminForm(
      context,
      'Add skill',
      {},
      (values, _) => [
        adminText(values, 'name', 'Skill name', required: true, max: 120),
      ],
      (values) async {
        await data.client.rpc(
          'add_worker_skill',
          params: {
            'target_worker': workerId,
            'name': fieldText(values, 'name'),
          },
        );
      },
      action: 'Add skill',
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (saved && mounted) {
      reload();
      adminMessage(context, 'Skill added.');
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
    final saved = await adminForm(
      context,
      row == null ? 'Add certification' : 'Edit certification',
      row ?? {},
      (values, refresh) => [
        adminText(
          values,
          'certification_name',
          'Certification name',
          required: true,
          max: 160,
        ),
        adminText(values, 'certification_no', 'Certificate ID', max: 120),
        AdminCommandButton(
          expand: true,
          onPressed: () async {
            try {
              final file = await openFile(
                acceptedTypeGroups: [
                  XTypeGroup(
                    label: 'Certificate files',
                    extensions: _mime.keys.toList(),
                    mimeTypes: _mime.values.toSet().toList(),
                  ),
                ],
              );
              if (file != null) {
                values['file'] = file;
                values.remove('file_error');
                refresh();
              }
            } catch (_) {
              values['file_error'] = 'Could not open the file picker.';
              refresh();
            }
          },
          icon: Icons.upload_file,
          label: values['file'] is XFile
              ? (values['file'] as XFile).name
              : oldPath == null
              ? 'Upload certificate'
              : 'Replace document',
        ),
        const Text('JPG, PNG, WebP or PDF, up to 10 MB.'),
        if (values['file_error'] case final String error) Text(error),
      ],
      (values) async {
        String? path = oldPath;
        if (values['file'] case final XFile file) {
          final ext = file.name.split('.').last.toLowerCase();
          final type = _mime[ext];
          final size = await file.length();
          if (type == null || size == 0 || size > 10485760) {
            throw const FormatException(
              'Choose a JPG, PNG, WebP or PDF file up to 10 MB.',
            );
          }
          path = '$workerId/$id/${_uuid.v4()}.${ext == "jpeg" ? "jpg" : ext}';
          await documents.uploadBinary(
            path,
            await file.readAsBytes(),
            fileOptions: FileOptions(contentType: type, cacheControl: '0'),
          );
        }
        final payload = {
          'certification_name': fieldText(values, 'certification_name'),
          'certification_no': optionalField(values, 'certification_no'),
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
        if (oldPath != null && oldPath != path) await removeDocument(oldPath);
      },
      action: row == null ? 'Add certification' : 'Save changes',
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (saved && mounted) {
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
    Future<String> getUrl() => documents.createSignedUrl(path, 300);
    var future = getUrl();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(row['certification_name'] as String),
        content: SizedBox(
          width: 520,
          child: StatefulBuilder(
            builder: (context, render) => AdminLoad(
              future,
              (url) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!path.toLowerCase().endsWith('.pdf'))
                    Flexible(
                      child: Image.network(
                        url,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            const Text('Could not preview this certificate.'),
                      ),
                    ),
                  Link(
                    uri: Uri.parse(url),
                    target: LinkTarget.blank,
                    builder: (context, open) => TextButton.icon(
                      onPressed: open,
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open document'),
                    ),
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
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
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
                              _fixedShiftLabels[profile['fixed_shift']] ??
                              'Standard / Roster',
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
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: ModernAdminPalette.indigoSoft,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: ModernAdminPalette.indigoBorder,
                                  ),
                                ),
                                child: Text(
                                  s,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: ModernAdminPalette.indigoDark,
                                  ),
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
                              width: 150,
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
                                width: 150,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          ModernAdminPalette.indigoSoft,
                                      foregroundColor:
                                          ModernAdminPalette.indigoDark,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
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

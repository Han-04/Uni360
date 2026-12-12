import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/utils/photo_upload.dart';
import '../../../shared/account/presentation/profile_avatar.dart';
import '../../../shared/account/supabase_account_repository.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_patrol_roster_fields.dart';
import 'admin_widgets.dart';
import 'modern_admin_theme.dart';

class AdminAccounts extends StatefulWidget {
  const AdminAccounts({
    super.key,
    required this.data,
    required this.superAdmin,
    this.reportersOnly = false,
  });
  final AdminData data;
  final bool superAdmin;
  final bool reportersOnly;

  @override
  State<AdminAccounts> createState() => _AdminAccountsState();
}

class _ReporterDeletionHistory extends StatefulWidget {
  const _ReporterDeletionHistory(this.data);
  final AdminData data;

  @override
  State<_ReporterDeletionHistory> createState() =>
      _ReporterDeletionHistoryState();
}

class _ReporterDeletionHistoryState extends State<_ReporterDeletionHistory> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  int _offset = 0;
  String _query = '', _sort = 'latest', _status = 'all';
  bool _restoring = false;
  late Future<List<AdminRow>> _entries = _load();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() => setState(() {});

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<List<AdminRow>> _load() async => adminRows(
    await widget.data.client.rpc(
      'admin_reporter_history',
      params: {
        'page_offset': _offset,
        'search_text': _query,
        'sort_order': _sort,
        'status_filter': _status,
      },
    ),
  );

  void _reload([int offset = 0]) {
    _debounce?.cancel();
    setState(() {
      _offset = offset;
      _query = _search.text.trim();
      _entries = _load();
    });
  }

  Future<void> _restore(AdminRow row) async {
    if (_restoring) return;
    setState(() => _restoring = true);
    try {
      await widget.data.client.rpc<void>(
        'admin_restore_reporter',
        params: {'removal_id': row['id']},
      );
      if (!mounted) return;
      _reload();
      adminMessage(context, 'Reporter restored.');
    } on Exception {
      if (mounted) {
        adminMessage(context, 'Could not restore the reporter. Try again.');
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  String _time(BuildContext context, String value) {
    final time = DateTime.parse(value).toUtc().add(const Duration(hours: 8));
    final locale = MaterialLocalizations.of(context);
    return '${locale.formatShortDate(time)} / ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(time))} MYT';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _entries,
    builder: (context, snapshot) {
      final rows = snapshot.data ?? const <AdminRow>[];
      final loading = snapshot.connectionState != ConnectionState.done;
      final suggest =
          !loading &&
          _focus.hasFocus &&
          _query.isNotEmpty &&
          _query == _search.text.trim() &&
          rows.isNotEmpty;
      return AlertDialog(
        icon: const Icon(
          Icons.history_rounded,
          color: ModernAdminPalette.indigo,
        ),
        title: const Text('Reporter history'),
        scrollable: true,
        content: SizedBox(
          width: 690,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              TextField(
                controller: _search,
                focusNode: _focus,
                decoration: InputDecoration(
                  labelText: 'Search names, campus IDs or administrators',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _search.clear();
                            _reload();
                          },
                          icon: const Icon(Icons.close),
                        ),
                ),
                onChanged: (_) {
                  setState(() {});
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 150), _reload);
                },
                onSubmitted: (_) {
                  _focus.unfocus();
                  _reload();
                },
              ),
              if (suggest)
                Card.outlined(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final row in rows.take(4))
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.person_search_outlined),
                          title: Text(row['reporter_name'] as String),
                          subtitle: Text(row['campus_id'] as String),
                          onTap: () {
                            _search.text = row['campus_id'] as String;
                            _focus.unfocus();
                            _reload();
                          },
                        ),
                    ],
                  ),
                ),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      initialValue: _sort,
                      decoration: const InputDecoration(labelText: 'Sort by'),
                      items: const [
                        DropdownMenuItem(
                          value: 'latest',
                          child: Text('Latest first'),
                        ),
                        DropdownMenuItem(
                          value: 'oldest',
                          child: Text('Oldest first'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          _sort = value;
                          _reload();
                        }
                      },
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      initialValue: _status,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All')),
                        DropdownMenuItem(
                          value: 'removed',
                          child: Text('Deleted'),
                        ),
                        DropdownMenuItem(
                          value: 'restored',
                          child: Text('Restored'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          _status = value;
                          _reload();
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (loading || _restoring) const LinearProgressIndicator(),
              if (snapshot.hasError)
                TextButton(
                  onPressed: () => _reload(_offset),
                  child: const Text('Retry loading history'),
                )
              else if (!loading && rows.isEmpty)
                const Text('No matching history records.')
              else if (!loading)
                for (final row in rows.take(20))
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Text(
                            "${row['reporter_name']} / ${row['campus_id']}",
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            "Deleted ${_time(context, row['deleted_at'] as String)} by ${row['deleted_by_name'] ?? 'Unknown administrator'}",
                          ),
                          if (row['restored_at'] case final String restored)
                            Text(
                              "Restored ${_time(context, restored)} by ${row['restored_by_name'] ?? 'Unknown administrator'}",
                            )
                          else if (row['can_restore'] == true)
                            OutlinedButton.icon(
                              onPressed: _restoring
                                  ? null
                                  : () => _restore(row),
                              icon: const Icon(Icons.restore),
                              label: const Text('Restore account'),
                            )
                          else
                            const Text('Permanently deleted'),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: loading || _offset == 0
                ? null
                : () => _reload(_offset - 20),
            child: const Text('Previous'),
          ),
          OutlinedButton(
            onPressed: loading || rows.length <= 20
                ? null
                : () => _reload(_offset + 20),
            child: const Text('Next'),
          ),
          FilledButton(
            onPressed: _restoring
                ? null
                : () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

class _AdminAccountsState extends State<AdminAccounts> {
  final _searchController = TextEditingController();
  late final _searchFocus = FocusNode()
    ..addListener(() {
      if (mounted) setState(() {});
    });
  Timer? _searchTimer;
  bool _changingReporter = false;
  late String _targetRole = widget.reportersOnly
      ? 'reporter'
      : widget.superAdmin
      ? 'administrator'
      : 'worker';
  int page = 0;
  String search = '';
  String status = 'all';
  String sort = 'name_asc';
  late Future<AdminRow> listing = load();
  bool get _managingAdmins => _targetRole == 'administrator';
  String get role => widget.reportersOnly
      ? 'Reporter'
      : _managingAdmins
      ? 'Administrator'
      : 'Worker';
  AdminData get data => widget.data;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<AdminRow> load() => data.accounts('list', {
    'search': search,
    'page': page,
    'status': status,
    'targetRole': _targetRole,
    if (widget.reportersOnly) 'sort': sort,
  });

  void _switchTargetRole(String nextRole) {
    if (_targetRole == nextRole) return;
    _targetRole = nextRole;
    page = 0;
    search = '';
    _searchController.clear();
    status = 'all';
    reload();
  }

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  void _applySearch(String value) {
    _searchTimer?.cancel();
    search = value.trim();
    page = 0;
    reload();
  }

  Future<void> edit([AdminRow? row]) async {
    final create = row == null;
    final saved = await showDialog<Object>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AccountEditorDialog(
        data: data,
        role: role,
        superAdmin: _managingAdmins,
        targetRole: _targetRole,
        existing: row,
      ),
    );
    if ((saved == true || saved is String) && mounted) {
      if (create) {
        page = 0;
        search = '';
        _searchController.clear();
        status = 'all';
      }
      reload();
      adminMessage(
        context,
        saved is String
            ? saved
            : (create ? 'Account created.' : 'Account updated.'),
      );
    }
  }

  Future<void> _deactivateRecord(AdminRow row) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeactivateAccountDialog(
        row: row,
        superAdmin: _managingAdmins,
        onConfirm: () => data.accounts('deactivate', {
          'id': row['user_id'],
          'targetRole': _targetRole,
        }),
      ),
    );
    if (saved == true && mounted) {
      page = 0;
      reload();
      adminMessage(context, 'Account deactivated.');
    }
  }

  Future<void> _changeReporter(AdminRow row, String action) async {
    if (_changingReporter) return;
    final deleting = action == 'delete';
    final activating = action == 'activate';
    final (label, description) = switch (action) {
      'activate' => ('Activate', 'The reporter can sign in again.'),
      'delete' => (
        'Delete',
        'This removes the reporter from the directory and blocks access. Restore the account from History if needed.',
      ),
      _ => ('Deactivate', 'The reporter will lose access to Uni360.'),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: ModernAdminPalette.surface,
        surfaceTintColor: Colors.transparent,
        icon: Icon(
          deleting
              ? Icons.delete_outline
              : activating
              ? Icons.person_add_alt_outlined
              : Icons.person_off_outlined,
          color: activating
              ? ModernAdminPalette.indigo
              : ModernAdminPalette.rose,
        ),
        title: Text('$label reporter?'),
        content: SizedBox(
          width: 390,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                tileColor: ModernAdminPalette.subtle,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(Icons.person_outline),
                title: Text('${row['full_name']}'),
                subtitle: Text('${row['employee_id']} · ${row['email'] ?? ''}'),
              ),
              const SizedBox(height: 16),
              Text(description),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: ModernAdminPalette.inkSecondary,
              side: const BorderSide(color: ModernAdminPalette.borderStrong),
            ),
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: activating
                  ? ModernAdminPalette.indigo
                  : ModernAdminPalette.rose,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(deleting ? 'Delete reporter' : label),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _changingReporter) return;
    _changingReporter = true;
    try {
      if (deleting) {
        await data.client.rpc<void>(
          'admin_delete_reporter',
          params: {'target': row['user_id']},
        );
      } else {
        await data.accounts(action, {
          'id': row['user_id'],
          'targetRole': 'reporter',
        });
      }
      if (!mounted) return;
      page = 0;
      reload();
      adminMessage(context, '${row['full_name']} ${label.toLowerCase()}d.');
    } on Exception catch (error) {
      if (mounted) {
        adminMessage(
          context,
          error is FormatException
              ? error.message
              : 'Could not update the reporter. Try again.',
        );
      }
    } finally {
      _changingReporter = false;
    }
  }

  Widget _reporterSuggestions() {
    if (!widget.reportersOnly ||
        !_searchFocus.hasFocus ||
        search.isEmpty ||
        search != _searchController.text.trim()) {
      return const SizedBox.shrink();
    }
    return FutureBuilder<AdminRow>(
      future: listing,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        final rows = adminRows(snapshot.data?['rows']).take(5);
        if (rows.isEmpty) return const SizedBox.shrink();
        return Material(
          color: ModernAdminPalette.subtle,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: ModernAdminPalette.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final row in rows)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.person_outline),
                  title: Text('${row['full_name']}'),
                  subtitle: Text(
                    '${row['employee_id']} · ${row['email'] ?? ''}',
                  ),
                  onTap: () {
                    final campusId = row['employee_id'] as String;
                    _searchController.text = campusId;
                    _searchFocus.unfocus();
                    _applySearch(campusId);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Modern Hero Header
        Wrap(
          spacing: 16,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.reportersOnly
                      ? 'Reporter Management'
                      : '$role Accounts',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: ModernAdminPalette.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Create, update, and manage ${role.toLowerCase()} access across Uni360.',
                  style: const TextStyle(
                    fontSize: 14,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
              ],
            ),
            if (widget.reportersOnly)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: ModernAdminPalette.surface,
                  foregroundColor: ModernAdminPalette.indigoDark,
                  side: const BorderSide(
                    color: ModernAdminPalette.indigoBorder,
                  ),
                  minimumSize: const Size(44, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () async {
                  await showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (dialog) => Theme(
                      data: buildModernAdminTheme(Theme.of(dialog)),
                      child: _ReporterDeletionHistory(data),
                    ),
                  );
                  if (mounted) reload();
                },
                icon: const Icon(Icons.history),
                label: const Text('History'),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ModernAdminPalette.indigo,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: edit,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 19),
              label: Text(
                'Create ${role.toLowerCase()}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        if (widget.superAdmin && !widget.reportersOnly) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (value, label, icon) in const [
                  (
                    'administrator',
                    'Administrators',
                    Icons.admin_panel_settings_outlined,
                  ),
                  ('worker', 'Workers', Icons.engineering_outlined),
                ])
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _switchTargetRole(value),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _targetRole == value
                            ? ModernAdminPalette.indigo
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 17,
                            color: _targetRole == value
                                ? Colors.white
                                : ModernAdminPalette.inkMuted,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: _targetRole == value
                                  ? Colors.white
                                  : ModernAdminPalette.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 22),

        // Main Elevated Directory Card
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
              // Filter & Search Toolbar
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
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextField(
                            controller: _searchController,
                            focusNode: _searchFocus,
                            onSubmitted: _applySearch,
                            decoration: InputDecoration(
                              hintText: widget.reportersOnly
                                  ? 'Search by name, campus ID or email'
                                  : 'Search by name or employee ID…',
                              hintStyle: const TextStyle(
                                color: ModernAdminPalette.inkFaint,
                                fontSize: 13.5,
                              ),
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 20,
                                color: ModernAdminPalette.inkMuted,
                              ),
                              suffixIcon:
                                  _searchController.text.isNotEmpty ||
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
                            onChanged: (value) {
                              setState(() {});
                              if (!widget.reportersOnly) return;
                              _searchTimer?.cancel();
                              _searchTimer = Timer(
                                const Duration(milliseconds: 150),
                                () => _applySearch(value),
                              );
                            },
                          ),
                          _reporterSuggestions(),
                        ],
                      ),
                    ),
                    if (!widget.reportersOnly)
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigoSoft,
                          foregroundColor: ModernAdminPalette.indigoDark,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: () => _applySearch(_searchController.text),
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label: const Text(
                          'Search',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    // Segmented Status Filter
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.subtle,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: ModernAdminPalette.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (value, label) in const [
                            ('all', 'All'),
                            ('active', 'Active'),
                            ('inactive', 'Inactive'),
                          ])
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                if (value == status) return;
                                status = value;
                                page = 0;
                                reload();
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: status == value
                                      ? ModernAdminPalette.surface
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  boxShadow: status == value
                                      ? const [
                                          BoxShadow(
                                            color: Color(0x120F172A),
                                            blurRadius: 4,
                                            offset: Offset(0, 1),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: status == value
                                        ? ModernAdminPalette.indigoDark
                                        : ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.reportersOnly)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DropdownButton<String>(
                      value: sort,
                      onChanged: (value) {
                        if (value == null || value == sort) return;
                        sort = value;
                        page = 0;
                        reload();
                      },
                      items: const [
                        DropdownMenuItem(
                          value: 'name_asc',
                          child: Text('Name A–Z'),
                        ),
                        DropdownMenuItem(
                          value: 'name_desc',
                          child: Text('Name Z–A'),
                        ),
                        DropdownMenuItem(
                          value: 'newest',
                          child: Text('Newest first'),
                        ),
                        DropdownMenuItem(
                          value: 'oldest',
                          child: Text('Oldest first'),
                        ),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              AdminLoad(listing, (result) {
                final rows = adminRows(result['rows']);
                if (rows.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 44),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.people_outline_rounded,
                            size: 34,
                            color: ModernAdminPalette.inkFaint,
                          ),
                          SizedBox(height: 10),
                          Text(
                            'No matching accounts',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Try adjusting your search query or status filter.',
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
                      child: Row(
                        children: [
                          const Expanded(flex: 3, child: _AcctHeader('NAME')),
                          Expanded(
                            flex: 2,
                            child: _AcctHeader(
                              widget.reportersOnly
                                  ? 'CAMPUS ID'
                                  : 'EMPLOYEE ID',
                            ),
                          ),
                          const Expanded(flex: 2, child: _AcctHeader('PHONE')),
                          const Expanded(flex: 2, child: _AcctHeader('STATUS')),
                          SizedBox(
                            width: widget.reportersOnly ? 274 : 244,
                            child: const Align(
                              alignment: Alignment.centerRight,
                              child: _AcctHeader('ACTIONS'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: ModernAdminPalette.border),
                    for (var i = 0; i < rows.length; i++) ...[
                      _buildAccountRow(rows[i]),
                      if (i < rows.length - 1)
                        const Divider(
                          height: 1,
                          color: ModernAdminPalette.subtle,
                        ),
                    ],
                    if (page > 0 || result['hasNext'] == true) ...[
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
                              onPressed: result['hasNext'] == true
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
              }, retry: reload),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildAccountRow(AdminRow row) {
    final active = row['is_active'] == true;
    final name = (row['full_name'] ?? '').toString();
    final phone = (row['phone'] ?? '').toString().trim();
    return InkWell(
      onTap: () => edit(row),
      hoverColor: ModernAdminPalette.canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  ProfileAvatar(
                    name: name,
                    dimension: 38,
                    photoUrl: _managingAdmins
                        ? null
                        : row['profile_photo_url'] as String?,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        if (widget.reportersOnly)
                          Text(
                            row['email'] as String? ?? '',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ModernAdminPalette.inkMuted,
                              fontSize: 12,
                            ),
                          ),
                      ],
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
              child: Text(
                phone.isEmpty ? '—' : phone,
                style: TextStyle(
                  fontSize: 13,
                  color: phone.isEmpty
                      ? ModernAdminPalette.inkFaint
                      : ModernAdminPalette.inkSecondary,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? ModernAdminPalette.emeraldSoft
                        : ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: active
                          ? ModernAdminPalette.emeraldBorder
                          : ModernAdminPalette.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 7,
                        color: active
                            ? ModernAdminPalette.emerald
                            : ModernAdminPalette.inkFaint,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        active ? 'Active' : 'Inactive',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: active
                              ? ModernAdminPalette.emeraldDark
                              : ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
              width: widget.reportersOnly ? 274 : 244,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigoSoft,
                      foregroundColor: ModernAdminPalette.indigoDark,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => edit(row),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text(
                      'Edit',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.reportersOnly) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: active
                            ? ModernAdminPalette.roseDark
                            : ModernAdminPalette.emeraldDark,
                        backgroundColor: active
                            ? ModernAdminPalette.roseSoft
                            : ModernAdminPalette.indigoSoft,
                        side: BorderSide(
                          color: active
                              ? ModernAdminPalette.roseBorder
                              : ModernAdminPalette.indigoBorder,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                      ),
                      icon: Icon(
                        active
                            ? Icons.person_off_outlined
                            : Icons.person_add_alt_1_outlined,
                        size: 17,
                      ),
                      onPressed: () => _changeReporter(
                        row,
                        active ? 'deactivate' : 'activate',
                      ),
                      label: Text(
                        active ? 'Deactivate' : 'Activate',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete reporter',
                      onPressed: () => _changeReporter(row, 'delete'),
                      icon: const Icon(
                        Icons.delete_outline,
                        color: ModernAdminPalette.roseDark,
                      ),
                    ),
                  ] else if (active) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ModernAdminPalette.roseDark,
                        backgroundColor: ModernAdminPalette.roseSoft,
                        side: const BorderSide(
                          color: ModernAdminPalette.roseBorder,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => _deactivateRecord(row),
                      icon: const Icon(Icons.person_off_outlined, size: 17),
                      label: const Text(
                        'Deactivate',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountEditorDialog extends StatefulWidget {
  const _AccountEditorDialog({
    required this.data,
    required this.role,
    required this.superAdmin,
    required this.targetRole,
    this.existing,
  });

  final AdminData data;
  final String role;
  final bool superAdmin;
  final String targetRole;
  final AdminRow? existing;

  @override
  State<_AccountEditorDialog> createState() => _AccountEditorDialogState();
}

class _AccountEditorDialogState extends State<_AccountEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: (widget.existing?['full_name'] ?? '').toString(),
  );
  late final _employeeId = TextEditingController(
    text: (widget.existing?['employee_id'] ?? '').toString(),
  );
  late final _phone = TextEditingController(
    text: (widget.existing?['phone'] ?? '').toString(),
  );
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _jobRole = TextEditingController();
  List<String> _jobRoleSuggestions = const [];

  bool _obscurePassword = true;
  String _workerType = 'general';
  String _guardShift = '8';
  int _guardDays = 0;

  Uint8List? _avatarBytes;
  bool _removeAvatar = false;
  bool _choosingAvatar = false;
  String? _avatarError;

  bool _saving = false;
  bool _loadingEmployeeId = false;
  String? _error;

  bool get _isCreate => widget.existing == null;
  bool get _reporter => widget.targetRole == 'reporter';
  bool get _autoEmployeeId =>
      _isCreate &&
      (widget.targetRole == 'worker' || widget.targetRole == 'administrator');
  bool get _creatingWorker => _isCreate && widget.targetRole == 'worker';
  bool get _canEditAvatar => !_isCreate && widget.targetRole == 'worker';

  @override
  void initState() {
    super.initState();
    if (_autoEmployeeId) {
      _loadNextEmployeeId();
    }
    if (_creatingWorker) {
      _loadJobRoleSuggestions();
    }
  }

  Future<void> _loadJobRoleSuggestions() async {
    try {
      final roles = await widget.data.workerJobRoles();
      if (!mounted) return;
      setState(() {
        _jobRoleSuggestions = [
          for (final role in roles)
            if (role.trim().isNotEmpty &&
                !role.toLowerCase().contains('security'))
              role.trim(),
        ];
      });
    } catch (_) {
      // Suggestions are optional; the admin can still type a role.
    }
  }

  Future<void> _loadNextEmployeeId() async {
    setState(() {
      _loadingEmployeeId = true;
      _error = null;
    });
    try {
      final nextId = widget.targetRole == 'administrator'
          ? await widget.data.nextAdministratorEmployeeId()
          : await widget.data.nextWorkerEmployeeId();
      if (!mounted) return;
      setState(() {
        _employeeId.text = nextId;
        _loadingEmployeeId = false;
      });
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        _loadingEmployeeId = false;
        _error = adminError(failure);
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _employeeId.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    _jobRole.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
    String? hint,
    Widget? suffixIcon,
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
    suffixIcon: suffixIcon,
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

  Future<void> _chooseAvatar() async {
    setState(() {
      _choosingAvatar = true;
      _avatarError = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (file == null) return;
      if (await file.length() > SupabaseAccountRepository.maxPhotoBytes) {
        throw const FormatException('Choose a photo up to 5 MB.');
      }
      final bytes = await file.readAsBytes();
      photoUploadType(bytes);
      if (mounted) {
        setState(() {
          _avatarBytes = bytes;
          _removeAvatar = false;
        });
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _avatarError = e.message);
    } on Exception {
      if (mounted) {
        setState(() => _avatarError = 'Could not open the photo. Try again.');
      }
    } finally {
      if (mounted) setState(() => _choosingAvatar = false);
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    final creatingGuard = _creatingWorker && _workerType == 'guard';
    final creatingGeneral = _creatingWorker && _workerType == 'general';
    final jobRole = _jobRole.text.trim();
    if (creatingGeneral && jobRole.length < 2) {
      setState(() => _error = 'Enter the worker\'s job role.');
      return;
    }
    if (creatingGuard && _guardDays == 0) {
      setState(() => _error = 'Choose at least one repeating workday.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.data.accounts(_isCreate ? 'create' : 'edit', {
        'targetRole': widget.targetRole,
        'name': _name.text.trim(),
        'employeeId': _employeeId.text.trim(),
        'phone': _phone.text.trim(),
        if (_isCreate) 'email': _email.text.trim(),
        if (_isCreate) 'password': _password.text,
        if (creatingGuard)
          'guardRoster': {
            'startHour': int.parse(_guardShift),
            'workdays': _guardDays,
          },
        if (!_isCreate) 'id': widget.existing!['user_id'],
        if (_avatarBytes case final Uint8List photo) 'avatar': photo,
        if (_removeAvatar) 'removeAvatar': true,
      });
      if (creatingGeneral) {
        await widget.data.setWorkerJobRoleByEmployeeId(
          _employeeId.text.trim(),
          jobRole,
        );
      }
      if (mounted) Navigator.pop(context, result['notice'] ?? true);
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
    final hasExistingPhoto = widget.existing?['profile_photo_path'] != null;
    final hasAnyPhoto =
        _avatarBytes != null || (hasExistingPhoto && !_removeAvatar);
    final selectedDayCount = [
      for (var i = 0; i < patrolWeekdays.length; i++)
        if ((_guardDays & (1 << i)) != 0) i,
    ].length;

    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 760),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 16, 16),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: Icon(
                      _isCreate
                          ? Icons.person_add_alt_1_rounded
                          : Icons.manage_accounts_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_isCreate ? 'Create' : 'Edit'} ${widget.role.toLowerCase()}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        Text(
                          _isCreate
                              ? 'Provision a new ${widget.role.toLowerCase()} account in Uni360.'
                              : 'Update account details and profile settings.',
                          style: const TextStyle(
                            fontSize: 12.5,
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
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            // Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_canEditAvatar) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.canvas,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: ModernAdminPalette.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'PROFILE AVATAR',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 14,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ProfileAvatar(
                                    name: _name.text.trim().isEmpty
                                        ? (widget.existing?['full_name'] ?? 'W')
                                              .toString()
                                        : _name.text.trim(),
                                    dimension: 60,
                                    photoUrl: _removeAvatar
                                        ? null
                                        : widget.existing?['profile_photo_url']
                                              as String?,
                                    preview: _avatarBytes,
                                  ),
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          ModernAdminPalette.indigoSoft,
                                      foregroundColor:
                                          ModernAdminPalette.indigoDark,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 11,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    onPressed: _choosingAvatar || _saving
                                        ? null
                                        : _chooseAvatar,
                                    icon: const Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 17,
                                    ),
                                    label: Text(
                                      hasAnyPhoto
                                          ? 'Change avatar'
                                          : 'Choose avatar',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (hasAnyPhoto)
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            ModernAdminPalette.roseDark,
                                        side: const BorderSide(
                                          color: ModernAdminPalette.roseBorder,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 11,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: _choosingAvatar || _saving
                                          ? null
                                          : () => setState(() {
                                              _avatarBytes = null;
                                              _removeAvatar = hasExistingPhoto;
                                              _avatarError = null;
                                            }),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 17,
                                      ),
                                      label: const Text(
                                        'Remove',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'JPG, PNG, or WebP, up to 5 MB.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                              if (_avatarError case final msg?) ...[
                                const SizedBox(height: 6),
                                Text(
                                  msg,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: ModernAdminPalette.roseDark,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],
                      TextFormField(
                        controller: _name,
                        enabled: !_saving,
                        maxLength: 120,
                        decoration: _inputDecoration(
                          label: 'Full name',
                          icon: Icons.person_outline_rounded,
                        ),
                        onChanged: (_) {
                          if (_canEditAvatar) setState(() {});
                        },
                        validator: (value) {
                          final v = (value ?? '').trim();
                          if (v.length < 2) {
                            return 'Enter at least 2 characters.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _employeeId,
                              enabled: !_saving && !_loadingEmployeeId,
                              readOnly: _autoEmployeeId,
                              canRequestFocus: !_autoEmployeeId,
                              enableInteractiveSelection: !_autoEmployeeId,
                              maxLength: _autoEmployeeId ? null : 40,
                              style: _autoEmployeeId
                                  ? const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: ModernAdminPalette.ink,
                                    )
                                  : null,
                              decoration:
                                  _inputDecoration(
                                    label: _reporter
                                        ? 'Campus ID'
                                        : 'Employee ID',
                                    hint: _loadingEmployeeId
                                        ? 'Generating…'
                                        : null,
                                    icon: Icons.badge_outlined,
                                    suffixIcon: _autoEmployeeId
                                        ? (_loadingEmployeeId
                                              ? const Padding(
                                                  padding: EdgeInsets.all(13),
                                                  child: SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color:
                                                              ModernAdminPalette
                                                                  .indigo,
                                                        ),
                                                  ),
                                                )
                                              : const Tooltip(
                                                  message: 'Auto-generated employee ID',
                                                  child: Icon(
                                                    Icons.lock_outline_rounded,
                                                    size: 17,
                                                    color: ModernAdminPalette
                                                        .inkFaint,
                                                  ),
                                                ))
                                        : null,
                                  ).copyWith(
                                    helperText: _autoEmployeeId
                                        ? 'Auto-generated sequence'
                                        : null,
                                    helperStyle: const TextStyle(
                                      fontSize: 11.5,
                                      color: ModernAdminPalette.inkMuted,
                                    ),
                                  ),
                              validator: (value) => (value ?? '').trim().isEmpty
                                  ? 'Employee ID is required.'
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _phone,
                              enabled: !_saving,
                              maxLength: 21,
                              decoration: _inputDecoration(
                                label: 'Phone (optional)',
                                icon: Icons.phone_outlined,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_isCreate) ...[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _email,
                          enabled: !_saving,
                          maxLength: 254,
                          keyboardType: TextInputType.emailAddress,
                          decoration: _inputDecoration(
                            label: 'Email address',
                            icon: Icons.mail_outline_rounded,
                          ),
                          validator: (value) {
                            final v = (value ?? '').trim();
                            if (_reporter &&
                                !RegExp(
                                  r'^[^\s@]+@(?:student\.)?tarc\.edu\.my$',
                                  caseSensitive: false,
                                ).hasMatch(v)) {
                              return 'Enter a TAR UMT campus email.';
                            }
                            if (v.isEmpty || !v.contains('@')) {
                              return 'Enter a valid email address.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _password,
                          enabled: !_saving,
                          maxLength: 72,
                          obscureText: _obscurePassword,
                          decoration: _inputDecoration(
                            label: 'Temporary password',
                            hint: 'At least 12 characters',
                            icon: Icons.lock_outline_rounded,
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                                color: ModernAdminPalette.inkMuted,
                              ),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                            ),
                          ),
                          validator: (value) {
                            if ((value ?? '').length < 12) {
                              return 'Use at least 12 characters.';
                            }
                            return null;
                          },
                        ),
                      ],
                      if (_creatingWorker) ...[
                        const SizedBox(height: 14),
                        const Text(
                          'WORKER TYPE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.subtle,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: ModernAdminPalette.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              for (final (key, label, icon) in const [
                                (
                                  'general',
                                  'General worker',
                                  Icons.engineering_outlined,
                                ),
                                (
                                  'guard',
                                  'Security Guard',
                                  Icons.shield_outlined,
                                ),
                              ])
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(9),
                                    onTap: _saving
                                        ? null
                                        : () => setState(() {
                                            _workerType = key;
                                            _error = null;
                                          }),
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 140,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                        horizontal: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _workerType == key
                                            ? ModernAdminPalette.surface
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(
                                          color: _workerType == key
                                              ? ModernAdminPalette.indigoBorder
                                              : Colors.transparent,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            icon,
                                            size: 17,
                                            color: _workerType == key
                                                ? ModernAdminPalette.indigo
                                                : ModernAdminPalette.inkMuted,
                                          ),
                                          const SizedBox(width: 7),
                                          Text(
                                            label,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: _workerType == key
                                                  ? ModernAdminPalette
                                                        .indigoDark
                                                  : ModernAdminPalette.inkMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_workerType == 'general') ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _jobRole,
                            enabled: !_saving,
                            maxLength: 120,
                            textCapitalization: TextCapitalization.words,
                            onChanged: (_) {
                              if (_error != null) {
                                setState(() => _error = null);
                              } else {
                                setState(() {});
                              }
                            },
                            decoration: _inputDecoration(
                              label: 'Job role',
                              hint: 'e.g. Cleaner, Technician, Electrician',
                              icon: Icons.work_outline_rounded,
                            ),
                            validator: (value) =>
                                _workerType == 'general' &&
                                    (value ?? '').trim().length < 2
                                ? 'Enter the worker\'s job role.'
                                : null,
                          ),
                          if (_jobRoleSuggestions.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final role in _jobRoleSuggestions)
                                  _JobRoleChip(
                                    label: role,
                                    selected:
                                        _jobRole.text.trim().toLowerCase() ==
                                        role.toLowerCase(),
                                    onTap: _saving
                                        ? null
                                        : () => setState(() {
                                            _jobRole.text = role;
                                            _error = null;
                                          }),
                                  ),
                              ],
                            ),
                          ],
                        ],
                        if (_workerType == 'guard') ...[
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.canvas,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: ModernAdminPalette.border,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'SECURITY PATROL SHIFT',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.7,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                DropdownButtonFormField<String>(
                                  initialValue: _guardShift,
                                  decoration: _inputDecoration(
                                    label: 'Shift window',
                                    icon: Icons.schedule_rounded,
                                  ),
                                  items: [
                                    for (final entry
                                        in patrolShiftLabels.entries)
                                      DropdownMenuItem(
                                        value: entry.key,
                                        child: Text(entry.value),
                                      ),
                                  ],
                                  onChanged: _saving
                                      ? null
                                      : (v) {
                                          if (v != null) {
                                            setState(() => _guardShift = v);
                                          }
                                        },
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    const Text(
                                      'REPEATING WORKDAYS',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.7,
                                        color: ModernAdminPalette.inkMuted,
                                      ),
                                    ),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ModernAdminPalette.indigoSoft,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        '${selectedDayCount * 7} / 35 hrs',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: ModernAdminPalette.indigoDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (
                                      var i = 0;
                                      i < patrolWeekdays.length;
                                      i++
                                    )
                                      _DayTogglePill(
                                        label: patrolWeekdays[i],
                                        selected: (_guardDays & (1 << i)) != 0,
                                        enabled:
                                            !_saving &&
                                            ((_guardDays & (1 << i)) != 0 ||
                                                selectedDayCount < 5),
                                        onTap: () => setState(() {
                                          _guardDays ^= (1 << i);
                                          _error = null;
                                        }),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                      if (_error case final msg?) ...[
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.roseSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: ModernAdminPalette.roseBorder,
                            ),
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
                                    fontSize: 13,
                                    color: ModernAdminPalette.roseDark,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            // Footer Actions
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _saving || _loadingEmployeeId ? null : _submit,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _isCreate
                                ? Icons.person_add_alt_1_rounded
                                : Icons.check_rounded,
                            size: 18,
                          ),
                    label: Text(
                      _saving
                          ? 'Saving…'
                          : _isCreate
                          ? 'Create account'
                          : 'Save changes',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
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

class _DeactivateAccountDialog extends StatefulWidget {
  const _DeactivateAccountDialog({
    required this.row,
    required this.superAdmin,
    required this.onConfirm,
  });

  final AdminRow row;
  final bool superAdmin;
  final Future<void> Function() onConfirm;

  @override
  State<_DeactivateAccountDialog> createState() =>
      _DeactivateAccountDialogState();
}

class _DeactivateAccountDialogState extends State<_DeactivateAccountDialog> {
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
    } catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(failure);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.row['full_name'] ?? '').toString();
    final empId = (widget.row['employee_id'] ?? '').toString();
    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 450),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.roseSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ModernAdminPalette.roseBorder),
                    ),
                    child: const Icon(
                      Icons.person_off_rounded,
                      color: ModernAdminPalette.rose,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Deactivate account?',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        Text(
                          'This revokes Uni360 sign-in access immediately.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Row(
                  children: [
                    ProfileAvatar(
                      name: name,
                      dimension: 40,
                      photoUrl: widget.superAdmin
                          ? null
                          : widget.row['profile_photo_url'] as String?,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          if (empId.isNotEmpty)
                            Text(
                              empId,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '$name will lose Uni360 access. Their account record and historical work orders will be kept.',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: ModernAdminPalette.inkSecondary,
                  height: 1.45,
                ),
              ),
              if (_error case final msg?) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: Text(
                    msg,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, false),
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
                        horizontal: 20,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _busy ? null : _confirm,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.person_off_outlined, size: 18),
                    label: Text(
                      _busy ? 'Deactivating…' : 'Deactivate account',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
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
}

class _DayTogglePill extends StatelessWidget {
  const _DayTogglePill({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(9),
    onTap: enabled ? onTap : null,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 130),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: selected
            ? ModernAdminPalette.indigo
            : enabled
            ? ModernAdminPalette.surface
            : ModernAdminPalette.subtle,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: selected
              ? ModernAdminPalette.indigo
              : ModernAdminPalette.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: selected
              ? Colors.white
              : enabled
              ? ModernAdminPalette.inkSecondary
              : ModernAdminPalette.inkFaint,
        ),
      ),
    ),
  );
}

class _JobRoleChip extends StatelessWidget {
  const _JobRoleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 130),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: selected
            ? ModernAdminPalette.indigoSoft
            : ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: selected
              ? ModernAdminPalette.indigo
              : ModernAdminPalette.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: selected
              ? ModernAdminPalette.indigoDark
              : ModernAdminPalette.inkSecondary,
        ),
      ),
    ),
  );
}

class _AcctHeader extends StatelessWidget {
  const _AcctHeader(this.text);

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

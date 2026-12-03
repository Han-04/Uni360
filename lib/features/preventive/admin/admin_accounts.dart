import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/utils/photo_upload.dart';
import '../../../shared/account/presentation/profile_avatar.dart';
import '../../../shared/account/supabase_account_repository.dart';
import 'admin_data.dart';
import 'admin_widgets.dart';

class AdminAccounts extends StatefulWidget {
  const AdminAccounts({
    super.key,
    required this.data,
    required this.superAdmin,
  });
  final AdminData data;
  final bool superAdmin;

  @override
  State<AdminAccounts> createState() => _AdminAccountsState();
}

class _AdminAccountsState extends State<AdminAccounts> {
  int page = 0;
  String search = '';
  String status = 'all';
  late Future<AdminRow> listing = load();
  String get role => widget.superAdmin ? 'Administrator' : 'Worker';
  AdminData get data => widget.data;

  Future<AdminRow> load() =>
      data.accounts('list', {'search': search, 'page': page, 'status': status});

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  Future<void> edit([AdminRow? row]) async {
    final create = row == null;
    final editAvatar = row != null && !widget.superAdmin;
    final saved = await adminForm(
      context,
      '${create ? "Create" : "Edit"} ${role.toLowerCase()}',
      {
        'name': row?['full_name'],
        'employeeId': row?['employee_id'],
        'phone': row?['phone'],
      },
      (values, refresh) => [
        if (editAvatar) _avatarFields(row, values, refresh),
        adminText(
          values,
          'name',
          'Full name',
          required: true,
          min: 2,
          max: 120,
        ),
        adminText(values, 'employeeId', 'Employee ID', required: true, max: 40),
        adminText(values, 'phone', 'Phone (optional)', max: 21),
        if (create) ...[
          adminText(values, 'email', 'Email', required: true, max: 254),
          adminText(
            values,
            'password',
            'Temporary password',
            required: true,
            min: 12,
            max: 72,
            secret: true,
          ),
        ],
      ],
      (values) async {
        await data.accounts(create ? 'create' : 'edit', {
          'name': fieldText(values, 'name'),
          'employeeId': fieldText(values, 'employeeId'),
          'phone': fieldText(values, 'phone'),
          if (create) 'email': fieldText(values, 'email'),
          if (create) 'password': values['password'],
          if (!create) 'id': row['user_id'],
          if (values['avatar'] case final Uint8List photo) 'avatar': photo,
          if (values['removeAvatar'] == true) 'removeAvatar': true,
        });
      },
      action: create ? 'Create account' : 'Save changes',
      dialogTheme: create ? null : adminCatalogDialogTheme(context),
      useCommandButton: !create,
    );
    if (saved && mounted) {
      if (create) {
        page = 0;
        search = '';
        status = 'all';
      }
      reload();
      adminMessage(context, create ? 'Account created.' : 'Account updated.');
    }
  }

  Widget _avatarFields(AdminRow row, AdminRow values, VoidCallback refresh) {
    final preview = values['avatar'] as Uint8List?;
    final removed = values['removeAvatar'] == true;
    final hasPhoto = row['profile_photo_path'] != null;
    final choosing = values['choosingAvatar'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Profile avatar', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ProfileAvatar(
                name: fieldText(values, 'name'),
                dimension: 64,
                photoUrl: removed ? null : row['profile_photo_url'] as String?,
                preview: preview,
              ),
              AdminCommandButton(
                label: preview != null || (hasPhoto && !removed)
                    ? 'Change avatar'
                    : 'Choose avatar',
                icon: Icons.add_a_photo_outlined,
                onPressed: choosing
                    ? null
                    : () => _chooseAvatar(values, refresh),
              ),
              if (preview != null || (hasPhoto && !removed))
                AdminCommandButton(
                  label: 'Remove avatar',
                  icon: Icons.delete_outline,
                  onPressed: choosing
                      ? null
                      : () {
                          values.remove('avatar');
                          values['removeAvatar'] = hasPhoto;
                          values.remove('avatarError');
                          refresh();
                        },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'JPG, PNG or WebP, up to 5 MB.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (values['avatarError'] case final String error)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  Future<void> _chooseAvatar(AdminRow values, VoidCallback refresh) async {
    values['choosingAvatar'] = true;
    values.remove('avatarError');
    refresh();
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
      values['avatar'] = bytes;
      values.remove('removeAvatar');
    } on FormatException catch (error) {
      values['avatarError'] = error.message;
    } on Exception {
      values['avatarError'] = 'Could not open the photo. Try again.';
    } finally {
      values.remove('choosingAvatar');
      refresh();
    }
  }

  Future<void> _deactivateRecord(AdminRow row) async {
    final saved = await adminDeactivate(
      context,
      'Deactivate account?',
      '${row['full_name']} will lose Uni360 access. Their account record will be kept.',
      () async {
        await data.accounts('deactivate', {'id': row['user_id']});
      },
      action: 'Deactivate account',
    );
    if (saved && mounted) {
      page = 0;
      reload();
      adminMessage(context, 'Account deactivated.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AdminHeading(
        '$role accounts',
        subtitle: 'Create, update and deactivate ${role.toLowerCase()} access.',
        actions: [
          AdminCommandButton(
            onPressed: edit,
            icon: Icons.add,
            label: 'Create ${role.toLowerCase()}',
          ),
        ],
      ),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AdminSearch(
            'Search by name or employee ID',
            (value) {
              search = value;
              page = 0;
              reload();
            },
            key: ValueKey(search),
            initial: search,
          ),
          SizedBox(
            width: 180,
            child: AdminFilterMenu(
              label: 'Status',
              value: status,
              options: const {
                'all': 'All statuses',
                'active': 'Active',
                'inactive': 'Inactive',
              },
              onChanged: (value) {
                if (value == status) return;
                status = value;
                page = 0;
                reload();
              },
            ),
          ),
        ],
      ),
      AdminLoad(
        listing,
        (result) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminTable(
              ['Name', 'Employee ID', 'Phone', 'Status', 'Actions'],
              [
                for (final row in adminRows(result['rows']))
                  [
                    if (widget.superAdmin)
                      adminCell(row['full_name'])
                    else
                      adminWorkerNameCell(row),
                    adminCell(row['employee_id']),
                    adminCell(row['phone']),
                    AdminStatusBadge(active: row['is_active'] == true),
                    adminCommandRow([
                      AdminCommandButton.edit(onPressed: () => edit(row)),
                      if (row['is_active'] == true)
                        AdminCommandButton.deactivate(
                          icon: Icons.person_off_outlined,
                          onPressed: () => _deactivateRecord(row),
                        ),
                    ]),
                  ],
              ],
              empty: 'No matching accounts.',
              darkHeading: true,
            ),
            AdminPager(
              page: page,
              next: result['hasNext'] == true,
              change: (number) {
                page = number;
                reload();
              },
            ),
          ],
        ),
        retry: reload,
      ),
    ],
  );
}

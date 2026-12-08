import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

const patrolShiftLabels = {
  '0': 'Overnight · 12:00 AM–8:00 AM',
  '8': 'Day · 8:00 AM–4:00 PM',
  '16': 'Evening · 4:00 PM–12:00 AM',
};
const patrolWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

List<Widget> adminPatrolRosterFields(AdminRow values, VoidCallback refresh) {
  final days = values['days'] as int;
  final count = [
    for (var i = 0; i < patrolWeekdays.length; i++)
      if ((days & (1 << i)) != 0) i,
  ].length;
  return [
    adminSelect(
      values,
      'shift',
      'Shift',
      patrolShiftLabels,
      refresh,
      required: true,
    ),
    const Text('Repeating workdays'),
    Wrap(
      spacing: 6,
      children: [
        for (var i = 0; i < patrolWeekdays.length; i++)
          FilterChip(
            label: Text(patrolWeekdays[i]),
            selected: (days & (1 << i)) != 0,
            onSelected: (days & (1 << i)) != 0 || count < 5
                ? (_) {
                    values['days'] = days ^ (1 << i);
                    refresh();
                  }
                : null,
          ),
      ],
    ),
    Text('${count * 7} of 35 working hours per week'),
  ];
}

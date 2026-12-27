import 'package:agenda/core/database/database_helper.dart';
import 'package:flutter/material.dart';

import '../../../../core/widgets/record_table_screen.dart';

class AdminWorkScreen extends StatelessWidget {
  final DatabaseHelper? database;
  const AdminWorkScreen({super.key, this.database});
  @override
  Widget build(BuildContext context) => RecordTableScreen(
    database: database,
    table: 'admin_notes',
    title: 'الأعمال الإدارية',
    singular: 'عمل إداري',
    empty: 'لا توجد أعمال مسجلة',
    completion: true,
    fields: const [
      RecordField('title', 'العنوان', required: true),
      RecordField('content', 'التفاصيل', required: true, lines: 3),
      RecordField('note_date', 'موعد العمل', required: true, date: true),
    ],
    headers: const ['العنوان / التفاصيل', 'الموعد', 'الحالة'],
    columns: const [
      ['title', 'content'],
      ['note_date'],
      ['is_completed'],
    ],
  );
}

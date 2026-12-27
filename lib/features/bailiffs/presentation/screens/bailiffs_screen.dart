import 'package:agenda/core/database/database_helper.dart';
import 'package:flutter/material.dart';

import '../../../../core/widgets/record_table_screen.dart';

class BailiffsScreen extends StatelessWidget {
  final DatabaseHelper? database;
  const BailiffsScreen({super.key, this.database});
  @override
  Widget build(BuildContext context) => RecordTableScreen(
    database: database,
    table: 'bailiff_papers',
    title: 'أوراق المحضرين',
    singular: 'ورقة محضرين',
    empty: 'لا توجد أوراق مسجلة',
    completion: false,
    fields: const [
      RecordField('reference_number', 'الرقم', required: true),
      RecordField('bailiffs_office', 'قلم المحضرين', required: true),
      RecordField('client_name', 'اسم الموكل', required: true),
      RecordField('delivery_date', 'تاريخ التسليم', date: true),
      RecordField('hearing_date', 'تاريخ الجلسة', date: true),
      RecordField(
        'status',
        'الحالة',
        choices: [
          'قيد التجهيز',
          'تم التسليم',
          'تم الإعلان',
          'تعذر الإعلان',
          'تم الاستلام',
        ],
      ),
      RecordField('notes', 'ملاحظات', lines: 3),
    ],
    headers: const ['الرقم / القلم', 'الموكل', 'التواريخ / الحالة'],
    columns: const [
      ['reference_number', 'bailiffs_office'],
      ['client_name'],
      ['delivery_date', 'hearing_date', 'status'],
    ],
  );
}

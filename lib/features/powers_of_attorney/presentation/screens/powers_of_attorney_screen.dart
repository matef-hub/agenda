import 'package:agenda/core/database/database_helper.dart';
import 'package:flutter/material.dart';

import '../../../../core/widgets/record_table_screen.dart';

class PowersOfAttorneyScreen extends StatelessWidget {
  final DatabaseHelper? database;
  const PowersOfAttorneyScreen({super.key, this.database});
  @override
  Widget build(BuildContext context) => RecordTableScreen(
    database: database,
    table: 'powers_of_attorney',
    title: 'التوكيلات',
    singular: 'توكيل',
    empty: 'لا توجد توكيلات مسجلة',
    completion: false,
    fields: const [
      RecordField('client_name', 'اسم الموكل', required: true),
      RecordField('poa_number', 'رقم التوكيل', required: true),
      RecordField('notarization_office', 'مكتب التوثيق'),
      RecordField('poa_type', 'نوع التوكيل'),
      RecordField('poa_date', 'التاريخ', date: true),
      RecordField('notes', 'ملاحظات', lines: 3),
    ],
    headers: const ['الموكل', 'رقم / مكتب', 'النوع / التاريخ'],
    columns: const [
      ['client_name'],
      ['poa_number', 'notarization_office'],
      ['poa_type', 'poa_date'],
    ],
  );
}

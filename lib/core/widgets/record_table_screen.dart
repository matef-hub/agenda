import 'dart:async';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../reports/report_action.dart';
import '../theme/app_colors.dart';
import '../utils/arabic_format.dart';
import 'arabic_text.dart';
import 'daybook_add_bar.dart';

class RecordField {
  final String keyName, label;
  final bool required, date;
  final int lines;
  final List<String>? choices;
  const RecordField(
    this.keyName,
    this.label, {
    this.required = false,
    this.date = false,
    this.lines = 1,
    this.choices,
  });
}

class RecordTableScreen extends StatefulWidget {
  final String table, title, singular, empty;
  final List<RecordField> fields;
  final List<String> headers;
  final List<List<String>> columns;
  final bool completion;
  final DatabaseHelper? database;
  const RecordTableScreen({
    super.key,
    required this.table,
    required this.title,
    required this.singular,
    required this.empty,
    required this.fields,
    required this.headers,
    required this.columns,
    this.completion = false,
    this.database,
  });
  @override
  State<RecordTableScreen> createState() => _RecordTableScreenState();
}

class _RecordTableScreenState extends State<RecordTableScreen> {
  late final DatabaseHelper _db = widget.database ?? DatabaseHelper();
  final _search = TextEditingController();
  final _busyRows = <int>{};
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _more = false, _ascending = false;
  String? _error;
  int _request = 0;
  int? _completed;
  DateTime? _date;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _request++;
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    if (!mounted) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final db = await _db.database;
      final conditions = <String>[];
      final args = <Object?>[];
      final query = ArabicFormat.normalize(_search.text.trim())
          .replaceAll('\\', '\\\\')
          .replaceAll('%', '\\%')
          .replaceAll('_', '\\_');
      if (query.isNotEmpty) {
        final expressions = widget.fields.map((field) {
          var expression = "COALESCE(${field.keyName}, '')";
          const arabic = '٠١٢٣٤٥٦٧٨٩';
          const persian = '۰۱۲۳۴۵۶۷۸۹';
          for (var i = 0; i < 10; i++) {
            expression =
                "replace(replace($expression, '${arabic[i]}', '$i'), '${persian[i]}', '$i')";
          }
          args.add('%$query%');
          return "$expression LIKE ? ESCAPE '\\'";
        });
        conditions.add('(${expressions.join(' OR ')})');
      }
      if (_completed != null) {
        conditions.add('is_completed = ?');
        args.add(_completed);
      }
      if (_date != null) {
        conditions.add('note_date >= ? AND note_date < ?');
        args.addAll([
          ArabicFormat.dateKey(_date!),
          ArabicFormat.dateKey(ArabicFormat.shiftDay(_date!, 1)),
        ]);
      }
      final data = await db.query(
        widget.table,
        where: conditions.isEmpty ? null : conditions.join(' AND '),
        whereArgs: args,
        orderBy: _ascending
            ? '${widget.fields.first.keyName} ASC, id ASC'
            : 'id DESC',
        limit: 51,
        offset: append ? _rows.length : 0,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _more = data.length > 50;
        _rows = [if (append) ..._rows, ...data.take(50)];
        _loading = false;
      });
    } catch (e) {
      debugPrint('Record load failed: $e');
      if (mounted && request == _request) {
        setState(() {
          _error = 'تعذر تحميل البيانات. أعد المحاولة.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _edit([Map<String, dynamic>? record]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RecordEditorDialog(
        database: _db,
        table: widget.table,
        title: '${record == null ? 'إضافة' : 'تعديل'} ${widget.singular}',
        fields: widget.fields,
        record: record,
        completion: widget.completion,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _delete(Map<String, dynamic> record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const ArabicText('تأكيد الحذف'),
        content: ArabicText('هل تريد حذف ${widget.singular}؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const ArabicText('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const ArabicText(
              'حذف',
              style: TextStyle(color: AppColors.accentRed),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _change(
      record['id'] as int,
      () => _db.delete(widget.table, record['id'] as int),
    );
  }

  Future<void> _change(int id, Future<int> Function() operation) async {
    if (_busyRows.contains(id)) return;
    setState(() => _busyRows.add(id));
    try {
      if (await operation() != 1) throw StateError('Missing record');
      if (mounted) await _load();
    } catch (e) {
      debugPrint('Record update failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: ArabicText('تعذر حفظ التغيير. أعد المحاولة.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyRows.remove(id));
    }
  }

  String _value(Map<String, dynamic> row, String key) {
    final value = (row[key] ?? '').toString();
    final field = widget.fields.firstWhere((f) => f.keyName == key);
    if (field.date && value.isNotEmpty) {
      final date = ArabicFormat.parseDate(value);
      final formatted = date == null ? value : ArabicFormat.date(date);
      return key == 'delivery_date' || key == 'hearing_date'
          ? '${field.label}\n$formatted'
          : formatted;
    }
    return value;
  }

  static const _ink = AppColors.primaryOlive;
  static const _rule = BorderSide(color: Color(0xffc3c4ae), width: .75);

  Widget _table(List<Widget> cells, Color color) => Table(
    columnWidths: widget.completion
        ? const {0: FlexColumnWidth(47), 1: FlexColumnWidth(33), 2: FlexColumnWidth(20)}
        : const {0: FlexColumnWidth(31), 1: FlexColumnWidth(30), 2: FlexColumnWidth(39)},
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    border: const TableBorder(verticalInside: _rule, bottom: _rule),
    children: [TableRow(decoration: BoxDecoration(color: color), children: cells)],
  );

  Widget _toolbar() => Column(
    children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            inputFormatters: const [ArabicDigitsFormatter()],
            style: const TextStyle(fontSize: 12),
            decoration: InputDecoration(
              hintText: 'بحث في ${widget.title}',
              hintStyle: const TextStyle(fontSize: 12),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 38),
              prefixIcon: const Icon(Icons.search, size: 18, color: _ink),
            ),
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 250), _load);
            },
          ),
        ),
        IconButton(
          tooltip: 'تصدير كل سجلات القسم للطباعة',
          onPressed: () => exportOfficeReport(context, database: _db, section: widget.table),
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 20, color: _ink),
        ),
        IconButton(
          tooltip: _ascending ? 'الأحدث أولاً' : 'ترتيب بالاسم',
          onPressed: () {
            setState(() => _ascending = !_ascending);
            _load();
          },
          icon: Icon(_ascending ? Icons.sort_by_alpha : Icons.schedule, size: 20, color: _ink),
        ),
      ]),
      if (widget.completion)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.brand100)),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    isDense: true,
                    value: _completed ?? -1,
                    style: const TextStyle(fontSize: 12, color: AppColors.brand900, fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                    items: const [
                      DropdownMenuItem(value: -1, child: ArabicText('كل الأعمال')),
                      DropdownMenuItem(value: 0, child: ArabicText('غير المكتمل')),
                      DropdownMenuItem(value: 1, child: ArabicText('المكتمل')),
                    ],
                    onChanged: (value) {
                      setState(() => _completed = value == -1 ? null : value);
                      _load();
                    },
                  ),
                ),
              ),
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date ?? DateTime.now(),
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2200),
                  );
                  if (picked != null && mounted) {
                    setState(() => _date = picked);
                    _load();
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.brand100)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.date_range, size: 16, color: AppColors.brand700),
                      const SizedBox(width: 6),
                      ArabicText(_date == null ? 'التاريخ' : ArabicFormat.date(_date!), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.brand800)),
                    ],
                  ),
                ),
              ),
              if (_date != null)
                IconButton(
                  tooltip: 'إلغاء فلتر التاريخ',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  style: IconButton.styleFrom(backgroundColor: AppColors.accentRed.withValues(alpha: 0.1)),
                  onPressed: () {
                    setState(() => _date = null);
                    _load();
                  },
                  icon: const Icon(Icons.close, size: 16, color: AppColors.accentRed),
                ),
            ],
          ),
        ),
      const SizedBox(height: 5),
      _table([
        for (final label in widget.headers)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: ArabicText(label, textAlign: TextAlign.center, style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, height: 1.4, fontSize: 12)),
          ),
      ], _ink),
      if (_loading) const LinearProgressIndicator(),
    ],
  );

  Widget _record(Map<String, dynamic> row, int index) {
    final id = row['id'] as int;
    final busy = _busyRows.contains(id);
    return InkWell(
      onTap: busy ? null : () => _edit(row),
      child: Column(children: [
        _table([
          for (final column in widget.columns)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final key in column)
                  if (key == 'is_completed')
                    Checkbox(
                      value: row[key] == 1,
                      activeColor: _ink,
                      onChanged: busy ? null : (value) => _change(id, () =>
                        _db.update(widget.table, {key: value == true ? 1 : 0}, id)),
                    )
                  else if ((row[key] ?? '').toString().trim().isNotEmpty)
                    ArabicText(_value(row, key), textAlign: TextAlign.center,
                      maxLines: key == 'content' ? 4 : null,
                      overflow: key == 'content' ? TextOverflow.ellipsis : TextOverflow.visible,
                      style: TextStyle(fontSize: 12, height: 1.45,
                        fontWeight: key == column.first && !key.endsWith('_date')
                            ? FontWeight.bold : FontWeight.w500,
                        color: key == 'status' && _value(row, key).contains('تعذر')
                            ? AppColors.accentRed : _ink)),
              ]),
            ),
        ], index.isEven ? Colors.white : const Color(0xfff6f5ee)),
        Row(children: [
          TextButton.icon(
            onPressed: busy ? null : () => _edit(row),
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: const ArabicText('تعديل التفاصيل', style: TextStyle(fontSize: 11)),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'حذف',
            onPressed: busy ? null : () => _delete(row),
            icon: const Icon(Icons.delete_outline, color: AppColors.accentRed, size: 18),
          ),
        ]),
        const Divider(height: 1, color: Color(0xffc3c4ae)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfffcfbf8),
    bottomNavigationBar: DaybookAddBar(label: 'إضافة ${widget.singular}', onPressed: () => _edit()),
    body: SafeArea(
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(9, 6, 9, 0),
            sliver: SliverToBoxAdapter(child: _toolbar()),
          ),
          if (_error != null || _rows.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                ArabicText(_error ?? (_loading ? 'جارٍ التحميل…'
                    : _search.text.isEmpty && _date == null && _completed == null
                    ? widget.empty : 'لا توجد نتائج'),
                  style: const TextStyle(fontSize: 13, color: AppColors.textLight)),
                if (_error != null)
                  TextButton(onPressed: _load, child: const ArabicText('إعادة المحاولة')),
              ])),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              sliver: SliverList.builder(
                itemCount: _rows.length + (_more ? 1 : 0),
                itemBuilder: (context, index) => index == _rows.length
                    ? TextButton(onPressed: _loading ? null : () => _load(append: true),
                        child: const ArabicText('عرض المزيد'))
                    : _record(_rows[index], index),
              ),
            ),
        ],
      ),
    ),
  );
}

class RecordEditorDialog extends StatefulWidget {
  final DatabaseHelper database;
  final String table, title;
  final List<RecordField> fields;
  final Map<String, dynamic>? record;
  final bool completion;
  const RecordEditorDialog({
    super.key,
    required this.database,
    required this.table,
    required this.title,
    required this.fields,
    this.record,
    this.completion = false,
  });
  @override
  State<RecordEditorDialog> createState() => _RecordEditorDialogState();
}

class _RecordEditorDialogState extends State<RecordEditorDialog> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _controllers;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final f in widget.fields)
        f.keyName: TextEditingController(
          text: ArabicFormat.digits(
            widget.record?[f.keyName] ??
                (f.keyName == 'note_date'
                    ? ArabicFormat.date(DateTime.now())
                    : ''),
          ),
        ),
    };
    for (final f in widget.fields.where((f) => f.date)) {
      final date = ArabicFormat.parseDate(_controllers[f.keyName]!.text);
      if (date != null) _controllers[f.keyName]!.text = ArabicFormat.date(date);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final data = <String, dynamic>{
      'created_at':
          widget.record?['created_at'] ?? DateTime.now().toIso8601String(),
      if (widget.completion)
        'is_completed': widget.record?['is_completed'] ?? 0,
    };
    for (final field in widget.fields) {
      final text = _controllers[field.keyName]!.text.trim();
      data[field.keyName] = field.date && text.isNotEmpty
          ? ArabicFormat.dateKey(ArabicFormat.parseDate(text)!)
          : ArabicFormat.normalize(text);
    }
    try {
      if (widget.record == null) {
        await widget.database.insert(widget.table, data);
      } else if (await widget.database.update(
            widget.table,
            data,
            widget.record!['id'] as int,
          ) !=
          1) {
        throw StateError('Missing record');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Record save failed: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذر الحفظ. بياناتك ما زالت موجودة؛ أعد المحاولة.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Dialog(
      backgroundColor: const Color(0xfffcfbf8),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
              child: ArabicText(widget.title, textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: AppColors.primaryOlive, fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            // Form Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Form(
                  key: _form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final field in widget.fields)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 9),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  ArabicText(field.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.brand800)),
                                  if (field.required)
                                    const ArabicText(' *', style: TextStyle(color: AppColors.accentRed, fontSize: 12, fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const SizedBox(height: 3),
                              field.choices != null
                                  ? DropdownButtonFormField<String>(
                                      initialValue: _controllers[field.keyName]!.text.isEmpty ? null : _controllers[field.keyName]!.text,
                                      isExpanded: true,
                                      icon: const Icon(Icons.keyboard_arrow_down, color: AppColors.brand700),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand200)),
                                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand200)),
                                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand800, width: 1.5)),
                                        filled: true,
                                        fillColor: Colors.white,
                                      ),
                                      items: {
                                        ...field.choices!,
                                        if (_controllers[field.keyName]!.text.isNotEmpty) _controllers[field.keyName]!.text,
                                      }.map((value) => DropdownMenuItem(value: value, child: ArabicText(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)))).toList(),
                                      onChanged: _saving ? null : (value) => _controllers[field.keyName]!.text = value ?? '',
                                    )
                                  : TextFormField(
                                      controller: _controllers[field.keyName],
                                      enabled: !_saving,
                                      inputFormatters: const [ArabicDigitsFormatter()],
                                      textDirection: TextDirection.rtl,
                                      maxLines: field.lines,
                                      readOnly: field.date,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.brand900),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        hintText: field.date ? 'اختر التاريخ' : 'أدخل ${field.label}...',
                                        hintStyle: const TextStyle(color: Colors.black38, fontSize: 12, fontWeight: FontWeight.normal),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand200)),
                                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand200)),
                                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: AppColors.brand800, width: 1.5)),
                                        filled: true,
                                        fillColor: Colors.white,
                                        suffixIcon: field.date
                                            ? Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (!field.required && _controllers[field.keyName]!.text.isNotEmpty)
                                                    IconButton(
                                                      tooltip: 'مسح التاريخ',
                                                      onPressed: _saving ? null : () {
                                                        setState(() {
                                                          _controllers[field.keyName]!.clear();
                                                        });
                                                      },
                                                      icon: const Icon(Icons.close, size: 16),
                                                    ),
                                                  const Padding(
                                                    padding: EdgeInsets.symmetric(horizontal: 12),
                                                    child: Icon(Icons.calendar_today, size: 18, color: AppColors.brand700),
                                                  ),
                                                ],
                                              )
                                            : null,
                                      ),
                                      onTap: !field.date
                                          ? null
                                          : () async {
                                              final parsed = ArabicFormat.parseDate(_controllers[field.keyName]!.text);
                                              final picked = await showDatePicker(
                                                context: context,
                                                initialDate: parsed != null && parsed.year >= 1900 && parsed.year < 2200 ? parsed : DateTime.now(),
                                                firstDate: DateTime(1900),
                                                lastDate: DateTime(2200),
                                                builder: (context, child) {
                                                  return Theme(
                                                    data: Theme.of(context).copyWith(
                                                      colorScheme: const ColorScheme.light(
                                                        primary: AppColors.brand800,
                                                        onPrimary: Colors.white,
                                                        onSurface: AppColors.textDark,
                                                      ),
                                                    ),
                                                    child: child!,
                                                  );
                                                },
                                              );
                                              if (picked != null && mounted) {
                                                setState(() {
                                                  _controllers[field.keyName]!.text = ArabicFormat.date(picked);
                                                });
                                              }
                                            },
                                      validator: (value) {
                                        if (field.required && (value == null || value.trim().isEmpty)) {
                                          return 'هذا الحقل مطلوب';
                                        }
                                        if (field.date && value != null && value.trim().isNotEmpty && ArabicFormat.parseDate(value) == null) {
                                          return 'اختر تاريخًا صحيحًا';
                                        }
                                        return null;
                                      },
                                    ),
                            ],
                          ),
                        ),
                      if (_error != null)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: AppColors.accentRed.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline, color: AppColors.accentRed, size: 16),
                              const SizedBox(width: 8),
                              Expanded(child: ArabicText(_error!, style: const TextStyle(color: AppColors.accentRed, fontSize: 12, fontWeight: FontWeight.bold))),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Footer (Actions)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.brand50)),
                color: AppColors.paperCream,
                borderRadius: BorderRadius.only(bottomLeft: Radius.circular(10), bottomRight: Radius.circular(10)),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: TextButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: const BorderSide(color: AppColors.brand200)),
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.brand700,
                      ),
                      child: const ArabicText('إلغاء', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        backgroundColor: AppColors.brand800,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                      ),
                      child: _saving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const ArabicText('حفظ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

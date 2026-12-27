import '../../../../core/widgets/daybook_add_bar.dart';
import 'package:file_picker/file_picker.dart';
import '../../data/repositories/schedule_export.dart';
import 'package:agenda/core/widgets/arabic_text.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../../../core/utils/arabic_format.dart';
import '../../../../core/widgets/holiday_status.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/reports/office_report.dart';
import '../../../../core/reports/report_action.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/models/session_model.dart';
import '../providers/session_provider.dart';
import 'add_edit_session_screen.dart';
import 'decision_sheet.dart';
import 'case_history_dialog.dart';

/// الشاشة اليومية للأجندة القضائية بتصميم Juris Modern
class DailyScheduleScreen extends StatefulWidget {
  final bool embedded;
  const DailyScheduleScreen({super.key, this.embedded = false});

  @override
  State<DailyScheduleScreen> createState() => DailyScheduleScreenState();
}

class DailyScheduleScreenState extends State<DailyScheduleScreen> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  final _deleting = <int>{};
  bool _exporting = false;

  Future<void> _addToCalendar(SessionProvider provider) async {
    if (_exporting) return;
    final sessions = List<Session>.from(provider.visibleSessions);
    if (sessions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: ArabicText('لا توجد جلسات لإضافتها.')));
      return;
    }
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: ArabicText('الإضافة المباشرة متاحة على Android؛ استخدم تصدير ملف التقويم على هذا الجهاز.')));
      return;
    }
    setState(() => _exporting = true);
    try {
      const channel = MethodChannel('com.ateflaw.agenda/calendar');
      final calendars = await channel.invokeListMethod<Map<Object?, Object?>>('calendars') ?? [];
      if (!mounted) return;
      if (calendars.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: ArabicText('لا يوجد تقويم متاح للكتابة على الجهاز.')));
        return;
      }
      final selected = await showDialog<Map<Object?, Object?>>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: ArabicText('اختر التقويم لإضافة ${ArabicFormat.digits(sessions.length.toString())} جلسة'),
          children: [
            const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: ArabicText('ستُضاف الجلسات المعروضة كمواعيد طوال اليوم مع تذكير قبل يوم. الجلسات التي أضيفت سابقًا إلى نفس التقويم ستُتخطى؛ تعديلات الجلسة لا تحدّث التقويم تلقائيًا.')),
            for (final calendar in calendars)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, calendar),
                child: ArabicText('${calendar['name']} — ${calendar['account']}'),
              ),
            SimpleDialogOption(onPressed: () => Navigator.pop(dialogContext), child: const ArabicText('إلغاء')),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final events = sessions.map((s) {
        final date = s.sessionDate;
        final start = DateTime.utc(date.year, date.month, date.day);
        return {
          'sourceKey': '${s.id}:${s.createdAt.toIso8601String()}',
          'title': ArabicFormat.digits('جلسة ${s.caseNumber} لسنة ${s.caseYear}'),
          'description': ArabicFormat.digits('الموكل: ${s.clientName}\nالدائرة: ${s.circuit}\n${s.hearingTask}\n${s.notes}'),
          'location': s.courtName,
          'start': start.millisecondsSinceEpoch,
          'end': start.add(const Duration(days: 1)).millisecondsSinceEpoch,
        };
      }).toList();
      final result = await channel.invokeMapMethod<String, dynamic>('addEvents', {'calendarId': selected['id'], 'events': events});
      if (mounted) {
        final added = result?['added'] as int? ?? 0;
        final skipped = result?['skipped'] as int? ?? 0;
        final warning = result?['remembered'] == false
            ? ' تعذر حفظ سجل الإضافة؛ تحقق من التقويم قبل المحاولة مجددًا.'
            : '';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: ArabicText('تمت إضافة $added وتخطي $skipped جلسة موجودة.$warning')));
      }
    } on PlatformException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: ArabicText(error.code == 'permission_denied' ? 'لم يُمنح إذن الوصول إلى التقويم.' : 'تعذرت إضافة الجلسات إلى التقويم.')));
    } catch (error) {
      debugPrint('Calendar export failed: $error');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: ArabicText('تعذرت إضافة الجلسات إلى التقويم.')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _export(String format, SessionProvider provider) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final sessions = List<Session>.from(provider.visibleSessions);
      final bytes = format == 'pdf'
          ? await ScheduleExport.pdf(
              sessions,
              provider.selectedDate,
              searchResults: provider.searchQuery.isNotEmpty,
              office: await OfficeReport.office(DatabaseHelper()),
            )
          : ScheduleExport.calendar(sessions);
      final saved = await FilePicker.saveFile(
        fileName:
            'أجندة-${ArabicFormat.digits(ArabicFormat.dateKey(provider.selectedDate))}.$format',
        bytes: bytes,
        mimeType: format == 'pdf' ? 'application/pdf' : 'text/calendar',
      );
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: ArabicText(
              format == 'pdf'
                  ? 'تم حفظ الجدول؛ يمكنك طباعته من قارئ الملفات.'
                  : 'تم حفظ ملف التقويم. افتحه في تطبيق التقويم لإضافة المواعيد والتذكير.',
            ),
            backgroundColor: AppColors.brand800,
          ),
        );
      }
    } catch (e) {
      debugPrint('Schedule export failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: ArabicText('تعذر تصدير الجدول. أعد المحاولة.'),
            backgroundColor: AppColors.accentRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _pickDate(SessionProvider provider) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: provider.selectedDate,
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
      _debounce?.cancel();
      _searchController.clear();
      provider.setSelectedDate(picked);
    }
  }

  Future<void> _delete(Session session) async {
    if (_deleting.contains(session.id)) return;
    final provider = context.read<SessionProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const ArabicText('تأكيد الحذف', style: TextStyle(color: AppColors.accentRed, fontWeight: FontWeight.bold)),
        content: const ArabicText('هل تريد حذف هذه الجلسة بشكل نهائي؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const ArabicText('إلغاء', style: TextStyle(color: AppColors.textLight)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accentRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const ArabicText('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting.add(session.id!));
    final saved = await provider.deleteSession(session.id!);
    if (!mounted) return;
    setState(() => _deleting.remove(session.id));
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: ArabicText(provider.errorMessage ?? 'تعذر حذف الجلسة'),
          backgroundColor: AppColors.accentRed,
        ),
      );
    }
  }

  void _changeDate(int days, SessionProvider provider) {
    final newDate = ArabicFormat.shiftDay(provider.selectedDate, days);
    _debounce?.cancel();
    _searchController.clear();
    provider.setSelectedDate(newDate);
  }

  static const ink = AppColors.primaryOlive;
  static const gold = Color(0xff917323);
  static const rule = BorderSide(color: Color(0xffc3c4ae), width: .75);
  static const paper = Color(0xfffcfbf8);

  void exportRoll(String value) {
    final provider = context.read<SessionProvider>();
    if (_exporting || provider.isLoading) return;
    if (value == 'device_calendar') {
      _addToCalendar(provider);
    } else if (value == 'all_sessions_pdf') {
      exportOfficeReport(context, section: 'sessions');
    } else {
      _export(value, provider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<SessionProvider>();
    final day = p.selectedDate;
    final sessions = p.visibleSessions;
    final total = p.sessions.length;
    final dates = [
      '${AppDateUtils.getWeekday(day)} ${AppDateUtils.getGregorianDay(day)} ${AppDateUtils.getGregorianMonth(day)} ${AppDateUtils.getGregorianYear(day)}',
      '${AppDateUtils.getHijriDay(day)} ${AppDateUtils.getHijriMonth(day)} ${AppDateUtils.getHijriYear(day)} هـ',
    ];
    final labels = [p.searchQuery.isEmpty ? 'كل الجلسات' : 'نتائج البحث', 'تم تسجيل القرار', 'بدون قرار'];
    final counts = [total, total - p.pendingCount, p.pendingCount];
    return Scaffold(
      backgroundColor: paper,
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        children: [
          Row(children: [
            IconButton(tooltip: 'اليوم السابق', onPressed: () => _changeDate(-1,p),
              icon: const Icon(Icons.arrow_back_ios, size: 16, color: gold)),
            Expanded(child: InkWell(onTap: () => _pickDate(p), child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: TweenAnimationBuilder<double>(
                key: ValueKey(day), tween: Tween(begin: .45, end: 1.0),
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 170),
                builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
                child: Column(children: [
                ArabicText(dates.first, key: const ValueKey('gregorian'), textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, height: 1.45, color: ink, fontWeight: FontWeight.bold)),
                ArabicText(dates.last, key: const ValueKey('hijri'), textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Color(0xff626656), height: 1.4)),
                HolidayStatus(date: day, compact: true),
              ])),
            ))),
            IconButton(tooltip: 'اليوم التالي', onPressed: () => _changeDate(1,p),
              icon: const Icon(Icons.arrow_forward_ios, size: 16, color: gold)),
          ]),
          const Divider(height: 1, color: gold),
          const SizedBox(height: 9),
          Row(children: [
            Expanded(child: TextField(
              controller: _searchController,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 9),
                hintText: 'بحث برقم الدعوى أو الاسم',
                hintStyle: const TextStyle(fontSize: 12),
                prefixIcon: const Icon(Icons.search, size: 20, color: ink),
                prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 38),
                suffixIconConstraints: const BoxConstraints(maxWidth: 36, maxHeight: 38),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                suffixIcon: _searchController.text.isEmpty ? null : IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () { _debounce?.cancel(); _searchController.clear(); p.search(''); }),
              ),
              onChanged: (value) {
                setState(() {});
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 250), () => p.search(value));
              },
            )),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: () {
              _debounce?.cancel();
              _searchController.clear();
              p.setSelectedDate(DateTime.now());
            }, style: OutlinedButton.styleFrom(foregroundColor: ink,
              padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0,38),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
              icon: const Icon(Icons.today, size: 17),
              label: const ArabicText('اليوم', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
            if (!widget.embedded) RollExportMenu(onSelected: exportRoll),
          ]),
          if (_exporting || p.isLoading) const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 7),
          Container(
            decoration: BoxDecoration(color: const Color(0xfff3f1eb), borderRadius: BorderRadius.circular(6)),
            child: Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) Container(width: 1, height: 16, color: rule.color),
                Expanded(flex: i == 1 ? 13 : 10, child: Semantics(
                  selected: p.filter == i, button: true,
                  child: InkWell(onTap: () => p.setFilter(p.filter == i ? 0 : i),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      alignment: Alignment.center,
                      color: p.filter == i && i != 0 ? const Color(0xffe2ebdf) : null,
                      child: Wrap(spacing: 6, alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center, children: [
                          ArabicText(labels[i], style: const TextStyle(fontSize: 11.5, color: ink, fontWeight: FontWeight.w600)),
                          ArabicText('${counts[i]}', style: const TextStyle(fontSize: 14, color: gold, fontWeight: FontWeight.bold)),
                        ]),
                    ),
                  ),
                )),
              ],
            ]),
          ),
          const SizedBox(height: 10),
          if (p.errorMessage != null) _buildErrorState(p.errorMessage!)
          else if (sessions.isEmpty && !p.isLoading && p.filter != 0)
            TextButton(onPressed: () => p.setFilter(0), child: const ArabicText('لا توجد نتائج • عرض الكل'))
          else if (sessions.isEmpty && !p.isLoading) _buildEmptyState(p)
          else if (sessions.isNotEmpty) ...[
            Table(
              columnWidths: widths, border: const TableBorder(verticalInside: rule),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [TableRow(decoration: const BoxDecoration(color: ink), children: [
                for (final label in ['الدعوى والمحكمة', 'الموكل والخصم', 'القرار'])
                  Padding(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                    child: ArabicText(label, textAlign: TextAlign.center, style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold, height: 1.4, fontSize: 12))),
              ])],
            ),
            for (final session in sessions)
              TweenAnimationBuilder<double>(
                key: ValueKey((session.id, day, p.searchQuery, p.filter)),
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
                tween: Tween(begin: .55, end: 1.0),
                builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
                child: _row(session, p),
              ),
          ],
          const SizedBox(height: 10),
        ],
      )),
      bottomNavigationBar: DaybookAddBar(
        label: 'جلسة جديدة',
        onPressed: () => Navigator.push(context, MaterialPageRoute(
          builder: (_) => AddEditSessionScreen(initialDate: day, repository: p.repository))),
      ),
    );
  }

  static const widths = {0: FlexColumnWidth(33), 1: FlexColumnWidth(36), 2: FlexColumnWidth(31)};

  Widget line(String text, {bool strong = false, Color color = AppColors.textDark, double size = 12}) =>
      ArabicText(text, textAlign: TextAlign.center, style: TextStyle(fontSize: size,
        color: color, height: 1.45, fontWeight: strong ? FontWeight.bold : FontWeight.w500));

  Widget _row(Session s, SessionProvider p) {
    Widget cell(List<Widget> children) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Column(mainAxisSize: MainAxisSize.min, children: children));
    void decide() => showDecision(context, p, s);
    return Dismissible(
      key: ValueKey(s.id), direction: DismissDirection.endToStart,
      background: Container(color: AppColors.accentRed, alignment: Alignment.centerLeft,
        child: const Icon(Icons.delete, color: Colors.white)),
      confirmDismiss: (_) async { await _delete(s); return false; },
      child: InkWell(
        onLongPress: () => _delete(s),
        onTap: () => _details(s,p),
        child: Container(
          decoration: const BoxDecoration(border: Border(left: rule, right: rule, bottom: rule)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (p.searchQuery.isNotEmpty)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Expanded(child: Divider(indent: 14, endIndent: 9, height: 1, thickness: .6, color: Color(0xffc5b27b))),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.event_outlined, size: 12, color: gold),
                  const SizedBox(width: 4),
                  line(ArabicFormat.date(s.sessionDate), color: gold, strong: true),
                ]),
                const Expanded(child: Divider(indent: 9, endIndent: 14, height: 1, thickness: .6, color: Color(0xffc5b27b))),
              ]),
            Table(columnWidths: widths, border: const TableBorder(verticalInside: rule),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [TableRow(children: [
                cell([
                  Directionality(textDirection: TextDirection.ltr, child: ArabicText(
                    '${s.caseNumber} / ${s.caseYear}', textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 13, height: 1.45, color: ink, fontWeight: FontWeight.bold))),
                  if (s.courtName.isNotEmpty) line(s.courtName),
                  if (s.circuit.isNotEmpty) line(s.circuit, size: 11.5),
                ]),
                cell([
                  line(s.clientName.isEmpty ? '—' : s.clientName, strong: true),
                  line('ضد', size: 10.5, color: gold),
                  line(s.opponentName.isEmpty ? '—' : s.opponentName),
                ]),
                cell([
                  if (s.decision.trim().isEmpty)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink, padding: const EdgeInsets.symmetric(horizontal: 3),
                        side: const BorderSide(color: ink),
                        minimumSize: const Size(0, 32),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5))),
                      onPressed: decide,
                      child: const Wrap(alignment: WrapAlignment.center, spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center, children: [
                          Icon(Icons.edit_outlined,size: 14),
                          ArabicText('تسجيل القرار', textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, height: 1.45, fontWeight: FontWeight.bold)),
                        ]))
                  else InkWell(onTap: decide, child: Column(children: [
                    line(s.decision, strong: true, color: ink),
                    if (s.nextHearing != null) line(ArabicFormat.date(s.nextHearing!), size: 11),
                  ])),
                ]),
              ])],
            ),
            if (s.hearingTask.isNotEmpty) Container(
              margin: const EdgeInsetsDirectional.fromSTEB(10, 0, 8, 6),
              padding: const EdgeInsetsDirectional.only(start: 7),
              decoration: const BoxDecoration(border: BorderDirectional(start: BorderSide(color: gold,width: 3))),
              child: ArabicText('المطلوب: ${s.hearingTask}',
                style: const TextStyle(fontSize: 12, height: 1.45, fontWeight: FontWeight.w600))),
          ]),
        ),
      ),
    );
  }

  Future<void> _details(Session s, SessionProvider p) async {
    final action = await showModalBottomSheet<String>(
      context: context, useSafeArea: true, isScrollControlled: true,
      builder: (ctx) => SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          line('رقم ${s.caseNumber} لسنة ${s.caseYear} • ${ArabicFormat.date(s.sessionDate)}', strong: true, size: 15),
          line('${s.courtName}  ${s.circuit}', size: 14),
          line('${s.clientName} ${s.clientCapacity} ضد ${s.opponentName} ${s.opponentCapacity}', size: 14),
          const Divider(),
          for (final item in [
            ('السابقة',s.previousSession), ('المطلوب',s.hearingTask),
            ('القرار',s.decision), ('ملاحظات',s.notes),
          ]) if (item.$2.isNotEmpty) ArabicText('${item.$1}: ${item.$2}'),
          if (s.nextHearing != null) ArabicText('الجلسة التالية: ${ArabicFormat.date(s.nextHearing!)}'),
          for (final action in [
            ('edit',Icons.edit_outlined,'تعديل'),
            ('history',Icons.history,'سجل الجلسات'),
            ('decision',Icons.balance,s.decision.isEmpty ? 'تسجيل القرار' : 'تعديل القرار'),
          ]) ListTile(leading: Icon(action.$2), title: ArabicText(action.$3),
            onTap: () => Navigator.pop(ctx, action.$1)),
        ]),
      )),
    );
    if (!mounted) return;
    if (action == 'edit') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => AddEditSessionScreen(
        session: s, initialDate: s.sessionDate, repository: p.repository)));
    } else if (action == 'history') {
      showDialog<void>(context: context, builder: (_) => CaseHistoryDialog(session: s, repository: p.repository));
    } else if (action == 'decision') {
      showDecision(context, p, s);
    }
  }

  Widget _buildEmptyState(SessionProvider provider) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      margin: const EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
        color: AppColors.brand50.withValues(alpha: 0.4),
        border: Border.all(color: AppColors.brand200, style: BorderStyle.none), // Using dashed visually normally, fallback to clear
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ArabicText(
            provider.searchQuery.isEmpty ? 'لا توجد جلسات مسجلة لهذا اليوم' : 'لا توجد نتائج للبحث',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.brand700),
          ),
          const SizedBox(height: 4),
          const ArabicText(
            'اضغط على زر الجلسة الجديدة أدناه لإدراج جلسة جديدة أو تعديل الرول.',
            style: TextStyle(fontSize: 11, color: AppColors.textLight),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      margin: const EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
        color: AppColors.accentRed.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 48, color: AppColors.accentRed),
          const SizedBox(height: 16),
          ArabicText(
            message,
            style: const TextStyle(fontSize: 14, color: AppColors.accentRed, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accentRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => context.read<SessionProvider>().loadSessions(),
            icon: const Icon(Icons.refresh, size: 18),
            label: const ArabicText('إعادة المحاولة'),
          ),
        ],
      ),
    );
  }
}

class RollExportMenu extends StatelessWidget {
  final ValueChanged<String> onSelected;
  const RollExportMenu({super.key, required this.onSelected});

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'مشاركة وطباعة',
    icon: const Icon(Icons.share_outlined, color: AppColors.primaryOlive, size: 22),
    onSelected: onSelected,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'pdf', child: ArabicText('طباعة الجلسات المعروضة (PDF)')),
                PopupMenuItem(value: 'all_sessions_pdf', child: ArabicText('طباعة كل الجلسات (PDF)')),
                PopupMenuItem(value: 'device_calendar', child: ArabicText('إضافة إلى تقويم الجهاز')),
                PopupMenuItem(value: 'ics', child: ArabicText('حفظ ملف التقويم (ICS)')),
              ],
  );
}

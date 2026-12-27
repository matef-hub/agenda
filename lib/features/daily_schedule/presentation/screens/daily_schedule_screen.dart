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
  const DailyScheduleScreen({super.key});

  @override
  State<DailyScheduleScreen> createState() => _DailyScheduleScreenState();
}

class _DailyScheduleScreenState extends State<DailyScheduleScreen> {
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

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SessionProvider>();
    final selectedDate = provider.selectedDate;
    final sessions = provider.visibleSessions;
    final isLoading = provider.isLoading;

    // Dates calculations
    final gregorianDay = AppDateUtils.getGregorianDay(selectedDate);
    final gregorianMonth = AppDateUtils.getGregorianMonth(selectedDate);
    final gregorianYear = AppDateUtils.getGregorianYear(selectedDate);
    final hijriDay = AppDateUtils.getHijriDay(selectedDate);
    final hijriMonth = AppDateUtils.getHijriMonth(selectedDate);
    final hijriYear = AppDateUtils.getHijriYear(selectedDate);
    final weekday = AppDateUtils.getWeekday(selectedDate);

    return Scaffold(
      backgroundColor: AppColors.paperCream,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                children: [
                  // --- Dual Date Card ---
                  _buildDualDateCard(
                    provider,
                    gregorianDay, gregorianMonth, gregorianYear,
                    hijriDay, hijriMonth, hijriYear, weekday,
                  ),
                  const SizedBox(height: 16),

                  // --- Search and Filter Bar ---
                  _buildSearchAndFilterBar(provider, provider.sessions.length),
                  if (!isLoading && provider.sessions.isNotEmpty)
                    Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      ArabicText('تم تسجيل القرار ${provider.sessions.length - provider.pendingCount}'),
                      FilterChip(
                        selected: provider.pendingOnly,
                        onSelected: (_) => provider.togglePending(),
                        label: ArabicText('بدون قرار ${provider.pendingCount}'),
                      ),
                    ]),
                  const SizedBox(height: 16),

                  // --- Hearings Table Section ---
                  if (isLoading)
                    const Padding(
                      padding: EdgeInsets.all(32.0),
                      child: Center(child: CircularProgressIndicator(color: AppColors.brand800)),
                    )
                  else if (provider.errorMessage != null)
                    _buildErrorState(provider.errorMessage!)
                  else if (sessions.isEmpty && provider.pendingOnly)
                    TextButton(onPressed: provider.togglePending,
                      child: const ArabicText('تم تسجيل كل القرارات • عرض الكل'))
                  else if (sessions.isEmpty)
                    _buildEmptyState(provider)
                  else
                    _buildHearingsList(sessions),

                  const SizedBox(height: 80), // Padding for FAB
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab_daily_schedule',
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => AddEditSessionScreen(initialDate: provider.selectedDate),
            ),
          );
        },
        backgroundColor: AppColors.brand800,
        elevation: 4,
        icon: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.secondaryGold.withValues(alpha: 0.2),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.add, color: AppColors.secondaryGoldLight, size: 20),
        ),
        label: const ArabicText('جلسة جديدة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
    );
  }

  Widget _buildDualDateCard(
    SessionProvider provider,
    String gDay, String gMonth, String gYear,
    String hDay, String hMonth, String hYear, String weekday
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.brand100),
        boxShadow: [
          BoxShadow(
            color: AppColors.brand900.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Header of card (Navigation)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios, size: 20),
                color: AppColors.brand700,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _changeDate(-1, provider),
              ),
              InkWell(
                onTap: () => _pickDate(provider),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_month, size: 16, color: AppColors.secondaryGold),
                    const SizedBox(width: 6),
                    const ArabicText('جدول الجلسات اليومية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.brand900)),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_forward_ios, size: 20),
                color: AppColors.brand700,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _changeDate(1, provider),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppColors.brand50),
          ),
          // Dates display
          Row(
            children: [
              // Gregorian
              Expanded(
                flex: 3,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.brand50.withValues(alpha: 0.7),
                    border: Border.all(color: AppColors.brand100),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      const ArabicText('ميلادي', style: TextStyle(fontSize: 11, color: AppColors.textLight, fontWeight: FontWeight.w500)),
                      ArabicText(gDay, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.brand900, height: 1.2)),
                      ArabicText(gMonth, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.brand700, height: 1.2)),
                    ],
                  ),
                ),
              ),
              // Center (Weekday and Years)
              Expanded(
                flex: 6,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.brand100.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppColors.secondaryGold, shape: BoxShape.circle)),
                          const SizedBox(width: 4),
                          Flexible(child: HolidayStatus(date: provider.selectedDate, compact: true)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    ArabicText(weekday, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.brand900)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ArabicText('$hYear هـ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.brand700)),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(Icons.balance, size: 14, color: AppColors.secondaryGold),
                        ),
                        ArabicText('$gYear م', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.brand700)),
                      ],
                    ),
                  ],
                ),
              ),
              // Hijri
              Expanded(
                flex: 3,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.brand800,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.brand900.withValues(alpha: 0.1),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      const ArabicText('هجري', style: TextStyle(fontSize: 11, color: AppColors.brand200, fontWeight: FontWeight.w500)),
                      ArabicText(hDay, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white, height: 1.2)),
                      ArabicText(hMonth, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.secondaryGoldLight, height: 1.2)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterBar(SessionProvider provider, int sessionCount) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.brand200.withValues(alpha: 0.9)),
                ),
                child: TextField(
                  controller: _searchController,
                  inputFormatters: const [ArabicDigitsFormatter()],
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  decoration: InputDecoration(
                    hintText: 'بحث في كل الجلسات...',
                    hintStyle: const TextStyle(color: Colors.black38, fontSize: 14),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    prefixIcon: const Icon(Icons.search, size: 20, color: AppColors.brand700),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18, color: Colors.black38),
                            onPressed: () {
                              _debounce?.cancel();
                              _searchController.clear();
                              provider.search('');
                            },
                          )
                        : null,
                  ),
                  onChanged: (value) {
                    setState(() {});
                    _debounce?.cancel();
                    _debounce = Timer(
                      const Duration(milliseconds: 250),
                      () => provider.search(value),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () {
                _debounce?.cancel();
                _searchController.clear();
                provider.setSelectedDate(DateTime.now());
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.brand200),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 4, offset: const Offset(0, 1))],
                ),
                child: Row(
                  children: const [
                    Icon(Icons.today, size: 18, color: AppColors.brand700),
                    SizedBox(width: 4),
                    ArabicText('اليوم', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.brand800)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              enabled: !_exporting && !provider.isLoading,
              onSelected: (value) => value == 'device_calendar'
                  ? _addToCalendar(provider)
                  : value == 'all_sessions_pdf'
                      ? exportOfficeReport(context, section: 'sessions')
                      : _export(value, provider),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'pdf', child: ArabicText('طباعة الجلسات المعروضة (PDF)')),
                PopupMenuItem(value: 'all_sessions_pdf', child: ArabicText('طباعة كل الجلسات (PDF)')),
                PopupMenuItem(value: 'device_calendar', child: ArabicText('إضافة إلى تقويم الجهاز')),
                PopupMenuItem(value: 'ics', child: ArabicText('حفظ ملف التقويم (ICS)')),
              ],
              child: Container(
                height: 44,
                width: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.brand200),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 4, offset: const Offset(0, 1))],
                ),
                child: _exporting
                    ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brand800))
                    : const Icon(Icons.ios_share, size: 18, color: AppColors.brand800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                ArabicText(
                  provider.searchQuery.isEmpty ? 'إجمالي القضايا المجدولة لهذا اليوم' : 'نتائج البحث',
                  style: const TextStyle(fontSize: 12, color: AppColors.textLight, fontWeight: FontWeight.w500),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.brand100.withValues(alpha: 0.7),
                border: Border.all(color: AppColors.brand200.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  const ArabicText('الجلسات: ', style: TextStyle(fontSize: 12, color: AppColors.brand800, fontWeight: FontWeight.bold)),
                  ArabicText(ArabicFormat.digits(sessionCount.toString()), style: const TextStyle(fontSize: 14, color: AppColors.brand900, fontWeight: FontWeight.w900)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHearingsList(List<Session> sessions) {
    return Column(
      children: [
        // Header
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.brand800,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 1))],
          ),
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: Row(
                  children: const [
                    Icon(Icons.account_balance, size: 14, color: AppColors.secondaryGoldLight),
                    SizedBox(width: 4),
                    ArabicText('المحكمة / الدائرة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.brand50)),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: const ArabicText('الموكل / الخصم', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.brand50)),
              ),
              Expanded(
                flex: 3,
                child: const ArabicText('القرار / السابقة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.brand50)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // List
        ...sessions.map((session) => _buildSessionCard(session)),
      ],
    );
  }

  Widget _buildSessionCard(Session session) {
    // تحديد لون الإطار الجانبي بناءً على حالة الجلسة (افتراضيات بسيطة)
    Color statusColor = AppColors.brand200;
    if (session.decision.isNotEmpty) {
      statusColor = AppColors.primaryOlive;
    } else if (session.previousSession.isNotEmpty) {
      statusColor = AppColors.accentOrange;
    }

    return Dismissible(
      key: Key(session.id.toString()),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.accentRed,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        await _delete(session);
        return false;
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.brand100),
          boxShadow: [
            BoxShadow(
              color: AppColors.brand900.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onLongPress: () => _delete(session),
          onTap: () => _edit(session),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // الشريط الجانبي الملون
                Container(width: 4, color: statusColor),

                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        if (context.read<SessionProvider>().searchQuery.isNotEmpty)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: ArabicText(
                                'تاريخ الجلسة: ${ArabicFormat.date(session.sessionDate)}',
                                style: const TextStyle(fontSize: 11, color: AppColors.accentRed, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. المحكمة والدائرة
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ArabicText(
                                    session.courtName,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.brand900, height: 1.2),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.brand50,
                                      border: Border.all(color: AppColors.brand100),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: ArabicText(
                                      session.circuit,
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.brand800),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  ArabicText(
                                    'رقم ${ArabicFormat.digits(session.caseNumber)} لسنة ${ArabicFormat.digits(session.caseYear.toString())}',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textLight, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),

                            // 2. الموكل والخصم
                            Expanded(
                              flex: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                decoration: const BoxDecoration(
                                  border: Border(right: BorderSide(color: AppColors.brand50)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const ArabicText('الموكل', style: TextStyle(fontSize: 10, color: Colors.black45, fontWeight: FontWeight.w600)),
                                    ArabicText(session.clientName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.brand900), maxLines: 1, overflow: TextOverflow.ellipsis),
                                    const SizedBox(height: 6),
                                    const ArabicText('الخصم', style: TextStyle(fontSize: 10, color: Colors.black45, fontWeight: FontWeight.w600)),
                                    ArabicText(session.opponentName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textLight), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  ],
                                ),
                              ),
                            ),

                            // 3. القرار وتاريخ الجلسة السابقة
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (session.decision.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceContainerLow,
                                        border: Border.all(color: AppColors.surfaceContainer),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: ArabicText(
                                        session.decision,
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.brand800),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),

                                  if (session.previousSession.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    const ArabicText('القرار السابق:', style: TextStyle(fontSize: 10, color: Colors.black45, fontWeight: FontWeight.w600)),
                                    ArabicText(
                                      session.previousSession,
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textLight),
                                      maxLines: 4,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ]
                                ],
                              ),
                            ),
                          ],
                        ),

                        if (session.nextHearing != null)
                          Align(alignment: AlignmentDirectional.centerStart,
                            child: ArabicText('الجلسة التالية: ${ArabicFormat.date(session.nextHearing!)}',
                              style: const TextStyle(color: AppColors.primaryOlive))),
                        if (session.hearingTask.isNotEmpty)
                          Align(alignment: AlignmentDirectional.centerStart,
                            child: ArabicText('المطلوب: ${session.hearingTask}',
                              style: const TextStyle(fontWeight: FontWeight.bold))),
                        if (session.decision.trim().isEmpty)
                          const Align(alignment: AlignmentDirectional.centerStart,
                            child: ArabicText('لم يُسجل القرار', style: TextStyle(color: Color(0xff975200)))),
                        Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
                          FilledButton(
                            onPressed: () => showDecision(context, context.read<SessionProvider>(), session),
                            child: ArabicText(session.decision.trim().isEmpty ? 'تسجيل القرار' : 'تعديل القرار')),
                          TextButton(onPressed: () => _edit(session), child: const ArabicText('تعديل')),
                          TextButton(onPressed: () => showDialog<void>(context: context,
                            builder: (_) => CaseHistoryDialog(session: session,
                              repository: context.read<SessionProvider>().repository)),
                            child: const ArabicText('سجل الجلسات')),
                        ]),
                        if (session.notes.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Divider(height: 1, color: AppColors.brand50),
                          ),
                          Row(
                            children: [
                              const Icon(Icons.notes, size: 14, color: AppColors.brand200),
                              const SizedBox(width: 4),
                              Expanded(
                                child: ArabicText(
                                  session.notes,
                                  style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: AppColors.textLight),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          )
                        ]
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _edit(Session session) {
    Navigator.push(context, MaterialPageRoute(builder: (_) =>
        AddEditSessionScreen(session: session, initialDate: session.sessionDate)));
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

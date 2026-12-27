import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/utils/arabic_format.dart';
import '../../../../core/widgets/arabic_text.dart';
import '../../data/models/session_model.dart';
import '../../data/repositories/session_repository.dart';
import '../providers/session_provider.dart';
import '../widgets/entry_suggestions.dart';

class PriorHearingDialog extends StatefulWidget {
  final SessionRepository repository;
  final DateTime before;
  final DateTime? date;
  final String decision;
  const PriorHearingDialog({super.key, required this.repository, required this.before, this.date, this.decision = ''});
  @override
  State<PriorHearingDialog> createState() => _PriorHearingDialogState();
}

class _PriorHearingDialogState extends State<PriorHearingDialog> {
  late final date = TextEditingController(text: widget.date == null ? '' : ArabicFormat.date(widget.date!));
  late final decision = TextEditingController(text: widget.decision);
  String? error;

  @override
  void dispose() {
    date.dispose();
    decision.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    final last = ArabicFormat.shiftDay(widget.before, -1);
    if (last.year < 1900) return;
    final input = ArabicFormat.parseDate(date.text);
    final picked = await showDatePicker(context: context, firstDate: DateTime(1900),
      lastDate: last, initialDate: input != null && input.year >= 1900 &&
        !input.isAfter(last) ? input : last);
    if (mounted && picked != null) date.text = ArabicFormat.date(picked);
  }

  void submit() {
    final day = ArabicFormat.parseDate(date.text);
    if (day == null || day.year < 1900 || !day.isBefore(ArabicFormat.day(widget.before))) {
      setState(() => error = 'اكتب تاريخًا صحيحًا قبل تاريخ الجلسة الحالية');
    } else if (decision.text.trim().isEmpty) {
      setState(() => error = 'اكتب قرار الجلسة السابقة');
    } else {
      Navigator.pop(context, (day, decision.text.trim()));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const ArabicText('إضافة جلسة سابقة'),
    scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: date, textDirection: TextDirection.ltr,
        decoration: InputDecoration(labelText: 'تاريخ الجلسة السابقة', hintText: '24/10/2026',
          suffixIcon: IconButton(onPressed: pick, tooltip: 'اختيار التاريخ', icon: const Icon(Icons.calendar_month)))),
      EntrySuggestions(repository: widget.repository, field: EntryField.decision,
        controller: decision, child: TextField(controller: decision, minLines: 2, maxLines: 5,
        decoration: const InputDecoration(labelText: 'قرار الجلسة السابقة'))),
      if (error != null) ArabicText(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      const ArabicText('هتتحفظ في سجل القضية عند حفظ الجلسة.', style: TextStyle(fontSize: 12)),
    ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const ArabicText('إلغاء')),
      FilledButton(onPressed: submit, child: const ArabicText('إضافة')),
    ],
  );
}

class CaseHistoryDialog extends StatefulWidget {
  final Session session;
  final SessionRepository? repository;
  const CaseHistoryDialog({super.key, required this.session, this.repository});
  @override
  State<CaseHistoryDialog> createState() => _CaseHistoryDialogState();
}

class _CaseHistoryDialogState extends State<CaseHistoryDialog> {
  late final repo = widget.repository ?? SessionRepository();
  late Future<List<Session>> history = load();
  bool linking = false;
  bool busy = false;
  String? error;

  Future<List<Session>> load() async {
    final anchor = widget.session;
    if (!linking) return (await repo.caseHistory(anchor)).reversed.toList();
    final groups = await repo.findPreviousHearings(anchor.caseNumber, anchor.caseYear.toString());
    return groups.expand((g) => g.hearings).where((h) => h.caseId != anchor.caseId).toList();
  }

  void refresh() => setState(() { error = null; history = load(); });

  Future<void> change(Session other) async {
    if (busy) return;
    final separate = !linking;
    final action = separate ? 'فصل' : 'ضم';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: ArabicText('$action الجلسة؟'),
      content: ArabicText('${ArabicFormat.date(other.sessionDate)} • ${other.courtName} • ${other.circuit}\n'
          '${other.clientName} ضد ${other.opponentName}\n'
          'سيتم $action الجلسة وكل التأجيلات المتصلة بها دون حذف أي بيانات.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const ArabicText('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: ArabicText('تأكيد $action')),
      ],
    ));
    if (!mounted || ok != true) return;
    final provider = context.read<SessionProvider>();
    setState(() => busy = true);
    try {
      await repo.regroup(widget.session, other, separate: separate);
      await provider.loadSessions(keepRoll: true);
      if (!mounted) return;
      linking = false;
      refresh();
    } catch (e) {
      if (mounted) setState(() => error = e is ArgumentError ? e.message.toString() : 'تعذر تغيير الربط. أعد فتح السجل.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    title: ArabicText('جلسات القضية ${widget.session.caseNumber} لسنة ${widget.session.caseYear}',
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
    content: SizedBox(width: 500, height: 410, child: Column(children: [
      if (error != null) ArabicText(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      Expanded(child: FutureBuilder<List<Session>>(
        future: history,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: TextButton(onPressed: refresh, child: const ArabicText('إعادة المحاولة')));
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.requireData;
          if (rows.isEmpty) return const Center(child: ArabicText('لا توجد جلسات أخرى بنفس الرقم والسنة'));
          return ListView.separated(itemCount: rows.length, separatorBuilder: (_, _) => const Divider(),
            itemBuilder: (_, index) {
              final s = rows[index];
              return ListTile(contentPadding: EdgeInsets.zero,
                title: ArabicText(ArabicFormat.date(s.sessionDate)),
                subtitle: ArabicText([
                  '${s.courtName} • ${s.circuit}', '${s.clientName} ضد ${s.opponentName}',
                  if (s.hearingTask.isNotEmpty) 'المطلوب: ${s.hearingTask}',
                  if (s.previousSession.isNotEmpty) 'السابقة: ${s.previousSession}',
                  s.decision.isNotEmpty ? s.decision : s.sessionDate.isAfter(DateTime.now()) ? 'جلسة قادمة' : 'لم يسجل قرار',
                  if (s.notes.isNotEmpty) s.notes,
                ].join('\n')),
                trailing: s.id == widget.session.id ? null : IconButton(
                  tooltip: linking ? 'ضم الجلسة' : 'فصل الجلسة',
                  onPressed: busy ? null : () => change(s),
                  icon: Icon(linking ? Icons.link : Icons.link_off)),
              );
            });
        },
      )),
    ])),
    actions: [
      TextButton(onPressed: busy ? null : () { linking = !linking; refresh(); },
        child: ArabicText(linking ? 'عرض السجل' : 'ضم جلسة محفوظة')),
      TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const ArabicText('إغلاق')),
    ],
  );
}

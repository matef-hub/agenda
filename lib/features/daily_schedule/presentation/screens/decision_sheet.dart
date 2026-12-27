import 'package:flutter/material.dart';
import '../../../../core/utils/arabic_format.dart';
import '../../../../core/widgets/arabic_text.dart';
import '../../data/models/session_model.dart';
import '../../data/repositories/session_repository.dart';
import '../providers/session_provider.dart';
import '../widgets/entry_suggestions.dart';

Future<bool> confirmDiscard(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const ArabicText('تجاهل التعديلات غير المحفوظة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const ArabicText('متابعة الكتابة')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const ArabicText('تجاهل')),
        ],
      ),
    ) ?? false;

Future<bool> confirmDuplicate(BuildContext context, Session other) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const ArabicText('توجد جلسة بنفس الرقم والسنة في هذا اليوم'),
        content: SingleChildScrollView(child: ArabicText([
          ArabicFormat.date(other.sessionDate),
          'رقم ${other.caseNumber} لسنة ${other.caseYear}',
          '${other.courtName}  ${other.circuit}',
          '${other.clientName} ضد ${other.opponentName}',
          other.previousSession, other.hearingTask, other.decision, other.notes,
        ].where((line) => line.trim().isNotEmpty).join('\n'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const ArabicText('رجوع')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const ArabicText('تسجيل على أي حال')),
        ],
      ),
    ) ?? false;

Future<void> showDecision(BuildContext context, SessionProvider provider, Session session) async {
  try {
    final child = await provider.repository.following(session.id!);
    if (!context.mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _DecisionSheet(session, child, provider),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(milliseconds: 1200),
        content: Row(children: [
          TweenAnimationBuilder<double>(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 190),
            tween: Tween(begin: 0.6, end: 1.0),
            builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
            child: const Icon(Icons.check_circle_outline, color: Colors.white, size: 20)),
          const SizedBox(width: 8),
          const ArabicText('تم حفظ القرار'),
        ]),
      ));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: ArabicText('تعذر فتح القرار')));
    }
  }
}

class _DecisionSheet extends StatefulWidget {
  final Session session;
  final Session? child;
  final SessionProvider provider;
  const _DecisionSheet(this.session, this.child, this.provider);

  @override
  State<_DecisionSheet> createState() => _DecisionSheetState();
}

class _DecisionSheetState extends State<_DecisionSheet> {
  late final decision = TextEditingController(text: widget.session.decision);
  final task = TextEditingController();
  DateTime? date;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    decision.dispose();
    task.dispose();
    super.dispose();
  }

  Future<void> close() async {
    if (busy) return;
    if (decision.text != widget.session.decision || date != null || task.text.isNotEmpty) {
      if (!await confirmDiscard(context)) return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> chooseDate() async {
    final first = ArabicFormat.shiftDay(widget.session.sessionDate, 1);
    final picked = await showDatePicker(context: context, firstDate: first,
      initialDate: date ?? first, lastDate: DateTime(2200, 12, 31));
    if (mounted && picked != null) setState(() => date = picked);
  }

  Future<void> save() async {
    if (busy) return;
    if (decision.text.trim().isEmpty) {
      setState(() => error = 'اكتب القرار الصادر أولًا');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      Future<void> commit(bool allow) => widget.provider.repository.recordDecision(
        widget.session, decision.text, nextDate: date,
        task: date == null ? '' : task.text, allowDuplicate: allow);
      try {
        await commit(false);
      } on DuplicateHearing catch (duplicate) {
        if (!mounted || !await confirmDuplicate(context, duplicate.existing)) return;
        await commit(true);
      }
      await widget.provider.loadSessions(keepRoll: true);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر حفظ القرار. راجع بيانات الجلسة وأعد المحاولة.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) { if (!popped) close(); },
      child: SafeArea(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: ArabicText('رقم ${s.caseNumber} لسنة ${s.caseYear} • ${ArabicFormat.date(s.sessionDate)}')),
            IconButton(onPressed: busy ? null : close, icon: const Icon(Icons.close), tooltip: 'إغلاق'),
          ]),
          ArabicText('${s.courtName}  ${s.circuit}  ${s.clientName}'),
          if (s.hearingTask.isNotEmpty) ArabicText('المطلوب اليوم: ${s.hearingTask}'),
          const SizedBox(height: 12),
          EntrySuggestions(repository: widget.provider.repository, field: EntryField.decision,
            controller: decision, child: TextField(controller: decision, autofocus: true, enabled: !busy,
            minLines: 2, maxLines: 6, decoration: const InputDecoration(
              labelText: 'القرار الصادر', border: OutlineInputBorder()))),
          if (widget.child != null)
            ListTile(contentPadding: EdgeInsets.zero,
              title: ArabicText('الموعد المسجل: ${ArabicFormat.date(widget.child!.sessionDate)}'),
              subtitle: ArabicText(widget.child!.hearingTask))
          else if (s.sessionDate.year < 2200)
            Row(children: [
              Expanded(child: TextButton.icon(onPressed: busy ? null : chooseDate,
                icon: const Icon(Icons.event),
                label: ArabicText(date == null ? 'تاريخ الجلسة القادمة (اختياري)' : ArabicFormat.date(date!)))),
              if (date != null) IconButton(tooltip: 'إزالة الموعد', icon: const Icon(Icons.clear),
                onPressed: busy ? null : () => setState(() => date = null)),
            ]),
          if (date != null) EntrySuggestions(repository: widget.provider.repository,
            field: EntryField.task, controller: task, child: TextField(controller: task, enabled: !busy, maxLines: 2,
            decoration: const InputDecoration(labelText: 'المطلوب بالجلسة القادمة (اختياري)'))),
          if (error != null) ArabicText(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy ? null : save, child: const ArabicText('حفظ القرار')),
        ]),
      )),
    );
  }
}

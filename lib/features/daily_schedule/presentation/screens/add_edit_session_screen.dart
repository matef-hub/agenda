import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/arabic_format.dart';
import '../../../../core/widgets/holiday_status.dart';
import '../../../../core/widgets/arabic_text.dart';
import '../../data/models/session_model.dart';
import '../../data/repositories/session_repository.dart';
import '../providers/session_provider.dart';
import '../widgets/previous_hearing_lookup.dart';
import '../widgets/entry_suggestions.dart';
import 'case_history_dialog.dart';
import 'decision_sheet.dart';

class AddEditSessionScreen extends StatefulWidget {
  final Session? session;
  final DateTime initialDate;
  final SessionRepository? repository;

  const AddEditSessionScreen({
    super.key,
    this.session,
    required this.initialDate,
    this.repository,
  });

  @override
  State<AddEditSessionScreen> createState() => _AddEditSessionScreenState();
}

class _AddEditSessionScreenState extends State<AddEditSessionScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _courtController;
  late TextEditingController _circuitController;
  late TextEditingController _caseNumberController;
  late TextEditingController _caseYearController;
  late TextEditingController _clientNameController;
  late TextEditingController _clientCapacityController;
  late TextEditingController _opponentNameController;
  late TextEditingController _opponentCapacityController;
  late TextEditingController _prevSessionController;
  late TextEditingController _decisionController;
  late TextEditingController _notesController;

  late DateTime _selectedDate;
  late final TextEditingController _task;
  int? _selectedCase;
  bool _dirty = false;
  DateTime? _priorDate;
  String _priorDecision = '';
  Future<void> _prior() async {
    final value = await showDialog<(DateTime, String)>(
      context: context, barrierDismissible: false,
      builder: (_) => PriorHearingDialog(repository: _repository, before: _selectedDate,
        date: _priorDate, decision: _priorDecision),
    );
    if (!mounted || value == null) return;
    setState(() {
      _dirty = true;
      _priorDate = ArabicFormat.day(value.$1);
      _priorDecision = value.$2;
    });
  }

  Future<void> _close() async {
    if (_isSaving) return;
    if (_dirty && !await confirmDiscard(context)) return;
    if (mounted) Navigator.pop(context);
  }
  bool _isSaving = false;
  late final _repository = widget.repository ?? SessionRepository();
  final _sections = List.generate(4, (_) => GlobalKey());
  final _expanded = [true, true, true, false];
  int _step = 0;
  static const _labels = ['الدعوى', 'المحكمة', 'الأطراف', 'التفاصيل'];
  static const _ink = AppColors.primaryOlive;

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _expanded[step] = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(_sections[step].currentContext!,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero : const Duration(milliseconds: 210),
        curve: Curves.easeOut);
    });
  }

  Widget _section(int index, String title, List<Widget> children) => Focus(
    key: _sections[index],
    canRequestFocus: false,
    onFocusChange: (active) {
      if (active && mounted && index != _step) setState(() => _step = index);
    },
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: () {
          if (!_expanded[index]) {
            _go(index);
          } else {
            setState(() => _expanded[index] = false);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Container(width: 3, height: 15, color: AppColors.secondaryGold),
            const SizedBox(width: 7),
            Expanded(child: ArabicText(title, style: const TextStyle(fontSize: 13,
              color: _ink, fontWeight: FontWeight.bold))),
            Icon(_expanded[index] ? Icons.expand_less : Icons.expand_more, size: 19),
          ]),
        ),
      ),
      Visibility(visible: _expanded[index], maintainState: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
      const SizedBox(height: 5),
      const Divider(height: 1, color: Color(0xffd9d7c7)),
    ]),
  );

  void _lookupKeyChanged() {
    if (mounted) setState(() => _selectedCase = null);
  }

  void _usePreviousDetails(Session source) {
    _selectedCase = source.caseId;
    _dirty = true;
    for (final (controller, value) in [
      (_courtController, source.courtName),
      (_circuitController, source.circuit),
      (_clientNameController, source.clientName),
      (_opponentNameController, source.opponentName),
      (_clientCapacityController, source.clientCapacity),
      (_opponentCapacityController, source.opponentCapacity),
    ]) {
      if (controller.text.trim().isEmpty) {
        controller.text = ArabicFormat.digits(value);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.session?.sessionDate ?? widget.initialDate;

    _courtController = TextEditingController(text: widget.session?.courtName);
    _circuitController = TextEditingController(text: widget.session?.circuit);
    _caseNumberController = TextEditingController(
      text: widget.session?.caseNumber,
    );
    _caseYearController = TextEditingController(
      text: widget.session != null
          ? widget.session!.caseYear.toString()
          : widget.initialDate.year.toString(),
    );
    _clientNameController = TextEditingController(
      text: widget.session?.clientName,
    );
    _clientCapacityController = TextEditingController(
      text: widget.session?.clientCapacity,
    );
    _opponentNameController = TextEditingController(
      text: widget.session?.opponentName,
    );
    _opponentCapacityController = TextEditingController(
      text: widget.session?.opponentCapacity,
    );
    _prevSessionController = TextEditingController(
      text: widget.session?.previousSession,
    );
    _decisionController = TextEditingController(text: widget.session?.decision);
    _task = TextEditingController(text: widget.session?.hearingTask);
    _notesController = TextEditingController(text: widget.session?.notes);

    for (final controller in [
      _courtController,
      _circuitController,
      _caseNumberController,
      _caseYearController,
      _clientNameController,
      _clientCapacityController,
      _opponentNameController,
      _opponentCapacityController,
      _prevSessionController,
      _decisionController,
      _notesController,
      _task,
    ]) {
      controller.text = ArabicFormat.digits(controller.text);
    }

    if (widget.session == null) {
      _caseNumberController.addListener(_lookupKeyChanged);
      _caseYearController.addListener(_lookupKeyChanged);
    }
  }

  @override
  void dispose() {
    _caseNumberController.removeListener(_lookupKeyChanged);
    _caseYearController.removeListener(_lookupKeyChanged);
    _courtController.dispose();
    _circuitController.dispose();
    _caseNumberController.dispose();
    _caseYearController.dispose();
    _clientNameController.dispose();
    _clientCapacityController.dispose();
    _opponentNameController.dispose();
    _opponentCapacityController.dispose();
    _prevSessionController.dispose();
    _decisionController.dispose();
    _task.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _saveSession() async {
    if (!_formKey.currentState!.validate()) {
      _go(0);
      return;
    }
    if (_isSaving) return;

    setState(() => _isSaving = true);

    try {
      final yearText = ArabicFormat.normalize(_caseYearController.text).replaceAll(RegExp(r'\s+'), '');
      if (!RegExp(r'^\d{1,4}\s*ق?$').hasMatch(yearText)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: ArabicText('سنة الدعوى يجب أن تكون رقماً صحيحاً'),
              backgroundColor: AppColors.accentRed,
            ),
          );
        }
        return;
      }
      final Object caseYear = int.tryParse(yearText) ?? yearText;

      final session = Session(
        id: widget.session?.id,
        caseId: widget.session?.caseId ?? _selectedCase,
        parentId: widget.session?.parentId,
        hearingTask: _task.text.trim(),
        courtName: ArabicFormat.normalize(_courtController.text.trim()),
        circuit: ArabicFormat.normalize(_circuitController.text.trim()),
        caseNumber: ArabicFormat.normalize(_caseNumberController.text.trim()),
        caseYear: caseYear,
        clientName: ArabicFormat.normalize(_clientNameController.text.trim()),
        clientCapacity: ArabicFormat.normalize(
          _clientCapacityController.text.trim(),
        ),
        opponentName: ArabicFormat.normalize(
          _opponentNameController.text.trim(),
        ),
        opponentCapacity: ArabicFormat.normalize(
          _opponentCapacityController.text.trim(),
        ),
        previousSession: _prevSessionController.text == ArabicFormat.digits(widget.session?.previousSession ?? '')
            ? widget.session?.previousSession ?? ''
            : ArabicFormat.normalize(_prevSessionController.text.trim()),
        decision: ArabicFormat.normalize(_decisionController.text.trim()),
        notes: ArabicFormat.normalize(_notesController.text.trim()),
        sessionDate: _selectedDate,
        createdAt: widget.session?.createdAt,
      );

      final provider = context.read<SessionProvider>();
      bool allowCurrent = false, allowPrior = false;
      int saved;
      while (true) {
        try {
          saved = await provider.repository.saveHearing(session,
            expectedUpdate: widget.session?.updatedAt,
            allowDuplicate: allowCurrent, allowPriorDuplicate: allowPrior,
            priorDate: _priorDate, priorDecision: _priorDecision);
          break;
        } on DuplicateHearing catch (duplicate) {
          if (!mounted || !await confirmDuplicate(context, duplicate.existing)) return;
          if (ArabicFormat.day(duplicate.existing.sessionDate) == _priorDate) {
            allowPrior = true;
          } else {
            allowCurrent = true;
          }
        }
      }
      if (saved == 0) throw StateError('Missing hearing');
      await provider.loadSessions();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: ArabicText(
          error is ArgumentError ? error.message.toString() : 'تعذر الحفظ. راجع الجلسة وأعد المحاولة.')));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.brand800,
              onPrimary: Colors.white,
              onSurface: AppColors.brand900,
            ),
          ),
          child: child!,
        );
      },
    );
    if (mounted && picked != null && picked != _selectedDate) {
      if (widget.session != null) {
        final move = await showDialog<bool>(context: context, builder: (ctx) =>
          AlertDialog(
            title: const ArabicText('تصحيح تاريخ الجلسة؟'),
            content: const ArabicText('سيُنقل الموعد نفسه. للتأجيل استخدم «تسجيل القرار» من الرول للحفاظ على الجلسة الحالية.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const ArabicText('رجوع')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const ArabicText('تصحيح التاريخ')),
            ],
          ));
        if (move != true || !mounted) return;
      }
      setState(() {
        _dirty = true;
        _selectedDate = picked;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) { if (!popped) _close(); },
      child: Scaffold(
        backgroundColor: AppColors.paperCream,
        appBar: AppBar(
          elevation: 0,
          backgroundColor: Colors.white,
          foregroundColor: AppColors.brand900,
          titleSpacing: 0,
          title: ArabicText(widget.session == null ? 'إضافة جلسة جديدة' : 'تعديل الجلسة',
            style: const TextStyle(fontSize: 16, color: _ink, fontWeight: FontWeight.bold)),
          actions: [
            if (widget.session != null) ...[
              IconButton(
                tooltip: 'سجل جلسات القضية',
                icon: const Icon(Icons.history, color: AppColors.brand800),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: AppColors.brand100),
                  ),
                ),
                onPressed: _isSaving
                    ? null
                    : () => showDialog(
                        context: context,
                        builder: (_) =>
                            CaseHistoryDialog(session: widget.session!, repository: _repository),
                      ),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
        body: SafeArea(child: Column(children: [
          Material(color: Colors.white, child: Row(children: [
            for (var i = 0; i < _labels.length; i++)
              Expanded(child: Semantics(selected: _step == i, button: true,
                child: InkWell(onTap: () => _go(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: BoxDecoration(
                      color: _step == i ? const Color(0xffeef2ea) : Colors.white,
                      border: Border(bottom: BorderSide(width: 2,
                        color: _step == i ? _ink : const Color(0xffe9e7dc)))),
                    child: Column(children: [
                      ArabicText('${i + 1}', style: const TextStyle(fontSize: 12,
                        height: 1.3, color: Color(0xff917323), fontWeight: FontWeight.bold)),
                      ArabicText(_labels[i], textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, height: 1.5, color: _ink,
                          fontWeight: _step == i ? FontWeight.bold : FontWeight.w500)),
                    ]),
                  ),
                ),
              )),
          ])),
          Expanded(child: Form(
            key: _formKey,
            onChanged: () => _dirty = true,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 18),
              child: Column(children: [
                _section(0, 'تاريخ الجلسة وبيانات الدعوى', [
                  OutlinedButton.icon(
                    key: const ValueKey('hearing-date'),
                    onPressed: _isSaving ? null : _selectDate,
                    style: OutlinedButton.styleFrom(backgroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5))),
                    icon: const Icon(Icons.calendar_month_outlined, size: 17),
                    label: ArabicText(ArabicFormat.date(_selectedDate),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                  ),
                  HolidayStatus(date: _selectedDate, compact: true),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 3, child: _field(_caseNumberController, 'رقم الدعوى',
                      hint: 'مثال ٥٤٢٨', requiredValue: true)),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: _field(_caseYearController, 'السنة',
                      hint: '٢٠٢٦ أو ٧٠ق', requiredValue: true)),
                  ]),
                      if (widget.session == null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 0),
                          child: PreviousHearingLookup(
                            number: _caseNumberController.text,
                            year: _caseYearController.text,
                            date: _selectedDate,
                            repository: _repository,
                            onUse: _usePreviousDetails,
                            enabled: !_isSaving,
                          ),
                        ),

                ]),
                _section(1, 'بيانات المحكمة والدعوى', [
                  _field(_courtController, 'اسم المحكمة', source: EntryField.court),
                  _field(_circuitController, 'الدائرة', hint: 'مثال مدني كلي ٣', source: EntryField.circuit),
                ]),
                _section(2, 'أطراف الخصومة', [
                  _party(_clientNameController, _clientCapacityController, true),
                  _party(_opponentNameController, _opponentCapacityController, false),
                ]),
                _section(3, 'تفاصيل إضافية', [
                  _field(_task, 'المطلوب بالجلسة', source: EntryField.task, lines: 2),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  onPressed: _isSaving ? null : _prior,
                  icon: const Icon(Icons.history, size: 18),
                  label: ArabicText(_priorDate == null ? 'إضافة جلسة سابقة' :
                    '${ArabicFormat.date(_priorDate!)} — $_priorDecision'),
                )),
                if (_priorDate != null) IconButton(tooltip: 'إلغاء الإضافة',
                  onPressed: _isSaving ? null : () => setState(() {
                    _priorDate = null;
                    _priorDecision = '';
                  }), icon: const Icon(Icons.close)),
              ]),
                  if (widget.session?.previousSession.isNotEmpty ?? false)
                    _field(_prevSessionController, 'بيان سابق محفوظ', lines: 2),
                  _field(_decisionController, 'القرار الصادر', source: EntryField.decision, lines: 3),
                  _field(_notesController, 'ملاحظات', lines: 4),
                ]),
              ]),
            ),
          )),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(children: [
              TextButton(onPressed: _isSaving ? null : _close, child: const ArabicText('إلغاء')),
              if (_step < 3)
                Expanded(child: OutlinedButton(
                  onPressed: _isSaving ? null : () => _go(_step + 1),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                  child: const ArabicText('التالي', style: TextStyle(fontSize: 13)))),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _ink,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                onPressed: _isSaving ? null : _saveSession,
                child: _isSaving
                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const ArabicText('حفظ الجلسة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              )),
            ])),
        ])),
      ),
    );
  }

  Widget _party(TextEditingController name, TextEditingController role, bool client) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 3, child: _field(name, client ? 'اسم الموكل' : 'اسم الخصم',
          source: client ? EntryField.client : EntryField.opponent)),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: _field(role, client ? 'صفة الموكل' : 'صفة الخصم',
          source: EntryField.capacity)),
      ]);

  Widget _field(TextEditingController controller, String label, {
    String? hint, EntryField? source, int lines = 1, bool requiredValue = false,
  }) {
    final input = TextFormField(
      key: ValueKey(label),
      controller: controller,
      enabled: !_isSaving,
      inputFormatters: const [ArabicDigitsFormatter()],
      minLines: 1, maxLines: lines,
      textInputAction: lines == 1 ? TextInputAction.next : TextInputAction.newline,
      textDirection: TextDirection.rtl,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink),
      decoration: InputDecoration(
        hintText: hint, isDense: true,
        hintStyle: const TextStyle(fontSize: 11, color: AppColors.textLight),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      validator: !requiredValue ? null : (value) {
        if (value == null || value.trim().isEmpty) return 'مطلوب';
        if (controller == _caseYearController &&
            !RegExp(r'^\d{1,4}\s*ق?$').hasMatch(ArabicFormat.normalize(value.trim()))) {
          return 'سنة غير صالحة';
        }
        return null;
      },
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ArabicText(requiredValue ? '$label *' : label,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
        if (source == null) input else EntrySuggestions(
          repository: _repository, field: source, controller: controller, child: input),
      ]),
    );
  }
}

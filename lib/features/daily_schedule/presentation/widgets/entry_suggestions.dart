import 'dart:async';

import 'package:flutter/material.dart';
import '../../../../core/widgets/arabic_text.dart';
import '../../data/repositories/session_repository.dart';

/// Keep suggestions inside the scroll view, including above a phone keyboard.
class EntrySuggestions extends StatefulWidget {
  final SessionRepository repository;
  final EntryField field;
  final TextEditingController controller;
  final Widget child;

  const EntrySuggestions({super.key, required this.repository, required this.field,
    required this.controller, required this.child});

  @override
  State<EntrySuggestions> createState() => _EntrySuggestionsState();
}

class _EntrySuggestionsState extends State<EntrySuggestions> {
  Timer? _timer;
  int _revision = 0;
  List<String> _values = [];
  bool _focused = false;
  String _last = '';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _revision++;
    _timer?.cancel();
    super.dispose();
  }

  void _changed() {
    final query = _focused ? widget.controller.text.trim() : '';
    if (query == _last) return;
    _last = query;
    final revision = ++_revision;
    _timer?.cancel();
    if (_values.isNotEmpty) setState(() => _values = []);
    if (query.isEmpty) return;
    _timer = Timer(const Duration(milliseconds: 130), () async {
      try {
        final results = await widget.repository.suggestions(widget.field, query);
        if (!mounted || revision != _revision) return;
        setState(() => _values = results.where((s) => s != query).toList());
        if (_values.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _focused && revision == _revision) {
              Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 140),
                alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
            }
          });
        }
      } catch (_) {
        // Manual entry remains available if the local lookup fails.
      }
    });
  }

  void _choose(String value) {
    _last = value;
    widget.controller.value = TextEditingValue(text: value,
      selection: TextSelection.collapsed(offset: value.length));
    setState(() => _values = []);
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onFocusChange: (focused) {
      _focused = focused;
      _changed();
    },
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      widget.child,
      if (_values.isNotEmpty)
        TextFieldTapRegion(child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(top: 14), // Clear the text cursor drag handle.
          child: Row(children: [
            for (final value in _values)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 5),
                child: ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .65),
                    child: ArabicText(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12))),
                  tooltip: value,
                  onPressed: () => _choose(value),
                ),
              ),
          ]),
        )),
    ]),
  );
}

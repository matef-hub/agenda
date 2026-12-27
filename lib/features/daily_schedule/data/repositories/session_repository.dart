import 'package:sqflite/sqflite.dart';
import '../../../../core/utils/arabic_format.dart';
import '../../../../core/database/database_helper.dart';
import '../models/session_model.dart';
import '../models/hearing_suggestion.dart';

class DuplicateHearing implements Exception {
  final Session existing;
  DuplicateHearing(this.existing);
}

enum EntryField {
  capacity(['client_capacity', 'opponent_capacity']),
  court(['court_name']),
  circuit(['circuit']),
  client(['client_name']),
  opponent(['opponent_name']),
  task(['hearing_task']),
  decision(['decision']);

  const EntryField(this.columns);
  final List<String> columns;
}

class SessionRepository {
  final DatabaseHelper _dbHelper;
  SessionRepository({DatabaseHelper? database})
    : _dbHelper = database ?? DatabaseHelper();

  // Identifiers passed here are internal column names, never user input.
  static String _normalizedDigitsSql(String field) {
    var result = field;
    for (final digit in '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹'.split('')) {
      result = "replace($result, '$digit', '${ArabicFormat.normalize(digit)}')";
    }
    return result;
  }

  Future<List<HearingSuggestion>> findPreviousHearings(
    String caseNumber,
    String caseYear,
  ) async {
    final number = ArabicFormat.normalize(caseNumber).trim();
    final yearText = ArabicFormat.normalize(caseYear).replaceAll(RegExp(r'\s+'), '');
    if (number.isEmpty || !RegExp(r'^\d{1,4}\s*ق?$').hasMatch(yearText)) {
      return [];
    }
    final Object year = int.tryParse(yearText) ?? yearText;
    final db = await _dbHelper.database;
    // SQLite's default trim removes only spaces. Match Dart's surrounding
    // whitespace trimming for older records too, without rewriting them.
    const whitespace =
        ' \t\n\r\u000B\u000C\u0085\u00A0\u1680'
        '\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200A'
        '\u2028\u2029\u202F\u205F\u3000\uFEFF';
    final rows = await db.query(
      'sessions',
      where:
          'case_year = ? AND trim(${_normalizedDigitsSql('case_number')}, ?) = ?',
      whereArgs: [year, whitespace, number],
      orderBy: 'session_date DESC, id DESC',
    );
    return HearingSuggestion.group(rows.map(Session.fromMap));
  }

  Future<List<String>> capacities() => suggestions(EntryField.capacity, '');

  // Count both sides of a case for roles. Only the enum supplies SQL identifiers.
  Future<List<String>> suggestions(EntryField field, String input) async {
    final db = await _dbHelper.database;
    final source = field.columns
        .map((column) => 'SELECT trim($column) AS entry, id FROM sessions')
        .join(' UNION ALL ');
    final prefix = ArabicFormat.normalize(input.trim()).toLowerCase();
    final match = prefix.contains(RegExp('[0-9]'))
        ? _normalizedDigitsSql('entry')
        : 'entry';
    final rows = await db.rawQuery('''
      SELECT entry FROM ($source)
      WHERE entry <> '' AND lower(substr($match, 1, length(?))) = ?
      GROUP BY entry ORDER BY count(*) DESC, max(id) DESC, entry
      ${prefix.isEmpty ? '' : 'LIMIT 8'}
    ''', [prefix, prefix]);
    return rows.map((row) => ArabicFormat.digits(row['entry'] as String)).toSet().toList();
  }

  // إضافة جلسة جديدة
  Future<int> insertSession(Session session) async {
    return saveHearing(session, allowDuplicate: true);
  }

  Future<void> _checkDay(DatabaseExecutor txn, Session session) async {
    final rows = await txn.query('sessions',
      where: 'session_date >= ? AND session_date < ?',
      whereArgs: [ArabicFormat.dateKey(session.sessionDate),
        ArabicFormat.dateKey(ArabicFormat.shiftDay(session.sessionDate, 1))]);
    for (final row in rows) {
      final other = Session.fromMap(row);
      if (other.id == session.id) continue;
      bool same(String a, String b) =>
          ArabicFormat.normalize(a.trim()) == ArabicFormat.normalize(b.trim());
      if ((session.caseId != null && other.caseId == session.caseId) ||
          (same(other.caseNumber, session.caseNumber) &&
           same(other.caseYear.toString(), session.caseYear.toString()) &&
           (other.courtName.isEmpty || session.courtName.isEmpty ||
            same(other.courtName, session.courtName)))) {
        throw DuplicateHearing(other);
      }
    }
  }

  Future<int> saveHearing(Session session, {bool allowDuplicate = false,
      DateTime? expectedUpdate, bool allowPriorDuplicate = false, DateTime? priorDate, String priorDecision = ''}) async {
    if (priorDate != null && (priorDecision.trim().isEmpty ||
        !ArabicFormat.day(priorDate).isBefore(ArabicFormat.day(session.sessionDate)))) {
      throw ArgumentError('أدخل قرارًا وتاريخًا أسبق من الجلسة الحالية');
    }
    final db = await _dbHelper.database;
    return db.transaction((txn) async {
      final row = session.toMap();
      Future<void> addPrior(int group) async {
        if (priorDate == null) return;
        final previous = session.toMap()..remove('id')..remove('parent_id');
        final now = DateTime.now().toIso8601String();
        previous.addAll({
          'session_date': ArabicFormat.dateKey(priorDate), 'case_id': group,
          'previous_session': '', 'hearing_task': '', 'notes': '',
          'decision': priorDecision.trim(), 'created_at': now, 'updated_at': now,
        });
        if (!allowPriorDuplicate) await _checkDay(txn, Session.fromMap(previous));
        await txn.insert('sessions', previous);
      }
      if (session.id != null) {
        final old = await txn.query('sessions', where: 'id = ?', whereArgs: [session.id]);
        if (old.isEmpty) return 0;
        final original = Session.fromMap(old.single);
        if (expectedUpdate != null && original.updatedAt != expectedUpdate) {
          throw StateError('Stale hearing');
        }
        if (!allowDuplicate && (original.sessionDate != session.sessionDate ||
            original.caseNumber != session.caseNumber || original.caseYear != session.caseYear ||
            original.courtName != session.courtName)) {
          await _checkDay(txn, session);
        }
        if (original.parentId != null) {
          final parent = await txn.query('sessions', where: 'id = ?', whereArgs: [original.parentId]);
          if (parent.isNotEmpty && !ArabicFormat.day(session.sessionDate)
              .isAfter(ArabicFormat.day(Session.fromMap(parent.single).sessionDate))) {
            throw ArgumentError('يجب أن تكون الجلسة بعد الجلسة السابقة');
          }
        }
        if (original.sessionDate != session.sessionDate || original.decision != session.decision) {
          await _syncChild(txn, session);
        }
        await addPrior(original.caseId ?? original.id!);
        return txn.update('sessions', row, where: 'id = ?', whereArgs: [session.id]);
      }
      if (!allowDuplicate) await _checkDay(txn, session);
      final key = DatabaseHelper.hearingKey(row);
      if (session.caseId == null && key != null) {
        final matches = await txn.query('sessions', where: 'case_year = ?', whereArgs: [session.caseYear]);
        final ids = matches.where((r) => DatabaseHelper.hearingKey(r) == key)
            .map((r) => r['case_id']).whereType<int>().toSet();
        if (ids.length == 1) row['case_id'] = ids.single;
      }
      final id = await txn.insert('sessions', row);
      if (row['case_id'] == null) {
        await txn.update('sessions', {'case_id': id}, where: 'id = ?', whereArgs: [id]);
      }
      await addPrior(row['case_id'] as int? ?? id);
      return id;
    });
  }

  // Read the actual linked date, including any correction or deletion.
  static const _roll = '''
    SELECT sessions.*,
      (SELECT child.session_date FROM sessions AS child
       WHERE child.parent_id = sessions.id) AS next_hearing
    FROM sessions
  ''';

  // جلب جميع الجلسات ليوم معين
  Future<List<Session>> getSessionsForDate(DateTime date) async {
    // استخدام نطاق تاريخي (Range Query) للاستفادة من الفهارس (Indexes)
    // بدلاً من LIKE الذي يمنع استخدام الفهرس ويسبب بطئاً مع زيادة البيانات.
    final String dateStrStart = ArabicFormat.dateKey(date);
    final String dateStrEnd = ArabicFormat.dateKey(
      ArabicFormat.shiftDay(date, 1),
    );

    final db = await _dbHelper.database;
    final maps = await db.rawQuery(
      '$_roll WHERE session_date >= ? AND session_date < ? '
      'ORDER BY session_date ASC, court_name ASC, id ASC',
      [dateStrStart, dateStrEnd],
    );

    return List.generate(maps.length, (i) {
      return Session.fromMap(maps[i]);
    });
  }

  // جلب جلسة واحدة حسب المعرف
  Future<Session?> getSession(int id) async {
    final List<Map<String, dynamic>> maps = await _dbHelper.queryWhere(
      'sessions',
      'id = ?',
      [id],
    );
    if (maps.isNotEmpty) {
      return Session.fromMap(maps.first);
    }
    return null;
  }

  // تحديث جلسة
  Future<int> updateSession(Session session) async {
    if (session.id == null) return 0;
    return saveHearing(session);
  }

  // حذف جلسة
  Future<int> deleteSession(int id) async {
    return await _dbHelper.delete('sessions', id);
  }

  // البحث عن جلسات (باسم الموكل أو رقم القضية)
  Future<List<Session>> searchSessions(String query) async {
    query = ArabicFormat.normalize(query)
        .replaceAll('\\', '\\\\')
        .replaceAll('%', '\\%')
        .replaceAll('_', '\\_');
    final db = await _dbHelper.database;
    const fields = [
      'client_name',
      'opponent_name',
      'case_number',
      'court_name',
    ];
    final filter = fields
        .map((field) => "${_normalizedDigitsSql(field)} LIKE ? ESCAPE '\\'")
        .join(' OR ');
    final maps = await db.rawQuery(
      '$_roll WHERE $filter ORDER BY session_date ASC, court_name ASC, id ASC',
      fields.map((_) => '%$query%').toList(),
    );
    return maps.map(Session.fromMap).toList();
  }

  Future<List<Session>> caseHistory(Session session) async {
    final db = await _dbHelper.database;
    final rows = await db.query('sessions',
      where: session.caseId == null ? 'id = ?' : 'case_id = ?',
      whereArgs: [session.caseId ?? session.id],
      orderBy: 'session_date DESC, id DESC');
    return rows.map(Session.fromMap).toList();
  }

  // Move a selected hearing together with its linked adjournments.
  // A fresh negative key cannot collide with SQLite's future positive row IDs.
  Future<void> regroup(Session anchor, Session selected, {required bool separate}) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final target = anchor.caseId;
      final source = selected.caseId;
      if (target == null || source == null || selected.id == null ||
          (target == source) != separate) {
        throw StateError('Invalid selection');
      }
      final current = await txn.query('sessions', where: 'id = ? AND case_id = ?',
        whereArgs: [anchor.id, target]);
      final rows = await txn.query('sessions', where: 'case_id = ?', whereArgs: [source]);
      final entry = Session.fromMap(rows.singleWhere((r) => r['id'] == selected.id));
      if (current.isEmpty || entry.updatedAt != selected.updatedAt ||
          Session.fromMap(current.single).updatedAt != anchor.updatedAt) {
        throw StateError('Reload history');
      }
      if (!separate && (ArabicFormat.normalize(entry.caseNumber.trim()) !=
          ArabicFormat.normalize(anchor.caseNumber.trim()) ||
          entry.caseYear.toString() != anchor.caseYear.toString())) {
        throw StateError('Different case number');
      }
      final ids = <int>{entry.id!};
      int before;
      do {
        before = ids.length;
        for (final row in rows) {
          final id = row['id'] as int;
          final parent = row['parent_id'] as int?;
          if (parent != null && (ids.contains(id) || ids.contains(parent))) {
            ids.addAll([id, parent]);
          }
        }
      } while (ids.length != before);
      if (separate && ids.contains(anchor.id)) {
        throw ArgumentError('لا يمكن فصل جلسات مرتبطة بقرار تأجيل واحد');
      }
      final destination = separate
          ? (await txn.rawQuery('SELECT MIN(0, MIN(case_id)) - 1 AS n FROM sessions')).single['n'] as int
          : target;
      final now = DateTime.now().toIso8601String();
      for (final row in rows.where((r) => ids.contains(r['id']))) {
        await txn.update('sessions', {'case_id': destination, 'updated_at': now},
          where: 'id = ?', whereArgs: [row['id']]);
      }
    });
  }

  Future<Session?> following(int id) async {
    final db = await _dbHelper.database;
    final rows = await db.query('sessions', where: 'parent_id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Session.fromMap(rows.single);
  }

  String _previous(Session s) => '${ArabicFormat.date(s.sessionDate)} — ${s.decision}';

  Future<bool> _syncChild(DatabaseExecutor txn, Session session) async {
    final rows = await txn.query('sessions', where: 'parent_id = ?', whereArgs: [session.id]);
    if (rows.isEmpty) return false;
    final child = Session.fromMap(rows.single);
    if (!ArabicFormat.day(child.sessionDate).isAfter(ArabicFormat.day(session.sessionDate))) {
      throw ArgumentError('يجب أن تسبق الجلسة الموعد التالي');
    }
    final previous = _previous(session);
    if (child.previousSession != previous) {
      await txn.update('sessions', {'previous_session': previous,
        'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?', whereArgs: [child.id]);
    }
    return true;
  }

  Future<void> recordDecision(Session session, String text, {
    DateTime? nextDate, String task = '', bool allowDuplicate = false,
  }) async {
    if (session.id == null || text.trim().isEmpty ||
        (nextDate != null && !ArabicFormat.day(nextDate)
            .isAfter(ArabicFormat.day(session.sessionDate)))) {
      throw ArgumentError('قرار أو تاريخ غير صالح');
    }
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final rows = await txn.query('sessions', where: 'id = ?', whereArgs: [session.id]);
      if (rows.isEmpty) throw StateError('Missing hearing');
      final original = Session.fromMap(rows.single);
      if (original.updatedAt != session.updatedAt) throw StateError('Stale hearing');
      final decided = original.copyWith(decision: text.trim());
      final hasChild = await _syncChild(txn, decided);
      if (nextDate != null && hasChild) throw StateError('Already scheduled');
      final now = decided.updatedAt.toIso8601String();
      await txn.update('sessions', {'decision': decided.decision, 'updated_at': now},
          where: 'id = ?', whereArgs: [original.id]);
      if (nextDate == null) return;
      final row = original.toMap()..remove('id');
      row.addAll({
        'parent_id': original.id,
        'case_id': original.caseId ?? original.id,
        'session_date': ArabicFormat.dateKey(nextDate),
        'previous_session': _previous(decided),
        'hearing_task': task.trim(),
        'decision': '',
        'notes': '',
        'created_at': now,
        'updated_at': now,
      });
      if (!allowDuplicate) await _checkDay(txn, Session.fromMap(row));
      await txn.insert('sessions', row);
    });
  }

  Future<void> postpone(Session session, DateTime nextDate) =>
      recordDecision(session, session.decision.trim().isEmpty
        ? 'تأجيل إلى ${ArabicFormat.date(nextDate)}' : session.decision, nextDate: nextDate);
}

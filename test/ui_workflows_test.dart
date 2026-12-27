import 'package:agenda/features/powers_of_attorney/presentation/screens/powers_of_attorney_screen.dart';
import 'package:agenda/features/bailiffs/presentation/screens/bailiffs_screen.dart';
import 'package:agenda/features/admin_work/presentation/screens/admin_work_screen.dart';
import 'package:agenda/core/theme/reading_size.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:agenda/core/widgets/app_lock.dart';
import 'package:agenda/core/theme/app_theme.dart';
import 'package:agenda/core/security/secret_vault.dart';

import 'dart:convert' as convert;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:agenda/main.dart';
import 'package:agenda/core/database/database_helper.dart';
import 'package:agenda/core/utils/agenda_localizations.dart';
import 'package:agenda/core/widgets/record_table_screen.dart';
import 'package:agenda/features/daily_schedule/data/models/session_model.dart';
import 'package:agenda/features/daily_schedule/data/models/hearing_suggestion.dart';
import 'package:agenda/features/daily_schedule/presentation/screens/add_edit_session_screen.dart';
import 'package:agenda/features/daily_schedule/presentation/widgets/previous_hearing_lookup.dart';
import 'package:agenda/features/daily_schedule/data/repositories/session_repository.dart';
import 'package:agenda/features/daily_schedule/data/repositories/schedule_export.dart';
import 'package:agenda/features/daily_schedule/presentation/providers/session_provider.dart';
import 'package:agenda/features/daily_schedule/presentation/screens/daily_schedule_screen.dart';

class PreviewRepository extends SessionRepository {
  final List<Session> data;
  PreviewRepository(this.data);
  @override
  Future<List<String>> suggestions(EntryField field, String input) async => [];
  @override
  Future<List<Session>> getSessionsForDate(DateTime date) async => data;
  @override
  Future<List<Session>> searchSessions(String query) async => data;
  @override
  Future<List<HearingSuggestion>> findPreviousHearings(
    String number,
    String year,
  ) async => HearingSuggestion.group(data);
}

Session previewSession({DateTime? next}) => Session(
  nextHearing: next,
  id: 1,
  courtName: 'محكمة القاهرة',
  circuit: 'الدائرة ٥ مدني',
  caseNumber: '1234',
  caseYear: 2026,
  clientName: 'موكل تجريبي',
  clientCapacity: 'مدعي',
  opponentName: 'خصم تجريبي',
  opponentCapacity: '',
  previousSession: '١ / ١٠ / ٢٠٢٦ — تأجيل للمستندات',
  decision: 'تقديم المستندات والمذكرات',
  notes: 'بيانات تجريبية لفحص العرض',
  sessionDate: DateTime(2026, 10, 24),
);

Widget host(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: const Locale('ar', 'EG'),
  supportedLocales: const [Locale('ar', 'EG')],
  localizationsDelegates: const [
    AgendaLocalizationsDelegate(),
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  theme: AppTheme.lightTheme,
  home: child,
);

Future<void> waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 500; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    if (condition()) {
      for (var j = 0; j < 50; j++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      return;
    }
  }
  fail('UI did not finish the requested operation');
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    for (final name in ['Cairo', 'Amiri', 'MaterialIcons']) {
      final loader = FontLoader(name);
      loader.addFont(
        rootBundle.load(
          name == 'Cairo'
              ? 'assets/fonts/Cairo.ttf'
              : name == 'Amiri'
              ? 'assets/fonts/Amiri-Regular.ttf'
              : 'fonts/MaterialIcons-Regular.otf',
        ),
      );
      await loader.load();
    }
  });

  test('Reading preference survives restart and respects system size', () async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(() => ReadingSize.index.value = 1);
    for (final i in [0, 1, 2]) {
      await ReadingSize.save(i);
      ReadingSize.index.value = -1;
      await ReadingSize.load();
      expect(ReadingSize.index.value, i);
      final scale = ReadingScaler(const TextScaler.linear(1.25), ReadingSize.factors[i]);
      expect(scale.scale(12), closeTo(15 * ReadingSize.factors[i], 0.01));
    }
  });

  for (final size in [
    const Size(390, 844),
    const Size(360, 640),
    const Size(844, 390),
  ]) {
    testWidgets(
      'Judicial table remains readable at ${size.width} x ${size.height}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final provider = SessionProvider(
          repository: PreviewRepository([
            previewSession().copyWith(clientName: 'أحمد منصور', opponentName: 'سامح علي',
              hearingTask: 'مذكرة دفاع', courtName: 'شرق الإسكندرية', circuit: '٢٤ مدني', decision: ''),
            previewSession(next: DateTime(2027, 1, 10)).copyWith(id: 2, caseNumber: '482', courtName: 'محكمة الرمل',
              circuit: '٣ إيجارات', clientName: 'منى عادل', opponentName: 'كريم حسن', decision: 'تأجيل للإعلان'),
            previewSession(next: DateTime(2027, 1, 17)).copyWith(id: 3, caseNumber: '876', courtName: 'غرب الإسكندرية',
              circuit: '٧ عمال', clientName: 'عادل سالم', opponentName: 'شركة النور', decision: 'حجز للحكم'),
            previewSession().copyWith(id: 4, caseNumber: '345', courtName: 'محكمة المنتزه',
              circuit: '٢ أسرة', clientName: 'سارة محمود', opponentName: 'عمر نبيل', decision: ''),
            previewSession(next: DateTime(2027, 1, 24)).copyWith(id: 5, caseNumber: '210', courtName: 'الإسكندرية',
              circuit: '٥ تجاري', clientName: 'حسن يوسف', opponentName: 'عمرو فؤاد', decision: 'للمذكرات'),
          ]),
          autoLoad: false,
        );
        provider.setSelectedDate(DateTime(2026, 12, 27));
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ChangeNotifierProvider.value(
              value: provider,
              child: const MyApp(enableLock: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(
          find.text('الدعوى والمحكمة', skipOffstage: false),
          findsOneWidget,
        );
        expect(
          find.text('الموكل والخصم', skipOffstage: false),
          findsOneWidget,
        );
        expect(
          find.text('القرار', skipOffstage: false),
          findsOneWidget,
        );
        expect(
          find.text('١٢٣٤ / ٢٠٢٦', skipOffstage: false),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(
            'build/review/table-${size.width.toInt()}x${size.height.toInt()}.png',
          );
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        provider.dispose();
      },
    );
  }

  testWidgets('Search dates keep the same line height and the form preserves a draft across steps', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final repository = PreviewRepository([previewSession().copyWith(decision: '')]);
    final provider = SessionProvider(repository: repository, autoLoad: false);
    addTearDown(provider.dispose);
    final key = GlobalKey();
    Future<void> capture(String label) async {
      expect(tester.takeException(), isNull);
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/review/table-$label.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
    await tester.pumpWidget(RepaintBoundary(key: key, child: ChangeNotifierProvider.value(
      value: provider, child: const MyApp(enableLock: false))));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'موكل');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final date = find.byIcon(Icons.event_outlined).first;
    expect(date, findsOneWidget);
    expect(tester.getSize(find.ancestor(of: date, matching: find.byType(Row)).first).height,
      lessThanOrEqualTo(20));
    await capture('search');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(RepaintBoundary(key: key, child: host(
      AddEditSessionScreen(initialDate: DateTime(2026, 12, 27), repository: repository))));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byIcon(Icons.expand_less), findsNothing);
    await capture('steps');
    await tester.tap(find.text('ابدأ'));
    await tester.pumpAndSettle();
    final number = find.byKey(const ValueKey('رقم الدعوى'));
    await tester.enterText(number, '١٢٣٤');
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      expect(number, findsNothing);
      if (i == 0) {
        expect(find.byKey(const ValueKey('اسم المحكمة')), findsOneWidget);
        await capture('court');
      }
    }
    await tester.tap(find.text('الأطراف'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.enterText(find.byKey(const ValueKey('صفة الموكل')), 'صفة خاصة');
    await tester.pumpAndSettle();
    expect(find.text('حفظ الجلسة').hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.tap(find.text('الدعوى'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(number).controller!.text, '١٢٣٤');
    expect(find.text('صفة خاصة'), findsNothing);
    await tester.tap(find.text('أطراف الخصومة'));
    await tester.pumpAndSettle();
    expect(number, findsNothing);
    expect(find.text('صفة خاصة'), findsOneWidget);
    expect(find.byIcon(Icons.expand_less), findsOneWidget);
    await capture('parties');
    await tester.tap(find.text('الأطراف'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Assisted entry remains readable and retains selection while scrolling on a phone',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = PreviewRepository([previewSession()]);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: host(
            AddEditSessionScreen(
              initialDate: DateTime(2026, 10, 25),
              repository: repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('الدعوى'));
      await tester.pumpAndSettle();
      final number = find.byType(TextFormField).first;
      await tester.enterText(number, '١٢٣٤');
      await tester.pumpAndSettle();
      final outerScroll = find
          .descendant(of: find.byType(Form), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.text('استرجاع البيانات السابقة', skipOffstage: false),
        50,
        scrollable: outerScroll,
      );
      await tester.tap(
        find.text('استرجاع البيانات السابقة', skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('استخدام هذه البيانات', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('استخدام هذه البيانات', skipOffstage: false));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('حفظ الجلسة'),
        400,
        scrollable: outerScroll,
      );
      await tester.pumpAndSettle();
      // The helper is now outside the viewport and must retain its selected source.
      await tester.scrollUntilVisible(
        find.byType(PreviousHearingLookup),
        -400,
        scrollable: outerScroll,
      );
      await tester.ensureVisible(find.byType(PreviousHearingLookup));
      await tester.pumpAndSettle();
      expect(find.byType(Card).last, findsOneWidget);
      expect(find.text('تقديم المستندات والمذكرات'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/review/table-assisted-entry-390x844.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    },
  );

  testWidgets('Calendar renders Arabic digits and parses Arabic date input', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDatePicker(
                context: context,
                initialDate: DateTime(2026, 10, 24),
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
              ),
              child: const Text('calendar'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('calendar'));
    await tester.pumpAndSettle();
    expect(find.text('٢٤'), findsWidgets);
    expect(find.textContaining('٢٠٢٦'), findsWidgets);
    final localizations = MaterialLocalizations.of(
      tester.element(find.byType(DatePickerDialog)),
    );
    expect(
      localizations.parseCompactDate('٢٥ / ١٠ / ٢٠٢٦'),
      DateTime(2026, 10, 25),
    );
    expect(localizations.formatDecimal(1234), '١٢٣٤');
  });

  testWidgets('Office registers share a centered add button and compact editors', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 610);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = DatabaseHelper.forTesting(inMemoryDatabasePath);
    await tester.runAsync(() async {
      await db.insert('powers_of_attorney', {
        'created_at': '2026-11-02',
        'client_name': 'أحمد منصور', 'poa_number': '102 أ', 'poa_type': 'عام قضايا',
        'notarization_office': 'الرمل', 'poa_date': '2026-11-02',
      });
      await db.insert('bailiff_papers', {
        'created_at': '2026-11-02',
        'client_name': 'سامح علي', 'reference_number': '137', 'bailiffs_office': 'المنتزه',
        'status': 'تم التسليم', 'delivery_date': '2026-11-02', 'hearing_date': '2026-12-12',
      });
      await db.insert('admin_notes', {
        'created_at': '2026-11-02',
        'title': 'استلام شهادة', 'content': 'محكمة شرق الإسكندرية', 'note_date': '2026-11-02',
      });
    });
    for (final page in [
      PowersOfAttorneyScreen(database: db),
      BailiffsScreen(database: db),
      AdminWorkScreen(database: db),
    ]) {
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: host(page)));
      await waitFor(tester, () => find.byTooltip('حذف').evaluate().isNotEmpty);
      final button = find.byWidgetPredicate((w) => w is FilledButton);
      expect(tester.getCenter(button).dx, closeTo(170, 1));
      expect(tester.getCenter(button).dy, greaterThan(550));
      Future<void> capture(String name) async {
        expect(tester.takeException(), isNull);
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('build/review/table-${page.runtimeType}-$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await capture('list');
      await tester.tap(button);
      await tester.pumpAndSettle();
      await capture('editor');
      tester.view.viewInsets = const FakeViewPadding(bottom: 245);
      await tester.pumpAndSettle();
      expect(find.text('حفظ').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('إلغاء'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
    await tester.runAsync(db.close);
  });

  testWidgets('A temporary loss of focus keeps the draft visible without a lock', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => AppLock(child: child!),
      home: const Scaffold(body: TextField()),
    ));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'مذكرة دفاع');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('مذكرة دفاع'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('مذكرة دفاع'), findsOneWidget);
  });

  testWidgets(
    'Admin work supports validated create, edit, completion, search and delete',
    (tester) async {
      final db = DatabaseHelper.forTesting(inMemoryDatabasePath);
      await tester.runAsync(() async {
        await db.database;
      });
      await tester.pumpWidget(
        host(
          AdminWorkScreen(database: db),
        ),
      );
      await waitFor(
        tester,
        () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      await tester.tap(find.text('إضافة عمل إداري'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.text('هذا الحقل مطلوب'), findsNWidgets(2));
      await tester.enterText(find.byType(TextFormField).at(0), 'مهمة ١٢٣');
      await tester.enterText(find.byType(TextFormField).at(1), 'تفاصيل العمل');
      await tester.tap(find.text('حفظ'));
      await waitFor(
        tester,
        () =>
            find.byType(RecordEditorDialog).evaluate().isEmpty &&
            find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      expect(find.text('مهمة ١٢٣', skipOffstage: false), findsOneWidget);
      final original = (await tester.runAsync(
        () => db.queryAll('admin_notes'),
      ))!.single;
      expect(original['title'], 'مهمة 123');
      await tester.tap(find.text('مهمة ١٢٣', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'مهمة ٤٥٦');
      await tester.tap(find.text('حفظ'));
      await waitFor(
        tester,
        () =>
            find.byType(RecordEditorDialog).evaluate().isEmpty &&
            find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      await tester.tap(find.byType(Checkbox));
      await waitFor(
        tester,
        () =>
            find.byType(LinearProgressIndicator).evaluate().isEmpty &&
            tester.widget<Checkbox>(find.byType(Checkbox)).value == true,
      );
      final updated = (await tester.runAsync(() => db.queryAll('admin_notes')))!
          .single;
      expect(updated['created_at'], original['created_at']);
      expect(updated['is_completed'], 1);
      await tester.enterText(find.byType(TextField).first, '٤٥٦');
      await tester.pump(const Duration(milliseconds: 300));
      await waitFor(
        tester,
        () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      expect(find.text('مهمة ٤٥٦', skipOffstage: false), findsOneWidget);
      await tester.tap(find.byTooltip('حذف'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await waitFor(
        tester,
        () =>
            find.byType(AlertDialog).evaluate().isEmpty &&
            find.byType(LinearProgressIndicator).evaluate().isEmpty &&
            find.text('مهمة ٤٥٦').evaluate().isEmpty,
      );
      expect(await tester.runAsync(() => db.queryAll('admin_notes')), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    },
  );

  testWidgets('backup reminder disappears five seconds after it appears', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final provider = SessionProvider(repository: PreviewRepository([]), autoLoad: false);
    await provider.loadSessions();
    await tester.pumpWidget(ChangeNotifierProvider.value(value: provider, child: const MyApp(enableLock: false)));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
    expect(find.text('تذكير بالنسخ الاحتياطي'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('تذكير بالنسخ الاحتياطي'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('تذكير بالنسخ الاحتياطي'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
  });

  testWidgets('backup reminder does not expire while the screen is inactive', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final provider = SessionProvider(repository: PreviewRepository([]), autoLoad: false);
    await provider.loadSessions();
    Widget app(bool enabled) => TickerMode(
      enabled: enabled,
      child: ChangeNotifierProvider.value(value: provider, child: const MyApp(enableLock: false)),
    );
    await tester.pumpWidget(app(false));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(app(true));
    await tester.pump();
    expect(find.text('تذكير بالنسخ الاحتياطي'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('تذكير بالنسخ الاحتياطي'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
  });

  testWidgets('daily schedule identifies official and weekly holidays', (tester) async {
    final provider = SessionProvider(repository: PreviewRepository([]), autoLoad: false);
    provider.setSelectedDate(DateTime(2026, 10, 8));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: provider, child: host(const DailyScheduleScreen())));
    await tester.pumpAndSettle();
    expect(find.text('إجازة رسمية معلنة'), findsOneWidget);
    expect(find.text('عيد القوات المسلحة'), findsOneWidget);
    provider.setSelectedDate(DateTime(2026, 10, 9));
    await tester.pumpAndSettle();
    expect(find.text('عطلة أسبوعية معتادة'), findsOneWidget);
    expect(find.text('يوم العمل الرسمي'), findsNothing);
    provider.setSelectedDate(DateTime(2026, 12, 27));
    await tester.pumpAndSettle();
    expect(find.text('تحقق من الإجازات الرسمية'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
  });

  testWidgets('calendar export sends stable identity and reports skipped events', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('com.ateflaw.agenda/calendar');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'calendars') return [{'id': 9, 'name': 'تقويم تجريبي', 'account': 'test'}];
      if (call.method == 'addEvents') return {'added': 0, 'skipped': 1, 'remembered': true};
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final session = previewSession();
    final provider = SessionProvider(repository: PreviewRepository([session]), autoLoad: false);
    await provider.loadSessions();
    await tester.pumpWidget(ChangeNotifierProvider.value(value: provider, child: host(const DailyScheduleScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة إلى تقويم الجهاز'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('تقويم تجريبي — test'));
    await tester.pumpAndSettle();
    final arguments = calls.last.arguments as Map;
    final event = (arguments['events'] as List).single as Map;
    expect(event['sourceKey'], '${session.id}:${session.createdAt.toIso8601String()}');
    expect(find.textContaining('تخطي ١ جلسة'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Welcome screen animates and opens an unlocked app', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(
        home: AppLock(child: Scaffold(body: Text('welcome-home'))),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الأجندة القضائية'), findsOneWidget);
    expect(find.text('برمجة أ/ محمد عاطف'), findsOneWidget);
    expect(find.byTooltip('GitHub'), findsOneWidget);
    expect(find.byTooltip('LinkedIn'), findsOneWidget);
    final website = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton &&
            widget.tooltip == 'الموقع الإلكتروني',
      ),
    );
    expect(website.onPressed, isNotNull);
    expect(find.text('welcome-home'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('welcome-home'), findsOneWidget);
  });

  testWidgets(
    'App lock hides the navigator until unlocked and locks after backgrounding',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await tester.runAsync(() => PasswordCipher.setLock('1234'));
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => AppLock(child: child!),
          home: const Scaffold(body: Text('private-content')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('private-content'), findsNothing);
      await tester.enterText(find.byType(TextField), 'wrong-password');
      await tester.tap(find.text('فتح الأجندة'));
      await waitFor(
        tester,
        () => find.text('كلمة المرور غير صحيحة.').evaluate().isNotEmpty,
      );
      expect(find.text('private-content'), findsNothing);
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('فتح الأجندة'));
      await waitFor(
        tester,
        () => find.text('private-content').evaluate().isNotEmpty,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('private-content'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('private-content'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      // Hidden/paused suppress frames. Inspect the first visible frame before resume.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('private-content'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('private-content'), findsNothing);
      expect(find.text('فتح الأجندة'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => PasswordCipher.removeLock('1234'));
    },
  );

  test('PDF and calendar exports use Arabic presentation and valid calendar folding', () async {
    final sample = previewSession();
    final bytes = await ScheduleExport.pdf([sample], sample.sessionDate);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    final file = File('build/review/schedule.pdf');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
    final calendar = ScheduleExport.calendar([sample]);
    final content = convert.utf8.decode(calendar);
    expect(content, contains('DTSTART;VALUE=DATE:20261024'));
    expect(content, contains('TRIGGER:-P1D'));
    expect(content.replaceAll('\r\n ', ''), contains('جلسة ١٢٣٤ لسنة ٢٠٢٦'));
    for (final line in content.split('\r\n')) {
      expect(
        Uint8List.fromList(convert.utf8.encode(line)).length,
        lessThanOrEqualTo(75),
      );
    }
  });
}

import 'core/theme/reading_size.dart';
import 'core/utils/agenda_localizations.dart';
import 'core/widgets/app_lock.dart';
import 'core/security/backup_reminder.dart';
import 'features/settings/presentation/screens/settings_screen.dart';

import 'package:agenda/core/widgets/arabic_text.dart';

import 'dart:io' show Platform;
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/app_colors.dart';
import 'features/daily_schedule/presentation/providers/session_provider.dart';
import 'features/daily_schedule/presentation/screens/daily_schedule_screen.dart';
import 'features/powers_of_attorney/presentation/screens/powers_of_attorney_screen.dart';
import 'features/bailiffs/presentation/screens/bailiffs_screen.dart';
import 'features/admin_work/presentation/screens/admin_work_screen.dart';

// إصلاح مشكلة SQLite على الويب
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

Future<void> main() async {
  // تهيئة قاعدة البيانات لجميع المنصات (يجب أن تكون async للويب)
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    // استخدام SQLite Web FFI للويب
    // تجنب مشكلة SharedWorker في وضع التصحيح باستخدام التنفيذ المباشر
    databaseFactory = databaseFactoryFfiWebNoWebWorker;
  } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  // Allows the screenshot build to open straight on the app instead of the
  // lock screen. Off unless the build passes --dart-define=DISABLE_APP_LOCK=true.
  const disableLock = bool.fromEnvironment('DISABLE_APP_LOCK');
  await ReadingSize.load();
  runApp(
    MultiProvider(
      providers: [ChangeNotifierProvider(create: (_) => SessionProvider())],
      child: MyApp(enableLock: !disableLock),
    ),
  );
}

class MyApp extends StatelessWidget {
  final bool enableLock;
  const MyApp({super.key, this.enableLock = true});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'الأجندة القضائية',
      theme: AppTheme.lightTheme,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar', 'EG'),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: ValueListenableBuilder<int>(
          valueListenable: ReadingSize.index,
          child: enableLock ? AppLock(child: child!) : child!,
          builder: (ctx, size, content) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(textScaler: ReadingScaler(
              MediaQuery.textScalerOf(ctx), ReadingSize.factors[size])),
            child: content!,
          ),
        ),
      ),
      supportedLocales: const [Locale('ar', 'EG')],
      localizationsDelegates: const [
        AgendaLocalizationsDelegate(),
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const JudicialAgendaShell(),
    );
  }
}

/// الواجهة الرئيسية الجديدة - تصميم نقي بالإيماءات
class JudicialAgendaShell extends StatefulWidget {
  const JudicialAgendaShell({super.key});

  @override
  State<JudicialAgendaShell> createState() => _JudicialAgendaShellState();
}

class _JudicialAgendaShellState extends State<JudicialAgendaShell> {
  late final PageController _pageController;
  int _currentIndex = 0;
  int _dataGeneration = 0;
  bool _backupNoticeDismissed = false;
  late Future<DateTime?> _lastBackup;
  Timer? _backupNoticeTimer;
  int _backupRequest = 0;

  final List<String> _titles = [
    'الجلسات',
    'التوكيلات',
    'المحضرين',
    'أعمال إدارية',
  ];

  final _rollKey = GlobalKey<DailyScheduleScreenState>();
  late final List<Widget> _screens = [
    DailyScheduleScreen(key: _rollKey, embedded: true),
    const PowersOfAttorneyScreen(),
    const BailiffsScreen(),
    const AdminWorkScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _lastBackup = _loadBackupReminder();
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _backupNoticeTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<DateTime?> _loadBackupReminder() async {
    _backupRequest++;
    _backupNoticeTimer?.cancel();
    _backupNoticeTimer = null;
    return BackupReminder.lastSaved();
  }

  void _navigateToPage(int index) {
    setState(() => _currentIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: const Color(0xfffcfbf8),
      body: SafeArea(
        child: Column(
          children: [
            // شريط العنوان الأنيق
            _buildMinimalistHeader(),
            if (!_backupNoticeDismissed)
              FutureBuilder<DateTime?>(
                future: _lastBackup,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done ||
                      snapshot.hasError ||
                      !BackupReminder.due(snapshot.data, DateTime.now())) {
                    return const SizedBox.shrink();
                  }
                  if (TickerMode.valuesOf(context).enabled && _backupNoticeTimer == null) {
                    final request = _backupRequest;
                    _backupNoticeTimer = Timer(const Duration(seconds: 5), () {
                      if (mounted && request == _backupRequest) {
                        setState(() => _backupNoticeDismissed = true);
                      }
                    });
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Material(
                      color: const Color(0xFFFFF4E1),
                      borderRadius: BorderRadius.circular(10),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.backup_outlined,
                          color: AppColors.secondaryGold,
                        ),
                        title: const ArabicText(
                          'تذكير بالنسخ الاحتياطي',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        subtitle: const ArabicText(
                          'احفظ نسخة مشفرة من الإعدادات.',
                          style: TextStyle(fontSize: 11),
                        ),
                        trailing: IconButton(
                          tooltip: 'إخفاء التذكير',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _backupNoticeTimer?.cancel();
                            setState(() => _backupNoticeDismissed = true);
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            // التنقل بالإيماءات (Swipe)
            Expanded(
              child: PageView(
                key: ValueKey(_dataGeneration),
                controller: _pageController,
                onPageChanged: (index) => setState(() => _currentIndex = index),
                children: _screens
                    .map((screen) => _KeepAlivePage(child: screen))
                    .toList(),
              ),
            ),
            // مؤشر الصفحات السفلي
            _buildPageIndicator(),
          ],
        ),
      ),
    );
  }

  /// الهيدر النقي - بدون أزرار، فقط عنوان ومؤشرات تنقل خفية
  Widget _buildMinimalistHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(children: [
        Row(children: [
          const Expanded(child: Row(children: [Flexible(child: ArabicText('الأجندة القضائية', style: TextStyle(
            fontFamily: 'Amiri', fontSize: 21, height: 1.25,
            fontWeight: FontWeight.bold, color: AppColors.primaryOlive))),
          SizedBox(width: 10),
          Icon(Icons.balance, color: Color(0xff987b2c), size: 23),
          ])),
          IconButton(tooltip: 'الإعدادات', color: AppColors.primaryOlive,
            icon: const Icon(Icons.settings_outlined, size: 22),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SettingsScreen(
                        onRestored: () {
                          if (!mounted) return;
                          context.read<SessionProvider>().loadSessions();
                          if (_pageController.hasClients) {
                            _pageController.jumpToPage(0);
                          }
                          setState(() {
                            _dataGeneration++;
                            _currentIndex = 0;
                          });
                        },
                      ),
                    ),
                  );
                  if (mounted) {
                    setState(() {
                      _lastBackup = _loadBackupReminder();
                      _backupNoticeDismissed = false;
                    });
                  }
                },
              ),
          if (_currentIndex == 0) ...[
            Container(width: 1, height: 18, color: AppColors.secondaryGold),
            RollExportMenu(onSelected: (value) => _rollKey.currentState?.exportRoll(value)),
          ],
        ]),
        Row(children: [
          for (var i = 0; i < _titles.length; i++) ...[
            if (i > 0) Container(width: 1, height: 17, color: const Color(0xffc3c2a8)),
            Expanded(flex: i == 3 ? 12 : 10, child: Semantics(
              selected: _currentIndex == i, button: true,
              child: InkWell(onTap: () => _navigateToPage(i),
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(minHeight: 40),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(
                    width: 2, color: _currentIndex == i ? AppColors.primaryOlive : Colors.transparent))),
                  child: ArabicText(_titles[i], textAlign: TextAlign.center, style: TextStyle(
                    fontSize: 12, height: 1.25, color: AppColors.primaryOlive,
                    fontWeight: _currentIndex == i ? FontWeight.bold : FontWeight.w500)),
                ),
              ),
            )),
          ],
        ]),
      ]),
    );
  }

  /// مؤشر الصفحات السفلي (خط ذهبي رفيع)
  Widget _buildPageIndicator() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Container(
        width: 60,
        height: 2,
        decoration: BoxDecoration(
          color: AppColors.secondaryGold.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(1),
        ),
      ),
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  final Widget child;
  const _KeepAlivePage({required this.child});
  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

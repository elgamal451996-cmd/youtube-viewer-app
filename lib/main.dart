import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// واجهة عربية بسيطة تعرض موقع يوتيوب الرسمي كما هو داخل WebView.
/// لا يتم حظر الإعلانات ولا تعديل محتوى يوتيوب بأي شكل؛
/// الإعلانات تبقى كما يفرضها يوتيوب.
const String kCurrentVersion = '1.0.0';
const int kCurrentBuild = 1;

/// ملف إصدار ثابت في مستودع التطبيق؛ يُفحص يدويًا فقط عند ضغط الزر.
const String kUpdateJsonUrl =
    'https://raw.githubusercontent.com/elgamal451996-cmd/youtube-viewer-app/main/version.json';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const YoutubeViewerApp());
}

class YoutubeViewerApp extends StatelessWidget {
  const YoutubeViewerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'نورين فيديو',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F0F0F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF0000),
          surface: Color(0xFF0F0F0F),
        ),
        useMaterial3: true,
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: YoutubeHomePage(),
      ),
    );
  }
}

class _Tab {
  const _Tab(this.label, this.icon, this.url);
  final String label;
  final IconData icon;
  final String url;
}

const List<_Tab> _tabs = <_Tab>[
  _Tab('الرئيسية', Icons.home, 'https://m.youtube.com/?hl=ar'),
  _Tab('بحث', Icons.search, 'https://m.youtube.com/results?search_query=&hl=ar'),
  _Tab('اشتراكات', Icons.subscriptions,
      'https://m.youtube.com/feed/subscriptions?hl=ar'),
  _Tab('المكتبة', Icons.video_library, 'https://m.youtube.com/feed/library?hl=ar'),
];

class YoutubeHomePage extends StatefulWidget {
  const YoutubeHomePage({super.key});

  @override
  State<YoutubeHomePage> createState() => _YoutubeHomePageState();
}

class _YoutubeHomePageState extends State<YoutubeHomePage> {
  late final WebViewController _controller;
  int _tabIndex = 0;
  int _progress = 0;
  bool _loading = true;
  bool _hasError = false;

  // ملء الشاشة للفيديو (HTML5 custom view على أندرويد).
  Widget? _fullscreenWidget;
  VoidCallback? _exitFullscreen;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0F0F0F))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            if (!mounted) return;
            setState(() {
              _progress = progress;
              _loading = progress < 100;
            });
          },
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _loading = true;
              _hasError = false;
            });
          },
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _loading = false);
          },
          onWebResourceError: (WebResourceError error) {
            // نعرض رسالة انقطاع النت فقط عند فشل تحميل الصفحة الرئيسية،
            // لا عند فشل مورد فرعي (صورة/إعلان) داخل الصفحة.
            if (error.isForMainFrame ?? false) {
              if (!mounted) return;
              setState(() {
                _hasError = true;
                _loading = false;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_tabs[0].url));

    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
      platform.setCustomWidgetCallbacks(
        onShowCustomWidget: (Widget widget, VoidCallback onHidden) {
          if (!mounted) return;
          setState(() {
            _fullscreenWidget = widget;
            _exitFullscreen = onHidden;
          });
          SystemChrome.setEnabledSystemUIMode(
            SystemUiMode.immersiveSticky,
          );
          SystemChrome.setPreferredOrientations(<DeviceOrientation>[
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        },
        onHideCustomWidget: () {
          if (!mounted) return;
          setState(() {
            _fullscreenWidget = null;
            _exitFullscreen = null;
          });
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
          SystemChrome.setPreferredOrientations(<DeviceOrientation>[
            DeviceOrientation.portraitUp,
          ]);
        },
      );
    }
  }

  void _openTab(int index) {
    setState(() {
      _tabIndex = index;
      _hasError = false;
      _loading = true;
    });
    _controller.loadRequest(Uri.parse(_tabs[index].url));
  }

  Future<void> _handleBack() async {
    if (_fullscreenWidget != null) {
      _exitFullscreen?.call();
      return;
    }
    if (await _controller.canGoBack()) {
      await _controller.goBack();
    } else if (mounted) {
      await SystemNavigator.pop();
    }
  }


  static const MethodChannel _installer =
      MethodChannel('youtube_viewer/installer');

  /// فحص يدوي فقط — لا يُستدعى أبدًا تلقائيًا عند فتح التطبيق.
  Future<void> _checkForUpdates() async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          content: Row(
            children: <Widget>[
              CircularProgressIndicator(color: Color(0xFFFF0000)),
              SizedBox(width: 16),
              Text('جاري التحقق من التحديثات...'),
            ],
          ),
        ),
      ),
    );
    Map<String, dynamic>? info;
    try {
      final HttpClient client = HttpClient();
      final HttpClientRequest request =
          await client.getUrl(Uri.parse(kUpdateJsonUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'YoutubeViewer/1.0');
      final HttpClientResponse response = await request.close();
      final String body = await response.transform(utf8.decoder).join();
      client.close();
      if (response.statusCode == 200) {
        info = jsonDecode(body) as Map<String, dynamic>;
      }
    } catch (_) {
      info = null;
    }
    if (!mounted) return;
    Navigator.of(context).pop(); // إغلاق حوار التحقق
    if (info == null) {
      _showArabicMessage('تعذّر التحقق من التحديثات',
          'تأكد من اتصالك بالإنترنت ثم حاول مرة أخرى.');
      return;
    }
    final int remoteBuild = (info['buildNumber'] as num?)?.toInt() ?? 0;
    final String remoteVersion = '${info['version'] ?? ''}';
    if (remoteBuild <= kCurrentBuild) {
      _showArabicMessage('لا يوجد تحديث جديد',
          'أنت على أحدث إصدار ($kCurrentVersion).');
      return;
    }
    final String notes = '${info['notesAr'] ?? ''}';
    final String apkUrl = '${info['apkUrl'] ?? ''}';
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تحديث جديد: $remoteVersion'),
          content: Text(notes.isEmpty ? 'يوجد إصدار أحدث متاح.' : notes),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('لاحقًا'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('تحديث الآن'),
            ),
          ],
        ),
      ),
    );
    if (go == true && apkUrl.isNotEmpty && mounted) {
      await _downloadAndInstall(apkUrl);
    }
  }

  Future<void> _downloadAndInstall(String apkUrl) async {
    double progress = 0;
    bool cancelled = false;
    StateSetter? setDialogState;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (BuildContext dialogContext, StateSetter setState) {
            setDialogState = setState;
            return AlertDialog(
              title: const Text('جاري تنزيل التحديث'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    color: const Color(0xFFFF0000),
                  ),
                  const SizedBox(height: 12),
                  Text('${(progress * 100).toStringAsFixed(0)}٪'),
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () {
                    cancelled = true;
                    Navigator.of(dialogContext).pop();
                  },
                  child: const Text('إلغاء'),
                ),
              ],
            );
          },
        ),
      ),
    );
    try {
      final HttpClient client = HttpClient();
      final HttpClientRequest request =
          await client.getUrl(Uri.parse(apkUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'YoutubeViewer/1.0');
      final HttpClientResponse response = await request.close();
      if (response.statusCode != 200) {
        throw const HttpException('download failed');
      }
      final File file =
          File('${Directory.systemTemp.path}/youtube_viewer_update.apk');
      final IOSink sink = file.openWrite();
      int received = 0;
      final int total = response.contentLength;
      await for (final List<int> chunk in response) {
        if (cancelled) break;
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          progress = received / total;
          setDialogState?.call(() {});
        }
      }
      await sink.close();
      client.close();
      if (cancelled || !mounted) return;
      Navigator.of(context).pop(); // إغلاق حوار التنزيل
      await _explainAndInstall(file.path);
    } catch (_) {
      if (!mounted || cancelled) return;
      Navigator.of(context).pop();
      _showArabicMessage(
          'فشل التنزيل', 'تعذّر تنزيل التحديث. حاول مرة أخرى لاحقًا.');
    }
  }

  Future<void> _explainAndInstall(String apkPath) async {
    bool canInstall = true;
    try {
      canInstall =
          await _installer.invokeMethod<bool>('canInstall') ?? true;
    } catch (_) {
      canInstall = true;
    }
    if (!mounted) return;
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تثبيت التحديث'),
          content: Text(canInstall
              ? 'اكتمل التنزيل. سيُفتح مثبّت أندرويد الآن، اضغط «تثبيت» لإكمال التحديث.'
              : 'اكتمل التنزيل. لتثبيت التحديث يحتاج أندرويد إذن «تثبيت التطبيقات» لهذا التطبيق: '
                  'سنفتح الإعدادات، فعّل «السماح بالتثبيت من هذا المصدر»، ثم ارجع واضغط «التحقق من التحديثات» مرة أخرى.'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('لاحقًا'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(canInstall ? 'تثبيت الآن' : 'فتح الإعدادات'),
            ),
          ],
        ),
      ),
    );
    if (go != true) return;
    try {
      if (canInstall) {
        await _installer
            .invokeMethod<void>('installApk', <String, String>{'path': apkPath});
      } else {
        await _installer.invokeMethod<void>('openInstallSettings');
      }
    } catch (_) {
      if (mounted) {
        _showArabicMessage(
            'تعذّر فتح المثبّت', 'حاول مرة أخرى من زر «التحقق من التحديثات».');
      }
    }
  }

  void _showArabicMessage(String title, String message) {
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('حسنًا'),
            ),
          ],
        ),
      ),
    );
  }

  void _showTranslationHelp() {
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('الترجمة التلقائية للعربية'),
          content: const Text(
            'الواجهة مضبوطة على العربية (hl=ar). لتفعيل ترجمة الفيديو:\n\n'
            '1) افتح الفيديو.\n'
            '2) اضغط زر CC (الترجمة) أو الترس ⚙ في المشغل.\n'
            '3) اختر «الترجمة» ثم «ترجمة تلقائية».\n'
            '4) اختر «العربية».\n\n'
            'ملحوظة: الترجمة تعتمد على يوتيوب نفسه؛ تتوفر فقط إذا كان '
            'للفيديو ترجمة أو صوت واضح يتعرف عليه يوتيوب، وليست مضمونة '
            'لكل فيديو أو لغة.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('حسنًا'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool fullscreen = _fullscreenWidget != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        body: SafeArea(
          top: !fullscreen,
          bottom: false,
          child: Stack(
            children: <Widget>[
              Positioned.fill(child: WebViewWidget(controller: _controller)),
              if (_loading && !_hasError)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    value: _progress > 0 ? _progress / 100 : null,
                    color: const Color(0xFFFF0000),
                    backgroundColor: Colors.white12,
                  ),
                ),
              if (_loading && !_hasError && _progress < 30)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Color(0xFF0F0F0F),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.play_circle_fill,
                              color: Color(0xFFFF0000), size: 72),
                          SizedBox(height: 16),
                          CircularProgressIndicator(
                              color: Color(0xFFFF0000)),
                          SizedBox(height: 16),
                          Text('جاري تحميل يوتيوب...',
                              style: TextStyle(fontSize: 17)),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_hasError)
                Positioned.fill(
                  child: ColoredBox(
                    color: const Color(0xFF0F0F0F),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(Icons.wifi_off,
                                size: 64, color: Colors.white70),
                            const SizedBox(height: 16),
                            const Text(
                              'لا يوجد اتصال بالإنترنت',
                              style: TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'تأكد من اتصالك بالنت ثم حاول مرة أخرى.',
                              style: TextStyle(color: Colors.white70),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              onPressed: () => _openTab(_tabIndex),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (fullscreen)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: _fullscreenWidget!,
                  ),
                ),
            ],
          ),
        ),
        floatingActionButton: fullscreen
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FloatingActionButton.small(
                    heroTag: 'update',
                    onPressed: _checkForUpdates,
                    tooltip: 'التحقق من التحديثات',
                    backgroundColor: const Color(0xFF272727),
                    foregroundColor: Colors.white,
                    child: const Icon(Icons.system_update),
                  ),
                  const SizedBox(height: 10),
                  FloatingActionButton.small(
                    heroTag: 'cc',
                    onPressed: _showTranslationHelp,
                    tooltip: 'الترجمة العربية',
                    backgroundColor: const Color(0xFF272727),
                    foregroundColor: Colors.white,
                    child: const Icon(Icons.closed_caption),
                  ),
                ],
              ),
        bottomNavigationBar: fullscreen
            ? null
            : NavigationBar(
                selectedIndex: _tabIndex,
                onDestinationSelected: _openTab,
                backgroundColor: const Color(0xFF0F0F0F),
                indicatorColor: const Color(0xFF272727),
                destinations: _tabs
                    .map(
                      (_Tab tab) => NavigationDestination(
                        icon: Icon(tab.icon),
                        label: tab.label,
                      ),
                    )
                    .toList(),
              ),
      ),
    );
  }
}

// QA ekran görüntüleri (yalnız "shots" işinde): her tür, 5. bölüm, açılış +
// birkaç saniye sonra; tr telefon, ar telefon (RTL), ja tablet.
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/studio_look.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:ozgun_motoru/ozgun_motoru.dart';

Future<void> _fonts() async {
  Future<void> load(String family, Iterable<File> files) async {
    final l = FontLoader(family);
    var n = 0;
    for (final f in files) {
      if (!f.existsSync()) continue;
      l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      n++;
    }
    if (n > 0) await l.load();
  }

  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final mf = Directory('${artifacts.path}/material_fonts');
  if (mf.existsSync()) {
    final all = mf.listSync().whereType<File>().toList();
    await load('Roboto', all.where((f) => f.path.contains('Roboto-') && f.path.endsWith('.ttf')));
    await load('MaterialIcons', all.where((f) => f.path.contains('MaterialIcons')));
  }
  const noto = '/usr/share/fonts/truetype/noto';
  await load('Noto Naskh Arabic', [File('$noto/NotoNaskhArabic-Regular.ttf'), File('$noto/NotoNaskhArabic-Bold.ttf')]);
  await load('Noto Sans CJK JP', [File('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'), File('/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc')]);
  await load('Noto Color Emoji', [File('$noto/NotoColorEmoji.ttf')]);
}

final _shotKey = GlobalKey();

PlayContext _ctx(GeneratedLevel gl, String lang) => PlayContext(
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D), Color(0xFF4F9A6E)],
      background: const [Color(0xFF203040), Color(0xFF304050)],
      colorBlind: false,
      reducedMotion: false,
      leftHanded: false,
      lang: lang,
      t: (k, [p = const {}]) => k,
      finish: (_) {},
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
    );

Widget _host(Widget child, String lang) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        fontFamily: lang == 'ar' ? 'Noto Naskh Arabic' : (lang == 'ja' ? 'Noto Sans CJK JP' : 'Roboto'),
        textTheme: const TextTheme().apply(fontFamilyFallback: const ['Noto Color Emoji', 'Noto Sans CJK JP', 'Noto Naskh Arabic', 'Roboto']),
        extensions: [StudioLook.fromSeed(const Color(0xFF3A86C8))],
      ),
      builder: (context, ch) => DefaultTextStyle.merge(
        style: const TextStyle(fontFamilyFallback: ['Noto Color Emoji', 'Noto Sans CJK JP', 'Noto Naskh Arabic', 'Roboto']),
        child: ch!,
      ),
      home: RepaintBoundary(
        key: _shotKey,
        child: Scaffold(
          backgroundColor: const Color(0xFF1A2348),
          body: SafeArea(
            child: Directionality(textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: child),
          ),
        ),
      ),
    );

Future<void> _shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 50));
  await t.runAsync(() async {
    final b = _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/shots').createSync(recursive: true);
    File('build/shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _fonts();
  });
  setUp(() {
    
  });
  const views = [('tr', Size(393, 852), 'tel'), ('ar', Size(393, 852), 'tel'), ('ja', Size(1280, 800), 'tab')];
  final only = (Platform.environment['SHOTS_ONLY'] ?? '').split(',').where((s) => s.isNotEmpty).toSet();
  for (final e in kOzgunKinds.entries) {
    if (only.isNotEmpty && !only.contains(e.key)) continue;
    for (final v in views) {
      testWidgets('shot ${e.key} ${v.$1} ${v.$3}', (tester) async {
        tester.view.physicalSize = v.$2;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final rules = ozgunRulesFor('oyun-test-${e.key}', e.key);
        final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
        final gl = rules.build(planner.spec(5));
        await tester.pumpWidget(_host(OzgunStage(ctx: _ctx(gl, v.$1), rules: rules), v.$1));
        for (var i = 0; i < 25; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        tester.takeException();
        await _shot(tester, '${e.key}_${v.$1}_${v.$3}');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 12));
      });
    }
  }
}

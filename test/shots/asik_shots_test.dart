// Aşık Oyunu ekran görüntüleri (yalnız SHOTS=true ile; CI'da elle çalıştırma).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/studio_ui.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:ozgun_motoru/ozgun_motoru.dart';
import 'package:ozgun_motoru/src/kinds/asik_logic.dart';

const _on = bool.fromEnvironment('SHOTS');

Future<void> _fonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return;
  final files = dir.listSync().whereType<File>().toList();
  final roboto = FontLoader('Roboto');
  for (final f in files.where((f) => f.path.contains('Roboto') && f.path.endsWith('.ttf'))) {
    roboto.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
  }
  await roboto.load();
  // Tuvale yazılan metinler (TextPainter, aile belirtilmemiş) test motorunun
  // varsayılan ailesini kullanır: onu da gerçek yazı tipiyle doldur.
  for (final fam in const ['FlutterTest', 'Ahem']) {
    final l = FontLoader(fam);
    for (final f in files.where((f) => f.path.contains('Roboto-Regular') || f.path.contains('Roboto-Bold'))) {
      l.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
    }
    await l.load();
  }
  // Arapça (RTL) ve CJK görüntüleri için sistem Noto yazı tipleri (CI'da kurulur).
  const extra = {
    'NotoArabic': '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
    'NotoCJK': '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
  };
  for (final e in extra.entries) {
    final f = File(e.value);
    if (!f.existsSync()) continue;
    for (final fam in [e.key, 'FlutterTest', 'Roboto']) {
      final l = FontLoader(fam)..addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
      await l.load();
    }
  }
  final icons = FontLoader('MaterialIcons');
  for (final f in files.where((f) => f.path.contains('MaterialIcons'))) {
    icons.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
  }
  await icons.load();
}


PlayContext _ctx(GeneratedLevel gl, String lang) => PlayContext(
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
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

final _key = GlobalKey();

Widget _host(Widget child, String lang) => RepaintBoundary(
      key: _key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            colorSchemeSeed: const Color(0xFF8A5A36),
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['NotoArabic', 'NotoCJK'],
            extensions: [StudioLook.fromSeed(const Color(0xFF8A5A36))]),
        // Merkezin oyun ekranı gibi koyu zemin (studio-core play.dart: StudioLook.base).
        home: Scaffold(
          backgroundColor: StudioLook.fromSeed(const Color(0xFF8A5A36)).base,
          body: SafeArea(child: Directionality(textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: child)),
        ),
      ),
    );

Future<void> _snap(WidgetTester t, String name) async {
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('build/shots/$name.png')..createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  if (!_on) return;
  for (final lang in const ['tr', 'ar', 'ja']) {
    testWidgets('shots asik $lang', (t) async {
      await _fonts();
      final sizes = lang == 'tr' ? const [('p', Size(393, 852)), ('t', Size(1280, 800))] : const [('p', Size(393, 852))];
      for (final dev in sizes) {
        t.view.physicalSize = dev.$2;
        t.view.devicePixelRatio = 1;
        for (final lv in lang == 'tr' && dev.$1 == 'p' ? const [1, 5, 10] : const [5]) {
          final rules = ozgunRulesFor('oyun-asik-oyunu', 'asik');
          final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(lv));
          await t.pumpWidget(_host(OzgunStage(ctx: _ctx(gl, lang), rules: rules), lang));
          await t.pump(const Duration(milliseconds: 300));
          final tag = 'asik_${lang}_L${lv}_${dev.$1}';
          await _snap(t, '${tag}_0acilis');
          final canvas = find.byType(GestureDetector).last;
          final r = t.getRect(canvas);
          final k = (r.width / kAsikW) < (r.height / kAsikH) ? r.width / kAsikW : r.height / kAsikH;
          final origin = r.center - Offset(kAsikW * k / 2, kAsikH * k / 2);
          final start = origin + const Offset(AsikSim.startX, AsikSim.startY) * k;
          // Nişan: sapan gerilmiş, nişan noktaları görünür.
          final g = await t.startGesture(start);
          await g.moveBy(Offset(0, 10 * k));
          await g.moveBy(Offset(3 * k, 18 * k));
          await t.pump(const Duration(milliseconds: 50));
          await _snap(t, '${tag}_1nisan');
          await g.up();
          await t.pump(const Duration(milliseconds: 16));
          for (var f = 0; f < 12; f++) {
            await t.pump(const Duration(milliseconds: 16));
          }
          await _snap(t, '${tag}_2ucus');
          for (var f = 0; f < 400; f++) {
            await t.pump(const Duration(milliseconds: 16));
          }
          await _snap(t, '${tag}_3sonra');
          // Bölüm sonuna kadar birkaç atış daha.
          for (var n = 0; n < 12; n++) {
            final h = await t.startGesture(start);
            await h.moveBy(Offset(0, 10 * k));
            await h.moveBy(Offset((n % 5 - 2) * 2.0 * k, 16 * k));
            await h.up();
            for (var f = 0; f < 400; f++) {
              await t.pump(const Duration(milliseconds: 16));
            }
          }
          await t.pump(const Duration(milliseconds: 300));
          await _snap(t, '${tag}_4son');
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 2));
        }
      }
      t.view.reset();
    }, timeout: const Timeout(Duration(minutes: 8)));
  }
}

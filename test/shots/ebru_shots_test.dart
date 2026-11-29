// Ebru Sanatı ekran görüntüleri (yalnız SHOTS=true ile; CI'da elle çalıştırma).
import 'dart:io';
import 'dart:math' as math;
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
import 'package:ozgun_motoru/src/kinds/ebru2.dart';
import 'package:ozgun_motoru/src/kinds/ebru2_logic.dart';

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
            colorSchemeSeed: const Color(0xFF2E5E8C),
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['NotoArabic', 'NotoCJK'],
            extensions: [StudioLook.fromSeed(const Color(0xFF2E5E8C))]),
        home: Scaffold(
          body: DecoratedBox(
            decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1B2347), Color(0xFF2B3C78)])),
            child: SafeArea(child: Directionality(textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: child)),
          ),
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

Future<void> _play(WidgetTester t, EbruLesson l, int upto) async {
  final box = t.getRect(find.byKey(const ValueKey('ebru-tray')));
  final k = [box.width / kTrayW, box.height / kTrayH].reduce((a, b) => a < b ? a : b);
  final o = box.center - Offset(kTrayW * k / 2, kTrayH * k / 2);
  Offset at(double x, double y) => o + Offset(x * k, y * k);
  for (final s in l.steps.take(upto)) {
    final g = s.lead;
    if (s.kind == EStep.serp || s.kind == EStep.damla) {
      await t.tapAt(at(g.x, g.y));
    } else if (s.kind == EStep.girdap) {
      final gest = await t.startGesture(at(g.x + 6, g.y));
      final sgn = g.a[2] >= 0 ? 1.0 : -1.0;
      for (var i = 1; i <= 16; i++) {
        final a = sgn * i * 0.4;
        await gest.moveTo(at(g.x + 6 * math.cos(a), g.y + 6 * math.sin(a)));
        await t.pump(const Duration(milliseconds: 16));
      }
      await gest.up();
    } else {
      final px = s.kind == EStep.cubuk ? g.x : kTrayW / 2, py = s.kind == EStep.cubuk ? g.y : kTrayH / 2;
      final a = at(px - g.a[2] * 25, py - g.a[3] * 25), b = at(px + g.a[2] * 25, py + g.a[3] * 25);
      final gest = await t.startGesture(a);
      for (var i = 1; i <= 10; i++) {
        await gest.moveTo(Offset.lerp(a, b, i / 10)!);
        await t.pump(const Duration(milliseconds: 16));
      }
      await gest.up();
    }
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }
}

void main() {
  if (!_on) return;
  for (final lang in const ['tr', 'ar', 'ja']) {
    testWidgets('shots ebru $lang', (t) async {
      await _fonts();
      ebruShare = (png, text) async {};
      final sizes = lang == 'tr' ? const [('p', Size(393, 852)), ('t', Size(1280, 800))] : const [('p', Size(393, 852))];
      final levels = lang == 'tr' ? const [1, 5, 10] : const [5];
      for (final dev in sizes) {
        t.view.physicalSize = dev.$2;
        t.view.devicePixelRatio = 1;
        for (final lv in dev.$1 == 't' ? const [10] : levels) {
          final rules = ozgunRulesFor('oyun-ebru-sanati', 'ebru-sanati');
          final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(lv));
          final l = (gl.puzzle.puzzle as EbruSanatiPuzzle).lesson;
          await t.pumpWidget(_host(OzgunStage(ctx: _ctx(gl, lang), rules: rules), lang));
          await t.pump(const Duration(milliseconds: 300));
          final tag = 'ebru-sanati_${lang}_L${lv}_${dev.$1}';
          await _snap(t, '${tag}_0giris');
          final half = (l.steps.length * 0.6).round();
          await _play(t, l, half);
          await _snap(t, '${tag}_1ara');
          await _play(t, EbruLesson(l.style, l.ground, l.inks, l.steps.sublist(half), l.tol, l.angTol), l.steps.length - half);
          await t.pump(const Duration(milliseconds: 300));
          await _snap(t, '${tag}_2bitti');
          if (lv == 5 || dev.$1 == 't') {
            await t.tap(find.byKey(const ValueKey('es_mode')));
            await t.pump();
            final box = t.getRect(find.byKey(const ValueKey('ebru-tray')));
            await t.tap(find.byKey(const ValueKey('tool4')));
            await t.pump();
            await t.dragFrom(box.centerLeft + const Offset(8, 0), Offset(box.width * 0.8, 0));
            for (var i = 0; i < 30; i++) {
              await t.pump(const Duration(milliseconds: 16));
            }
            await t.tap(find.byKey(const ValueKey('tool0')));
            await t.tap(find.byKey(const ValueKey('ink1')));
            await t.tapAt(box.center);
            for (var i = 0; i < 30; i++) {
              await t.pump(const Duration(milliseconds: 16));
            }
            await _snap(t, '${tag}_3serbest');
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 1));
        }
      }
      t.view.reset();
    }, timeout: const Timeout(Duration(minutes: 8)));
  }
}

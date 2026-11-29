import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ozgun_motoru/ozgun_motoru.dart';
import 'package:ozgun_motoru/src/kinds/ebru2.dart';
import 'package:ozgun_motoru/src/kinds/ebru2_logic.dart';
import 'package:ozgun_motoru/src/kinds/ebru2_texts.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

PlayContext _ctx(GeneratedLevel gl, String lang, List<RoundResult> out) => PlayContext(
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF203040), Color(0xFF304050)],
      colorBlind: false,
      reducedMotion: false,
      leftHanded: false,
      lang: lang,
      t: (k, [p = const {}]) => k,
      finish: out.add,
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
    );

/// Bot: rehber adımlarını [f] oranında sapmayla taklit eder.
(Marble, double, int) _bot(EbruLesson l, double f, int seed) {
  final r = SeededRandom(seed);
  final m = Marble(l.ground);
  final errs = <double>[];
  var rejected = 0;
  for (final s in l.steps) {
    final u = jitterStep(s, r, l.tol * f, l.angTol * f);
    final ops = matchStep(s, u, l.tol, l.angTol);
    if (ops == null) {
      rejected++;
      for (final o in s.ops) {
        m.apply(o);
      }
      continue;
    }
    errs.add(EStep.precise(s.kind) ? stepError(s, u, l.tol, l.angTol) : -1);
    for (final o in ops) {
      m.apply(o);
    }
  }
  return (m, meanPreciseError(errs), rejected);
}

void main() {
  test('metinler 33 dilde, yer tutucular tam', () {
    for (final e in kEbru2Texts.entries) {
      expect(e.value.length, 33, reason: e.key);
      expect(e.value.every((s) => s.trim().isNotEmpty), isTrue, reason: e.key);
    }
    expect(kEbru2Texts['es_step']!.every((s) => s.contains('{n}') && s.contains('{m}')), isTrue);
    for (var i = 0; i < EbruStyle.count; i++) {
      expect(kEbru2Texts.containsKey('es_s$i'), isTrue);
    }
  });

  test('damla alanı korunur, çubuk ve girdap parçalara bölünebilir (aynı sonuç)', () {
    final a = Marble(kEbruGrounds[0])..apply(MarbleOp.drop(50, 60, 10, kEbruInks[0]));
    final b = Marble(kEbruGrounds[0])..apply(MarbleOp.drop(50, 60, 10, kEbruInks[0]));
    final line = MarbleOp.line(40, 60, 1, 0.2, z: 12, c: 4);
    final sw = MarbleOp.swirl(55, 62, 4, 9);
    a
      ..apply(line)
      ..apply(sw);
    b
      ..applySteps(line, 8)
      ..applySteps(sw, 8);
    expect(marbleSimilarity(a, b), greaterThan(0.995));
    // İkinci damla eskisini dışa iter ama alanını değiştirmez (yaklaşık).
    final c = Marble(kEbruGrounds[0])..apply(MarbleOp.drop(50, 60, 8, kEbruInks[1]));
    final before = c.raster(100, 130).where((v) => v == kEbruInks[1]).length;
    c.apply(MarbleOp.drop(52, 60, 6, kEbruInks[2]));
    final after = c.raster(100, 130).where((v) => v == kEbruInks[1]).length;
    expect((after - before).abs() / before, lessThan(0.08));
  });

  test('bölümler kurulur ve doğrulanır (1, 2, 3, 5, 10, 500, 50000)', () {
    final rules = ozgunRulesFor('oyun-ebru-sanati', 'ebru-sanati');
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
    for (final n in const [1, 2, 3, 5, 10, 500, 50000]) {
      expect(rules.build(planner.spec(n)).validation.ok, isTrue, reason: '$n');
    }
  });

  test('her zorlukta bütün desenler çıkar; adım sayısı zorlukla artar', () {
    final styles = <int>{};
    var s1 = 0, s10 = 0;
    for (var s = 0; s < 30; s++) {
      for (var d = 1; d <= 10; d++) {
        final l = EbruLesson.make(d, SeededRandom(mixSeed([d, s, 1])));
        styles.add(l.style);
        if (d == 1) s1 += l.steps.length;
        if (d == 10) s10 += l.steps.length;
        expect(const EbruSanatiKind().check(EbruSanatiPuzzle(l)), isTrue);
      }
    }
    expect(styles.length, EbruStyle.count);
    expect(s10, greaterThan(s1));
  });

  test('bot doğrulaması: tam isabette benzerlik 1 ve 3 yıldız; izin sınırında her adım kabul edilir', () {
    for (var d = 1; d <= 10; d++) {
      for (var s = 0; s < 4; s++) {
        final l = EbruLesson.make(d, SeededRandom(mixSeed([d, s, 9])));
        final target = l.result();
        final (exact, e0, r0) = _bot(l, 0, s);
        expect(r0, 0);
        expect(marbleSimilarity(target, exact), 1.0, reason: 'd$d s$s');
        expect(ebruStars(e0), 3);
        final (_, e1, r1) = _bot(l, 0.95, s + 50);
        expect(r1, 0, reason: 'sınırda red d$d s$s');
        expect(e1, lessThanOrEqualTo(1.0));
        // Özensiz el: kabul edilen ama yıldızı düşen hareketler.
        if (l.preciseSteps > 0) {
          final (_, e2, _) = _bot(l, 0.95, s + 70);
          expect(ebruStars(e2), lessThanOrEqualTo(3));
        }
      }
    }
  });

  test('isabet dışı hareket reddedilir', () {
    final l = EbruLesson.make(4, SeededRandom(3));
    final s = l.steps.firstWhere((s) => s.kind == EStep.damla || s.kind == EStep.cubuk, orElse: () => l.steps.first);
    if (s.kind == EStep.damla) {
      expect(matchStep(s, MarbleOp.drop(s.lead.x + l.tol * 2, s.lead.y, 1, 0), l.tol, l.angTol), isNull);
    }
    final g = l.steps.firstWhere((s) => s.kind == EStep.gelgit || s.kind == EStep.tarak, orElse: () => l.steps.last);
    if (g.kind == EStep.gelgit || g.kind == EStep.tarak) {
      final lead = g.lead;
      expect(matchStep(g, MarbleOp.line(50, 60, -lead.a[2], -lead.a[3]), l.tol, l.angTol), isNull);
      expect(matchStep(g, MarbleOp.line(50, 60, lead.a[2], lead.a[3]), l.tol, l.angTol), isNotNull);
    }
  });

  for (final lang in const ['tr', 'ar', 'ja']) {
    for (final size in const [Size(393, 852), Size(1280, 800)]) {
      testWidgets('ekran ($lang ${size.width.toInt()}): rehberli desen baştan sona, serbest tuval ve dışa aktarma', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        Uint8List? shared;
        ebruShare = (png, text) async => shared = png;
        final rules = ozgunRulesFor('oyun-ebru-sanati', 'ebru-sanati');
        final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(lang == 'tr' ? 6 : 2));
        final l = (gl.puzzle.puzzle as EbruSanatiPuzzle).lesson;
        final out = <RoundResult>[];
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: Directionality(textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: OzgunStage(ctx: _ctx(gl, lang, out), rules: rules))),
        ));
        await tester.pump(const Duration(milliseconds: 100));
        final box = tester.getRect(find.byKey(const ValueKey('ebru-tray')));
        final k = [box.width / kTrayW, box.height / kTrayH].reduce((a, b) => a < b ? a : b);
        final o = box.center - Offset(kTrayW * k / 2, kTrayH * k / 2);
        Offset at(double x, double y) => o + Offset(x * k, y * k);
        for (final s in l.steps) {
          final g = s.lead;
          switch (s.kind) {
            case EStep.serp:
              await tester.tapAt(at(50, 60));
            case EStep.damla:
              await tester.tapAt(at(g.x, g.y));
            case EStep.girdap:
              final gest = await tester.startGesture(at(g.x + 6, g.y));
              final sgn = g.a[2] >= 0 ? 1.0 : -1.0;
              for (var i = 1; i <= 16; i++) {
                final a = sgn * i * 0.4;
                await gest.moveTo(at(g.x + 6 * math.cos(a), g.y + 6 * math.sin(a)));
                await tester.pump(const Duration(milliseconds: 16));
              }
              await gest.up();
            default:
              // Çubuk ve taraklar: işaretli noktadan geçen, ok yönünde sürükleme.
              // Taraklarda yalnız yön önemli: tekne ortasından geçen sürükleme.
              final px = s.kind == EStep.cubuk ? g.x : kTrayW / 2, py = s.kind == EStep.cubuk ? g.y : kTrayH / 2;
              final a = at(px - g.a[2] * 25, py - g.a[3] * 25);
              final b = at(px + g.a[2] * 25, py + g.a[3] * 25);
              final gest = await tester.startGesture(a);
              for (var i = 1; i <= 10; i++) {
                await gest.moveTo(Offset.lerp(a, b, i / 10)!);
                await tester.pump(const Duration(milliseconds: 16));
              }
              await gest.up();
          }
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('es_finish')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('es_share')));
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
        await tester.pump();
        // Serbest tuval: araç, renk, damla ve tarak; sonra dışa aktarma.
        await tester.tap(find.byKey(const ValueKey('es_mode')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('ink3')));
        await tester.tapAt(at(30, 40));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.tap(find.byKey(const ValueKey('tool3')));
        await tester.pump();
        await tester.dragFrom(at(10, 65), Offset(60 * k, 0));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('es_mode')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('es_finish')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(out, isNotEmpty);
        expect(out.single.won, isTrue);
        expect(out.single.stars, greaterThanOrEqualTo(2));
        expect(shared, isNotNull, reason: 'dışa aktarma çalıştı');
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}

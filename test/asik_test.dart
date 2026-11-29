import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ozgun_motoru/ozgun_motoru.dart';
import 'package:ozgun_motoru/src/kinds/asik.dart';
import 'package:ozgun_motoru/src/kinds/asik_logic.dart';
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

void main() {
  test('metinler 33 dilde', () {
    for (final e in kAsikTexts.entries) {
      expect(e.value.length, 33, reason: e.key);
    }
    expect(kAsikTexts['as_goal']!.every((s) => s.contains('{n}')), isTrue);
  });

  test('bölümler kurulur; zorluk arttıkça aşık artar, engel gelir', () {
    final rules = ozgunRulesFor('oyun-asik-oyunu', 'asik');
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
    for (final n in const [1, 2, 3, 5, 10, 500, 50000]) {
      expect(rules.build(planner.spec(n)).validation.ok, isTrue, reason: '$n');
    }
    final a = AsikLevel.make(1, SeededRandom(1)), b = AsikLevel.make(10, SeededRandom(1));
    expect(b.bones.length, greaterThan(a.bones.length));
    expect(a.stones, isEmpty);
    expect(b.stones, isNotEmpty);
  });

  test('fizik: düz atış ortadaki aşığa çarpar ve onu iter; aynı atış aynı sonucu verir', () {
    final lv = AsikLevel.make(2, SeededRandom(4));
    final s1 = AsikSim(lv)..fling(0, -1);
    final s2 = AsikSim(lv)..fling(0, -1);
    s1.settle();
    s2.settle();
    expect(s1.busy, isFalse);
    final moved = [for (var i = 0; i < lv.bones.length; i++) (s1.bones[i].x - lv.bones[i].$1).abs() + (s1.bones[i].y - lv.bones[i].$2).abs() > 0.5];
    expect(moved.contains(true), isTrue);
    expect([for (final b in s1.bones) b.x.toStringAsFixed(4)], [for (final b in s2.bones) b.x.toStringAsFixed(4)]);
    expect(s1.won, s2.won);
  });

  test('çözülebilirlik: açı-güç taramalı oyuncu 1, 3, 5, 7 ve 10. zorlukta hedefe ulaşır', () {
    for (final d in const [1, 3, 5, 7, 10]) {
      var ok = 0;
      for (var s = 0; s < 3; s++) {
        final lv = AsikLevel.make(d, SeededRandom(d * 100 + s));
        if (AsikSim.greedy(lv) >= lv.need) ok++;
      }
      expect(ok, greaterThanOrEqualTo(2), reason: 'd=$d');
    }
  });

  for (final lang in const ['tr', 'ar', 'ja']) {
    for (final size in const [Size(393, 852), Size(1280, 800)]) {
      testWidgets('ekran ($lang ${size.width.toInt()}): sürükle-bırak atış, bölüm sonu', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final rules = ozgunRulesFor('oyun-asik-oyunu', 'asik');
        final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(1));
        final out = <RoundResult>[];
        await tester.pumpWidget(MaterialApp(
          home: Directionality(
            textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(body: OzgunStage(ctx: _ctx(gl, lang, out), rules: rules)),
          ),
        ));
        await tester.pump();
        final canvas = find.byType(GestureDetector).last;
        final r = tester.getRect(canvas);
        final k = (r.width / kAsikW) < (r.height / kAsikH) ? r.width / kAsikW : r.height / kAsikH;
        final origin = r.center - Offset(kAsikW * k / 2, kAsikH * k / 2);
        final start = origin + const Offset(AsikSim.startX, AsikSim.startY) * k;
        for (var t = 0; t < 30 && out.isEmpty; t++) {
          final g = await tester.startGesture(start);
          await g.moveBy(Offset(0, 10 * k));
          await g.moveBy(Offset((t % 5 - 2) * 2.0 * k, 16 * k));
          await g.up();
          for (var f = 0; f < 400 && out.isEmpty; f++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.pump(const Duration(seconds: 1));
        }
        expect(tester.takeException(), isNull);
        expect(out, isNotEmpty);
      });
    }
  }
}

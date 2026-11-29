// Aşık Oyunu: Orta Asya'nın aşık kemiği atma oyunu (beceri; bahis yok).
// Saf Dart kurallar ve fizik: çizgide dizili aşıklar, oyuncu "saka"yı
// sapan gibi geri çekip fırlatır; sürtünmeli kayma, esnek çarpışma.
// Halkanın dışına çıkan aşıklar kazanılır. Saka durduğunda düştüğü yüze
// göre (alçı/tava iyi) ek atış kazanılır.
import 'dart:math' as math;

import 'package:studio_core/core/rng.dart';

/// Alan birimleri: 100 genişlik × 160 yükseklik; halka merkezi (50, 60).
const double kAsikW = 100, kAsikH = 160;
const double kRingR = 34;
const double kBoneR = 3.4;
const double kShooterR = 4.2;

class AsikLevel {
  /// Hedef aşıkların başlangıç konumları (x, y).
  final List<(double, double)> bones;

  /// Engel taşları (x, y, r).
  final List<(double, double, double)> stones;
  final int throws;
  final int need;
  final int seed;
  const AsikLevel(this.bones, this.stones, this.throws, this.need, this.seed);

  static AsikLevel make(int d, SeededRandom r) {
    final n = math.min(4 + d ~/ 2, 9);
    final bones = <(double, double)>[];
    // Sıra: halkanın ortasında yatay çizgi; zor bölümlerde ikinci sıra ve dağınık.
    final rows = d >= 8 ? 2 : 1;
    for (var i = 0; i < n; i++) {
      final row = rows == 2 ? i % 2 : 0;
      final perRow = rows == 2 ? (n / 2).ceil() : n;
      final k = rows == 2 ? i ~/ 2 : i;
      final span = math.min(44.0, perRow * 8.0);
      final x = 50 - span / 2 + (perRow == 1 ? span / 2 : span * k / (perRow - 1));
      final y = 60 + (row == 0 ? 0.0 : -10.0) + (d >= 8 ? (r.nextDouble() - 0.5) * 6 : 0);
      bones.add((x, y));
    }
    final stones = <(double, double, double)>[
      if (d >= 4) (30 + r.nextDouble() * 40, 92 + r.nextDouble() * 6, 3.5),
      if (d >= 9) (20 + r.nextDouble() * 60, 80, 3.0),
    ];
    final need = math.max(2, (n * (d <= 3 ? 0.5 : 0.55)).round());
    final throws = math.max(4, 3 + n ~/ 2 - d ~/ 5) + (rows == 2 ? 1 : 0);
    return AsikLevel(bones, stones, throws, need, r.nextInt(1 << 30));
  }
}

class Body {
  double x, y, vx = 0, vy = 0;
  final double r;
  bool out = false;
  Body(this.x, this.y, this.r);
  bool get moving => vx * vx + vy * vy > 0.0004;
}

/// Atış yüzleri: 0 alçı, 1 tava, 2 çik, 3 bük. Alçı ek atış verir.
bool goodFace(int f) => f == 0;

class AsikSim {
  final AsikLevel lv;
  late List<Body> bones;
  Body? shooter;
  int throwsLeft;
  int won = 0;
  int lastFace = -1;
  int thrown = 0;

  AsikSim(this.lv) : throwsLeft = lv.throws {
    bones = [for (final b in lv.bones) Body(b.$1, b.$2, kBoneR)];
  }

  bool get busy => shooter != null || bones.any((b) => !b.out && b.moving);
  bool get finished => !busy && (won >= lv.need || throwsLeft <= 0 || bones.every((b) => b.out));
  bool get victory => won >= lv.need;

  /// Atış başlangıcı: sapan çizgisinin ortası.
  static const double startX = 50, startY = 140;

  /// Atış: [dx, dy] çekme vektörünün tersi yönünde, uzunluğuna göre güç.
  bool fling(double ax, double ay) {
    if (busy || throwsLeft <= 0) return false;
    final len = math.sqrt(ax * ax + ay * ay);
    if (len < 0.05) return false;
    final p = math.min(len, 1.0) * 3.2;
    shooter = Body(startX, startY, kShooterR)
      ..vx = ax / len * p
      ..vy = ay / len * p;
    throwsLeft--;
    thrown++;
    return true;
  }

  bool _inRing(Body b) {
    final dx = b.x - 50, dy = b.y - 60;
    return dx * dx + dy * dy <= kRingR * kRingR;
  }

  /// Bir fizik adımı (sabit zaman adımı).
  void step() {
    final all = [if (shooter != null) shooter!, for (final b in bones) if (!b.out) b];
    for (final b in all) {
      b.x += b.vx;
      b.y += b.vy;
      b.vx *= 0.975;
      b.vy *= 0.975;
      if (!b.moving) {
        b.vx = 0;
        b.vy = 0;
      }
    }
    // Çarpışmalar (eşit kütle değil: saka biraz ağır).
    for (var i = 0; i < all.length; i++) {
      for (var j = i + 1; j < all.length; j++) {
        final a = all[i], c = all[j];
        final dx = c.x - a.x, dy = c.y - a.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        final min = a.r + c.r;
        if (dist <= 0 || dist >= min) continue;
        final nx = dx / dist, ny = dy / dist;
        final ma = a.r * a.r, mc = c.r * c.r;
        final rel = (a.vx - c.vx) * nx + (a.vy - c.vy) * ny;
        if (rel > 0) {
          final imp = 2 * rel / (ma + mc) * 0.92;
          a.vx -= imp * mc * nx;
          a.vy -= imp * mc * ny;
          c.vx += imp * ma * nx;
          c.vy += imp * ma * ny;
        }
        final push = (min - dist) / 2;
        a.x -= nx * push;
        a.y -= ny * push;
        c.x += nx * push;
        c.y += ny * push;
      }
      // Taşlar: sabit, sekme.
      final b = all[i];
      for (final s in lv.stones) {
        final dx = b.x - s.$1, dy = b.y - s.$2;
        final dist = math.sqrt(dx * dx + dy * dy);
        final min = b.r + s.$3;
        if (dist <= 0 || dist >= min) continue;
        final nx = dx / dist, ny = dy / dist;
        final vn = b.vx * nx + b.vy * ny;
        if (vn < 0) {
          b.vx -= 1.7 * vn * nx;
          b.vy -= 1.7 * vn * ny;
        }
        b.x = s.$1 + nx * min;
        b.y = s.$2 + ny * min;
      }
    }
    // Alan dışına çıkan saka kaybolur; halkadan çıkan aşık kazanılır.
    final s = shooter;
    if (s != null && (s.x < -10 || s.x > kAsikW + 10 || s.y < -10 || s.y > kAsikH + 10)) {
      s.vx = s.vy = 0;
    }
    for (final b in bones) {
      if (!b.out && !_inRing(b) && !b.moving) {
        b.out = true;
        won++;
      }
    }
    if (s != null && !s.moving) {
      // Yüz: atış sırası ve son konumdan tohumlu (oyuncu için tahmin edilemez, test için deterministik).
      final f = SeededRandom(mixSeed([lv.seed, thrown, (s.x * 10).round(), (s.y * 10).round()])).nextInt(4);
      lastFace = f;
      if (goodFace(f) && throwsLeft >= 0) throwsLeft++;
      shooter = null;
    }
  }

  /// Bütün hareket durana dek.
  void settle({int max = 3000}) {
    var k = 0;
    while (busy && k++ < max) {
      step();
    }
  }

  /// Basit çözücü: her atışta açı ve güç taraması; en çok aşık çıkaranı seçer.
  static int greedy(AsikLevel lv) {
    final sim = AsikSim(lv);
    while (!sim.finished) {
      var best = -1.0, bx = 0.0, by = -1.0;
      for (var ai = -8; ai <= 8; ai++) {
        for (final p in const [0.75, 1.0]) {
          final a = ai * 0.05;
          final trial = sim.copy();
          trial.fling(math.sin(a) * p, -math.cos(a) * p);
          trial.settle(max: 1500);
          final score = trial.won + (goodFace(trial.lastFace) ? 0.5 : 0.0);
          if (score > best) {
            best = score;
            bx = math.sin(a) * p;
            by = -math.cos(a) * p;
          }
        }
      }
      sim.fling(bx, by);
      sim.settle();
    }
    return sim.won;
  }

  AsikSim copy() {
    final c = AsikSim(lv)
      ..throwsLeft = throwsLeft
      ..won = won
      ..thrown = thrown
      ..lastFace = lastFace;
    c.bones = [
      for (final b in bones)
        Body(b.x, b.y, b.r)
          ..vx = b.vx
          ..vy = b.vy
          ..out = b.out
    ];
    final s = shooter;
    if (s != null) {
      c.shooter = Body(s.x, s.y, s.r)
        ..vx = s.vx
        ..vy = s.vy;
    }
    return c;
  }
}

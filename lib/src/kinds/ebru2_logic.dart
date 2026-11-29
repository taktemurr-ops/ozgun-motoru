import 'dart:math' as math;

import 'package:studio_core/core/rng.dart';

/// Ebru Sanatı (serbest tuval + rehberli desenler) için saf Dart çekirdek.
///
/// Boya, teknedeki su yüzeyinde çokgenlerle tutulur. Her işlem (damla,
/// çubuk, tarak, dalgalı tarak, girdap) bütün çokgen köşelerini alan
/// koruyan bir dönüşümle taşır; damla eski boyayı dışa iter, yeni damla
/// üste eklenir. Dönüşümler küçük adımlara bölünebilir (aynı sonuç), bu
/// yüzden ekranda canlandırma birebir doğrudur. Uzayan kenarlar dönüşüm
/// öncesi orta noktadan bölünür; desen ince çizgilere kadar düzgün kalır.

/// Tekne boyutu (dünya birimi).
const double kTrayW = 100, kTrayH = 130;

/// Geleneksel ebru renkleri.
const List<int> kEbruInks = [
  0xFF1F3A6B, // lacivert
  0xFFB3322F, // al
  0xFFE0A526, // aşı sarısı
  0xFF4C7A4A, // yeşil
  0xFF8A5A3B, // toprak
  0xFFD9828C, // gül
  0xFF3A8FA3, // turkuaz
  0xFF2B2B2E, // is
  0xFFF5EFE2, // aharlı beyaz
  0xFF6B4C83, // mor
];

/// Tekne zemini (suya serpilen ilk kat).
const List<int> kEbruGrounds = [0xFFF1E6CF, 0xFFDCE8EE, 0xFFF3DCD2, 0xFF1E2A44, 0xFFE9E4C9];

/// İşlem türleri.
class MOp {
  static const drop = 0, line = 1, comb = 2, wave = 3, swirl = 4;
}

/// Bir ebru işlemi. Değerler:
/// - damla: x, y, r
/// - çubuk/tarak/dalga: x, y (çizgi üstünde bir nokta), dx, dy (yön), z
///   (en büyük kayma), c (keskinlik), aralık (tarak), dalga boyu, genlik
/// - girdap: x, y, açı (radyan, işaretli), yarıçap
class MarbleOp {
  final int t;
  final List<double> a;
  final int color;
  const MarbleOp(this.t, this.a, {this.color = 0});

  factory MarbleOp.drop(double x, double y, double r, int color) => MarbleOp(MOp.drop, [x, y, r], color: color);

  /// Çubuk: (x, y) noktasından geçen, (dx, dy) yönünde tek diş.
  factory MarbleOp.line(double x, double y, double dx, double dy, {double z = 9, double c = 4}) {
    final l = math.sqrt(dx * dx + dy * dy);
    return MarbleOp(MOp.line, [x, y, dx / l, dy / l, z, c]);
  }

  /// Tarak: aynı yönde, [gap] aralıklı paralel dişler (tekneyi boydan boya).
  factory MarbleOp.comb(double x, double y, double dx, double dy, double gap, {double z = 7, double c = 3}) {
    final l = math.sqrt(dx * dx + dy * dy);
    return MarbleOp(MOp.comb, [x, y, dx / l, dy / l, z, c, gap]);
  }

  /// Dalgalı tarak: dişler sinüs izinde.
  factory MarbleOp.wave(double x, double y, double dx, double dy, double gap, double wl, double amp, {double z = 7, double c = 3}) {
    final l = math.sqrt(dx * dx + dy * dy);
    return MarbleOp(MOp.wave, [x, y, dx / l, dy / l, z, c, gap, wl, amp]);
  }

  factory MarbleOp.swirl(double x, double y, double angle, double radius) => MarbleOp(MOp.swirl, [x, y, angle, radius]);

  double get x => a[0];
  double get y => a[1];

  List<Object> toJson() => [t, color, ...a];
  factory MarbleOp.fromJson(List<Object?> j) =>
      MarbleOp((j[0] as num).toInt(), [for (final v in j.skip(2)) (v as num).toDouble()], color: (j[1] as num).toInt());

  /// İşlemin [f] kadarı (0..1): damlada alan, kaymalarda büyüklük bölünür.
  MarbleOp part(double f) {
    switch (t) {
      case MOp.drop:
        return MarbleOp(t, [a[0], a[1], a[2] * math.sqrt(f)], color: color);
      case MOp.swirl:
        return MarbleOp(t, [a[0], a[1], a[2] * f, a[3]], color: color);
      default:
        final b = List.of(a);
        b[4] = a[4] * f;
        return MarbleOp(t, b, color: color);
    }
  }

  /// Tarak dişlerinin çizgi üstündeki noktaları (tekneyi kaplayacak kadar).
  List<(double, double)> tines() {
    if (t == MOp.line) return [(a[0], a[1])];
    if (t != MOp.comb && t != MOp.wave) return const [];
    final nx = -a[3], ny = a[2];
    final gap = a[6];
    final reach = math.sqrt(kTrayW * kTrayW + kTrayH * kTrayH);
    final out = <(double, double)>[];
    // Tekne merkezine en yakın dişten iki yana.
    final cx = kTrayW / 2 - a[0], cy = kTrayH / 2 - a[1];
    final k0 = ((cx * nx + cy * ny) / gap).round();
    for (var k = k0 - (reach / gap).ceil(); k <= k0 + (reach / gap).ceil(); k++) {
      final px = a[0] + nx * gap * k, py = a[1] + ny * gap * k;
      // Tekneden çok uzak dişler atlanır.
      final mx = px - kTrayW / 2, my = py - kTrayH / 2;
      if ((mx * nx + my * ny).abs() > reach / 2 + gap) continue;
      out.add((px, py));
    }
    return out;
  }
}

/// Teknedeki tek renk boya lekesi (kapalı çokgen; x,y sırayla).
class Blob {
  final int color;
  List<double> p;
  Blob(this.color, this.p);
  int get n => p.length ~/ 2;
}

/// Ebru teknesi: boya lekeleri ve dönüşümler.
class Marble {
  final int ground;
  final List<Blob> blobs = [];

  /// Kenar uzunluğu üst sınırı (köşe sayısı büyüdükçe gevşer).
  double maxEdge = 1.6;
  static const int vertexCap = 60000;

  Marble(this.ground);

  int get vertices => blobs.fold(0, (a, b) => a + b.n);

  Marble copy() {
    final m = Marble(ground)..maxEdge = maxEdge;
    for (final b in blobs) {
      m.blobs.add(Blob(b.color, List.of(b.p)));
    }
    return m;
  }

  void apply(MarbleOp op) {
    switch (op.t) {
      case MOp.drop:
        _drop(op);
      case MOp.line:
      case MOp.comb:
      case MOp.wave:
        for (final (px, py) in op.tines()) {
          _transform((x, y) => _tine(op, px, py, x, y));
        }
      case MOp.swirl:
        _transform((x, y) => _swirl(op, x, y));
    }
    _budget();
  }

  /// Canlandırma: işlemi [steps] parçada uygula.
  void applySteps(MarbleOp op, int steps) {
    if (op.t == MOp.drop) {
      // Aynı merkezli damlalar: r² toplanır; son parça yeni lekeyi ekler.
      apply(op);
      return;
    }
    for (var i = 0; i < steps; i++) {
      apply(op.part(1 / steps));
    }
  }

  void _budget() {
    final v = vertices;
    if (v > vertexCap) {
      maxEdge = math.min(6, maxEdge * 1.35);
      _decimate();
    }
  }

  /// Köşe sınırı aşılınca çok kısa kenarları birleştir.
  void _decimate() {
    final min2 = (maxEdge * 0.35) * (maxEdge * 0.35);
    for (final b in blobs) {
      final p = b.p;
      if (p.length < 24) continue;
      final out = <double>[p[0], p[1]];
      for (var i = 2; i < p.length; i += 2) {
        final dx = p[i] - out[out.length - 2], dy = p[i + 1] - out[out.length - 1];
        if (dx * dx + dy * dy >= min2 || i == p.length - 2) {
          out
            ..add(p[i])
            ..add(p[i + 1]);
        }
      }
      if (out.length >= 12) b.p = out;
    }
  }

  /// Damlanın yalnız itme etkisi (yeni leke eklemeden): aynı merkezli
  /// damlaların r² toplamı tek damlaya eşittir (canlandırma için).
  void push(double cx, double cy, double r) {
    final r2 = r * r;
    _transform((x, y) {
      final dx = x - cx, dy = y - cy;
      final d2 = dx * dx + dy * dy;
      if (d2 < 1e-9) return (cx + r, cy);
      final k = math.sqrt(1 + r2 / d2);
      return (cx + dx * k, cy + dy * k);
    });
  }

  void _drop(MarbleOp op) {
    final cx = op.a[0], cy = op.a[1], r = op.a[2];
    final r2 = r * r;
    _transform((x, y) {
      final dx = x - cx, dy = y - cy;
      final d2 = dx * dx + dy * dy;
      if (d2 < 1e-9) return (cx + r, cy);
      final k = math.sqrt(1 + r2 / d2);
      return (cx + dx * k, cy + dy * k);
    });
    final n = math.max(28, math.min(160, (2 * math.pi * r / (maxEdge * 0.8)).ceil()));
    final p = <double>[];
    for (var i = 0; i < n; i++) {
      final t = 2 * math.pi * i / n;
      p
        ..add(cx + r * math.cos(t))
        ..add(cy + r * math.sin(t));
    }
    blobs.add(Blob(op.color, p));
  }

  static (double, double) _tine(MarbleOp op, double px, double py, double x, double y) {
    final mx = op.a[2], my = op.a[3], z = op.a[4], c = op.a[5];
    final nx = -my, ny = mx;
    var d = (x - px) * nx + (y - py) * ny;
    if (op.t == MOp.wave) {
      final s = (x - px) * mx + (y - py) * my;
      d -= op.a[8] * math.sin(2 * math.pi * s / op.a[7]);
    }
    final k = z * math.pow(0.5, d.abs() / c);
    return (x + mx * k, y + my * k);
  }

  static (double, double) _swirl(MarbleOp op, double x, double y) {
    final cx = op.a[0], cy = op.a[1], ang = op.a[2], rad = op.a[3];
    final dx = x - cx, dy = y - cy;
    final h = math.sqrt(dx * dx + dy * dy);
    final a = ang * math.exp(-h / rad);
    final cs = math.cos(a), sn = math.sin(a);
    return (cx + dx * cs - dy * sn, cy + dx * sn + dy * cs);
  }

  /// Bütün köşeleri [f] ile taşır; dönüşüm sonrası uzun kalan kenarlara
  /// dönüşüm öncesi orta noktadan köşe ekler.
  void _transform((double, double) Function(double x, double y) f) {
    final lim2 = maxEdge * maxEdge;
    for (final b in blobs) {
      final src = b.p;
      final n = src.length ~/ 2;
      final out = <double>[];
      var (qx, qy) = f(src[0], src[1]);
      for (var i = 0; i < n; i++) {
        final ax = src[2 * i], ay = src[2 * i + 1];
        final j = (i + 1) % n;
        final bx = src[2 * j], by = src[2 * j + 1];
        final (rx, ry) = f(bx, by);
        out
          ..add(qx)
          ..add(qy);
        _split(f, ax, ay, qx, qy, bx, by, rx, ry, lim2, 0, out);
        qx = rx;
        qy = ry;
      }
      b.p = out;
    }
  }

  static void _split((double, double) Function(double x, double y) f, double ax, double ay, double qx, double qy, double bx,
      double by, double rx, double ry, double lim2, int depth, List<double> out) {
    final dx = rx - qx, dy = ry - qy;
    if (dx * dx + dy * dy <= lim2 || depth >= 6) return;
    final mx = (ax + bx) / 2, my = (ay + by) / 2;
    final (sx, sy) = f(mx, my);
    _split(f, ax, ay, qx, qy, mx, my, sx, sy, lim2, depth + 1, out);
    out
      ..add(sx)
      ..add(sy);
    _split(f, mx, my, sx, sy, bx, by, rx, ry, lim2, depth + 1, out);
  }

  /// Teknenin [cols]×[rows] örneklemesi: her hücrede üstteki boyanın rengi
  /// (yoksa zemin). Satır tarama ile (çift-tek kuralı).
  List<int> raster(int cols, int rows) {
    final out = List<int>.filled(cols * rows, ground);
    final sx = kTrayW / cols, sy = kTrayH / rows;
    final xs = <double>[];
    for (final b in blobs) {
      final p = b.p;
      final n = p.length ~/ 2;
      var minY = double.infinity, maxY = -double.infinity;
      for (var i = 1; i < p.length; i += 2) {
        if (p[i] < minY) minY = p[i];
        if (p[i] > maxY) maxY = p[i];
      }
      final r0 = math.max(0, ((minY / sy) - 0.5).floor()), r1 = math.min(rows - 1, ((maxY / sy) - 0.5).ceil());
      for (var r = r0; r <= r1; r++) {
        final y = (r + 0.5) * sy;
        xs.clear();
        for (var i = 0; i < n; i++) {
          final j = (i + 1) % n;
          final y1 = p[2 * i + 1], y2 = p[2 * j + 1];
          if ((y1 <= y) == (y2 <= y)) continue;
          final x1 = p[2 * i], x2 = p[2 * j];
          xs.add(x1 + (y - y1) / (y2 - y1) * (x2 - x1));
        }
        if (xs.length < 2) continue;
        xs.sort();
        for (var k = 0; k + 1 < xs.length; k += 2) {
          final c0 = math.max(0, ((xs[k] / sx) - 0.5).ceil()), c1 = math.min(cols - 1, ((xs[k + 1] / sx) - 0.5).floor());
          for (var c = c0; c <= c1; c++) {
            out[r * cols + c] = b.color;
          }
        }
      }
    }
    return out;
  }
}

/// İki desenin benzerliği (0..1): örnek hücrelerinin aynı renkte olma oranı.
double marbleSimilarity(Marble a, Marble b, {int cols = 40, int rows = 52}) {
  final ra = a.raster(cols, rows), rb = b.raster(cols, rows);
  var same = 0;
  for (var i = 0; i < ra.length; i++) {
    if (ra[i] == rb[i]) same++;
  }
  return same / ra.length;
}

/// Geleneksel desen türleri.
class EbruStyle {
  static const battal = 0, gelgit = 1, tarakli = 2, sal = 3, bulbul = 4, hatip = 5, cicek = 6;
  static const count = 7;
}

/// Rehber adım türleri.
class EStep {
  /// Fırçayla serpme (bir rengin birçok damlası; teknenin her yerine dokunulabilir).
  static const serp = 0;

  /// Tek damla (işaretli yere).
  static const damla = 1;

  /// Gelgit: bizle tekneyi boydan boya, yönü dönüşümlü birkaç geçiş.
  static const gelgit = 2;

  /// Tarak (düz).
  static const tarak = 3;

  /// Dalgalı tarak (şal).
  static const dalga = 4;

  /// Tek çubuk çekişi (işaretli çizgide).
  static const cubuk = 5;

  /// Girdap (işaretli noktada).
  static const girdap = 6;

  /// Konum isabeti gereken adımlar.
  static bool precise(int k) => k == damla || k == cubuk || k == girdap;
}

/// Bir rehber adım: tür ve teknede yapılacak işlemler.
class EbruStep {
  final int kind;
  final List<MarbleOp> ops;
  const EbruStep(this.kind, this.ops);

  /// Rehberin gösterdiği ana işlem (konum ve yön).
  MarbleOp get lead => ops.first;

  /// Adımın rengi (serpme ve damla).
  int get color => ops.first.color;

  List<Object> toJson() => [kind, for (final o in ops) o.toJson()];
  factory EbruStep.fromJson(List<Object?> j) =>
      EbruStep((j[0] as num).toInt(), [for (final o in j.skip(1)) MarbleOp.fromJson(o as List<Object?>)]);
}

/// Rehberli bölüm: zemin, renkler ve adım adım işlemler.
class EbruLesson {
  final int style;
  final int ground;
  final List<int> inks;
  final List<EbruStep> steps;

  /// Oyuncunun hareketine izin verilen sapma (birim): konum ve açı (derece).
  final double tol;
  final double angTol;
  const EbruLesson(this.style, this.ground, this.inks, this.steps, this.tol, this.angTol);

  Marble result([int upto = -1]) {
    final m = Marble(ground);
    final n = upto < 0 ? steps.length : upto;
    for (var i = 0; i < n; i++) {
      for (final o in steps[i].ops) {
        m.apply(o);
      }
    }
    return m;
  }

  int get preciseSteps => steps.where((s) => EStep.precise(s.kind)).length;

  Map<String, Object> toJson() => {
        's': style,
        'g': ground,
        'i': inks,
        'o': [for (final o in steps) o.toJson()],
        't': tol,
        'a': angTol,
      };

  factory EbruLesson.fromJson(Map<String, Object?> j) => EbruLesson(
        (j['s'] as num).toInt(),
        (j['g'] as num).toInt(),
        [for (final v in j['i'] as List) (v as num).toInt()],
        [for (final o in j['o'] as List) EbruStep.fromJson(o as List<Object?>)],
        (j['t'] as num).toDouble(),
        (j['a'] as num).toDouble(),
      );

  /// Zorluk 1..10 için desen.
  static EbruLesson make(int d, SeededRandom r) {
    final style = _styleFor(d, r);
    final ground = kEbruGrounds[r.nextInt(d <= 3 ? 3 : kEbruGrounds.length)];
    final dark = ground == 0xFF1E2A44;
    final pool = [
      for (final c in kEbruInks)
        if (dark ? c != 0xFF2B2B2E && c != 0xFF1F3A6B : c != 0xFFF5EFE2) c
    ];
    r.shuffle(pool);
    final nInk = math.min(pool.length, 3 + (d >= 5 ? 1 : 0));
    final inks = pool.take(nInk).toList();
    final steps = <EbruStep>[];
    final tol = 8.0 - d * 0.4;
    final angTol = 20.0 - d;
    // Zemin: her renk fırçayla serpilir (battal).
    final drops = 12 + d;
    final rad = 7.2 - d * 0.15;
    for (var i = 0; i < inks.length; i++) {
      steps.add(_serp(inks[i], r, drops - i * 2, rad - i * 0.6));
    }
    switch (style) {
      case EbruStyle.battal:
        // Battal üstüne birkaç göz damlası (damla atmayı öğretir).
        _accents(steps, inks, r, 3, 6.5);
      case EbruStyle.gelgit:
        _accents(steps, inks, r, 2, 7.5);
        steps.add(_gelgit(r, 6 + d ~/ 3, horizontal: r.chance(0.5)));
      case EbruStyle.tarakli:
        final h = r.chance(0.5);
        steps.add(_gelgit(r, 6, horizontal: h));
        steps.add(EbruStep(EStep.tarak, [h ? MarbleOp.comb(kTrayW / 2, 3, 0, 1, 7.5 - d * 0.25, z: 8) : MarbleOp.comb(3, kTrayH / 2, 1, 0, 7.5 - d * 0.25, z: 8)]));
        _accents(steps, inks, r, 2 + d ~/ 4, 5.5);
      case EbruStyle.sal:
        steps.add(_gelgit(r, 6, horizontal: true));
        steps.add(EbruStep(EStep.dalga, [MarbleOp.wave(kTrayW / 2, 3, 0, 1, 9, 26 + r.nextInt(10).toDouble(), 3 + r.nextInt(3).toDouble(), z: 9)]));
        _accents(steps, inks, r, 2 + d ~/ 4, 5.5);
      case EbruStyle.bulbul:
        steps.add(_gelgit(r, 6, horizontal: true));
        // Bülbül yuvası: sıra sıra girdaplar (yönleri dönüşümlü).
        final cols = d >= 9 ? 3 : 2, rows = d >= 8 ? 3 : 2;
        var k = 0;
        for (var y = 0; y < rows; y++) {
          for (var x = 0; x < cols; x++) {
            final cx = kTrayW * (x + 0.5) / cols + (r.nextDouble() - 0.5) * 6, cy = kTrayH * (y + 0.5) / rows + (r.nextDouble() - 0.5) * 6;
            final sgn = k.isEven ? 1.0 : -1.0;
            k++;
            steps.add(EbruStep(EStep.girdap, [MarbleOp.swirl(cx, cy, sgn * (5 + r.nextDouble() * 1.5), 8 + r.nextDouble() * 2)]));
          }
        }
      case EbruStyle.hatip:
        // Hatip: iç içe damlalar, sonra damlaların ortasından geçen çubuk.
        final n = d >= 7 ? 3 : 2;
        final centers = <(double, double)>[];
        for (var i = 0; i < n; i++) {
          final cy = kTrayH * (i + 0.5) / n + (r.nextDouble() - 0.5) * 6;
          final cx = kTrayW / 2 + (r.nextDouble() - 0.5) * 24;
          centers.add((cx, cy));
          for (var ring = 0; ring < 3 + (d >= 6 ? 1 : 0); ring++) {
            steps.add(EbruStep(EStep.damla, [MarbleOp.drop(cx, cy, 10.0 - ring * 2.0, inks[(ring + i + 1) % inks.length])]));
          }
        }
        for (final (cx, cy) in centers) {
          final dir = r.chance(0.5) ? 1.0 : -1.0;
          steps.add(EbruStep(EStep.cubuk, [MarbleOp.line(cx, cy, dir, 0, z: 16, c: 3)]));
        }
      default:
        // Çiçek: iç içe damla, sonra merkezden dışa yaprak çekişleri.
        final cx = kTrayW / 2 + (r.nextDouble() - 0.5) * 10, cy = kTrayH * 0.5 + (r.nextDouble() - 0.5) * 12;
        for (var ring = 0; ring < 4; ring++) {
          steps.add(EbruStep(EStep.damla, [MarbleOp.drop(cx, cy, 17.0 - ring * 3.4, inks[(ring + 1) % inks.length])]));
        }
        final petals = d >= 9 ? 6 : (d >= 7 ? 5 : 4);
        final rot = r.nextDouble() * math.pi;
        for (var i = 0; i < petals; i++) {
          final ang = 2 * math.pi * i / petals + rot;
          final dx = math.cos(ang), dy = math.sin(ang);
          steps.add(EbruStep(EStep.cubuk, [MarbleOp.line(cx + dx * 8, cy + dy * 8, dx, dy, z: 12, c: 2.5)]));
        }
    }
    return EbruLesson(style, ground, inks, steps, tol, angTol);
  }

  static int _styleFor(int d, SeededRandom r) {
    if (d <= 1) return EbruStyle.battal;
    if (d == 2) return EbruStyle.gelgit;
    if (d == 3) return r.chance(0.5) ? EbruStyle.gelgit : EbruStyle.hatip;
    if (d == 4) return r.chance(0.5) ? EbruStyle.tarakli : EbruStyle.hatip;
    if (d == 5) return r.chance(0.5) ? EbruStyle.tarakli : EbruStyle.sal;
    if (d == 6) return r.chance(0.5) ? EbruStyle.sal : EbruStyle.bulbul;
    if (d == 7) return r.chance(0.5) ? EbruStyle.bulbul : EbruStyle.cicek;
    return [EbruStyle.tarakli, EbruStyle.sal, EbruStyle.bulbul, EbruStyle.hatip, EbruStyle.cicek][r.nextInt(5)];
  }

  /// Fırçayla serpme: teknenin her yerine dağılmış damlalar.
  static EbruStep _serp(int ink, SeededRandom r, int n, double rad) {
    final ops = <MarbleOp>[];
    for (var i = 0; i < n; i++) {
      final x = 4 + r.nextDouble() * (kTrayW - 8), y = 4 + r.nextDouble() * (kTrayH - 8);
      ops.add(MarbleOp.drop(x, y, rad * (0.75 + r.nextDouble() * 0.5), ink));
    }
    return EbruStep(EStep.serp, ops);
  }

  /// İşaretli yerlere tek tek atılan göz damlaları (iç içe iki renk).
  static void _accents(List<EbruStep> steps, List<int> inks, SeededRandom r, int n, double rad) {
    final pts = <(double, double)>[];
    var guard = 0;
    while (pts.length < n && guard++ < 200) {
      final x = 16 + r.nextDouble() * (kTrayW - 32), y = 16 + r.nextDouble() * (kTrayH - 32);
      if (pts.any((q) => (q.$1 - x) * (q.$1 - x) + (q.$2 - y) * (q.$2 - y) < 30 * 30)) continue;
      pts.add((x, y));
    }
    for (var i = 0; i < pts.length; i++) {
      final (x, y) = pts[i];
      steps.add(EbruStep(EStep.damla, [MarbleOp.drop(x, y, rad, inks[(i + 1) % inks.length])]));
      steps.add(EbruStep(EStep.damla, [MarbleOp.drop(x, y, rad * 0.55, inks[(i + 2) % inks.length])]));
    }
  }

  /// Gelgit: tekneyi boydan boya giden, yönü dönüşümlü çubuk geçişleri.
  static EbruStep _gelgit(SeededRandom r, int n, {required bool horizontal}) {
    final first = r.chance(0.5) ? 1.0 : -1.0;
    return EbruStep(EStep.gelgit, [
      for (var i = 0; i < n; i++)
        horizontal
            ? MarbleOp.line(kTrayW / 2, kTrayH * (i + 0.5) / n, i.isEven ? first : -first, 0, z: 13, c: 4)
            : MarbleOp.line(kTrayW * (i + 0.5) / n, kTrayH / 2, 0, i.isEven ? first : -first, z: 13, c: 4),
    ]);
  }
}

/// Serbest tuvalde fırça serpmesi: [x],[y] çevresine [n] damla.
List<MarbleOp> sprinkleAt(double x, double y, double spread, double rad, int ink, SeededRandom r, {int n = 7}) => [
      for (var i = 0; i < n; i++)
        () {
          final a = r.nextDouble() * 2 * math.pi, e = spread * math.sqrt(r.nextDouble());
          return MarbleOp.drop(x + math.cos(a) * e, y + math.sin(a) * e, rad * (0.6 + r.nextDouble() * 0.6), ink);
        }(),
    ];

/// Oyuncunun bir hareketi rehber adıma uyuyor mu: konum sapması ve açı.
/// Uyuyorsa oyuncunun kendi işlemi (renk ve büyüklük rehberden) döner.
MarbleOp? matchGuide(MarbleOp guide, MarbleOp user, double tol, double angTol) {
  if (guide.t != user.t) return null;
  switch (guide.t) {
    case MOp.drop:
      final dx = user.x - guide.x, dy = user.y - guide.y;
      if (dx * dx + dy * dy > tol * tol) return null;
      return MarbleOp(MOp.drop, [user.x, user.y, guide.a[2]], color: guide.color);
    case MOp.swirl:
      final dx = user.x - guide.x, dy = user.y - guide.y;
      if (dx * dx + dy * dy > tol * tol) return null;
      if (user.a[2].sign != guide.a[2].sign) return null;
      return MarbleOp(MOp.swirl, [user.x, user.y, guide.a[2], guide.a[3]], color: guide.color);
    default:
      // Yön: aynı yön (ok yönü önemli).
      final dot = user.a[2] * guide.a[2] + user.a[3] * guide.a[3];
      if (dot < math.cos(angTol * math.pi / 180)) return null;
      // Konum: kullanıcı çizgisinin, rehber çizgisinin geçtiği noktaya uzaklığı.
      final nx = -user.a[3], ny = user.a[2];
      final off = ((guide.x - user.x) * nx + (guide.y - user.y) * ny).abs();
      final lim = guide.t == MOp.line ? tol : math.max(tol, guide.a[6] / 2);
      if (off > lim) return null;
      final b = List.of(guide.a);
      b[0] = user.x;
      b[1] = user.y;
      b[2] = user.a[2];
      b[3] = user.a[3];
      return MarbleOp(guide.t, b, color: guide.color);
  }
}

/// Oyuncunun hareketi rehber adımı karşılıyor mu: karşılıyorsa teknede
/// yapılacak işlemler (isabet gereken adımlarda oyuncunun kendi konumu).
/// [user]: dokunuşta damla (x, y), sürüklemede çubuk (nokta + yön),
/// girdapta girdap (merkez + yön işareti).
List<MarbleOp>? matchStep(EbruStep step, MarbleOp user, double tol, double angTol) {
  switch (step.kind) {
    case EStep.serp:
      return user.t == MOp.drop ? step.ops : null;
    case EStep.gelgit:
    case EStep.tarak:
    case EStep.dalga:
      if (user.t == MOp.drop || user.t == MOp.swirl) return null;
      final g = step.lead;
      final dot = user.a[2] * g.a[2] + user.a[3] * g.a[3];
      return dot >= math.cos(angTol * math.pi / 180) ? step.ops : null;
    default:
      final g = step.lead;
      final u = g.t == MOp.line && user.t != MOp.drop && user.t != MOp.swirl ? MarbleOp(MOp.line, user.a.take(6).toList()) : user;
      final m = matchGuide(g, u, tol, angTol);
      return m == null ? null : [m];
  }
}

/// Rehber adımı, en çok [err] sapma ve [angErr] derece açıyla taklit eden
/// "el" (bot): testlerde ve ipucu dışı doğrulamada kullanılır.
MarbleOp jitter(MarbleOp g, SeededRandom r, double err, double angErr) {
  final ang = r.nextDouble() * 2 * math.pi;
  final e = err * r.nextDouble();
  final x = g.x + math.cos(ang) * e, y = g.y + math.sin(ang) * e;
  switch (g.t) {
    case MOp.drop:
      return MarbleOp(MOp.drop, [x, y, g.a[2]], color: g.color);
    case MOp.swirl:
      return MarbleOp(MOp.swirl, [x, y, g.a[2], g.a[3]], color: g.color);
    default:
      final th = math.atan2(g.a[3], g.a[2]) + (r.nextDouble() * 2 - 1) * angErr * math.pi / 180;
      final b = List.of(g.a);
      b[0] = x;
      b[1] = y;
      b[2] = math.cos(th);
      b[3] = math.sin(th);
      return MarbleOp(g.t, b, color: g.color);
  }
}

/// Oyuncunun bir adımı taklidi ([jitter] ile).
MarbleOp jitterStep(EbruStep s, SeededRandom r, double err, double angErr) {
  if (s.kind == EStep.serp) return MarbleOp.drop(50, 60, 1, s.color);
  return jitter(s.lead, r, err, angErr);
}

/// İsabet hatası (0..1): işaretli yere/çizgiye uzaklığın izin verilen sapmaya
/// oranı (çubukta açı sapması da). İsabet gerekmeyen adımlarda 0.
double stepError(EbruStep s, MarbleOp user, double tol, double angTol) {
  if (!EStep.precise(s.kind)) return 0;
  final g = s.lead;
  if (g.t == MOp.line) {
    final dot = (user.a[2] * g.a[2] + user.a[3] * g.a[3]).clamp(-1.0, 1.0);
    final ang = math.acos(dot) * 180 / math.pi;
    final nx = -user.a[3], ny = user.a[2];
    final off = ((g.x - user.x) * nx + (g.y - user.y) * ny).abs();
    return math.min(1.0, math.max(off / tol, ang / angTol));
  }
  final dx = user.x - g.x, dy = user.y - g.y;
  return math.min(1.0, math.sqrt(dx * dx + dy * dy) / tol);
}

/// İsabet gereken adımların ortalama hatası ([errs]: adım başına hata; isabet
/// gerekmeyen adımlarda negatif).
double meanPreciseError(List<double> errs) {
  final p = errs.where((e) => e >= 0).toList();
  return p.isEmpty ? 0 : p.reduce((a, b) => a + b) / p.length;
}

/// Ortalama isabet hatasına göre yıldız.
int ebruStars(double meanError) => meanError <= 0.35 ? 3 : (meanError <= 0.6 ? 2 : 1);

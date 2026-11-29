import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:studio_core/app/services/audio.dart';
import 'package:studio_core/core/rng.dart';

import '../core.dart';
import '../texts.dart';
import 'ebru2_logic.dart';
import 'ebru2_texts.dart';

/// Dışa aktarma (paylaşım sayfası). Testlerde değiştirilir.
Future<void> Function(Uint8List png, String text) ebruShare = (png, text) async {
  await SharePlus.instance.share(ShareParams(files: [XFile.fromData(png, mimeType: 'image/png', name: 'ebru.png')], text: text));
};

class EbruSanatiPuzzle extends OPuzzle {
  final EbruLesson lesson;
  const EbruSanatiPuzzle(this.lesson);
}

/// Ebru Sanatı: rehberli geleneksel desenler (battal, gelgit, taraklı, şal,
/// bülbül yuvası, hatip, çiçekli) ve serbest tuval; görüntü dışa aktarma.
class EbruSanatiKind extends OzgunKind {
  @override
  String get id => 'ebru-sanati';
  const EbruSanatiKind();

  @override
  OPuzzle? make(int d, SeededRandom r) => EbruSanatiPuzzle(EbruLesson.make(d, r));

  @override
  bool check(OPuzzle p) {
    if (p is! EbruSanatiPuzzle) return false;
    final l = p.lesson;
    if (l.steps.isEmpty || l.inks.length < 2 || l.inks.toSet().length != l.inks.length) return false;
    if (l.inks.contains(l.ground)) return false;
    for (final s in l.steps) {
      if (s.ops.isEmpty) return false;
      final g = s.lead;
      // İşaretli yerler teknenin içinde, el ile ulaşılabilir.
      if (EStep.precise(s.kind) && (g.x < 4 || g.y < 4 || g.x > kTrayW - 4 || g.y > kTrayH - 4)) return false;
      for (final o in s.ops) {
        if (o.t == MOp.drop && !l.inks.contains(o.color)) return false;
      }
    }
    return true;
  }

  @override
  Widget build(OzgunPlay play) => EbruSanatiView(play: play);
}

/// Canlandırılan işlem parçası.
class _Anim {
  final MarbleOp op;
  final int n;
  int k = 0;
  _Anim(this.op, this.n);
}

class EbruSanatiView extends StatefulWidget {
  final OzgunPlay play;
  const EbruSanatiView({super.key, required this.play});

  @override
  State<EbruSanatiView> createState() => _EbruSanatiViewState();
}

class _EbruSanatiViewState extends State<EbruSanatiView> with SingleTickerProviderStateMixin {
  late final EbruLesson lesson = (widget.play.puzzle as EbruSanatiPuzzle).lesson;
  late Marble m = Marble(lesson.ground);
  late final Marble target = lesson.result();
  int step = 0;
  final List<Marble> snaps = [];
  final List<double> errs = [];
  int hints = 0;
  bool done = false;
  bool ended = false;
  double sim = 0;
  String note = '';
  final _clock = Stopwatch()..start();

  // Serbest tuval.
  bool free = false;
  late Marble fm = Marble(kEbruGrounds[0]);
  final List<Marble> fsnaps = [];
  int tool = 0, ink = 0, size = 1, groundIdx = 0;
  final _rnd = SeededRandom(DateTime.now().millisecondsSinceEpoch & 0x7fffffff);

  // Sürükleme.
  Offset? dragStart, dragNow;
  final List<Offset> path = [];

  // Canlandırma.
  final List<_Anim> queue = [];
  late final Ticker _ticker;
  double _t = 0;
  Duration _last = Duration.zero;

  // Çizim önbelleği.
  int _ver = 0, _cacheVer = -1;
  List<(Path, Color)> _paths = const [];

  String get lang => widget.play.lang;
  Marble get cur => free ? fm : m;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.0 : (now - _last).inMicroseconds / 1e6;
    _last = now;
    _t += dt;
    if (queue.isNotEmpty) {
      var budget = 6;
      while (budget-- > 0 && queue.isNotEmpty) {
        final a = queue.first;
        final mk = cur;
        if (a.op.t == MOp.drop) {
          final r = a.op.a[2] / math.sqrt(a.n);
          if (a.k == 0) {
            mk.apply(MarbleOp.drop(a.op.x, a.op.y, r, a.op.color));
          } else {
            mk.push(a.op.x, a.op.y, r);
          }
        } else {
          mk.apply(a.op.part(1 / a.n));
        }
        a.k++;
        if (a.k >= a.n) queue.removeAt(0);
      }
      _ver++;
      if (queue.isEmpty) _settled();
      setState(() {});
    } else if (!free && !done) {
      // Rehber işaretleri nabız gibi atar.
      setState(() {});
    }
  }

  bool get busy => queue.isNotEmpty;

  void _enqueue(List<MarbleOp> ops) {
    for (final o in ops) {
      queue.add(_Anim(o, o.t == MOp.drop ? (ops.length > 3 ? 2 : 5) : (o.t == MOp.swirl ? 14 : 10)));
    }
  }

  void _settled() {
    if (free || done) return;
    if (step >= lesson.steps.length) {
      done = true;
      sim = marbleSimilarity(target, m);
      widget.play.sfx(Sfx.win);
    }
  }

  // ---------------------------------------------------------------- rehber

  EbruStep? get curStep => step < lesson.steps.length ? lesson.steps[step] : null;

  void _userAction(MarbleOp user) {
    final s = curStep;
    if (s == null || busy || done) return;
    final ops = matchStep(s, user, lesson.tol, lesson.angTol);
    if (ops == null) {
      setState(() => note = ebT(lang, 'es_miss'));
      return;
    }
    snaps.add(m.copy());
    errs.add(EStep.precise(s.kind) ? stepError(s, user, lesson.tol, lesson.angTol) : -1);
    step++;
    note = '';
    _enqueue(ops);
    widget.play.sfx(s.kind == EStep.serp || s.kind == EStep.damla ? Sfx.tap : Sfx.place);
    setState(() {});
  }

  void _hint() {
    final s = curStep;
    if (s == null || busy || done || free) return;
    snaps.add(m.copy());
    errs.add(EStep.precise(s.kind) ? 0.5 : -1);
    hints++;
    step++;
    _enqueue(s.ops);
    setState(() {});
  }

  void _undo() {
    if (busy || ended) return;
    if (free) {
      if (fsnaps.isEmpty) return;
      setState(() {
        fm = fsnaps.removeLast();
        _ver++;
      });
      return;
    }
    if (snaps.isEmpty) return;
    setState(() {
      m = snaps.removeLast();
      errs.removeLast();
      step--;
      done = false;
      note = '';
      _ver++;
    });
  }

  void _reset() {
    if (busy || ended) return;
    setState(() {
      if (free) {
        fsnaps.add(fm.copy());
        fm = Marble(kEbruGrounds[groundIdx]);
      } else {
        m = Marble(lesson.ground);
        snaps.clear();
        errs.clear();
        step = 0;
        done = false;
        note = '';
      }
      _ver++;
    });
  }

  void _finish() {
    if (ended) return;
    ended = true;
    final mean = meanPreciseError(errs);
    final stars = math.max(1, ebruStars(mean) - hints);
    final score = (1000 * (1 - mean)).round() + (sim * 500).round();
    widget.play.win(score: score, stars: stars, seconds: _clock.elapsed.inSeconds, hints: hints);
  }

  // ---------------------------------------------------------------- serbest

  static const _dropR = [3.5, 6.5, 10.0];
  static const _gap = [5.0, 8.0, 12.0];

  void _freeOps(List<MarbleOp> ops) {
    if (busy) return;
    fsnaps.add(fm.copy());
    if (fsnaps.length > 30) fsnaps.removeAt(0);
    _enqueue(ops);
    widget.play.sfx(Sfx.tap);
    setState(() {});
  }

  void _freeTap(Offset p) {
    final c = kEbruInks[ink];
    if (tool == 0) _freeOps([MarbleOp.drop(p.dx, p.dy, _dropR[size], c)]);
    if (tool == 1) _freeOps(sprinkleAt(p.dx, p.dy, 8.0 + size * 6, 2.5 + size * 1.6, c, _rnd));
  }

  void _freeDrag(Offset a, Offset b) {
    final d = b - a;
    if (tool == 5) {
      final (cx, cy, sgn) = _circle(a, b);
      _freeOps([MarbleOp.swirl(cx, cy, sgn * (3.0 + size * 2), 6.0 + size * 3.5)]);
      return;
    }
    if (d.distance < 4) return;
    switch (tool) {
      case 2:
        _freeOps([MarbleOp.line(a.dx, a.dy, d.dx, d.dy, z: 6.0 + size * 4.5, c: 4)]);
      case 3:
        _freeOps([MarbleOp.comb(a.dx, a.dy, d.dx, d.dy, _gap[size], z: 5.0 + size * 2.5)]);
      case 4:
        _freeOps([MarbleOp.wave(a.dx, a.dy, d.dx, d.dy, _gap[size], 24, 3, z: 5.0 + size * 2.5)]);
      default:
        // Damla ya da serpme aracıyla sürükleme: dokunuş gibi.
        _freeTap(b);
    }
  }

  /// Sürükleme izinden girdap merkezi ve yönü (saat yönü +1).
  (double, double, double) _circle(Offset a, Offset b) {
    if (path.length < 3) {
      final cr = a.dx * b.dy - a.dy * b.dx;
      return (a.dx, a.dy, cr >= 0 ? 1.0 : -1.0);
    }
    var sx = 0.0, sy = 0.0, area = 0.0;
    for (var i = 0; i < path.length; i++) {
      final p = path[i], q = path[(i + 1) % path.length];
      sx += p.dx;
      sy += p.dy;
      area += p.dx * q.dy - q.dx * p.dy;
    }
    return (sx / path.length, sy / path.length, area >= 0 ? 1.0 : -1.0);
  }

  Future<void> _export() async {
    final mk = cur;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    const k = 10.0;
    c.scale(k);
    _paintMarble(c, mk, true);
    final pic = rec.endRecording();
    final img = await pic.toImage((kTrayW * k).round(), (kTrayH * k).round());
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bd == null) return;
    try {
      await ebruShare(bd.buffer.asUint8List(), ebT(lang, 'es_done'));
    } catch (_) {}
  }

  // ---------------------------------------------------------------- girdi

  void _onTap(Offset p) {
    if (ended) return;
    if (free) {
      _freeTap(p);
      return;
    }
    final s = curStep;
    if (s == null) return;
    if (s.kind == EStep.serp || s.kind == EStep.damla) {
      _userAction(MarbleOp.drop(p.dx, p.dy, 1, s.color));
    } else {
      setState(() => note = _instruction(s));
    }
  }

  void _onPanStart(Offset p) {
    dragStart = p;
    dragNow = p;
    path
      ..clear()
      ..add(p);
    setState(() {});
  }

  void _onPanUpdate(Offset p) {
    if (dragStart == null) return;
    dragNow = p;
    if (path.isEmpty || (path.last - p).distance > 1.2) path.add(p);
    setState(() {});
  }

  void _onPanEnd() {
    final a = dragStart, b = dragNow;
    dragStart = null;
    dragNow = null;
    if (a == null || b == null || ended) {
      setState(() {});
      return;
    }
    if (free) {
      _freeDrag(a, b);
      path.clear();
      setState(() {});
      return;
    }
    final s = curStep;
    if (s == null) return;
    if (s.kind == EStep.serp || s.kind == EStep.damla) {
      _onTap(b);
    } else if (s.kind == EStep.girdap) {
      final (cx, cy, sgn) = _circle(a, b);
      _userAction(MarbleOp.swirl(cx, cy, sgn, 1));
    } else {
      final d = b - a;
      if (d.distance < 6) {
        setState(() => note = _instruction(s));
      } else {
        _userAction(MarbleOp.line(a.dx, a.dy, d.dx, d.dy));
      }
    }
    path.clear();
  }

  String _instruction(EbruStep s) => ebT(lang, const ['es_serp', 'es_damla', 'es_gelgit', 'es_tarak', 'es_dalga', 'es_cubuk', 'es_girdap'][s.kind]);

  // ---------------------------------------------------------------- çizim

  void _paintMarble(Canvas c, Marble mk, bool export) {
    const tray = Rect.fromLTWH(0, 0, kTrayW, kTrayH);
    c.save();
    c.clipRect(tray);
    c.drawRect(tray, Paint()..color = Color(mk.ground));
    // Su yüzeyinin hafif dokusu (sabit tohum).
    final rnd = math.Random(11);
    final dark = Color(mk.ground).computeLuminance() < 0.3;
    for (var i = 0; i < 140; i++) {
      c.drawCircle(Offset(rnd.nextDouble() * kTrayW, rnd.nextDouble() * kTrayH), 0.25 + rnd.nextDouble() * 0.5,
          Paint()..color = dark ? const Color(0x14FFFFFF) : const Color(0x10000000));
    }
    final List<(Path, Color)> list;
    if (export) {
      list = _build(mk);
    } else {
      if (_cacheVer != _ver) {
        _paths = _build(mk);
        _cacheVer = _ver;
      }
      list = _paths;
    }
    for (final (path, col) in list) {
      c.drawPath(path, Paint()..color = col);
    }
    c.restore();
  }

  static List<(Path, Color)> _build(Marble mk) => [
        for (final b in mk.blobs)
          () {
            final p = b.p;
            final path = Path()..moveTo(p[0], p[1]);
            for (var i = 2; i < p.length; i += 2) {
              path.lineTo(p[i], p[i + 1]);
            }
            return (path..close(), Color(b.color));
          }(),
      ];

  void _arrow(Canvas c, Offset a, Offset b, Color col, double w, {bool dashed = false}) {
    final d = b - a;
    final l = d.distance;
    if (l < 1) return;
    final u = d / l;
    final p = stroke(col, w);
    if (dashed) {
      var t = 0.0;
      while (t < l - 4) {
        c.drawLine(a + u * t, a + u * math.min(t + 3.5, l - 4), p);
        t += 6;
      }
    } else {
      c.drawLine(a, b - u * 3, p);
    }
    final nrm = Offset(-u.dy, u.dx);
    final head = Path()
      ..moveTo(b.dx, b.dy)
      ..lineTo(b.dx - u.dx * 5 + nrm.dx * 3, b.dy - u.dy * 5 + nrm.dy * 3)
      ..lineTo(b.dx - u.dx * 5 - nrm.dx * 3, b.dy - u.dy * 5 - nrm.dy * 3)
      ..close();
    c.drawPath(head, fill(col));
  }

  /// Çizginin tekne sınırları içindeki parçası.
  (Offset, Offset) _span(double x, double y, double dx, double dy) {
    var t0 = -1e9, t1 = 1e9;
    void clip(double p, double d, double lo, double hi) {
      if (d.abs() < 1e-9) return;
      final a = (lo - p) / d, b = (hi - p) / d;
      t0 = math.max(t0, math.min(a, b));
      t1 = math.min(t1, math.max(a, b));
    }

    clip(x, dx, 3, kTrayW - 3);
    clip(y, dy, 3, kTrayH - 3);
    return (Offset(x + dx * t0, y + dy * t0), Offset(x + dx * t1, y + dy * t1));
  }

  void _paintGuide(Canvas c) {
    final s = curStep;
    if (s == null || busy || done) return;
    final pulse = 0.5 + 0.5 * math.sin(_t * 4);
    final dark = Color(lesson.ground).computeLuminance() < 0.3;
    final ink = dark ? const Color(0xFFFFF4D6) : const Color(0xFF22303F);
    final g = s.lead;
    switch (s.kind) {
      case EStep.serp:
        // Fırça: tekne ortasında renk halkası.
        const o = Offset(kTrayW / 2, kTrayH / 2);
        c.drawCircle(o, 14 + pulse * 2, fill(Color(s.color).withValues(alpha: 0.25)));
        c.drawCircle(o, 14 + pulse * 2, stroke(ink.withValues(alpha: 0.7), 0.8));
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4 + _t * 0.6;
          c.drawCircle(o + Offset(math.cos(a), math.sin(a)) * (20 + pulse * 3), 1.6, fill(Color(s.color)));
        }
        c.drawCircle(o, 6, fill(Color(s.color)));
      case EStep.damla:
        final o = Offset(g.x, g.y);
        c.drawCircle(o, lesson.tol, fill(ink.withValues(alpha: 0.08 + pulse * 0.06)));
        _dashCircle(c, o, g.a[2], stroke(ink.withValues(alpha: 0.85), 0.7));
        c.drawCircle(o, 1.8, fill(Color(s.color)));
        c.drawCircle(o, 1.8, stroke(ink, 0.4));
      case EStep.cubuk:
        final (a, b) = _span(g.x, g.y, g.a[2], g.a[3]);
        final nrm = Offset(-g.a[3], g.a[2]) * lesson.tol;
        final band = Path()
          ..moveTo(a.dx + nrm.dx, a.dy + nrm.dy)
          ..lineTo(b.dx + nrm.dx, b.dy + nrm.dy)
          ..lineTo(b.dx - nrm.dx, b.dy - nrm.dy)
          ..lineTo(a.dx - nrm.dx, a.dy - nrm.dy)
          ..close();
        c.drawPath(band, fill(ink.withValues(alpha: 0.07 + pulse * 0.05)));
        _arrow(c, a, b, ink.withValues(alpha: 0.9), 0.9, dashed: true);
      case EStep.girdap:
        final o = Offset(g.x, g.y);
        c.drawCircle(o, lesson.tol, fill(ink.withValues(alpha: 0.08 + pulse * 0.06)));
        final r = g.a[3];
        final sgn = g.a[2] >= 0 ? 1.0 : -1.0;
        final arc = Path()..addArc(Rect.fromCircle(center: o, radius: r), 0, sgn * math.pi * 1.6);
        c.drawPath(arc, stroke(ink.withValues(alpha: 0.9), 0.9));
        final end = sgn * math.pi * 1.6;
        final tip = o + Offset(math.cos(end), math.sin(end)) * r;
        final tan = Offset(-math.sin(end), math.cos(end)) * sgn;
        _arrow(c, tip - tan * 3, tip + tan * 1.5, ink, 0.9);
        c.drawCircle(o, 1.4, fill(ink));
      default:
        // Gelgit ve taraklar: geçiş çizgileri ve ana ok.
        if (s.kind == EStep.gelgit) {
          for (var i = 0; i < s.ops.length; i++) {
            final o = s.ops[i];
            final (a, b) = _span(o.x, o.y, o.a[2], o.a[3]);
            _arrow(c, a, b, ink.withValues(alpha: i == 0 ? 0.95 : 0.35 + pulse * 0.1), i == 0 ? 1.1 : 0.6, dashed: i != 0);
          }
        } else {
          for (final (px, py) in g.tines()) {
            final (a, b) = _span(px, py, g.a[2], g.a[3]);
            c.drawLine(a, b, stroke(ink.withValues(alpha: 0.18), 0.4));
          }
          const mid = Offset(kTrayW / 2, kTrayH / 2);
          final u = Offset(g.a[2], g.a[3]);
          _arrow(c, mid - u * 30, mid + u * 30, ink.withValues(alpha: 0.95), 1.4);
        }
    }
  }

  void _dashCircle(Canvas c, Offset o, double r, Paint p) {
    const n = 24;
    for (var i = 0; i < n; i += 2) {
      c.drawArc(Rect.fromCircle(center: o, radius: r), i * 2 * math.pi / n, 2 * math.pi / n, false, p);
    }
  }

  void _paint(Canvas c) {
    _paintMarble(c, cur, false);
    if (!free) {
      c.save();
      c.clipRect(const Rect.fromLTWH(0, 0, kTrayW, kTrayH));
      _paintGuide(c);
      c.restore();
    }
    final a = dragStart, b = dragNow;
    if (a != null && b != null) {
      if (path.length > 2) {
        final pp = Path()..moveTo(path.first.dx, path.first.dy);
        for (final q in path.skip(1)) {
          pp.lineTo(q.dx, q.dy);
        }
        c.drawPath(pp, stroke(const Color(0x99FFFFFF), 1.6));
        c.drawPath(pp, stroke(const Color(0xCC22303F), 0.6));
      }
      _arrow(c, a, b, const Color(0xEE22303F), 0.7);
    }
    // Teknenin kenarı.
    c.drawRect(const Rect.fromLTWH(0.4, 0.4, kTrayW - 0.8, kTrayH - 0.8), stroke(const Color(0xFF6B4E33), 0.8));
  }

  // ---------------------------------------------------------------- ekran

  Widget _swatch(int color, {double size = 22, bool selected = false, VoidCallback? onTap, Key? key}) => GestureDetector(
        key: key,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: Color(color),
            shape: BoxShape.circle,
            border: Border.all(color: selected ? Colors.white : Colors.white38, width: selected ? 3 : 1),
          ),
        ),
      );

  Widget _guideBottom() {
    if (done) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${ebT(lang, 'es_done')}  ${ot(lang, 'match')}: %${(sim * 100).round()}',
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 6, children: [
          OChip(key: const ValueKey('es_share'), onTap: _export, child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.ios_share, size: 18), const SizedBox(width: 6), Text(ebT(lang, 'es_share'))])),
          OChip(key: const ValueKey('es_finish'), selected: true, onTap: _finish, child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.check, size: 18), const SizedBox(width: 6), Text(ebT(lang, 'es_finish'))])),
        ]),
      ]);
    }
    final s = curStep;
    final text = note.isNotEmpty ? note : (s == null ? '' : _instruction(s));
    return Row(children: [
      if (s != null && (s.kind == EStep.serp || s.kind == EStep.damla)) _swatch(s.color, size: 28),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: note.isNotEmpty ? const Color(0xFFFFD27A) : Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
      ),
    ]);
  }

  Widget _freeBottom() {
    const icons = [Icons.water_drop, Icons.grain, Icons.gesture, Icons.view_week, Icons.waves, Icons.cyclone];
    const keys = ['es_t_drop', 'es_t_serp', 'es_t_line', 'es_t_comb', 'es_t_wave', 'es_t_swirl'];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < icons.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: OChip(
                key: ValueKey('tool$i'),
                selected: tool == i,
                tooltip: ebT(lang, keys[i]),
                onTap: () => setState(() => tool = i),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icons[i], size: 20),
                  Text(ebT(lang, keys[i]), style: const TextStyle(fontSize: 11)),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < kEbruInks.length; i++)
            _swatch(kEbruInks[i], size: 26, selected: ink == i, key: ValueKey('ink$i'), onTap: () => setState(() => ink = i)),
        ]),
      ),
      const SizedBox(height: 6),
      Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 4, children: [
        OChip(
          key: const ValueKey('size'),
          tooltip: ebT(lang, 'es_size'),
          onTap: () => setState(() => size = (size + 1) % 3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++) Icon(Icons.circle, size: 7.0 + i * 4, color: i <= size ? null : Colors.white24),
          ]),
        ),
        OChip(
          key: const ValueKey('ground'),
          tooltip: ebT(lang, 'es_ground'),
          onTap: () => setState(() {
            groundIdx = (groundIdx + 1) % kEbruGrounds.length;
            fsnaps.add(fm.copy());
            final n = Marble(kEbruGrounds[groundIdx])..maxEdge = fm.maxEdge;
            n.blobs.addAll(fm.blobs);
            fm = n;
            _ver++;
          }),
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.format_color_fill, size: 18), const SizedBox(width: 4), _swatch(kEbruGrounds[groundIdx], size: 16)]),
        ),
        OChip(key: const ValueKey('clear'), tooltip: ebT(lang, 'es_clear'), onTap: _reset, child: const Icon(Icons.delete_sweep, size: 20)),
        OChip(key: const ValueKey('share'), tooltip: ebT(lang, 'es_share'), onTap: _export, child: const Icon(Icons.ios_share, size: 20)),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final total = lesson.steps.length;
    final styleName = ebT(lang, 'es_s${lesson.style}');
    return OScreen(
      bar: OBar(
        lang: lang,
        left: free ? '' : styleName,
        status: free ? ebT(lang, 'es_free') : ebT(lang, 'es_step', {'n': math.min(step + 1, total), 'm': total}),
        onUndo: (free ? fsnaps.isEmpty : snaps.isEmpty) || ended ? null : _undo,
        onReset: ended ? null : _reset,
        onHint: free || done || ended ? null : _hint,
        extra: [
          IconButton(
            key: const ValueKey('es_mode'),
            tooltip: ebT(lang, free ? 'es_guide' : 'es_free'),
            onPressed: ended || busy
                ? null
                : () => setState(() {
                      free = !free;
                      dragStart = null;
                      _ver++;
                    }),
            icon: Icon(free ? Icons.school : Icons.brush),
          ),
        ],
      ),
      top: free ? Text(ebT(lang, 'es_hint_free'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13)) : null,
      board: TapCanvas(
        key: const ValueKey('ebru-tray'),
        w: kTrayW,
        h: kTrayH,
        semantics: free ? ebT(lang, 'es_free') : (curStep == null ? ebT(lang, 'es_done') : _instruction(curStep!)),
        paint: _paint,
        onTap: _onTap,
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
      ),
      bottom: free ? _freeBottom() : _guideBottom(),
    );
  }
}

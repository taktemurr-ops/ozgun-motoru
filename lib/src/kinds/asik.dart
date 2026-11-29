import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:studio_core/app/services/audio.dart';
import 'package:studio_core/core/rng.dart';
import 'package:studio_core/core/strings.dart';

import '../core.dart';
import 'asik_logic.dart';

/// Aşık Oyunu metinleri (33 dil). Sıra:
/// tr en de es fr ar fa he ur ru uk pl cs ro hu el it pt nl sv da nb fi ja ko zh hi bn id ms th vi fil
const Map<String, List<String>> kAsikTexts = {
  'as_goal': ['Halkadan {n} aşık çıkar', 'Knock {n} knucklebones out of the ring', 'Stoße {n} Knöchel aus dem Ring', 'Saca {n} tabas del círculo', 'Sortez {n} osselets du cercle', 'أخرج {n} كعاب من الدائرة', '{n} قاپ را از دایره بیرون بینداز', 'הוציאו {n} עצמות מהמעגל', 'دائرے سے {n} ہڈیاں باہر نکالیں', 'Выбей {n} альчиков из круга', 'Вибий {n} бабок із кола', 'Wybij {n} kostek z koła', 'Vyraž {n} kůstek z kruhu', 'Scoate {n} arșice din cerc', 'Üss ki {n} bokacsontot a körből', 'Βγάλε {n} αστραγάλους από τον κύκλο', 'Fai uscire {n} astragali dal cerchio', 'Tira {n} ossinhos do círculo', 'Stoot {n} bikkels uit de ring', 'Slå ut {n} knotor ur ringen', 'Slå {n} knogler ud af ringen', 'Slå {n} knokler ut av ringen', 'Lyö {n} nilkkaluuta ulos renkaasta', '輪から骨を{n}個はじき出そう', '원 밖으로 뼈 {n}개를 쳐내세요', '把{n}块羊拐打出圈外', 'घेरे से {n} हड्डियाँ बाहर निकालें', 'বৃত্ত থেকে {n}টি হাড় বের করো', 'Keluarkan {n} tulang dari lingkaran', 'Keluarkan {n} tulang dari bulatan', 'ดีดกระดูก {n} ชิ้นออกจากวง', 'Đánh {n} xương ra khỏi vòng', 'Patalsikin ang {n} buto sa bilog'],
  'as_drag': ['Sakayı geri çek, nişan al ve bırak', 'Pull the shooter back, aim and let go', 'Zieh den Werfer zurück, ziele und lass los', 'Tira hacia atrás, apunta y suelta', 'Tirez le lanceur en arrière, visez et lâchez', 'اسحب الرامية للخلف، صوّب ثم أفلت', 'سنگ پرتاب را عقب بکش، نشانه بگیر و رها کن', 'משכו את הזורקת אחורה, כוונו ושחררו', 'پھینکنے والی ہڈی پیچھے کھینچیں، نشانہ لیں اور چھوڑیں', 'Оттяни биту назад, прицелься и отпусти', 'Відтягни биту, націлься й відпусти', 'Odciągnij miotacz, wyceluj i puść', 'Natáhni vrhač, zamiř a pusť', 'Trage aruncătorul înapoi, ochește și dă drumul', 'Húzd hátra a dobócsontot, célozz, engedd el', 'Τράβα πίσω, σημάδεψε και άφησε', 'Tira indietro il lanciatore, mira e lascia', 'Puxa para trás, aponta e larga', 'Trek de werper terug, mik en laat los', 'Dra tillbaka, sikta och släpp', 'Træk kasteren tilbage, sigt og slip', 'Trekk kasteren tilbake, sikt og slipp', 'Vedä heittoluu taakse, tähtää ja päästä', '投げ骨を引いて狙い、離そう', '던질 뼈를 뒤로 당겨 겨누고 놓으세요', '把投掷拐往后拉，瞄准后松手', 'फेंकने वाली हड्डी पीछे खींचें, निशाना लगाएँ, छोड़ें', 'ছোড়ার হাড় পেছনে টেনে নিশানা করে ছাড়ো', 'Tarik pelempar ke belakang, bidik, lalu lepas', 'Tarik pelontar ke belakang, bidik dan lepaskan', 'ดึงกระดูกลูกยิงถอยหลัง เล็ง แล้วปล่อย', 'Kéo xương ném lùi lại, ngắm rồi thả', 'Hilahin pabalik ang pamato, umasinta at bitawan'],
  'as_lucky': ['Şanslı yüz! Bir atış daha', 'Lucky side! One more throw', 'Glücksseite! Noch ein Wurf', '¡Cara de la suerte! Otro tiro', 'Face chanceuse ! Un lancer de plus', 'وجه الحظ! رمية إضافية', 'روی خوش‌شانس! یک پرتاب دیگر', 'צד המזל! עוד זריקה', 'خوش قسمت رخ! ایک اور پھینک', 'Счастливая сторона! Ещё бросок', 'Щаслива сторона! Ще кидок', 'Szczęśliwa strona! Jeszcze jeden rzut', 'Šťastná strana! Ještě jeden hod', 'Fața norocoasă! Încă o aruncare', 'Szerencsés oldal! Még egy dobás', 'Τυχερή πλευρά! Άλλη μία ρίψη', 'Lato fortunato! Un altro tiro', 'Lado da sorte! Mais um lançamento', 'Gelukskant! Nog een worp', 'Tursida! Ett kast till', 'Heldig side! Et kast mere', 'Heldig side! Ett kast til', 'Onnenpuoli! Vielä yksi heitto', 'ラッキーな面！もう一投', '행운의 면! 한 번 더', '幸运面！再投一次', 'भाग्यशाली पहलू! एक और फेंक', 'ভাগ্যের পিঠ! আরেকবার ছোড়ো', 'Sisi beruntung! Satu lemparan lagi', 'Muka bertuah! Satu lagi balingan', 'ด้านโชคดี! ยิงอีกครั้ง', 'Mặt may mắn! Thêm một lượt ném', 'Masuwerteng gilid! Isa pang hagis'],
  'as_throws': ['Atış', 'Throws', 'Würfe', 'Tiros', 'Lancers', 'رميات', 'پرتاب', 'זריקות', 'پھینک', 'Броски', 'Кидки', 'Rzuty', 'Hody', 'Aruncări', 'Dobások', 'Ρίψεις', 'Tiri', 'Lançamentos', 'Worpen', 'Kast', 'Kast', 'Kast', 'Heitot', '投数', '던지기', '投掷', 'फेंक', 'ছোড়া', 'Lemparan', 'Balingan', 'ครั้ง', 'Lượt ném', 'Hagis'],
};

String asT(String lang, String key, [Map<String, Object> a = const {}]) {
  var s = Strings.pick(kAsikTexts[key]!, lang);
  a.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

class AsikPuzzle extends OPuzzle {
  final AsikLevel level;
  const AsikPuzzle(this.level);
}

class AsikKind extends OzgunKind {
  @override
  String get id => 'asik';
  const AsikKind();

  @override
  OPuzzle? make(int d, SeededRandom r) => AsikPuzzle(AsikLevel.make(d, r));

  @override
  bool check(OPuzzle p) {
    if (p is! AsikPuzzle) return false;
    final lv = p.level;
    if (lv.need > lv.bones.length || lv.throws < 3) return false;
    // Aşıklar halkanın içinde ve üst üste değil.
    for (var i = 0; i < lv.bones.length; i++) {
      final (x, y) = lv.bones[i];
      if ((x - 50) * (x - 50) + (y - 60) * (y - 60) > (kRingR - 4) * (kRingR - 4)) return false;
      for (var j = i + 1; j < lv.bones.length; j++) {
        final (u, v) = lv.bones[j];
        if ((x - u) * (x - u) + (y - v) * (y - v) < (2 * kBoneR) * (2 * kBoneR)) return false;
      }
    }
    return true;
  }

  @override
  Widget build(OzgunPlay play) => AsikView(play: play);
}

class AsikView extends StatefulWidget {
  final OzgunPlay play;
  const AsikView({super.key, required this.play});

  @override
  State<AsikView> createState() => _AsikViewState();
}

class _AsikViewState extends State<AsikView> with SingleTickerProviderStateMixin {
  late final AsikLevel lv = (widget.play.puzzle as AsikPuzzle).level;
  late AsikSim sim = AsikSim(lv);
  late final Ticker _ticker;
  Offset? pull; // parmak konumu (mantıksal)
  bool ended = false;
  String note = '';
  int _lastWon = 0;
  final _clock = Stopwatch()..start();

  String get lang => widget.play.lang;

  @override
  void initState() {
    super.initState();
    note = asT(lang, 'as_drag');
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration _) {
    if (!sim.busy || ended) return;
    final hadShooter = sim.shooter != null;
    for (var k = 0; k < 2; k++) {
      sim.step();
    }
    if (sim.won > _lastWon) {
      _lastWon = sim.won;
      widget.play.sfx(Sfx.place);
    }
    if (hadShooter && sim.shooter == null && goodFace(sim.lastFace)) {
      note = asT(lang, 'as_lucky');
      widget.play.sfx(Sfx.unlock);
    }
    setState(() {});
    if (sim.finished) _end();
  }

  void _end() {
    if (ended) return;
    ended = true;
    final secs = _clock.elapsed.inSeconds;
    if (sim.victory) {
      final spare = sim.throwsLeft;
      widget.play.sfx(Sfx.win);
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) widget.play.win(score: sim.won * 100 + spare * 50, stars: spare >= 2 ? 3 : (spare == 1 ? 2 : 1), seconds: secs);
      });
    } else {
      Future.delayed(const Duration(milliseconds: 700), () {
        if (mounted) widget.play.lose(seconds: secs, headline: '${sim.won} / ${lv.need}');
      });
    }
  }

  void _release() {
    final p = pull;
    pull = null;
    if (p == null) return;
    final v = (const Offset(AsikSim.startX, AsikSim.startY) - p) / 30;
    if (sim.fling(v.dx, v.dy)) {
      widget.play.sfx(Sfx.tap);
      note = '';
    }
    setState(() {});
  }

  void _restart() {
    setState(() {
      sim = AsikSim(lv);
      ended = false;
      _lastWon = 0;
      note = asT(lang, 'as_drag');
    });
  }

  @override
  Widget build(BuildContext context) {
    return OScreen(
      bar: OBar(
        lang: lang,
        left: '${sim.won}/${lv.need}',
        status: '${asT(lang, 'as_throws')}: ${sim.throwsLeft}',
        onReset: ended ? null : _restart,
      ),
      top: Text(note.isEmpty ? asT(lang, 'as_goal', {'n': lv.need}) : note,
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
      board: TapCanvas(
        w: kAsikW,
        h: kAsikH,
        semantics: asT(lang, 'as_goal', {'n': lv.need}),
        paint: _paint,
        onPanStart: (p) {
          if (sim.busy || ended) return;
          if ((p - const Offset(AsikSim.startX, AsikSim.startY)).distance < 18) setState(() => pull = p);
        },
        onPanUpdate: (p) {
          if (pull != null) setState(() => pull = p);
        },
        onPanEnd: _release,
      ),
    );
  }

  void _bone(Canvas c, Offset o, double r, Color fillC, double ang, {int face = -1}) {
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(ang);
    final k = r / 12;
    final body = Path()
      ..moveTo(-12 * k, -5 * k)
      ..quadraticBezierTo(-14 * k, -11 * k, -6 * k, -9 * k)
      ..quadraticBezierTo(0, -4 * k, 6 * k, -9 * k)
      ..quadraticBezierTo(14 * k, -11 * k, 12 * k, -5 * k)
      ..quadraticBezierTo(15 * k, 4 * k, 8 * k, 9 * k)
      ..quadraticBezierTo(0, 6 * k, -8 * k, 9 * k)
      ..quadraticBezierTo(-15 * k, 4 * k, -12 * k, -5 * k)
      ..close();
    c.drawPath(body.shift(Offset(0, 0.8 * k)), Paint()..color = const Color(0x55000000));
    c.drawPath(body, Paint()..color = fillC);
    c.drawPath(body, Paint()
      ..color = const Color(0xFF8C7556)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.4);
    if (face == 0) c.drawCircle(Offset.zero, 2.2 * k, Paint()..color = const Color(0xFFB5452E));
    c.restore();
  }

  void _paint(Canvas c) {
    const full = Rect.fromLTWH(0, 0, kAsikW, kAsikH);
    c.drawRect(full, Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
        Color(0xFFB9925E),
        Color(0xFFA07A48),
      ]).createShader(full));
    // Çimen tutamları ve toprak lekeleri (sabit tohum).
    final rnd = math.Random(5);
    for (var i = 0; i < 40; i++) {
      final o = Offset(rnd.nextDouble() * kAsikW, rnd.nextDouble() * kAsikH);
      c.drawCircle(o, 0.6 + rnd.nextDouble(), Paint()..color = const Color(0x22000000));
    }
    for (var i = 0; i < 14; i++) {
      final o = Offset(rnd.nextDouble() * kAsikW, rnd.nextDouble() * kAsikH);
      for (var k = -1; k <= 1; k++) {
        c.drawLine(o, o + Offset(k * 1.2, -2.5), Paint()
          ..color = const Color(0x886B8A3A)
          ..strokeWidth = 0.5);
      }
    }
    // Halka (tebeşir).
    c.drawCircle(const Offset(50, 60), kRingR, Paint()
      ..color = const Color(0xCCF4EBD6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2);
    // Atış çizgisi.
    c.drawLine(const Offset(30, AsikSim.startY + 6), const Offset(70, AsikSim.startY + 6), Paint()
      ..color = const Color(0x99F4EBD6)
      ..strokeWidth = 0.8);
    for (final s in lv.stones) {
      c.drawCircle(Offset(s.$1, s.$2 + 0.6), s.$3, Paint()..color = const Color(0x55000000));
      c.drawCircle(Offset(s.$1, s.$2), s.$3, Paint()..color = const Color(0xFF8A8B85));
    }
    // Kazanılan aşıklar: üstte dizilir.
    var won = 0;
    for (var i = 0; i < sim.bones.length; i++) {
      final b = sim.bones[i];
      if (b.out) {
        _bone(c, Offset(8 + won * 9.0, 8), kBoneR * 0.8, const Color(0xFFF1E6CF), 0);
        won++;
        continue;
      }
      _bone(c, Offset(b.x, b.y), kBoneR, const Color(0xFFF1E6CF), (i * 0.7) % 1.2 - 0.6);
    }
    for (var k = 0; k < lv.need; k++) {
      if (k >= won) {
        c.drawCircle(Offset(8 + k * 9.0, 8), 2.6, Paint()
          ..color = const Color(0x88F4EBD6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5);
      }
    }
    // Saka (kırmızıya boyanmış atış aşığı).
    final s = sim.shooter;
    if (s != null) {
      _bone(c, Offset(s.x, s.y), kShooterR, const Color(0xFFC0503A), s.x * 0.2);
    } else if (!ended && sim.throwsLeft > 0) {
      final p = pull;
      final at = p == null
          ? const Offset(AsikSim.startX, AsikSim.startY)
          : const Offset(AsikSim.startX, AsikSim.startY) +
              Offset.fromDirection((p - const Offset(AsikSim.startX, AsikSim.startY)).direction,
                  math.min(12, (p - const Offset(AsikSim.startX, AsikSim.startY)).distance));
      if (p != null) {
        // Nişan çizgisi: çekişin tersi yönünde.
        final dir = const Offset(AsikSim.startX, AsikSim.startY) - p;
        final len = math.min(dir.distance / 30, 1.0);
        final u = dir.distance == 0 ? Offset.zero : dir / dir.distance;
        for (var k = 1; k <= 10; k++) {
          c.drawCircle(const Offset(AsikSim.startX, AsikSim.startY) + u * (k * 6.0 * (0.5 + len)), 0.7,
              Paint()..color = const Color(0xCCFFFFFF));
        }
        c.drawLine(at, const Offset(AsikSim.startX - 8, AsikSim.startY + 4), Paint()
          ..color = const Color(0xFF5B4636)
          ..strokeWidth = 0.6);
        c.drawLine(at, const Offset(AsikSim.startX + 8, AsikSim.startY + 4), Paint()
          ..color = const Color(0xFF5B4636)
          ..strokeWidth = 0.6);
      }
      _bone(c, at, kShooterR, const Color(0xFFC0503A), 0, face: sim.lastFace == 0 ? 0 : -1);
    }
  }
}

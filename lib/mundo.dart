import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'estilo.dart';
import 'main.dart';

/// Datos de cada mascota: nombre bonito, rareza y color
class _Especie {
  const _Especie(this.nombre, this.rareza, this.color);
  final String nombre, rareza;
  final Color color;
}

const _especies = {
  'gatito': _Especie('Gatito', 'comun', Color(0xFFFFB066)),
  'conejo': _Especie('Conejo', 'comun', Color(0xFFF5F0F0)),
  'slime': _Especie('Slime', 'comun', Color(0xFF6BE08C)),
  'zorro': _Especie('Zorro', 'rara', Color(0xFFFF7A33)),
  'pulpo': _Especie('Pulpo', 'rara', Color(0xFFB57BFF)),
  'fantasma': _Especie('Fantasma', 'rara', Color(0xFFE8F4FF)),
  'dragon': _Especie('Dragón', 'epica', Color(0xFFE5393F)),
  'robot': _Especie('Robot', 'epica', Color(0xFF9AA7B8)),
  'rana': _Especie('Rana', 'comun', Color(0xFF4CAF50)),
  'pollito': _Especie('Pollito', 'comun', Color(0xFFFFE066)),
  'panda': _Especie('Panda', 'rara', Color(0xFFF4F4F4)),
  'pinguino': _Especie('Pingüino', 'rara', Color(0xFF37474F)),
  'buho': _Especie('Búho', 'rara', Color(0xFFA9794B)),
  'unicornio': _Especie('Unicornio', 'epica', Color(0xFFFFEAF6)),
  'lobo': _Especie('Lobo', 'epica', Color(0xFF8E99A8)),
  'kitsune': _Especie('Kitsune', 'epica', Color(0xFF7FD8FF)),
};

const _juegos = {
  'saltador': ['Saltador', 'Salta los obstáculos con tu mascota. Toca la pantalla para saltar.'],
  'carriles': ['Carriles', 'Corre por 3 carriles: desliza a los lados para esquivar, hacia arriba para saltar. Junta monedas.'],
  'atrapa': ['Atrapa', 'Mueve a tu mascota con el dedo y atrapa las frutas. Esquiva las bombas (3 vidas).'],
  'parejas': ['Parejas', 'Encuentra las 6 parejas de animales lo más rápido que puedas, con pocos errores.'],
};

String nombresDe(String rareza) => _especies.values
    .where((e) => e.rareza == rareza)
    .map((e) => e.nombre)
    .join(', ');

String _rareza(String r) =>
    r == 'comun' ? 'Común' : (r == 'rara' ? 'Rara' : 'Épica');

/// Mascota dibujada con formas simples (original, sin personajes de nadie)
class Mascota extends StatefulWidget {
  const Mascota(this.especie,
      {super.key,
      this.lado = 80,
      this.animada = true,
      this.sombrero,
      this.gafas,
      this.animo = 1});
  final String especie;
  final String? sombrero, gafas;
  final double animo;
  final double lado;
  final bool animada;

  @override
  State<Mascota> createState() => _MascotaState();
}

class _MascotaState extends State<Mascota> with SingleTickerProviderStateMixin {
  late final AnimationController mov;

  @override
  void initState() {
    super.initState();
    mov = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900));
    if (widget.animada && !modoLigero.value) mov.repeat(reverse: true);
  }

  @override
  void dispose() {
    mov.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: mov,
      builder: (_, __) => CustomPaint(
        size: Size(widget.lado, widget.lado),
        painter: _PintorMascota(
            widget.especie, mov.value, widget.sombrero, widget.gafas, widget.animo),
      ),
    );
  }
}

class _PintorMascota extends CustomPainter {
  _PintorMascota(this.especie, this.t, this.sombrero, this.gafas, this.animo);
  final double animo;
  final String? sombrero, gafas;
  final String especie;
  final double t;

  @override
  void paint(Canvas c, Size s) {
    final e = _especies[especie] ?? _especies['gatito']!;
    final l = s.width;
    final salto = -sin(t * pi) * l * 0.05;
    c.translate(0, salto);
    final cuerpo = Paint()..color = e.color;
    final oscuro = Paint()..color = Color.alphaBlend(const Color(0x55000000), e.color);
    final negro = Paint()..color = const Color(0xFF1B1B1B);
    final blanco = Paint()..color = Colors.white;
    final centro = Offset(l / 2, l * 0.58);
    final r = l * 0.34;

    // detalles de atrás
    switch (especie) {
      case 'gatito':
      case 'zorro':
      case 'lobo':
      case 'buho':
      case 'kitsune':
        for (final lado in [-1, 1]) {
          final p = Path()
            ..moveTo(centro.dx + lado * r * 0.25, centro.dy - r * 0.8)
            ..lineTo(centro.dx + lado * r * 0.95, centro.dy - r * 1.35)
            ..lineTo(centro.dx + lado * r * 0.95, centro.dy - r * 0.35)
            ..close();
          c.drawPath(p, cuerpo);
        }
        break;
      case 'conejo':
        for (final lado in [-1, 1]) {
          c.drawOval(
              Rect.fromCenter(
                  center: Offset(centro.dx + lado * r * 0.45, centro.dy - r * 1.35),
                  width: r * 0.5,
                  height: r * 1.3),
              cuerpo);
        }
        break;
      case 'dragon':
        for (final lado in [-1, 1]) {
          c.drawOval(
              Rect.fromCenter(
                  center: Offset(centro.dx + lado * r * 1.1, centro.dy - r * 0.1),
                  width: r * 0.8,
                  height: r * 1.0),
              oscuro);
          final cuerno = Path()
            ..moveTo(centro.dx + lado * r * 0.4, centro.dy - r * 0.8)
            ..lineTo(centro.dx + lado * r * 0.6, centro.dy - r * 1.5)
            ..lineTo(centro.dx + lado * r * 0.8, centro.dy - r * 0.7)
            ..close();
          c.drawPath(cuerno, Paint()..color = const Color(0xFFFFE08A));
        }
        break;
      case 'panda':
        for (final lado in [-1, 1]) {
          c.drawCircle(Offset(centro.dx + lado * r * 0.78, centro.dy - r * 0.78), r * 0.32, negro);
        }
        break;
      case 'unicornio':
        final cuerno = Path()
          ..moveTo(centro.dx - r * 0.16, centro.dy - r * 0.85)
          ..lineTo(centro.dx, centro.dy - r * 1.75)
          ..lineTo(centro.dx + r * 0.16, centro.dy - r * 0.85)
          ..close();
        c.drawPath(cuerno, Paint()..color = const Color(0xFFFFD84D));
        c.drawCircle(Offset(centro.dx - r * 0.95, centro.dy - r * 0.1), r * 0.4,
            Paint()..color = const Color(0xFFFF9ACB));
        c.drawCircle(Offset(centro.dx - r * 0.85, centro.dy + r * 0.4), r * 0.3,
            Paint()..color = const Color(0xFF9AD7FF));
        break;
      case 'pinguino':
        for (final lado in [-1, 1]) {
          c.drawOval(
              Rect.fromCenter(
                  center: Offset(centro.dx + lado * r * 1.0, centro.dy + r * 0.2),
                  width: r * 0.5,
                  height: r * 1.1),
              oscuro);
        }
        break;
      case 'robot':
        c.drawLine(Offset(centro.dx, centro.dy - r), Offset(centro.dx, centro.dy - r * 1.5),
            Paint()..color = e.color..strokeWidth = l * 0.03);
        c.drawCircle(Offset(centro.dx, centro.dy - r * 1.55), l * 0.05,
            Paint()..color = const Color(0xFFFF4D6A));
        break;
      case 'pulpo':
        for (var i = 0; i < 4; i++) {
          final x = centro.dx - r * 0.75 + i * r * 0.5;
          c.drawOval(
              Rect.fromCenter(
                  center: Offset(x, centro.dy + r * 0.95 + sin(t * pi + i) * l * 0.02),
                  width: r * 0.42,
                  height: r * 0.8),
              cuerpo);
        }
        break;
    }

    // cuerpo
    if (especie == 'robot') {
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: centro, width: r * 2, height: r * 1.7),
              Radius.circular(r * 0.3)),
          cuerpo);
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: centro, width: r * 1.6, height: r * 1.2),
              Radius.circular(r * 0.2)),
          oscuro);
    } else if (especie == 'fantasma') {
      final p = Path()
        ..moveTo(centro.dx - r, centro.dy + r)
        ..lineTo(centro.dx - r, centro.dy)
        ..arcToPoint(Offset(centro.dx + r, centro.dy), radius: Radius.circular(r))
        ..lineTo(centro.dx + r, centro.dy + r)
        ..lineTo(centro.dx + r * 0.5, centro.dy + r * 0.75)
        ..lineTo(centro.dx, centro.dy + r)
        ..lineTo(centro.dx - r * 0.5, centro.dy + r * 0.75)
        ..close();
      c.drawPath(p, cuerpo);
    } else if (especie == 'slime') {
      c.drawOval(
          Rect.fromCenter(
              center: Offset(centro.dx, centro.dy + r * 0.15),
              width: r * 2.2 + sin(t * pi) * r * 0.1,
              height: r * 1.7),
          cuerpo);
    } else {
      c.drawCircle(centro, r, cuerpo);
    }
    if (especie == 'zorro') {
      c.drawOval(
          Rect.fromCenter(
              center: Offset(centro.dx, centro.dy + r * 0.45), width: r * 1.3, height: r * 0.8),
          blanco);
    }

    if (especie == 'panda') {
      for (final lado in [-1, 1]) {
        c.drawOval(
            Rect.fromCenter(
                center: Offset(centro.dx + lado * r * 0.42, centro.dy - r * 0.05),
                width: r * 0.55,
                height: r * 0.7),
            negro);
      }
    } else if (especie == 'pinguino') {
      c.drawOval(
          Rect.fromCenter(
              center: Offset(centro.dx, centro.dy + r * 0.3), width: r * 1.5, height: r * 1.3),
          blanco);
      for (final lado in [-1, 1]) {
        c.drawCircle(Offset(centro.dx + lado * r * 0.42, centro.dy - r * 0.05), r * 0.3, blanco);
      }
    } else if (especie == 'buho') {
      for (final lado in [-1, 1]) {
        c.drawCircle(Offset(centro.dx + lado * r * 0.42, centro.dy - r * 0.05), r * 0.36,
            Paint()..color = const Color(0xFFFFF3D6));
      }
    }

    // cara
    final oy = centro.dy - r * 0.05;
    final ox = r * 0.42;
    if (especie == 'rana') {
      for (final lado in [-1, 1]) {
        final o = Offset(centro.dx + lado * r * 0.55, centro.dy - r * 0.85);
        c.drawCircle(o, r * 0.3, cuerpo);
        c.drawCircle(o, r * 0.24, blanco);
        c.drawCircle(o, r * 0.12, negro);
      }
    } else if (especie == 'robot') {
      for (final lado in [-1, 1]) {
        c.drawRect(
            Rect.fromCenter(center: Offset(centro.dx + lado * ox, oy), width: r * 0.32, height: r * 0.32),
            Paint()..color = const Color(0xFF5CF2FF));
      }
    } else {
      for (final lado in [-1, 1]) {
        c.drawCircle(Offset(centro.dx + lado * ox, oy), r * 0.17, negro);
        c.drawCircle(Offset(centro.dx + lado * ox + r * 0.05, oy - r * 0.06), r * 0.06, blanco);
      }
    }
    final boca = Path()
      ..moveTo(centro.dx - r * 0.18, oy + r * 0.35)
      ..quadraticBezierTo(centro.dx, oy + r * (0.25 + 0.3 * animo), centro.dx + r * 0.18, oy + r * 0.35);
    c.drawPath(
        boca,
        Paint()
          ..color = const Color(0xFF1B1B1B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = l * 0.025
          ..strokeCap = StrokeCap.round);
    if (especie == 'pollito' || especie == 'pinguino') {
      final pico = Path()
        ..moveTo(centro.dx - r * 0.2, oy + r * 0.25)
        ..lineTo(centro.dx + r * 0.2, oy + r * 0.25)
        ..lineTo(centro.dx, oy + r * 0.55)
        ..close();
      c.drawPath(pico, Paint()..color = const Color(0xFFFF9F1C));
    }
    c.drawCircle(Offset(centro.dx - r * 0.75, oy + r * 0.3), r * 0.13, Paint()..color = const Color(0x44FF4D6A));
    c.drawCircle(Offset(centro.dx + r * 0.75, oy + r * 0.3), r * 0.13, Paint()..color = const Color(0x44FF4D6A));
    _dibujarAccesorios(c, centro, r, oy, ox, l);
  }

  void _dibujarAccesorios(Canvas c, Offset centro, double r, double oy, double ox, double l) {
    final cx = centro.dx;
    final cy = centro.dy;
    switch (sombrero) {
      case 'gorra':
        c.drawArc(Rect.fromCenter(center: Offset(cx, cy - r * 0.78), width: r * 1.6, height: r * 1.0),
            pi, pi, true, Paint()..color = const Color(0xFFE5393F));
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(cx - r * 0.1, cy - r * 0.86, r * 1.1, r * 0.16), Radius.circular(r * 0.08)),
            Paint()..color = const Color(0xFFB02A30));
        break;
      case 'lazo':
        final rosa = Paint()..color = const Color(0xFFFF6FA8);
        final p = Offset(cx + r * 0.6, cy - r * 0.95);
        c.drawPath(
            Path()
              ..moveTo(p.dx, p.dy)
              ..lineTo(p.dx - r * 0.5, p.dy - r * 0.25)
              ..lineTo(p.dx - r * 0.5, p.dy + r * 0.25)
              ..close(),
            rosa);
        c.drawPath(
            Path()
              ..moveTo(p.dx, p.dy)
              ..lineTo(p.dx + r * 0.5, p.dy - r * 0.25)
              ..lineTo(p.dx + r * 0.5, p.dy + r * 0.25)
              ..close(),
            rosa);
        c.drawCircle(p, r * 0.13, Paint()..color = const Color(0xFFD63F82));
        break;
      case 'mago':
        c.drawPath(
            Path()
              ..moveTo(cx - r * 0.6, cy - r * 0.72)
              ..lineTo(cx + r * 0.1, cy - r * 1.65)
              ..lineTo(cx + r * 0.6, cy - r * 0.72)
              ..close(),
            Paint()..color = const Color(0xFF6A3FD4));
        c.drawOval(Rect.fromCenter(center: Offset(cx, cy - r * 0.72), width: r * 1.7, height: r * 0.26),
            Paint()..color = const Color(0xFF55329F));
        c.drawCircle(Offset(cx + r * 0.05, cy - r * 1.05), r * 0.08, Paint()..color = const Color(0xFFFFD84D));
        break;
      case 'corona':
        c.drawPath(
            Path()
              ..moveTo(cx - r * 0.6, cy - r * 0.72)
              ..lineTo(cx - r * 0.6, cy - r * 1.3)
              ..lineTo(cx - r * 0.3, cy - r * 1.02)
              ..lineTo(cx, cy - r * 1.4)
              ..lineTo(cx + r * 0.3, cy - r * 1.02)
              ..lineTo(cx + r * 0.6, cy - r * 1.3)
              ..lineTo(cx + r * 0.6, cy - r * 0.72)
              ..close(),
            Paint()..color = const Color(0xFFFFC53D));
        break;
    }
    final trazo = Paint()
      ..color = const Color(0xFF1B1B1B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = l * 0.03;
    switch (gafas) {
      case 'sol':
        for (final lado in [-1, 1]) {
          c.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(center: Offset(cx + lado * ox, oy), width: r * 0.62, height: r * 0.4),
                  Radius.circular(r * 0.12)),
              Paint()..color = const Color(0xDD111111));
        }
        c.drawLine(Offset(cx - ox + r * 0.3, oy), Offset(cx + ox - r * 0.3, oy), trazo);
        break;
      case 'redondas':
        for (final lado in [-1, 1]) {
          c.drawCircle(Offset(cx + lado * ox, oy), r * 0.28, trazo);
        }
        c.drawLine(Offset(cx - ox + r * 0.28, oy), Offset(cx + ox - r * 0.28, oy), trazo);
        break;
      case 'corazon':
        for (final lado in [-1, 1]) {
          final e = Offset(cx + lado * ox, oy);
          final rosa = Paint()..color = const Color(0xFFFF4D8D);
          c.drawCircle(e + Offset(-r * 0.12, -r * 0.05), r * 0.17, rosa);
          c.drawCircle(e + Offset(r * 0.12, -r * 0.05), r * 0.17, rosa);
          c.drawPath(
              Path()
                ..moveTo(e.dx - r * 0.27, e.dy)
                ..lineTo(e.dx + r * 0.27, e.dy)
                ..lineTo(e.dx, e.dy + r * 0.3)
                ..close(),
              rosa);
        }
        break;
      case 'estrella':
        for (final lado in [-1, 1]) {
          final e = Offset(cx + lado * ox, oy);
          c.drawCircle(e, r * 0.28, Paint()..color = const Color(0xCCFFD84D));
          c.drawCircle(e, r * 0.28, Paint()..color = const Color(0xFFFF9F1C)..style = PaintingStyle.stroke..strokeWidth = l * 0.025);
          c.drawCircle(e + Offset(-r * 0.08, -r * 0.08), r * 0.07, Paint()..color = const Color(0xCCFFFFFF));
        }
        break;
    }
  }

  @override
  bool shouldRepaint(_PintorMascota old) =>
      old.t != t ||
      old.especie != especie ||
      old.sombrero != sombrero ||
      old.gafas != gafas ||
      old.animo != animo;
}

// ---------------------------------------------------------------------------

/// Pantalla del mundo: monedas gratis, mascotas, huevos y juegos
class PantallaMundo extends StatefulWidget {
  const PantallaMundo({super.key, this.incrustado = false});
  final bool incrustado;

  @override
  State<PantallaMundo> createState() => _PantallaMundoState();
}

class _PantallaMundoState extends State<PantallaMundo> {
  int monedas = 0;
  int gemas = 0;
  DateTime? ultimaComida;
  DateTime? ultimoMimo;
  String? sombrero;
  String? gafas;
  Set<String> misAccesorios = {};
  List<Map<String, dynamic>> catMascotas = [];
  List<Map<String, dynamic>> catAccesorios = [];
  String? puesta;
  String? ultimo;
  Set<String> mias = {};
  List<Map<String, dynamic>> top = [];
  Map<String, dynamic>? miPuesto;
  bool cargando = true;
  bool ocupado = false;
  String juego = 'saltador';

  @override
  void initState() {
    super.initState();
    iniciar();
  }

  Future<void> iniciar() async {
    try {
      final g = await db.rpc('reclamar_premios') as int;
      if (g > 0 && mounted) {
        avisar(context, '¡Ganaste $g gemas por tu puesto de la semana pasada!');
      }
    } catch (_) {}
    await cargar();
  }

  Future<void> cargar() async {
    try {
      final id = db.auth.currentUser!.id;
      final p = await db
          .from('perfiles')
          .select('monedas, gemas, mascota, mascota_sombrero, mascota_gafas, ultimo_diario, ultima_comida, ultimo_mimo')
          .eq('id', id)
          .maybeSingle();
      final m = await db.from('mascotas_dueno').select('especie') as List;
      final cm = await db
          .from('mascotas_catalogo')
          .select('especie, rareza, precio, gemas, exclusiva') as List;
      final ca = await db
          .from('accesorios_catalogo')
          .select('clave, tipo, nombre, precio, gemas') as List;
      final ma = await db.from('accesorios_dueno').select('clave') as List;
      final t = await db
          .rpc('top_semanal', params: {'j': juego, 'lim': 10}) as List;
      final yo = await db.rpc('mi_puesto', params: {'j': juego}) as List;
      if (!mounted) return;
      setState(() {
        monedas = (p?['monedas'] as num?)?.toInt() ?? 0;
        gemas = (p?['gemas'] as num?)?.toInt() ?? 0;
        ultimaComida = DateTime.tryParse('${p?['ultima_comida'] ?? ''}');
        ultimoMimo = DateTime.tryParse('${p?['ultimo_mimo'] ?? ''}');
        sombrero = p?['mascota_sombrero'] as String?;
        gafas = p?['mascota_gafas'] as String?;
        catMascotas = [for (final x in cm) Map<String, dynamic>.from(x as Map)];
        catAccesorios = [for (final x in ca) Map<String, dynamic>.from(x as Map)];
        misAccesorios = {for (final x in ma) (x as Map)['clave'] as String};
        puesta = p?['mascota'] as String?;
        ultimo = p?['ultimo_diario'] as String?;
        mias = {for (final x in m) (x as Map)['especie'] as String};
        top = [for (final x in t) Map<String, dynamic>.from(x as Map)];
        miPuesto = yo.isEmpty ? null : Map<String, dynamic>.from(yo.first as Map);
        cargando = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => cargando = false);
        avisar(context, textoError(e));
      }
    }
  }

  Future<void> hacer(Future<void> Function() accion) async {
    if (ocupado) return;
    setState(() => ocupado = true);
    try {
      await accion();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    await cargar();
    if (mounted) setState(() => ocupado = false);
  }

  // 1 = recién atendida, 0 = hace un día o más
  double nivel(DateTime? cuando) {
    if (cuando == null) return 0;
    final horas = DateTime.now().difference(cuando).inMinutes / 60;
    return (1 - horas / 24).clamp(0.0, 1.0).toDouble();
  }

  double get animo => (nivel(ultimaComida) + nivel(ultimoMimo)) / 2;

  bool get hoyReclamado {
    final u = ultimo;
    if (u == null) return false;
    final ahora = DateTime.now().toUtc().subtract(const Duration(hours: 6));
    final hoy =
        '${ahora.year}-${ahora.month.toString().padLeft(2, '0')}-${ahora.day.toString().padLeft(2, '0')}';
    return u == hoy;
  }

  Future<void> reclamar() => hacer(() async {
        final n = await db.rpc('reclamar_diario') as int;
        if (mounted) avisar(context, '¡Ganaste $n monedas!');
      });

  Future<void> abrirHuevo() => hacer(() async {
        final r = await db.rpc('abrir_huevo') as List;
        final f = Map<String, dynamic>.from(r.first as Map);
        final e = f['especie'] as String;
        final nueva = f['nueva'] == true;
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
            title: Text(nueva ? '¡Nueva mascota!' : 'Ya la tenías'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Mascota(e, lado: 120),
              Text('${_especies[e]?.nombre ?? e} · ${_rareza(_especies[e]?.rareza ?? 'comun')}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              if (!nueva) const Text('Te regresamos 40 monedas'),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Genial')),
            ],
          ),
        );
      });

  Future<void> regalar() async {
    final id = TextEditingController();
    final n = TextEditingController(text: '10');
    final seguir = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Regalar monedas'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: id,
              keyboardType: TextInputType.number,
              maxLength: 8,
              decoration: const InputDecoration(labelText: 'ID de 8 números')),
          TextField(
              controller: n,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Monedas (1 a 50, máx. 50 al día)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Mandar')),
        ],
      ),
    );
    final c = id.text.trim();
    final cantidad = int.tryParse(n.text.trim()) ?? 0;
    id.dispose();
    n.dispose();
    if (seguir != true) return;
    await hacer(() async {
      final nombre = await db.rpc('enviar_monedas', params: {'c': c, 'n': cantidad}) as String;
      if (mounted) avisar(context, 'Le mandaste $cantidad monedas a $nombre');
    });
  }

  Future<void> jugar() async {
    final Widget pantalla = switch (juego) {
      'atrapa' => const JuegoAtrapa(),
      'parejas' => const JuegoParejas(),
      'carriles' => const JuegoCarriles(),
      _ => const JuegoSaltador(),
    };
    await abrir<void>(context, pantalla);
    await cargar();
  }

  Widget tarjeta(List<Widget> hijos) => Card(
        color: tema.carta,
        margin: const EdgeInsets.only(bottom: 14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: hijos),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final comunes = _especies.entries.where((e) => e.value.rareza == 'comun');
    final cuerpo = cargando
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
              onRefresh: cargar,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                tarjeta([
                  Row(children: [
                    const Icon(Icons.monetization_on, color: Color(0xFFFFC53D), size: 34),
                    const SizedBox(width: 8),
                    Text('$monedas', style: titulo(30)),
                    const SizedBox(width: 14),
                    const Icon(Icons.diamond, color: Color(0xFF5CF2FF), size: 26),
                    const SizedBox(width: 4),
                    Text('$gemas', style: titulo(24)),
                    const Spacer(),
                    FilledButton(
                      onPressed: ocupado || hoyReclamado ? null : reclamar,
                      child: Text(hoyReclamado ? 'Vuelve mañana' : 'Reclamar hoy'),
                    ),
                  ]),
                  TextButton.icon(
                    onPressed: ocupado ? null : regalar,
                    icon: const Icon(Icons.card_giftcard),
                    label: const Text('Regalar monedas a alguien'),
                  ),
                  Text('Las monedas son gratis: entra cada día (más días seguidos = más monedas) y juega. '
                      'Las gemas se ganan siendo top 3 de la semana en un juego (3, 2 y 1 gemas cada lunes).',
                      style: TextStyle(color: gris, fontSize: 12)),
                ]),
                tarjeta([
                  Text('Tus mascotas', style: titulo(18)),
                  const SizedBox(height: 8),
                  if (mias.isEmpty) ...[
                    Text('Elige tu primera mascota gratis:', style: TextStyle(color: gris)),
                    const SizedBox(height: 8),
                    Wrap(alignment: WrapAlignment.spaceEvenly, spacing: 10, runSpacing: 10, children: [
                      for (final e in comunes)
                        GestureDetector(
                          onTap: ocupado
                              ? null
                              : () => hacer(() async {
                                    await db.rpc('mascota_inicial', params: {'e': e.key});
                                  }),
                          child: Column(children: [
                            Mascota(e.key, lado: 80),
                            Text(e.value.nombre, style: TextStyle(color: plata)),
                          ]),
                        ),
                    ]),
                  ] else
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      for (final e in mias)
                        GestureDetector(
                          onTap: ocupado || e == puesta
                              ? null
                              : () => hacer(() async {
                                    await db.rpc('poner_mascota', params: {'e': e});
                                  }),
                          child: Container(
                            width: 92,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: e == puesta ? morado : Colors.transparent, width: 2),
                            ),
                            child: Column(children: [
                              Mascota(e,
                                  lado: 70,
                                  animada: e == puesta,
                                  sombrero: e == puesta ? sombrero : null,
                                  gafas: e == puesta ? gafas : null),
                              Text(_especies[e]?.nombre ?? e,
                                  style: TextStyle(color: plata, fontSize: 12)),
                              Text(_rareza(_especies[e]?.rareza ?? 'comun'),
                                  style: TextStyle(color: gris, fontSize: 10)),
                            ]),
                          ),
                        ),
                    ]),
                  if (mias.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Toca una para usarla en tu perfil y en los juegos.',
                          style: TextStyle(color: gris, fontSize: 12)),
                    ),
                ]),
                if (puesta != null)
                  tarjeta([
                    Text('Cuida a tu mascota', style: titulo(18)),
                    const SizedBox(height: 8),
                    Center(
                        child: Mascota(puesta!,
                            lado: 120, sombrero: sombrero, gafas: gafas, animo: animo)),
                    const SizedBox(height: 8),
                    Text('Hambre', style: TextStyle(color: gris, fontSize: 12)),
                    LinearProgressIndicator(value: nivel(ultimaComida), minHeight: 8),
                    const SizedBox(height: 8),
                    Text('Cariño', style: TextStyle(color: gris, fontSize: 12)),
                    LinearProgressIndicator(value: nivel(ultimoMimo), minHeight: 8),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: ocupado
                              ? null
                              : () => hacer(() async {
                                    await db.rpc('dar_comida');
                                  }),
                          child: const Text('Dar de comer (5 🪙)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: ocupado
                              ? null
                              : () => hacer(() async {
                                    await db.rpc('dar_mimo');
                                  }),
                          child: const Text('Mimar (gratis)'),
                        ),
                      ),
                    ]),
                    Text('Comida cada hora, mimos cada 30 min. Si la descuidas se pone triste (todos lo ven en tu perfil).',
                        style: TextStyle(color: gris, fontSize: 11)),
                  ]),
                tarjeta([
                  Text('Catálogo de mascotas', style: titulo(18)),
                  Text('Compra directa, sin azar. Las que dicen 💎 solo se compran con gemas.',
                      style: TextStyle(color: gris, fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 10, children: [
                    for (final c in catMascotas)
                      if (_especies.containsKey(c['especie']))
                        Container(
                          width: 98,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: gris.withOpacity(0.3))),
                          child: Column(children: [
                            Opacity(
                              opacity: mias.contains(c['especie']) ? 1 : 0.5,
                              child: Mascota(c['especie'] as String, lado: 60, animada: false),
                            ),
                            Text(_especies[c['especie']]!.nombre,
                                style: TextStyle(color: plata, fontSize: 12)),
                            Text(_rareza(_especies[c['especie']]!.rareza),
                                style: TextStyle(color: gris, fontSize: 10)),
                            const SizedBox(height: 4),
                            if (mias.contains(c['especie']))
                              Text('Tuya', style: TextStyle(color: morado, fontSize: 12))
                            else
                              SizedBox(
                                height: 30,
                                child: FilledButton.tonal(
                                  style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 8)),
                                  onPressed: ocupado
                                      ? null
                                      : () => hacer(() async {
                                            await db.rpc('comprar_mascota',
                                                params: {'e': c['especie']});
                                          }),
                                  child: Text(c['gemas'] == true
                                      ? '💎 ${c['precio']}'
                                      : '${c['precio']} 🪙', style: const TextStyle(fontSize: 12)),
                                ),
                              ),
                          ]),
                        ),
                  ]),
                ]),
                if (puesta != null)
                  tarjeta([
                    Text('Personalizar a tu mascota', style: titulo(18)),
                    const SizedBox(height: 8),
                    Center(
                        child: Mascota(puesta!,
                            lado: 130, sombrero: sombrero, gafas: gafas)),
                    const SizedBox(height: 8),
                    for (final a in catAccesorios)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${a['nombre']}', style: TextStyle(color: plata)),
                        subtitle: Text(a['tipo'] == 'sombrero' ? 'Sombrero' : 'Gafas',
                            style: TextStyle(color: gris, fontSize: 11)),
                        trailing: misAccesorios.contains(a['clave'])
                            ? OutlinedButton(
                                onPressed: ocupado
                                    ? null
                                    : () {
                                        final puesto = (a['tipo'] == 'sombrero'
                                                ? sombrero
                                                : gafas) ==
                                            a['clave'];
                                        hacer(() async {
                                          await db.rpc('poner_accesorio', params: {
                                            't': a['tipo'],
                                            'c': puesto ? null : a['clave']
                                          });
                                        });
                                      },
                                child: Text((a['tipo'] == 'sombrero' ? sombrero : gafas) ==
                                        a['clave']
                                    ? 'Quitar'
                                    : 'Poner'),
                              )
                            : FilledButton.tonal(
                                onPressed: ocupado
                                    ? null
                                    : () => hacer(() async {
                                          await db.rpc('comprar_accesorio',
                                              params: {'c': a['clave']});
                                        }),
                                child: Text(a['gemas'] == true
                                    ? '💎 ${a['precio']}'
                                    : '${a['precio']} 🪙'),
                              ),
                      ),
                  ]),
                tarjeta([
                  Text('Huevo sorpresa', style: titulo(18)),
                  const SizedBox(height: 6),
                  Text(
                      'Cuesta 100 monedas. Probabilidades:\n'
                      '• Común 70% (${nombresDe('comun')})\n'
                      '• Rara 25% (${nombresDe('rara')})\n'
                      '• Épica 5% (${nombresDe('epica')})\n'
                      'Si te sale una que ya tienes, te regresamos 40 monedas.',
                      style: TextStyle(color: gris, fontSize: 13)),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: ocupado || monedas < 100 ? null : abrirHuevo,
                    icon: const Icon(Icons.egg),
                    label: Text(monedas < 100 ? 'Te faltan monedas' : 'Abrir huevo (100)'),
                  ),
                ]),
                tarjeta([
                  Text('Juegos', style: titulo(18)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    for (final j in _juegos.entries)
                      ChoiceChip(
                        label: Text(j.value[0]),
                        selected: juego == j.key,
                        onSelected: (_) {
                          setState(() => juego = j.key);
                          cargar();
                        },
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    if (puesta != null) Mascota(puesta!, lado: 56, sombrero: sombrero, gafas: gafas),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_juegos[juego]![0],
                            style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
                        Text('${_juegos[juego]![1]} 1 moneda cada 100 puntos (máx. 60 al día).',
                            style: TextStyle(color: gris, fontSize: 12)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: puesta == null ? null : jugar,
                    icon: const Icon(Icons.play_arrow),
                    label: Text(puesta == null ? 'Elige una mascota primero' : 'Jugar'),
                  ),
                  const SizedBox(height: 12),
                  Text('Top de la semana (se reinicia el lunes)', style: titulo(16)),
                  if (top.isEmpty)
                    Text('Todavía nadie. ¡Sé el primero!', style: TextStyle(color: gris)),
                  for (final f in top)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Text('${f['puesto']}', style: titulo(18)),
                      title: Text(f['nombre'] as String,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (f['mascota'] != null)
                          Mascota(f['mascota'] as String, lado: 32, animada: false),
                        const SizedBox(width: 8),
                        Text('${f['puntos']}',
                            style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
                      ]),
                    ),
                  if (miPuesto != null)
                    Text('Tu puesto: #${miPuesto!['puesto']} con ${miPuesto!['puntos']} puntos',
                        style: TextStyle(color: morado)),
                ]),
              ]),
            );
    if (widget.incrustado) return cuerpo;
    return Scaffold(appBar: barra('Mundo'), body: cuerpo);
  }
}

// ---------------------------------------------------------------------------

class _Obstaculo {
  _Obstaculo(this.x, this.ancho, this.alto);
  double x;
  final double ancho, alto;
  bool contado = false;
}

/// Juego de correr y saltar. Muy ligero: sin imágenes, todo dibujado.
class JuegoSaltador extends StatefulWidget {
  const JuegoSaltador({super.key});

  @override
  State<JuegoSaltador> createState() => _JuegoSaltadorState();
}

class _JuegoSaltadorState extends State<JuegoSaltador>
    with SingleTickerProviderStateMixin {
  late final Ticker reloj;
  final azar = Random();
  final obstaculos = <_Obstaculo>[];
  Duration anterior = Duration.zero;
  String especie = 'gatito';
  int? partida;
  double y = 0; // altura sobre el piso
  double vy = 0;
  double velocidad = 230;
  double tiempo = 0;
  int pasados = 0;
  double hastaNuevo = 0;
  bool jugando = false;
  bool terminado = false;
  bool enviando = false;
  int puntos = 0;
  int? aceptados;
  Size area = const Size(360, 600);
  final tick = ValueNotifier<int>(0);

  static const lado = 44.0;
  static const gravedad = 1900.0;

  @override
  void initState() {
    super.initState();
    reloj = createTicker(paso);
    cargarMascota();
  }

  @override
  void dispose() {
    reloj.dispose();
    tick.dispose();
    super.dispose();
  }

  Future<void> cargarMascota() async {
    try {
      final p = await db
          .from('perfiles')
          .select('mascota')
          .eq('id', db.auth.currentUser!.id)
          .maybeSingle();
      if (mounted) setState(() => especie = (p?['mascota'] as String?) ?? 'gatito');
    } catch (_) {}
  }

  Future<void> empezar() async {
    if (enviando) return;
    setState(() => enviando = true);
    try {
      partida = await db.rpc('iniciar_partida', params: {'j': 'saltador'}) as int;
    } catch (e) {
      if (mounted) {
        avisar(context, textoError(e));
        setState(() => enviando = false);
      }
      return;
    }
    obstaculos.clear();
    y = 0;
    vy = 0;
    velocidad = 230;
    tiempo = 0;
    pasados = 0;
    hastaNuevo = 0.9;
    puntos = 0;
    aceptados = null;
    anterior = Duration.zero;
    if (!mounted) return;
    setState(() {
      jugando = true;
      terminado = false;
      enviando = false;
    });
    reloj.start();
  }

  void saltar() {
    if (!jugando) return;
    if (y <= 1) vy = 700;
  }

  void paso(Duration t) {
    final dt = anterior == Duration.zero
        ? 0.016
        : min((t - anterior).inMicroseconds / 1e6, 0.05);
    anterior = t;
    tiempo += dt;
    velocidad = min(230 + tiempo * 7, 520);
    // física
    vy -= gravedad * dt;
    y += vy * dt;
    if (y < 0) {
      y = 0;
      vy = 0;
    }
    // obstáculos
    hastaNuevo -= dt;
    if (hastaNuevo <= 0) {
      obstaculos.add(_Obstaculo(
          area.width + 20, 22 + azar.nextInt(18).toDouble(), 28 + azar.nextInt(26).toDouble()));
      final separacion = 300 + azar.nextInt(260);
      hastaNuevo = separacion / velocidad;
    }
    const x = 60.0;
    var choco = false;
    for (final o in obstaculos) {
      o.x -= velocidad * dt;
      if (!o.contado && o.x + o.ancho < x) {
        o.contado = true;
        pasados++;
      }
      final choqueX = x + lado - 8 > o.x && x + 8 < o.x + o.ancho;
      if (choqueX && y < o.alto - 4) choco = true;
    }
    obstaculos.removeWhere((o) => o.x < -60);
    puntos = (tiempo * 10).floor() + pasados * 5;
    tick.value++;
    if (choco) terminar();
  }

  Future<void> terminar() async {
    reloj.stop();
    jugando = false;
    terminado = true;
    if (mounted) setState(() => enviando = true);
    try {
      aceptados = await db.rpc('terminar_partida',
          params: {'p': partida, 'pts': puntos}) as int;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Saltador'),
      body: LayoutBuilder(builder: (context, caja) {
        area = Size(caja.maxWidth, caja.maxHeight);
        final piso = caja.maxHeight * 0.72;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => saltar(),
          child: Stack(children: [
            Positioned.fill(
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => CustomPaint(
                  painter: _PintorJuego(obstaculos, piso, tiempo, tema.brillo, tema.linea),
                ),
              ),
            ),
            Positioned(
              left: 60,
              top: 0,
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => Transform.translate(
                  offset: Offset(0, piso - lado - y),
                  child: Mascota(especie, lado: lado, animada: false),
                ),
              ),
            ),
            Positioned(
              top: 14,
              right: 16,
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) =>
                    Text('$puntos', style: titulo(32)),
              ),
            ),
            if (!jugando)
              Center(
                child: Card(
                  color: tema.carta,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (terminado) ...[
                        Text('¡Chocaste!', style: titulo(22)),
                        Text('$puntos puntos', style: TextStyle(color: plata, fontSize: 18)),
                        if (aceptados == 0)
                          Text('Ese puntaje no se pudo validar',
                              style: TextStyle(color: gris, fontSize: 12)),
                      ] else
                        Text('Toca para saltar', style: titulo(20)),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: enviando ? null : empezar,
                        child: Text(terminado ? 'Jugar otra vez' : 'Empezar'),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        );
      }),
    );
  }
}

class _PintorJuego extends CustomPainter {
  _PintorJuego(this.obstaculos, this.piso, this.tiempo, this.color, this.linea);
  final List<_Obstaculo> obstaculos;
  final double piso, tiempo;
  final Color color, linea;

  @override
  void paint(Canvas c, Size s) {
    c.drawLine(Offset(0, piso), Offset(s.width, piso),
        Paint()..color = linea..strokeWidth = 3);
    final relleno = Paint()..color = color;
    for (final o in obstaculos) {
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(o.x, piso - o.alto, o.ancho, o.alto), const Radius.circular(6)),
          relleno);
    }
    // rayitas del piso que se mueven para dar sensación de velocidad
    final marca = Paint()..color = linea..strokeWidth = 2;
    final desfase = (tiempo * 200) % 60;
    for (var x = -desfase; x < s.width; x += 60) {
      c.drawLine(Offset(x, piso + 14), Offset(x + 16, piso + 14), marca);
    }
  }

  @override
  bool shouldRepaint(_PintorJuego old) => true;
}

/// Mascota pequeña que se ve en el perfil de cada persona
class MascotaPerfil extends StatefulWidget {
  const MascotaPerfil({super.key, required this.id});
  final String id;

  @override
  State<MascotaPerfil> createState() => _MascotaPerfilState();
}

class _MascotaPerfilState extends State<MascotaPerfil> {
  String? especie, sombrero, gafas;
  double animo = 1;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final r = await db.rpc('mascota_completa', params: {'u': widget.id});
        if (mounted && r is List && r.isNotEmpty) {
          final m = r.first as Map;
          setState(() {
            especie = m['especie'] as String?;
            sombrero = m['sombrero'] as String?;
            gafas = m['gafas'] as String?;
            animo = (m['animo'] as num?)?.toDouble() ?? 1;
          });
        }
      } catch (_) {}
    }();
  }

  @override
  Widget build(BuildContext context) {
    final e = especie;
    if (e == null) return const SizedBox.shrink();
    return Mascota(e, lado: 64, sombrero: sombrero, gafas: gafas, animo: animo);
  }
}

// ---------------------------------------------------------------------------

class _Cosa {
  _Cosa(this.x, this.y, this.bomba, this.tono);
  double x, y;
  final bool bomba;
  final Color tono;
}

/// Juego de atrapar frutas moviendo la mascota con el dedo
class JuegoAtrapa extends StatefulWidget {
  const JuegoAtrapa({super.key});

  @override
  State<JuegoAtrapa> createState() => _JuegoAtrapaState();
}

class _JuegoAtrapaState extends State<JuegoAtrapa>
    with SingleTickerProviderStateMixin {
  late final Ticker reloj;
  final azar = Random();
  final cosas = <_Cosa>[];
  Duration anterior = Duration.zero;
  String especie = 'gatito';
  int? partida;
  double x = 180;
  double tiempo = 0;
  double hastaNueva = 0;
  int atrapadas = 0;
  int vidas = 3;
  int puntos = 0;
  bool jugando = false;
  bool terminado = false;
  bool enviando = false;
  int? aceptados;
  Size area = const Size(360, 600);
  final tick = ValueNotifier<int>(0);

  static const lado = 56.0;
  static const colores = [Color(0xFFFF5C5C), Color(0xFFFFC53D), Color(0xFF6BE08C), Color(0xFFB57BFF)];

  @override
  void initState() {
    super.initState();
    reloj = createTicker(paso);
    () async {
      try {
        final p = await db
            .from('perfiles')
            .select('mascota')
            .eq('id', db.auth.currentUser!.id)
            .maybeSingle();
        if (mounted) setState(() => especie = (p?['mascota'] as String?) ?? 'gatito');
      } catch (_) {}
    }();
  }

  @override
  void dispose() {
    reloj.dispose();
    tick.dispose();
    super.dispose();
  }

  Future<void> empezar() async {
    if (enviando) return;
    setState(() => enviando = true);
    try {
      partida = await db.rpc('iniciar_partida', params: {'j': 'atrapa'}) as int;
    } catch (e) {
      if (mounted) {
        avisar(context, textoError(e));
        setState(() => enviando = false);
      }
      return;
    }
    cosas.clear();
    x = area.width / 2;
    tiempo = 0;
    hastaNueva = 0.8;
    atrapadas = 0;
    vidas = 3;
    puntos = 0;
    aceptados = null;
    anterior = Duration.zero;
    if (!mounted) return;
    setState(() {
      jugando = true;
      terminado = false;
      enviando = false;
    });
    reloj.start();
  }

  void paso(Duration t) {
    final dt = anterior == Duration.zero
        ? 0.016
        : min((t - anterior).inMicroseconds / 1e6, 0.05);
    anterior = t;
    tiempo += dt;
    final double velocidad = min(180 + tiempo * 5, 420.0);
    hastaNueva -= dt;
    if (hastaNueva <= 0) {
      final bomba = azar.nextDouble() < 0.25;
      cosas.add(_Cosa(20 + azar.nextDouble() * (area.width - 40), -20, bomba,
          colores[azar.nextInt(colores.length)]));
      hastaNueva = max(0.9 - tiempo * 0.01, 0.45).toDouble();
    }
    final piso = area.height * 0.82;
    for (final c in cosas) {
      c.y += velocidad * dt;
    }
    for (final c in List<_Cosa>.from(cosas)) {
      final dentro = (c.x - x).abs() < lado * 0.55 && c.y > piso - lado && c.y < piso + 10;
      if (dentro) {
        cosas.remove(c);
        if (c.bomba) {
          vidas--;
        } else {
          atrapadas++;
        }
      } else if (c.y > area.height + 20) {
        cosas.remove(c);
      }
    }
    puntos = atrapadas * 10;
    tick.value++;
    if (vidas <= 0) terminar();
  }

  Future<void> terminar() async {
    reloj.stop();
    jugando = false;
    terminado = true;
    if (mounted) setState(() => enviando = true);
    try {
      aceptados = await db.rpc('terminar_partida',
          params: {'p': partida, 'pts': puntos}) as int;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Atrapa'),
      body: LayoutBuilder(builder: (context, caja) {
        area = Size(caja.maxWidth, caja.maxHeight);
        final piso = caja.maxHeight * 0.82;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) {
            if (!jugando) return;
            x = (x + d.delta.dx).clamp(lado / 2, area.width - lado / 2).toDouble();
          },
          onTapDown: (d) {
            if (jugando) {
              x = d.localPosition.dx.clamp(lado / 2, area.width - lado / 2).toDouble();
            }
          },
          child: Stack(children: [
            Positioned.fill(
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => CustomPaint(painter: _PintorAtrapa(cosas)),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => Transform.translate(
                  offset: Offset(x - lado / 2, piso - lado + 10),
                  child: Mascota(especie, lado: lado, animada: false),
                ),
              ),
            ),
            Positioned(
              top: 14,
              left: 16,
              right: 16,
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => Row(children: [
                  Text('♥' * vidas, style: const TextStyle(color: Color(0xFFFF5C7A), fontSize: 24)),
                  const Spacer(),
                  Text('$puntos', style: titulo(32)),
                ]),
              ),
            ),
            if (!jugando)
              Center(
                child: Card(
                  color: tema.carta,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (terminado) ...[
                        Text('Fin del juego', style: titulo(22)),
                        Text('$puntos puntos', style: TextStyle(color: plata, fontSize: 18)),
                        if (aceptados == 0)
                          Text('Ese puntaje no se pudo validar',
                              style: TextStyle(color: gris, fontSize: 12)),
                      ] else ...[
                        Text('Arrastra para moverte', style: titulo(20)),
                        Text('Atrapa frutas, esquiva bombas',
                            style: TextStyle(color: gris, fontSize: 12)),
                      ],
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: enviando ? null : empezar,
                        child: Text(terminado ? 'Jugar otra vez' : 'Empezar'),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        );
      }),
    );
  }
}

class _PintorAtrapa extends CustomPainter {
  _PintorAtrapa(this.cosas);
  final List<_Cosa> cosas;

  @override
  void paint(Canvas c, Size s) {
    for (final o in cosas) {
      if (o.bomba) {
        c.drawCircle(Offset(o.x, o.y), 15, Paint()..color = const Color(0xFF222222));
        c.drawCircle(Offset(o.x + 7, o.y - 14), 3, Paint()..color = const Color(0xFFFF8A33));
      } else {
        c.drawCircle(Offset(o.x, o.y), 14, Paint()..color = o.tono);
        c.drawCircle(Offset(o.x - 4, o.y - 4), 4, Paint()..color = const Color(0x66FFFFFF));
      }
    }
  }

  @override
  bool shouldRepaint(_PintorAtrapa old) => true;
}

// ---------------------------------------------------------------------------

/// Juego de memoria: encuentra las 6 parejas de animales
class JuegoParejas extends StatefulWidget {
  const JuegoParejas({super.key});

  @override
  State<JuegoParejas> createState() => _JuegoParejasState();
}

class _JuegoParejasState extends State<JuegoParejas> {
  final azar = Random();
  List<String> cartas = [];
  final volteadas = <int>{};
  final encontradas = <int>{};
  final reloj = Stopwatch();
  Timer? latido;
  int? partida;
  int fallos = 0;
  int puntos = 0;
  int? aceptados;
  bool jugando = false;
  bool terminado = false;
  bool enviando = false;
  bool esperando = false;

  @override
  void dispose() {
    latido?.cancel();
    super.dispose();
  }

  Future<void> empezar() async {
    if (enviando) return;
    setState(() => enviando = true);
    try {
      partida = await db.rpc('iniciar_partida', params: {'j': 'parejas'}) as int;
    } catch (e) {
      if (mounted) {
        avisar(context, textoError(e));
        setState(() => enviando = false);
      }
      return;
    }
    final elegidos = _especies.keys.toList()..shuffle(azar);
    cartas = [...elegidos.take(6), ...elegidos.take(6)]..shuffle(azar);
    volteadas.clear();
    encontradas.clear();
    fallos = 0;
    puntos = 0;
    aceptados = null;
    reloj
      ..reset()
      ..start();
    latido?.cancel();
    latido = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    if (!mounted) return;
    setState(() {
      jugando = true;
      terminado = false;
      enviando = false;
    });
  }

  Future<void> tocar(int i) async {
    if (!jugando || esperando || volteadas.contains(i) || encontradas.contains(i)) return;
    setState(() => volteadas.add(i));
    if (volteadas.length < 2) return;
    final dos = volteadas.toList();
    if (cartas[dos[0]] == cartas[dos[1]]) {
      setState(() {
        encontradas.addAll(dos);
        volteadas.clear();
      });
      if (encontradas.length == cartas.length) await terminar();
    } else {
      esperando = true;
      fallos++;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      setState(() {
        volteadas.clear();
        esperando = false;
      });
    }
  }

  Future<void> terminar() async {
    reloj.stop();
    latido?.cancel();
    final seg = reloj.elapsed.inSeconds;
    puntos = max(0, 600 - fallos * 5 + max(0, 120 - seg));
    jugando = false;
    terminado = true;
    if (mounted) setState(() => enviando = true);
    try {
      aceptados = await db.rpc('terminar_partida',
          params: {'p': partida, 'pts': puntos}) as int;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Parejas'),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Text('Tiempo: ${reloj.elapsed.inSeconds} s', style: TextStyle(color: plata)),
            const Spacer(),
            Text('Errores: $fallos', style: TextStyle(color: plata)),
          ]),
        ),
        Expanded(
          child: jugando
              ? GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10),
                  itemCount: cartas.length,
                  itemBuilder: (_, i) {
                    final arriba = volteadas.contains(i) || encontradas.contains(i);
                    return GestureDetector(
                      onTap: () => tocar(i),
                      child: Container(
                        decoration: BoxDecoration(
                          color: arriba ? tema.carta : morado.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: encontradas.contains(i) ? Colors.greenAccent : Colors.transparent,
                              width: 2),
                        ),
                        child: arriba
                            ? Center(child: Mascota(cartas[i], lado: 70, animada: false))
                            : const Center(
                                child: Icon(Icons.pets, color: Colors.white70, size: 34)),
                      ),
                    );
                  },
                )
              : Center(
                  child: Card(
                    color: tema.carta,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (terminado) ...[
                          Text('¡Listo!', style: titulo(22)),
                          Text('$puntos puntos', style: TextStyle(color: plata, fontSize: 18)),
                          if (aceptados == 0)
                            Text('Ese puntaje no se pudo validar',
                                style: TextStyle(color: gris, fontSize: 12)),
                        ] else
                          Text('Encuentra las parejas', style: titulo(20)),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: enviando ? null : empezar,
                          child: Text(terminado ? 'Jugar otra vez' : 'Empezar'),
                        ),
                      ]),
                    ),
                  ),
                ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------

class _Reto {
  _Reto(this.carril, this.z, this.tipo);
  final int carril;
  double z;
  final int tipo; // 0 = muro (cambia de carril), 1 = valla baja (salta), 2 = moneda
  bool tocado = false;
}

/// Corredor de 3 carriles tipo "endless runner": desliza a los lados y salta
class JuegoCarriles extends StatefulWidget {
  const JuegoCarriles({super.key});

  @override
  State<JuegoCarriles> createState() => _JuegoCarrilesState();
}

class _JuegoCarrilesState extends State<JuegoCarriles>
    with SingleTickerProviderStateMixin {
  late final Ticker reloj;
  final azar = Random();
  final retos = <_Reto>[];
  Duration anterior = Duration.zero;
  String especie = 'gatito';
  String? sombrero, gafas;
  int? partida;
  int carril = 1;
  double carrilVisual = 1;
  double salto = 0; // altura en píxeles
  double vSalto = 0;
  double tiempo = 0;
  double hastaNuevo = 0;
  int monedas = 0;
  int puntos = 0;
  bool jugando = false;
  bool terminado = false;
  bool enviando = false;
  int? aceptados;
  Size area = const Size(360, 600);
  double dx = 0, dy = 0;
  bool gestoUsado = false;
  final tick = ValueNotifier<int>(0);

  static const lado = 52.0;

  @override
  void initState() {
    super.initState();
    reloj = createTicker(paso);
    () async {
      try {
        final p = await db
            .from('perfiles')
            .select('mascota, mascota_sombrero, mascota_gafas')
            .eq('id', db.auth.currentUser!.id)
            .maybeSingle();
        if (mounted) {
          setState(() {
            especie = (p?['mascota'] as String?) ?? 'gatito';
            sombrero = p?['mascota_sombrero'] as String?;
            gafas = p?['mascota_gafas'] as String?;
          });
        }
      } catch (_) {}
    }();
  }

  @override
  void dispose() {
    reloj.dispose();
    tick.dispose();
    super.dispose();
  }

  // perspectiva: z = 0 lejos, 1 cerca
  double yDe(double z, double horizonte, double piso) => horizonte + (piso - horizonte) * z;
  double xDe(int c, double z) =>
      area.width / 2 + (c - 1) * area.width * 0.30 * (0.25 + 0.75 * z);

  Future<void> empezar() async {
    if (enviando) return;
    setState(() => enviando = true);
    try {
      partida = await db.rpc('iniciar_partida', params: {'j': 'carriles'}) as int;
    } catch (e) {
      if (mounted) {
        avisar(context, textoError(e));
        setState(() => enviando = false);
      }
      return;
    }
    retos.clear();
    carril = 1;
    carrilVisual = 1;
    salto = 0;
    vSalto = 0;
    tiempo = 0;
    hastaNuevo = 0.8;
    monedas = 0;
    puntos = 0;
    aceptados = null;
    anterior = Duration.zero;
    if (!mounted) return;
    setState(() {
      jugando = true;
      terminado = false;
      enviando = false;
    });
    reloj.start();
  }

  void saltar() {
    if (jugando && salto <= 1) vSalto = 620;
  }

  void mover(int d) {
    if (jugando) carril = (carril + d).clamp(0, 2).toInt();
  }

  void paso(Duration t) {
    final dt = anterior == Duration.zero
        ? 0.016
        : min((t - anterior).inMicroseconds / 1e6, 0.05);
    anterior = t;
    tiempo += dt;
    final double vel = min(0.42 + tiempo * 0.012, 0.95);
    carrilVisual += (carril - carrilVisual) * min(1.0, dt * 14);
    vSalto -= 1700 * dt;
    salto += vSalto * dt;
    if (salto < 0) {
      salto = 0;
      vSalto = 0;
    }
    hastaNuevo -= dt;
    if (hastaNuevo <= 0) {
      final libre = azar.nextInt(3);
      for (var c = 0; c < 3; c++) {
        if (c == libre) {
          if (azar.nextDouble() < 0.8) retos.add(_Reto(c, 0, 2));
        } else if (azar.nextDouble() < 0.6) {
          retos.add(_Reto(c, 0, azar.nextDouble() < 0.5 ? 0 : 1));
        }
      }
      hastaNuevo = max(1.25 - tiempo * 0.012, 0.7);
    }
    var choco = false;
    for (final r in retos) {
      r.z += vel * dt;
      if (!r.tocado && r.z > 0.86 && r.z < 1.0 && (r.carril - carrilVisual).abs() < 0.55) {
        if (r.tipo == 2) {
          r.tocado = true;
          monedas++;
        } else if (r.tipo == 0 || salto < 30) {
          choco = true;
        }
      }
    }
    retos.removeWhere((r) => r.z > 1.15 || (r.tocado && r.tipo == 2));
    puntos = (tiempo * 10).floor() + monedas * 5;
    tick.value++;
    if (choco) terminar();
  }

  Future<void> terminar() async {
    reloj.stop();
    jugando = false;
    terminado = true;
    if (mounted) setState(() => enviando = true);
    try {
      aceptados = await db.rpc('terminar_partida',
          params: {'p': partida, 'pts': puntos}) as int;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Carriles'),
      body: LayoutBuilder(builder: (context, caja) {
        area = Size(caja.maxWidth, caja.maxHeight);
        final horizonte = caja.maxHeight * 0.18;
        final piso = caja.maxHeight * 0.86;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: saltar,
          onPanStart: (_) {
            dx = 0;
            dy = 0;
            gestoUsado = false;
          },
          onPanUpdate: (d) {
            if (gestoUsado) return;
            dx += d.delta.dx;
            dy += d.delta.dy;
            if (dx.abs() > 35 && dx.abs() > dy.abs()) {
              mover(dx > 0 ? 1 : -1);
              gestoUsado = true;
            } else if (dy < -35) {
              saltar();
              gestoUsado = true;
            }
          },
          child: Stack(children: [
            Positioned.fill(
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => CustomPaint(
                  painter: _PintorCarriles(retos, horizonte, piso, area.width, tema.linea),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => Transform.translate(
                  offset: Offset(
                      xDe(1, 1) + (carrilVisual - 1) * area.width * 0.30 - lado / 2,
                      yDe(0.93, horizonte, piso) - lado - salto),
                  child: Mascota(especie,
                      lado: lado, animada: false, sombrero: sombrero, gafas: gafas),
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: ValueListenableBuilder<int>(
                valueListenable: tick,
                builder: (_, __, ___) => Row(children: [
                  const Icon(Icons.monetization_on, color: Color(0xFFFFC53D)),
                  Text(' $monedas', style: TextStyle(color: plata, fontSize: 18)),
                  const Spacer(),
                  Text('$puntos', style: titulo(32)),
                ]),
              ),
            ),
            if (!jugando)
              Center(
                child: Card(
                  color: tema.carta,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (terminado) ...[
                        Text('¡Chocaste!', style: titulo(22)),
                        Text('$puntos puntos', style: TextStyle(color: plata, fontSize: 18)),
                        if (aceptados == 0)
                          Text('Ese puntaje no se pudo validar',
                              style: TextStyle(color: gris, fontSize: 12)),
                      ] else ...[
                        Text('Desliza para esquivar', style: titulo(20)),
                        Text('← → cambia de carril · ↑ o toca para saltar vallas bajas',
                            style: TextStyle(color: gris, fontSize: 12)),
                      ],
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: enviando ? null : empezar,
                        child: Text(terminado ? 'Jugar otra vez' : 'Empezar'),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        );
      }),
    );
  }
}

class _PintorCarriles extends CustomPainter {
  _PintorCarriles(this.retos, this.horizonte, this.piso, this.ancho, this.linea);
  final List<_Reto> retos;
  final double horizonte, piso, ancho;
  final Color linea;

  double _x(int c, double z) => ancho / 2 + (c - 1) * ancho * 0.30 * (0.25 + 0.75 * z);
  double _y(double z) => horizonte + (piso - horizonte) * z;

  @override
  void paint(Canvas c, Size s) {
    // camino
    final camino = Path()
      ..moveTo(_x(1, 0) - ancho * 0.30 * 0.25 * 1.5 - 4, _y(0))
      ..lineTo(_x(1, 0) + ancho * 0.30 * 0.25 * 1.5 + 4, _y(0))
      ..lineTo(_x(1, 1) + ancho * 0.30 * 1.5, _y(1.15))
      ..lineTo(_x(1, 1) - ancho * 0.30 * 1.5, _y(1.15))
      ..close();
    c.drawPath(camino, Paint()..color = linea.withOpacity(0.25));
    final raya = Paint()
      ..color = linea
      ..strokeWidth = 2;
    for (final b in [-0.5, 0.5]) {
      final x0 = ancho / 2 + b * 2 * ancho * 0.30 * 0.5 * 0.25;
      final x1 = ancho / 2 + b * 2 * ancho * 0.30 * 0.5 * 1.0 * 1.0;
      c.drawLine(Offset(x0, _y(0)), Offset(x1 * 1.0 + (x1 - ancho / 2) * 0.15, _y(1.15)), raya);
    }
    // de lejos a cerca
    final orden = [...retos]..sort((a, b) => a.z.compareTo(b.z));
    for (final r in orden) {
      final double z = r.z.clamp(0.0, 1.15).toDouble();
      final esc = 0.25 + 0.75 * z;
      final x = _x(r.carril, z);
      final y = _y(z);
      if (r.tipo == 2) {
        c.drawCircle(Offset(x, y - 20 * esc), 13 * esc, Paint()..color = const Color(0xFFFFC53D));
        c.drawCircle(Offset(x - 3 * esc, y - 23 * esc), 4 * esc, Paint()..color = const Color(0x88FFFFFF));
      } else if (r.tipo == 0) {
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset(x, y - 32 * esc), width: 56 * esc, height: 64 * esc),
                Radius.circular(8 * esc)),
            Paint()..color = const Color(0xFF8A2B3A));
      } else {
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset(x, y - 11 * esc), width: 60 * esc, height: 22 * esc),
                Radius.circular(5 * esc)),
            Paint()..color = const Color(0xFFE08A33));
      }
    }
  }

  @override
  bool shouldRepaint(_PintorCarriles old) => true;
}


/// Insignias que la persona ganó sola (se ven en su perfil)
class InsigniasPerfil extends StatefulWidget {
  const InsigniasPerfil({super.key, required this.id});
  final String id;

  @override
  State<InsigniasPerfil> createState() => _InsigniasPerfilState();
}

const _iconosInsignia = {
  'pionero': Icons.rocket_launch,
  'racha': Icons.local_fire_department,
  'campeon': Icons.emoji_events,
  'top3': Icons.military_tech,
  'coleccion': Icons.pets,
  'jugador': Icons.sports_esports,
};

class _InsigniasPerfilState extends State<InsigniasPerfil> {
  List<Map<String, dynamic>> lista = [];

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final r = await db.rpc('insignias_de', params: {'u': widget.id}) as List;
        if (mounted) {
          setState(() => lista = [for (final x in r) Map<String, dynamic>.from(x as Map)]);
        }
      } catch (_) {}
    }();
  }

  @override
  Widget build(BuildContext context) {
    if (lista.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
        for (final i in lista)
          Tooltip(
            message: i['nombre'] as String,
            child: Chip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(_iconosInsignia[i['clave']] ?? Icons.star, size: 16, color: morado),
              label: Text(i['nombre'] as String, style: const TextStyle(fontSize: 11)),
            ),
          ),
      ]),
    );
  }
}

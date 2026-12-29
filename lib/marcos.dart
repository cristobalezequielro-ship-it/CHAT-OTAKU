import 'dart:math';

import 'package:flutter/material.dart';

import 'estilo.dart';

/// Marcos de perfil (libres mientras se prueba la app)
const marcos = [
  'ninguno',
  'cromo',
  'rgb',
  'sangre',
  'flamas',
  'espinas',
  'tribal',
  'alas',
  'cuernos',
  'neon',
  'hielo',
  'sakura',
  'orbitas',
  'corona',
  'halo',
  'glitch',
  'cromado',
  'tornasol',
  'cristal',
  'aqua',
];

class MarcoAnimado extends StatefulWidget {
  const MarcoAnimado(
      {super.key, required this.tipo, required this.radio, required this.child});
  final String tipo;
  final double radio;
  final Widget child;

  @override
  State<MarcoAnimado> createState() => _MarcoAnimadoState();
}

class _MarcoAnimadoState extends State<MarcoAnimado>
    with SingleTickerProviderStateMixin {
  late final AnimationController control =
      AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lado = widget.radio * 2.9;
    // En listas (avatares de 16 px del chat general) el marco se queda quieto: así el chat y los
    // privados van fluidos aunque haya muchas personas con marco.
    if (modoLigero.value || widget.radio <= 18) {
      control
        ..stop()
        ..value = 0.25;
    } else if (!control.isAnimating) {
      control.repeat();
    }
    return SizedBox(
      width: lado,
      height: lado,
      child: Stack(alignment: Alignment.center, children: [
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: control,
            builder: (_, __) => CustomPaint(
              size: Size(lado, lado),
              painter: PintorMarco(widget.tipo, control.value, widget.radio),
            ),
          ),
        ),
        widget.child,
      ]),
    );
  }
}

class PintorMarco extends CustomPainter {
  PintorMarco(this.tipo, this.t, this.radio);
  final String tipo;
  final double t;
  final double radio;

  List<Color> get colores {
    switch (tipo) {
      case 'rgb':
        return const [
          Color(0xFFFF004C),
          Color(0xFFFFE600),
          Color(0xFF00FF85),
          Color(0xFF00C2FF),
          Color(0xFFB400FF),
          Color(0xFFFF004C),
        ];
      case 'sangre':
        return const [
          Color(0xFFFF1F3D),
          Color(0xFF14000A),
          Color(0xFF8A0018),
          Color(0xFF14000A),
          Color(0xFFFF1F3D),
        ];
      case 'flamas':
        return const [
          Color(0xFFFFF1A8),
          Color(0xFFFF8A00),
          Color(0xFFE01E00),
          Color(0xFFFF8A00),
          Color(0xFFFFF1A8),
        ];
      case 'neon':
        return const [
          Color(0xFF00F0FF),
          Color(0xFFFF2BD6),
          Color(0xFF00F0FF),
          Color(0xFFFF2BD6),
          Color(0xFF00F0FF),
        ];
      case 'hielo':
        return const [
          Color(0xFFFFFFFF),
          Color(0xFF8FE3FF),
          Color(0xFFE8FAFF),
          Color(0xFF4FB4FF),
          Color(0xFFFFFFFF),
        ];
      case 'sakura':
        return const [
          Color(0xFFFFD6E6),
          Color(0xFFFF7FB0),
          Color(0xFFFFEEF4),
          Color(0xFFFF9EC4),
          Color(0xFFFFD6E6),
        ];
      case 'corona':
      case 'halo':
        return const [
          Color(0xFFFFF4B0),
          Color(0xFFFFC53D),
          Color(0xFFFFE680),
          Color(0xFFD99A00),
          Color(0xFFFFF4B0),
        ];
      case 'cromado':
        return const [
          Color(0xFFFFFFFF),
          Color(0xFF6F7C8C),
          Color(0xFFE8EEF5),
          Color(0xFF2B323C),
          Color(0xFFFFFFFF),
        ];
      case 'tornasol':
        return const [
          Color(0xFFFF6FD8),
          Color(0xFF7F7BFF),
          Color(0xFF3DDCF0),
          Color(0xFF6BE35A),
          Color(0xFFFF6FD8),
        ];
      case 'cristal':
        return const [
          Color(0xCCFFFFFF),
          Color(0x55BFD8FF),
          Color(0xEEFFFFFF),
          Color(0x55E3C6FF),
          Color(0xCCFFFFFF),
        ];
      case 'aqua':
        return const [
          Color(0xFFE8FFFF),
          Color(0xFF3DDCF0),
          Color(0xFF3DDC97),
          Color(0xFF1B8FD6),
          Color(0xFFE8FFFF),
        ];
      case 'glitch':
        return const [
          Color(0xFFFFFFFF),
          Color(0xFF00E5FF),
          Color(0xFFFF1F5A),
          Color(0xFF00E5FF),
          Color(0xFFFFFFFF),
        ];
      default:
        return const [
          Color(0xFFFFFFFF),
          Color(0xFF5E6475),
          Color(0xFFF4F2FF),
          Color(0xFF8D74C9),
          Color(0xFFFFFFFF),
        ];
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final centro = size.center(Offset.zero);
    final area = Rect.fromCircle(center: centro, radius: radio * 1.4);
    final giro = t * 2 * pi;
    final pintura = Paint()
      ..shader = SweepGradient(
        colors: colores,
        transform: GradientRotation(giro),
      ).createShader(area);
    final brillo = Paint()
      ..color = colores[tipo == 'rgb' ? 3 : 0].withAlpha(120)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, radio * 0.18);
    canvas.drawCircle(centro, radio * 1.12, brillo);

    Offset punto(double angulo, double largo) =>
        centro + Offset(cos(angulo), sin(angulo)) * largo;

    if (tipo == 'tribal' || tipo == 'alas' || tipo == 'cuernos') {
      final metal = Paint()
        ..shader = SweepGradient(
          colors: [Colors.white, tema.acento, tema.brillo, Colors.white],
          transform: GradientRotation(giro),
        ).createShader(area);
      final r = radio;
      // Coordenadas en múltiplos del radio, medidas desde el centro
      void trazo(List<double> p, double ancho, [double pico = 0.4]) {
        final forma = hoja([
          for (var i = 0; i < 8; i++)
            (i.isEven ? centro.dx : centro.dy) + p[i] * r
        ], ancho * r, pico);
        canvas.drawPath(forma, brillo);
        canvas.drawPath(forma, metal);
      }

      final late_ = sin(giro);
      if (tipo == 'tribal') {
        for (var i = 0; i < 8; i++) {
          canvas.save();
          canvas.translate(centro.dx, centro.dy);
          canvas.rotate(i * pi / 4 + giro / 8);
          canvas.translate(-centro.dx, -centro.dy);
          trazo([0, -1.08, 0.5, -1.1, 0.5, -1.35, 0.3, -1.44], 0.2);
          trazo([0, -1.08, -0.2, -1.3, 0.05, -1.3, 0, -1.45], 0.13);
          canvas.restore();
        }
      } else if (tipo == 'alas') {
        for (final s in [-1.0, 1.0]) {
          for (var i = 0; i < 4; i++) {
            trazo([
              s * 0.9, 0.5 - i * 0.2, s * 1.3, 0.4 - i * 0.35, s * 1.1,
              -0.3 - i * 0.2, s * (1.45 - i * 0.04),
              -0.2 - i * 0.34 - 0.12 * late_
            ], 0.2);
          }
        }
      } else {
        for (final s in [-1.0, 1.0]) {
          trazo([
            s * 0.45, -0.95, s * 1.3, -1.0, s * 1.2, -1.45,
            s * (0.75 + 0.08 * late_), -1.45
          ], 0.34, 0.25);
          trazo([0, 1.08, s * 0.6, 1.45, s * 1.0, 0.9, s * 1.4, 1.1], 0.18);
          trazo([s * 1.05, 0, s * 1.25, 0.2, s * 1.2, 0.45, s * 1.45, 0.55],
              0.14);
        }
        trazo([0, 1.05, 0.12, 1.2, -0.12, 1.3, 0, 1.45], 0.2);
      }
    }

    if (tipo == 'flamas' || tipo == 'espinas' || tipo == 'sangre') {
      final picos = tipo == 'flamas' ? 18 : 12;
      final camino = Path();
      for (var i = 0; i < picos; i++) {
        final base = i * 2 * pi / picos + (tipo == 'flamas' ? 0 : giro / 8);
        final onda = sin(giro * 2 + i * 1.7);
        final alto = tipo == 'flamas'
            ? radio * (1.3 + 0.14 * onda)
            : radio * (i.isEven ? 1.44 : 1.26);
        final curva = tipo == 'flamas' ? 0.22 + 0.1 * onda : 0.05;
        final ini = punto(base - pi / picos, radio * 1.05);
        final punta = punto(base + curva, alto);
        final fin = punto(base + pi / picos, radio * 1.05);
        final c1 = punto(base, radio * 1.12);
        camino
          ..moveTo(ini.dx, ini.dy)
          ..quadraticBezierTo(c1.dx, c1.dy, punta.dx, punta.dy)
          ..quadraticBezierTo(c1.dx, c1.dy, fin.dx, fin.dy)
          ..close();
      }
      canvas.drawPath(camino, pintura);
    }
    if (tipo == 'hielo') {
      const cristales = 12;
      final camino = Path();
      for (var i = 0; i < cristales; i++) {
        final base = i * 2 * pi / cristales;
        final largo = radio * (1.3 + 0.16 * (i % 3) + 0.04 * sin(giro * 2 + i));
        final a = punto(base - 0.13, radio * 1.06);
        final b = punto(base, largo);
        final c = punto(base + 0.13, radio * 1.06);
        camino
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..lineTo(c.dx, c.dy)
          ..close();
      }
      canvas.drawPath(camino, pintura);
    } else if (tipo == 'sakura') {
      for (var i = 0; i < 6; i++) {
        final base = giro + i * 2 * pi / 6;
        final c = punto(base, radio * (1.26 + 0.05 * sin(giro * 2 + i)));
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(base * 2);
        final petalo = Path()
          ..moveTo(0, -radio * 0.2)
          ..quadraticBezierTo(radio * 0.2, 0, 0, radio * 0.22)
          ..quadraticBezierTo(-radio * 0.2, 0, 0, -radio * 0.2);
        canvas.drawPath(petalo, Paint()..color = colores[i.isEven ? 1 : 0]);
        canvas.restore();
      }
    } else if (tipo == 'orbitas') {
      for (var i = 0; i < 3; i++) {
        final angulo = giro * (i + 1) + i * 2.1;
        final p = punto(angulo, radio * (1.2 + 0.12 * i));
        canvas.drawCircle(
            p,
            radio * 0.16,
            Paint()
              ..color = tema.brillo.withAlpha(150)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, radio * 0.12));
        canvas.drawCircle(p, radio * 0.085, Paint()..color = Colors.white);
      }
      canvas.drawCircle(
          centro,
          radio * 1.3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = tema.brillo.withAlpha(70));
    } else if (tipo == 'corona') {
      final arriba = centro.dy - radio * 1.05;
      final ancho = radio * 1.05;
      final corona = Path()
        ..moveTo(centro.dx - ancho, arriba)
        ..lineTo(centro.dx - ancho * 1.05, arriba - radio * 0.55)
        ..lineTo(centro.dx - ancho * 0.5, arriba - radio * 0.2)
        ..lineTo(centro.dx, arriba - radio * 0.75)
        ..lineTo(centro.dx + ancho * 0.5, arriba - radio * 0.2)
        ..lineTo(centro.dx + ancho * 1.05, arriba - radio * 0.55)
        ..lineTo(centro.dx + ancho, arriba)
        ..close();
      canvas.drawPath(corona, brillo);
      canvas.drawPath(corona, pintura);
      canvas.drawCircle(Offset(centro.dx, arriba - radio * 0.75), radio * 0.08,
          Paint()..color = Colors.white);
    } else if (tipo == 'halo') {
      final subida = sin(giro) * radio * 0.05;
      final aro = Rect.fromCenter(
          center: Offset(centro.dx, centro.dy - radio * 1.28 + subida),
          width: radio * 1.3,
          height: radio * 0.38);
      canvas.drawOval(
          aro,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = radio * 0.22
            ..color = colores[1].withAlpha(120)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, radio * 0.14));
      canvas.drawOval(
          aro,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = radio * 0.1
            ..shader = SweepGradient(colors: colores, transform: GradientRotation(giro))
                .createShader(aro));
    } else if (tipo == 'glitch') {
      final salto = sin(giro * 5) * radio * 0.07 * (sin(giro * 2) > 0.3 ? 1 : 0.25);
      for (final par in [
        [colores[2], salto],
        [colores[1], -salto]
      ]) {
        canvas.drawCircle(
            centro + Offset(par[1] as double, 0),
            radio * 1.1,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = radio * 0.1
              ..color = (par[0] as Color).withAlpha(200));
      }
    } else if (tipo == 'neon') {
      final latido = 0.5 + 0.5 * sin(giro * 2);
      canvas.drawCircle(
          centro,
          radio * (1.22 + 0.04 * latido),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = radio * 0.08
            ..color = colores[1].withAlpha((90 + 120 * latido).round())
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, radio * 0.1));
    } else if (tipo == 'cristal' || tipo == 'aqua') {
      canvas.drawArc(
          Rect.fromCircle(center: centro, radius: radio * 1.2),
          pi * 1.1 + sin(giro) * 0.15,
          pi * 0.45,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = radio * 0.07
            ..color = Colors.white.withAlpha(210));
    }
    pintura
      ..style = PaintingStyle.stroke
      ..strokeWidth = radio * 0.14;
    if (tipo == 'halo' || tipo == 'corona') {
      pintura.strokeWidth = radio * 0.08;
    }
    canvas.drawCircle(centro, radio * 1.08, pintura);
  }

  @override
  bool shouldRepaint(PintorMarco old) => old.t != t || old.tipo != tipo;
}

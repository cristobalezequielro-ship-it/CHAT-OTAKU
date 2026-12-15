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
      AnimationController(vsync: this, duration: const Duration(seconds: 3))
        ..repeat();

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lado = widget.radio * 2.9;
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
    pintura
      ..style = PaintingStyle.stroke
      ..strokeWidth = radio * 0.14;
    canvas.drawCircle(centro, radio * 1.08, pintura);
  }

  @override
  bool shouldRepaint(PintorMarco old) => old.t != t || old.tipo != tipo;
}

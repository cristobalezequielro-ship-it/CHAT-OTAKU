import 'dart:math';

import 'package:flutter/material.dart';

/// Marcos de perfil y las estrellas que pide cada uno
const marcos = {
  'ninguno': 0,
  'cromo': 0,
  'rgb': 1,
  'sangre': 3,
  'flamas': 5,
  'espinas': 10,
};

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

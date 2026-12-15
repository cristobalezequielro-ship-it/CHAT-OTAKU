import 'dart:math';

import 'package:flutter/material.dart';

import 'estilo.dart';

/// Animaciones propias de la app para el fondo del perfil
const animaciones = {
  'ninguna': 'Ninguna',
  'espinas': 'Espinas',
  'alas': 'Alas',
  'telarana': 'Telaraña',
  'lluvia': 'Lluvia de estrellas',
  'sigilo': 'Sigilos',
};

class FondoAnimado extends StatefulWidget {
  const FondoAnimado(this.tipo, {super.key});
  final String tipo;

  @override
  State<FondoAnimado> createState() => _FondoAnimadoState();
}

class _FondoAnimadoState extends State<FondoAnimado>
    with SingleTickerProviderStateMixin {
  late final AnimationController control =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..repeat();

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: ClipRect(
          child: AnimatedBuilder(
            animation: control,
            builder: (_, __) => CustomPaint(
              size: Size.infinite,
              painter: _PintorFondo(widget.tipo, control.value),
            ),
          ),
        ),
      ),
    );
  }
}

class _PintorFondo extends CustomPainter {
  _PintorFondo(this.tipo, this.t);
  final String tipo;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final onda = sin(t * 2 * pi);
    final metal = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white, tema.brillo, tema.acento, Colors.white],
      ).createShader(Offset.zero & size);
    final luz = Paint()
      ..color = tema.acento.withAlpha(150)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);

    void trazo(List<double> p, double ancho, [double centro = 0.5]) {
      final forma = hoja(p, ancho, centro);
      canvas.drawPath(forma, luz);
      canvas.drawPath(forma, metal);
    }

    if (tipo == 'espinas') {
      for (var i = 0; i < 9; i++) {
        final y = h * i / 9;
        final largo = 34 + 22 * sin(t * 2 * pi + i * 1.4);
        for (final lado in [0.0, w]) {
          final s = lado == 0 ? 1.0 : -1.0;
          trazo([
            lado, y, lado + s * 26, y + 8, lado + s * 8, y + 34,
            lado + s * largo, y + 46
          ], 9, 0.25);
          trazo([
            lado, y + 20, lado + s * 16, y + 6, lado + s * 30, y + 14,
            lado + s * largo * 0.8, y - 6
          ], 5, 0.3);
        }
      }
    } else if (tipo == 'alas') {
      final sube = 24 * onda;
      for (final s in [-1.0, 1.0]) {
        final x = w / 2 + s * 30;
        for (var i = 0; i < 6; i++) {
          final fx = w / 2 + s * (w * 0.5 - i * 14);
          final fy = 14 + i * 36 - sube * (1 - i / 7);
          trazo([
            x, h * 0.62, x + s * 50, h * 0.2 - sube + i * 16,
            x + s * 100, h * 0.15 + i * 28, fx, fy
          ], 15 - i * 1.6, 0.35);
        }
      }
    } else if (tipo == 'telarana') {
      final hilo = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withAlpha(130);
      for (final centro in [Offset.zero, Offset(w, 0)]) {
        final s = centro.dx == 0 ? 1.0 : -1.0;
        Offset punto(int rayo, double r) {
          final a = rayo * pi / 12 + 0.02 * onda;
          return centro + Offset(s * cos(a) * r, sin(a) * r);
        }

        for (var i = 0; i <= 6; i++) {
          canvas.drawLine(centro, punto(i, w * 0.55), hilo);
        }
        for (var anillo = 1; anillo <= 5; anillo++) {
          final r = w * 0.1 * anillo;
          final camino = Path()..moveTo(punto(0, r).dx, punto(0, r).dy);
          for (var i = 1; i <= 6; i++) {
            final medio = punto(i, r * 0.86);
            final fin = punto(i, r);
            camino.quadraticBezierTo(medio.dx, medio.dy, fin.dx, fin.dy);
          }
          canvas.drawPath(camino, hilo);
        }
      }
    } else if (tipo == 'lluvia') {
      final azar = Random(7);
      for (var i = 0; i < 26; i++) {
        final x = azar.nextDouble() * w;
        final y = (azar.nextDouble() + t * (1 + i % 3)) % 1.0 * (h + 40) - 20;
        final r = 4 + azar.nextDouble() * 10;
        final estrella = Path()
          ..moveTo(x, y - r)
          ..quadraticBezierTo(x, y, x + r * 0.6, y)
          ..quadraticBezierTo(x, y, x, y + r)
          ..quadraticBezierTo(x, y, x - r * 0.6, y)
          ..quadraticBezierTo(x, y, x, y - r);
        canvas.drawPath(estrella, luz);
        canvas.drawPath(estrella, Paint()..color = Colors.white);
      }
    } else if (tipo == 'sigilo') {
      for (final capa in [0, 1]) {
        canvas.save();
        canvas.translate(w / 2, h * 0.45);
        canvas.rotate(t * 2 * pi / (capa == 0 ? 8 : -4));
        final r = capa == 0 ? h * 0.42 : h * 0.26;
        for (var i = 0; i < 8; i++) {
          canvas.rotate(pi / 4);
          trazo([0, -r * 0.6, r * 0.35, -r, r * 0.1, -r, 0, -r * 1.3], 9, 0.35);
          trazo([0, -r * 0.6, -r * 0.35, -r, -r * 0.1, -r, 0, -r * 1.3], 9,
              0.35);
        }
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_PintorFondo old) => old.t != t || old.tipo != tipo;
}

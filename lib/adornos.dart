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
  'corazones': 'Corazones',
  'cruces': 'Cruces',
  'llamas': 'Llamas',
  'rayos': 'Rayos',
  'murcielagos': 'Murciélagos',
  'cadenas': 'Cadenas',
  'petalos': 'Pétalos',
};

/// Colores para las animaciones; el primero sigue tu estilo
const coloresAnimacion = [
  colorAuto,
  0xFFE5233D,
  0xFFFF6FAA,
  0xFFB14BFF,
  0xFF4C8DFF,
  0xFF39D5CB,
  0xFF6BE35A,
  0xFFFFC53D,
  0xFFF4F4F4,
];

class FondoAnimado extends StatefulWidget {
  const FondoAnimado(this.tipo, {super.key, this.color = colorAuto});
  final String tipo;
  final int color;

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
              painter:
                  _PintorFondo(widget.tipo, control.value, widget.color),
            ),
          ),
        ),
      ),
    );
  }
}

class _PintorFondo extends CustomPainter {
  _PintorFondo(this.tipo, this.t, this.color);
  final String tipo;
  final double t;
  final int color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final onda = sin(t * 2 * pi);
    final propio = color == colorAuto ? null : Color(color);
    final claro = propio ?? tema.brillo;
    final fuerte = propio ?? tema.acento;
    final metal = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white, claro, fuerte, Colors.white],
      ).createShader(Offset.zero & size);
    final luz = Paint()
      ..color = fuerte.withAlpha(150)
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
    } else if (tipo == 'corazones' || tipo == 'petalos' || tipo == 'cruces') {
      final azar = Random(11);
      final sube = tipo == 'corazones';
      for (var i = 0; i < 18; i++) {
        var paso = (azar.nextDouble() + t * (1 + i % 2)) % 1.0;
        if (sube) paso = 1 - paso;
        final x = azar.nextDouble() * w + 14 * sin(t * 2 * pi + i);
        final y = paso * (h + 60) - 30;
        final r = 8 + azar.nextDouble() * 12;
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(tipo == 'petalos'
            ? t * 2 * pi * (i.isEven ? 1 : -1) + i
            : 0.3 * sin(t * 2 * pi + i));
        final forma = Path();
        if (tipo == 'corazones') {
          forma
            ..moveTo(0, r)
            ..cubicTo(-r * 1.6, -r * 0.1, -r * 0.7, -r * 1.3, 0, -r * 0.4)
            ..cubicTo(r * 0.7, -r * 1.3, r * 1.6, -r * 0.1, 0, r);
        } else if (tipo == 'petalos') {
          forma
            ..moveTo(0, -r)
            ..quadraticBezierTo(r * 0.9, -r * 0.1, 0, r)
            ..quadraticBezierTo(-r * 0.35, -r * 0.1, 0, -r);
        } else {
          forma
            ..addPath(hoja([0, -r * 1.3, 0, -r * 0.4, 0, r * 0.8, 0, r * 1.7],
                r * 0.5, 0.4), Offset.zero)
            ..addPath(hoja([-r, 0, -r * 0.4, 0, r * 0.4, 0, r, 0], r * 0.45),
                Offset.zero);
        }
        canvas.drawPath(forma, luz);
        canvas.drawPath(
            forma, Paint()..color = i % 3 == 0 ? Colors.white70 : claro);
        canvas.restore();
      }
    } else if (tipo == 'llamas') {
      for (var i = 0; i < 16; i++) {
        final x = w * i / 15;
        final alto = h * (0.22 + 0.16 * sin(t * 4 * pi + i * 2.1).abs());
        final lado = 16 * sin(t * 2 * pi + i);
        trazo([
          x, h + 8, x - 22, h - alto * 0.4, x + 24, h - alto * 0.6,
          x + lado, h - alto
        ], 20, 0.25);
      }
    } else if (tipo == 'rayos') {
      final momento = (t * 8).floor();
      final azar = Random(momento);
      final fuerza = 1 - (t * 8 - momento);
      for (var n = 0; n < 2; n++) {
        var punto = Offset(azar.nextDouble() * w, 0);
        final rayo = Path()..moveTo(punto.dx, punto.dy);
        while (punto.dy < h * 0.8) {
          punto += Offset(
              (azar.nextDouble() - 0.5) * 60, 14 + azar.nextDouble() * 30);
          rayo.lineTo(punto.dx, punto.dy);
        }
        final alfa = (255 * fuerza).round().clamp(0, 255);
        canvas.drawPath(
            rayo,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 7
              ..color = fuerte.withAlpha(alfa)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
        canvas.drawPath(
            rayo,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.8
              ..color = Colors.white.withAlpha(alfa));
      }
    } else if (tipo == 'murcielagos') {
      final azar = Random(5);
      for (var i = 0; i < 9; i++) {
        final paso = (azar.nextDouble() + t * (1 + i % 2)) % 1.0;
        final x = paso * (w + 80) - 40;
        final y = azar.nextDouble() * h * 0.75 + 10 * sin(t * 6 * pi + i);
        final r = 12 + azar.nextDouble() * 14;
        final ala = r * 0.7 * sin(t * 24 * pi + i);
        final forma = Path()
          ..moveTo(x, y - r * 0.2)
          ..quadraticBezierTo(x + r, y - r * 0.8 - ala, x + r * 2, y - ala)
          ..quadraticBezierTo(x + r * 1.3, y - r * 0.1, x + r, y + r * 0.35)
          ..quadraticBezierTo(x + r * 0.6, y, x, y + r * 0.45)
          ..quadraticBezierTo(x - r * 0.6, y, x - r, y + r * 0.35)
          ..quadraticBezierTo(x - r * 1.3, y - r * 0.1, x - r * 2, y - ala)
          ..quadraticBezierTo(x - r, y - r * 0.8 - ala, x, y - r * 0.2);
        canvas.drawPath(forma, luz);
        canvas.drawPath(forma, metal);
      }
    } else if (tipo == 'cadenas') {
      for (final base in [0.1, 0.24, 0.76, 0.9]) {
        final largo = base < 0.2 || base > 0.8 ? 0.85 : 0.5;
        final eslabones = (h * largo / 17).floor();
        for (var i = 0; i < eslabones; i++) {
          final mece = sin(t * 2 * pi + base * 9) * i * 1.3;
          final centro = Offset(w * base + mece, i * 17.0 + 6);
          final area = Rect.fromCenter(
              center: centro, width: i.isEven ? 13 : 5, height: 23);
          final borde = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5
            ..shader = metal.shader;
          canvas.drawOval(
              area,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 5
                ..color = fuerte.withAlpha(90)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
          canvas.drawOval(area, borde);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PintorFondo old) =>
      old.t != t || old.tipo != tipo || old.color != color;
}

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
  'estrellas': 'Estrellas',
  'nieve': 'Nieve',
  'matriz': 'Código',
  'ecualizador': 'Ecualizador',
  'notas': 'Notas',
  'burbujas': 'Burbujas',
  'aurora': 'Aurora',
  'cromo': 'Reflejos cromo',
  'tornasol': 'Tornasol',
  'vidrio': 'Esferas de cristal',
  'aero': 'Aero (rayos y burbujas)',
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
  0xFFC9D3DE,
  0xFF3DDCF0,
  colorTornasol,
];

/// Color especial que va cambiando como un tornasol
const colorTornasol = 1;
const gradienteTornasol = [
  Color(0xFFFF6FD8),
  Color(0xFF7F7BFF),
  Color(0xFF3DDCF0),
  Color(0xFF6BE35A),
  Color(0xFFFFC53D),
  Color(0xFFFF6FD8),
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
      AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (modoLigero.value) {
      control.stop();
      return const SizedBox.shrink();
    }
    if (!control.isAnimating) control.repeat();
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
    final tornasol = color == colorTornasol;
    final propio = color == colorAuto || tornasol ? null : Color(color);
    final claro = tornasol
        ? HSVColor.fromAHSV(1, (t * 360) % 360, 0.55, 1).toColor()
        : propio ?? tema.brillo;
    final fuerte = tornasol
        ? HSVColor.fromAHSV(1, (t * 360 + 80) % 360, 0.7, 1).toColor()
        : propio ?? tema.acento;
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
    } else if (tipo == 'estrellas') {
      final azar = Random(21);
      for (var i = 0; i < 46; i++) {
        final x = azar.nextDouble() * w;
        final y = azar.nextDouble() * h;
        final r = 0.8 + azar.nextDouble() * 2.2;
        final brillo = 0.5 + 0.5 * sin(t * 2 * pi * (1 + i % 3) + i);
        final alfa = (60 + 195 * brillo).round();
        canvas.drawCircle(Offset(x, y), r * 2.4,
            Paint()..color = fuerte.withAlpha((alfa * 0.35).round()));
        canvas.drawCircle(Offset(x, y), r, Paint()..color = Colors.white.withAlpha(alfa));
        if (r > 2.2) {
          final cruz = Paint()
            ..color = claro.withAlpha(alfa)
            ..strokeWidth = 1;
          canvas.drawLine(Offset(x - r * 3, y), Offset(x + r * 3, y), cruz);
          canvas.drawLine(Offset(x, y - r * 3), Offset(x, y + r * 3), cruz);
        }
      }
    } else if (tipo == 'nieve') {
      final azar = Random(8);
      for (var i = 0; i < 48; i++) {
        final paso = (azar.nextDouble() + t * (1 + i % 3)) % 1.0;
        final x = azar.nextDouble() * w + 16 * sin(t * 2 * pi * (1 + i % 2) + i);
        final y = paso * (h + 20) - 10;
        final r = 1.4 + azar.nextDouble() * 2.8;
        canvas.drawCircle(Offset(x, y), r * 2, Paint()..color = fuerte.withAlpha(35));
        canvas.drawCircle(Offset(x, y), r, Paint()..color = Colors.white.withAlpha(220));
      }
    } else if (tipo == 'matriz') {
      const columnas = 16;
      for (var c = 0; c < columnas; c++) {
        final x = w * (c + 0.5) / columnas;
        final paso = (c * 0.37 + t * (1 + c % 3)) % 1.0;
        final cabeza = paso * (h + 220) - 110;
        for (var j = 0; j < 11; j++) {
          final alfa = (255 * (1 - j / 11)).round();
          final color = j == 0 ? Colors.white : fuerte;
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(center: Offset(x, cabeza - j * 17), width: 7, height: 13),
                  const Radius.circular(2)),
              Paint()..color = color.withAlpha(alfa));
        }
      }
    } else if (tipo == 'ecualizador') {
      const barras = 22;
      final ancho = w / barras;
      for (var i = 0; i < barras; i++) {
        final alto = h * 0.1 +
            h * 0.3 * (0.5 + 0.5 * sin(t * 2 * pi * (1 + i % 3) + i * 1.3));
        final area = Rect.fromLTWH(i * ancho + 3, h - alto, ancho - 6, alto);
        canvas.drawRRect(
            RRect.fromRectAndRadius(area, const Radius.circular(4)),
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [claro, fuerte.withAlpha(60)],
              ).createShader(area));
      }
    } else if (tipo == 'notas') {
      const signos = ['♪', '♫', '♩', '♬'];
      final azar = Random(4);
      for (var i = 0; i < 12; i++) {
        final paso = (azar.nextDouble() + t * (1 + i % 2)) % 1.0;
        final x = azar.nextDouble() * w + 18 * sin(t * 2 * pi + i);
        final y = h - paso * (h + 40) + 10;
        final lapiz = TextPainter(
          text: TextSpan(
              text: signos[i % 4],
              style: TextStyle(
                  fontSize: 18 + azar.nextDouble() * 18,
                  color: (i.isEven ? claro : fuerte)
                      .withAlpha((230 * (1 - paso)).round()))),
          textDirection: TextDirection.ltr,
        )..layout();
        lapiz.paint(canvas, Offset(x, y));
      }
    } else if (tipo == 'burbujas') {
      final azar = Random(15);
      for (var i = 0; i < 16; i++) {
        final paso = (azar.nextDouble() + t * (1 + i % 2)) % 1.0;
        final x = azar.nextDouble() * w + 14 * sin(t * 2 * pi * (1 + i % 2) + i);
        final y = h - paso * (h + 60) + 20;
        final r = 6 + azar.nextDouble() * 16;
        canvas.drawCircle(Offset(x, y), r, Paint()..color = fuerte.withAlpha(28));
        canvas.drawCircle(
            Offset(x, y),
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = Colors.white.withAlpha(150));
        canvas.drawCircle(Offset(x - r * 0.35, y - r * 0.35), r * 0.18,
            Paint()..color = Colors.white.withAlpha(200));
      }
    } else if (tipo == 'aurora') {
      for (var k = 0; k < 3; k++) {
        final camino = Path();
        for (var x = 0.0; x <= w + 12; x += 12) {
          final y = h * 0.16 + k * 34 + 26 * sin(x / 70 + t * 2 * pi + k * 2);
          if (x == 0) {
            camino.moveTo(x, y);
          } else {
            camino.lineTo(x, y);
          }
        }
        canvas.drawPath(
            camino,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 46
              ..strokeCap = StrokeCap.round
              ..color = (k.isEven ? claro : fuerte).withAlpha(75)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
      }
    } else if (tipo == 'cromo') {
      for (var k = 0; k < 4; k++) {
        final x = ((k / 4 + t) % 1.0) * (w + h * 0.6 + 140) - 70;
        final banda = Path()
          ..moveTo(x, 0)
          ..lineTo(x + 70, 0)
          ..lineTo(x + 70 - h * 0.6, h)
          ..lineTo(x - h * 0.6, h)
          ..close();
        canvas.drawPath(
            banda,
            Paint()
              ..shader = LinearGradient(colors: [
                Colors.white.withAlpha(0),
                Colors.white.withAlpha(120),
                claro.withAlpha(90),
                Colors.white.withAlpha(0),
              ]).createShader(Rect.fromLTWH(x - h * 0.3, 0, 70, h)));
      }
    } else if (tipo == 'tornasol') {
      for (var k = 0; k < 4; k++) {
        final a = t * 2 * pi + k * 1.7;
        final centro = Offset(w * (0.5 + 0.38 * sin(a + k)),
            h * (0.5 + 0.38 * cos(a * 0.8 + k * 2)));
        final tono = HSVColor.fromAHSV(
                1, (t * 360 + k * 85) % 360, tornasol ? 0.5 : 0.6, 1)
            .toColor();
        // Mancha suave con degradado radial (mucho más barata que un difuminado grande)
        final rad = min(w, h) * 0.42;
        final base = (propio != null && !tornasol ? propio : tono);
        canvas.drawCircle(
            centro,
            rad,
            Paint()
              ..shader = RadialGradient(
                      colors: [base.withAlpha(95), base.withAlpha(0)])
                  .createShader(Rect.fromCircle(center: centro, radius: rad)));
      }
    } else if (tipo == 'vidrio') {
      final azar = Random(23);
      for (var i = 0; i < 8; i++) {
        final r = 22 + azar.nextDouble() * 40;
        final x = azar.nextDouble() * w +
            24 * sin(t * 2 * pi + i * 1.3);
        final y = azar.nextDouble() * h +
            30 * cos(t * 2 * pi * (1 + i % 2) + i);
        final c = Offset(x, y);
        canvas.drawCircle(c, r, Paint()..color = Colors.white.withAlpha(22));
        canvas.drawCircle(
            c,
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..shader = LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withAlpha(190), claro.withAlpha(20)],
              ).createShader(Rect.fromCircle(center: c, radius: r)));
        canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.72), pi * 1.05,
            pi * 0.35, false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.4
              ..strokeCap = StrokeCap.round
              ..color = Colors.white.withAlpha(170));
      }
    } else if (tipo == 'aero') {
      for (var k = 0; k < 4; k++) {
        final x0 = w * (0.12 + 0.27 * k) + 28 * sin(t * 2 * pi + k * 1.4);
        final rayo = Path()
          ..moveTo(x0 - 12, 0)
          ..lineTo(x0 + 12, 0)
          ..lineTo(x0 + 110, h * 0.85)
          ..lineTo(x0 - 110, h * 0.85)
          ..close();
        canvas.drawPath(
            rayo,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [claro.withAlpha(70), claro.withAlpha(0)],
              ).createShader(Rect.fromLTWH(0, 0, w, h * 0.85)));
      }
      final azar = Random(31);
      for (var i = 0; i < 12; i++) {
        final paso = (azar.nextDouble() + t * (1 + i % 2)) % 1.0;
        final x = azar.nextDouble() * w + 12 * sin(t * 2 * pi + i);
        final y = h - paso * (h + 40) + 20;
        final r = 5 + azar.nextDouble() * 14;
        final c = Offset(x, y);
        canvas.drawCircle(c, r, Paint()..color = fuerte.withAlpha(30));
        canvas.drawCircle(
            c,
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = Colors.white.withAlpha(170));
        canvas.drawCircle(Offset(x - r * 0.35, y - r * 0.4), r * 0.2,
            Paint()..color = Colors.white.withAlpha(210));
      }
    }
  }

  @override
  bool shouldRepaint(_PintorFondo old) =>
      old.t != t || old.tipo != tipo || old.color != color;
}

/// Símbolo que sale al dejar una estrella, según la decoración del perfil
const _glifosRafaga = {
  'espinas': '✶',
  'alas': '🕊',
  'telarana': '🕸',
  'lluvia': '★',
  'sigilo': '✦',
  'corazones': '♥',
  'cruces': '✝',
  'llamas': '🔥',
  'rayos': '⚡',
  'murcielagos': '🦇',
  'cadenas': '⛓',
  'petalos': '🌸',
  'estrellas': '★',
  'nieve': '❄',
  'matriz': '1',
  'ecualizador': '▮',
  'notas': '♪',
  'burbujas': '○',
  'aurora': '✧',
  'cromo': '✦',
  'tornasol': '✦',
  'vidrio': '◌',
  'aero': '○',
};

class _Chispa {
  _Chispa(this.angulo, this.fuerza, this.giro, this.retraso, this.pintor);
  final double angulo, fuerza, giro, retraso;
  final TextPainter pintor;
}

/// Ráfaga de una sola vez: una estrella grande y chispas con la decoración del perfil
class RafagaEstrella extends StatefulWidget {
  const RafagaEstrella(this.disparo,
      {super.key, required this.animacion, required this.tono});
  final ValueNotifier<int> disparo;
  final String animacion;
  final int tono;

  @override
  State<RafagaEstrella> createState() => _RafagaEstrellaState();
}

class _RafagaEstrellaState extends State<RafagaEstrella>
    with SingleTickerProviderStateMixin {
  late final AnimationController control = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2000));
  final azar = Random();
  List<_Chispa> chispas = [];
  Color brillo = const Color(0xFFFFD76A);

  @override
  void initState() {
    super.initState();
    widget.disparo.addListener(lanzar);
  }

  @override
  void dispose() {
    widget.disparo.removeListener(lanzar);
    control.dispose();
    super.dispose();
  }

  /// Un color para cada chispa, igual que el fondo del perfil
  Color colorChispa() {
    if (widget.tono == colorTornasol) {
      return HSVColor.fromAHSV(1, azar.nextDouble() * 360, 0.55, 1).toColor();
    }
    if (widget.tono == colorAuto) {
      final r = azar.nextDouble();
      return r < 0.5 ? tema.brillo : (r < 0.85 ? tema.acento : Colors.white);
    }
    final base = Color(widget.tono);
    return Color.lerp(base, Colors.white, azar.nextDouble() * 0.45)!;
  }

  void lanzar() {
    if (modoLigero.value) return;
    final glifo = _glifosRafaga[widget.animacion] ?? '★';
    brillo = widget.tono == colorTornasol
        ? const Color(0xFFB14BFF)
        : (widget.tono == colorAuto ? tema.brillo : Color(widget.tono));
    chispas = List.generate(18, (i) {
      final texto = widget.animacion == 'matriz' ? (azar.nextBool() ? '1' : '0') : glifo;
      final color = widget.animacion == 'matriz' ? const Color(0xFF3DFF7A) : colorChispa();
      final tp = TextPainter(
          text: TextSpan(
              text: texto,
              style: TextStyle(fontSize: 18 + azar.nextDouble() * 18, color: color)),
          textDirection: TextDirection.ltr)
        ..layout();
      return _Chispa(azar.nextDouble() * 2 * pi, 0.35 + azar.nextDouble() * 0.65,
          (azar.nextDouble() - 0.5) * 6, azar.nextDouble() * 0.15, tp);
    });
    control.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: control,
          builder: (_, __) {
            if (control.value == 0 || control.isCompleted) {
              return const SizedBox.shrink();
            }
            return CustomPaint(
              size: Size.infinite,
              painter: _PintorRafaga(control.value, chispas, brillo),
            );
          },
        ),
      ),
    );
  }
}

class _PintorRafaga extends CustomPainter {
  _PintorRafaga(this.t, this.chispas, this.brillo);
  final double t;
  final List<_Chispa> chispas;
  final Color brillo;

  @override
  void paint(Canvas canvas, Size size) {
    final centro = Offset(size.width / 2, size.height * 0.42);
    final aparece = Curves.elasticOut.transform((t * 3).clamp(0.0, 1.0));
    final apagado = t < 0.55 ? 1.0 : (1 - (t - 0.55) / 0.45).clamp(0.0, 1.0);
    // Estrella dorada grande
    final estrella = TextPainter(
        text: TextSpan(
            text: '★',
            style: TextStyle(
                fontSize: 120 * aparece.clamp(0.0, 1.3),
                color: const Color(0xFFFFD76A).withOpacity(apagado),
                shadows: [Shadow(color: brillo.withOpacity(0.8 * apagado), blurRadius: 30)])),
        textDirection: TextDirection.ltr)
      ..layout();
    estrella.paint(canvas, centro - Offset(estrella.width / 2, estrella.height / 2));
    // Chispas con el símbolo de la decoración
    for (final ch in chispas) {
      final u = ((t - ch.retraso) / (1 - ch.retraso)).clamp(0.0, 1.0);
      if (u <= 0) continue;
      final salida = Curves.easeOutCubic.transform(u);
      final dist = 260 * ch.fuerza * salida;
      final caida = 90 * u * u;
      final pos = centro + Offset(cos(ch.angulo) * dist, sin(ch.angulo) * dist + caida);
      final op = (1 - u * u).clamp(0.0, 1.0);
      // Capa chiquita (no de toda la pantalla): evita el tirón y que el fondo cambie de color
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(ch.giro * u);
      final caja = Rect.fromCenter(
          center: Offset.zero,
          width: ch.pintor.width + 8,
          height: ch.pintor.height + 8);
      canvas.saveLayer(caja, Paint()..color = Colors.white.withOpacity(op));
      ch.pintor.paint(canvas, Offset(-ch.pintor.width / 2, -ch.pintor.height / 2));
      canvas.restore();
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PintorRafaga viejo) => viejo.t != t;
}

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'main.dart';
import 'marcos.dart';

const plata = Color(0xFFE8ECF5);
const gris = Color(0xFF9AA1B2);
const morado = Color(0xFFA98BEA);
const metal = [
  Color(0xFFFFFFFF),
  Color(0xFFAEB4C4),
  Color(0xFF5E6475),
  Color(0xFFF4F2FF),
  Color(0xFF8D74C9),
  Color(0xFFFFFFFF),
];

/// Sigilo neotribal simétrico, con volumen metálico y brillo que gira
class PintorSigilo extends CustomPainter {
  PintorSigilo(this.giro, {this.semilla = 11, this.puas = 7});
  final double giro;
  final int semilla;
  final int puas;

  Path hoja(Offset a, Offset b, Offset c, Offset d, double ancho) {
    final izquierda = <Offset>[];
    final derecha = <Offset>[];
    for (var i = 0; i <= 24; i++) {
      final t = i / 24;
      final u = 1 - t;
      final p = a * (u * u * u) +
          b * (3 * u * u * t) +
          c * (3 * u * t * t) +
          d * (t * t * t);
      final v = (b - a) * (3 * u * u) +
          (c - b) * (6 * u * t) +
          (d - c) * (3 * t * t);
      final largo = v.distance == 0 ? 1.0 : v.distance;
      final n = Offset(-v.dy / largo, v.dx / largo) *
          (ancho * pow(u, 1.2).toDouble() * min(1.0, 0.35 + t * 4));
      izquierda.add(p + n);
      derecha.add(p - n);
    }
    return Path()..addPolygon([...izquierda, ...derecha.reversed], true);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final azar = Random(semilla);
    final w = size.width / 2;
    final h = size.height;
    final grosor = size.width / 70;
    final medio = Path();
    for (var i = 0; i < puas; i++) {
      final y = (azar.nextDouble() - 0.5) * h * 0.4;
      final fx = (0.35 + azar.nextDouble() * 0.65) * w;
      final fy = (azar.nextDouble() - 0.5) * h * 0.9;
      medio.addPath(
        hoja(
          Offset(0, y),
          Offset(fx * (0.2 + azar.nextDouble() * 0.7),
              y + (azar.nextDouble() - 0.5) * h * 1.1),
          Offset(fx * (0.5 + azar.nextDouble() * 0.6),
              fy + (azar.nextDouble() - 0.5) * h * 0.7),
          Offset(fx, fy),
          grosor * (0.6 + azar.nextDouble() * 0.7),
        ),
        Offset.zero,
      );
    }
    for (final s in [-1.0, 1.0]) {
      medio.addPath(
        hoja(Offset.zero, Offset(3, s * h * 0.15), Offset(0, s * h * 0.3),
            Offset(0, s * h * 0.5), grosor * 1.3),
        Offset.zero,
      );
    }
    canvas.save();
    canvas.translate(w, h / 2);
    final area = Rect.fromCenter(
        center: Offset.zero, width: size.width, height: size.height);
    final brillo = Paint()
      ..color = morado.withAlpha(110)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    final sombra = Paint()..color = Colors.black.withAlpha(170);
    final cromo = Paint()
      ..shader = SweepGradient(
        colors: metal,
        transform: GradientRotation(giro * 2 * pi),
      ).createShader(area);
    for (final lado in [1.0, -1.0]) {
      canvas.save();
      canvas.scale(lado, 1);
      canvas.drawPath(medio, brillo);
      canvas.drawPath(medio.shift(const Offset(2, 3)), sombra);
      canvas.drawPath(medio, cromo);
      canvas.restore();
    }
    canvas.drawCircle(
      Offset.zero,
      size.width * 0.035,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(-size.width * 0.01, -size.width * 0.01),
          size.width * 0.05,
          [Colors.white, const Color(0xFF5E6475)],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(PintorSigilo old) => old.giro != giro;
}

class Sigilo extends StatefulWidget {
  const Sigilo({
    super.key,
    required this.ancho,
    required this.alto,
    this.semilla = 11,
    this.puas = 7,
  });
  final double ancho;
  final double alto;
  final int semilla;
  final int puas;

  @override
  State<Sigilo> createState() => _SigiloState();
}

class _SigiloState extends State<Sigilo> with SingleTickerProviderStateMixin {
  late final AnimationController control =
      AnimationController(vsync: this, duration: const Duration(seconds: 8))
        ..repeat();

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: control,
        builder: (_, __) => CustomPaint(
          size: Size(widget.ancho, widget.alto),
          painter: PintorSigilo(control.value,
              semilla: widget.semilla, puas: widget.puas),
        ),
      ),
    );
  }
}

class Fondo extends StatelessWidget {
  const Fondo({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.5),
          radius: 1.1,
          colors: [Color(0xFF221C33), Color(0xFF060608)],
        ),
      ),
      child: child,
    );
  }
}

Future<T?> abrir<T>(BuildContext context, Widget pagina) {
  return Navigator.push<T>(
    context,
    PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, __, ___) => Fondo(child: pagina),
      transitionsBuilder: (_, animacion, __, hijo) {
        final curva =
            CurvedAnimation(parent: animacion, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curva,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.08), end: Offset.zero)
                .animate(curva),
            child: hijo,
          ),
        );
      },
    ),
  );
}

/// Botón de metal con relieve que se hunde al tocarlo
class Boton extends StatefulWidget {
  const Boton(this.texto, this.alTocar, {super.key, this.icono});
  final String texto;
  final VoidCallback? alTocar;
  final IconData? icono;

  @override
  State<Boton> createState() => _BotonState();
}

class _BotonState extends State<Boton> {
  bool hundido = false;

  void marcar(bool valor) => setState(() => hundido = valor);

  @override
  Widget build(BuildContext context) {
    final activo = widget.alTocar != null;
    return GestureDetector(
      onTap: widget.alTocar,
      onTapDown: (_) => marcar(true),
      onTapUp: (_) => marcar(false),
      onTapCancel: () => marcar(false),
      child: AnimatedScale(
        scale: hundido ? 0.96 : 1,
        duration: const Duration(milliseconds: 90),
        child: Opacity(
          opacity: activo ? 1 : 0.5,
          child: Container(
            width: double.infinity,
            height: 52,
            decoration: ShapeDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFFFFFFF),
                  Color(0xFFC3C8D6),
                  Color(0xFF8A90A2),
                  Color(0xFFE9E4FF),
                ],
                stops: [0, 0.45, 0.55, 1],
              ),
              shape: BeveledRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Colors.white),
              ),
              shadows: const [
                BoxShadow(
                    color: Color(0x668D74C9),
                    blurRadius: 14,
                    offset: Offset(0, 4)),
              ],
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (widget.icono != null) ...[
                Icon(widget.icono, color: Colors.black, size: 20),
                const SizedBox(width: 8),
              ],
              Text(widget.texto,
                  style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Foto de perfil con aro metálico
class Avatar extends StatelessWidget {
  const Avatar(
      {super.key,
      this.ruta,
      this.url,
      required this.color,
      this.radio = 20,
      this.marco = 'ninguno'});
  final String marco;
  final String? ruta;
  final String? url;
  final Color color;
  final double radio;

  @override
  Widget build(BuildContext context) {
    final direccion =
        ruta != null ? db.storage.from('fotos').getPublicUrl(ruta!) : url;
    final foto = Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(
            colors: [Colors.white, color, const Color(0xFF3A3D47), color, Colors.white]),
        boxShadow: [BoxShadow(color: color.withAlpha(90), blurRadius: 8)],
      ),
      child: CircleAvatar(
        radius: radio,
        backgroundColor: const Color(0xFF15141C),
        backgroundImage: direccion == null ? null : NetworkImage(direccion),
        child: direccion == null
            ? Icon(Icons.person, size: radio, color: gris)
            : null,
      ),
    );
    if (marco == 'ninguno') return foto;
    return MarcoAnimado(tipo: marco, radio: radio, child: foto);
  }
}

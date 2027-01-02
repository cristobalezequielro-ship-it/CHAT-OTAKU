import 'dart:async';

import 'package:flutter/material.dart';

import 'estilo.dart';

const nombresFx = {
  'ninguno': 'Normal',
  'neon': 'Neón',
  'holo': 'Holográfico',
  'oro': 'Oro',
  'cromo': 'Cromo',
};

const burbujasFx = {
  'ninguno': 'Normal',
  'neon': 'Neón',
  'holo': 'Holográfica',
  'oro': 'Oro',
};

const _holo = [
  Color(0xFF7DF9FF),
  Color(0xFFFF7AD9),
  Color(0xFFFFF27A),
  Color(0xFFA77BFF),
  Color(0xFF7DF9FF),
];
const _oro = [
  Color(0xFFFFE27A),
  Color(0xFFB8860B),
  Color(0xFFFFF3B0),
  Color(0xFFD4A017),
  Color(0xFFFFE27A),
];
const _cromo = [
  Color(0xFFFFFFFF),
  Color(0xFF8A96A3),
  Color(0xFFE9EEF3),
  Color(0xFF5E6B78),
  Color(0xFFFFFFFF),
];

// Un solo reloj para todos los nombres brillantes en pantalla (y se apaga si no hay ninguno)
final _fase = ValueNotifier<double>(0);
Timer? _reloj;
int _usuarios = 0;

void _arrancar() {
  _usuarios++;
  _reloj ??= Timer.periodic(const Duration(milliseconds: 100), (_) {
    if (!appActiva() || modoLigero.value) return;
    _fase.value = (_fase.value + 0.025) % 1;
  });
}

void _parar() {
  _usuarios--;
  if (_usuarios <= 0) {
    _reloj?.cancel();
    _reloj = null;
    _usuarios = 0;
  }
}

/// Nombre con efecto: neón, holográfico tipo carta, oro o cromo
class NombreFx extends StatefulWidget {
  const NombreFx(this.texto, this.estilo, this.fx, {super.key});
  final String texto;
  final TextStyle estilo;
  final String fx;

  @override
  State<NombreFx> createState() => _NombreFxState();
}

class _NombreFxState extends State<NombreFx> {
  bool get animado => const {'holo', 'oro', 'cromo'}.contains(widget.fx);

  @override
  void initState() {
    super.initState();
    if (animado) _arrancar();
  }

  @override
  void dispose() {
    if (animado) _parar();
    super.dispose();
  }

  @override
  void didUpdateWidget(NombreFx antes) {
    super.didUpdateWidget(antes);
    final eraAnimado = const {'holo', 'oro', 'cromo'}.contains(antes.fx);
    if (eraAnimado && !animado) _parar();
    if (!eraAnimado && animado) _arrancar();
  }

  @override
  Widget build(BuildContext context) {
    final fx = widget.fx;
    if (fx == 'neon') {
      final c = widget.estilo.color ?? Colors.white;
      return Text(widget.texto,
          style: widget.estilo.copyWith(
              color: Colors.white,
              shadows: [Shadow(color: c, blurRadius: 10), Shadow(color: c, blurRadius: 3)]));
    }
    final colores = fx == 'holo' ? _holo : fx == 'oro' ? _oro : _cromo;
    return ValueListenableBuilder<double>(
      valueListenable: _fase,
      builder: (_, f, __) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => LinearGradient(
          colors: colores,
          begin: Alignment(-1 + f * 4, -0.3),
          end: Alignment(1 + f * 4, 0.3),
          tileMode: TileMode.repeated,
        ).createShader(r),
        child: Text(widget.texto, style: widget.estilo.copyWith(color: Colors.white)),
      ),
    );
  }
}

/// Decoración de la burbuja de quien la eligió (solo chat general)
Widget burbujaFxWidget(String fx, Color color, Widget hijo) {
  switch (fx) {
    case 'neon':
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: color.withOpacity(0.55), blurRadius: 14, spreadRadius: 0.5)],
        ),
        child: hijo,
      );
    case 'holo':
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
              colors: [for (final c in _holo) c.withOpacity(0.22)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          border: Border.all(color: Colors.white24),
        ),
        child: hijo,
      );
    case 'oro':
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFD4A017), width: 1.5),
          boxShadow: const [BoxShadow(color: Color(0x66FFD700), blurRadius: 10)],
        ),
        child: hijo,
      );
    default:
      return hijo;
  }
}

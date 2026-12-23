import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'main.dart';
import 'mundo.dart' show ponerActividad;

/// Toca la estrella antes de que se mueva. Dura 30 segundos.
class JuegoReflejos extends StatefulWidget {
  const JuegoReflejos({super.key});

  @override
  State<JuegoReflejos> createState() => _JuegoReflejosState();
}

class _JuegoReflejosState extends State<JuegoReflejos> {
  final azar = Random();
  Timer? reloj;
  Timer? salto;
  int? partida;
  int puntos = 0;
  int segundos = 30;
  double x = 0;
  double y = 0;
  bool jugando = false;
  bool cargando = false;
  String mensaje = 'Toca la estrella antes de que se escape';

  @override
  void dispose() {
    reloj?.cancel();
    salto?.cancel();
    ponerActividad(null);
    super.dispose();
  }

  Future<void> empezar() async {
    setState(() => cargando = true);
    try {
      final id = await db.rpc('iniciar_partida', params: {'j': 'reflejos'});
      if (!mounted) return;
      partida = (id as num).toInt();
      setState(() {
        puntos = 0;
        segundos = 30;
        jugando = true;
        cargando = false;
      });
      ponerActividad('Jugando Reflejos');
      mover();
      reloj = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => segundos--);
        if (segundos <= 0) terminar();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => cargando = false);
      avisar(context, textoError(e));
    }
  }

  /// Cada vez va más rápido
  void mover() {
    salto?.cancel();
    if (!mounted) return;
    setState(() {
      x = azar.nextDouble() * 2 - 1;
      y = azar.nextDouble() * 2 - 1;
    });
    final espera = max(500, 1200 - puntos * 2);
    salto = Timer(Duration(milliseconds: espera), mover);
  }

  Future<void> terminar() async {
    reloj?.cancel();
    salto?.cancel();
    ponerActividad(null);
    if (!mounted) return;
    setState(() {
      jugando = false;
      mensaje = 'Hiciste $puntos puntos';
    });
    try {
      await db.rpc('terminar_partida', params: {'p': partida, 'pts': puntos});
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reflejos')),
      body: SafeArea(
        child: jugando
            ? Column(children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Puntos: $puntos    Tiempo: $segundos',
                      style: const TextStyle(fontSize: 18)),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment(x, y),
                    child: IconButton(
                      iconSize: 56,
                      icon: const Icon(Icons.star, color: Colors.amber),
                      onPressed: () {
                        puntos += 10;
                        mover();
                      },
                    ),
                  ),
                ),
              ])
            : Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(mensaje, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                      onPressed: cargando ? null : empezar,
                      child: const Text('Jugar')),
                ]),
              ),
      ),
    );
  }
}

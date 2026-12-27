import 'dart:async';

import 'package:flutter/material.dart';

/// Mientras sea false, los anuncios son de prueba (una pantalla con cuenta regresiva).
/// Cuando se conecte AdMob, aquí se llama al anuncio real y el servidor debe validarlo.
const anunciosReales = false;

/// Muestra el anuncio. Devuelve true si la persona lo vio completo.
Future<bool> verAnuncio(BuildContext context) async {
  final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _AnuncioPrueba());
  return r == true;
}

class _AnuncioPrueba extends StatefulWidget {
  const _AnuncioPrueba();

  @override
  State<_AnuncioPrueba> createState() => _AnuncioPruebaState();
}

class _AnuncioPruebaState extends State<_AnuncioPrueba> {
  int falta = 5;
  Timer? reloj;

  @override
  void initState() {
    super.initState();
    reloj = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => falta--);
      if (falta <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Anuncio de prueba'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.smart_display, size: 64),
        const SizedBox(height: 8),
        Text(falta > 0
            ? 'Espera $falta segundos...'
            : '¡Listo! Ya puedes cerrar.'),
        const SizedBox(height: 6),
        const Text('Todavía no hay anuncios reales: esto es una simulación.',
            style: TextStyle(fontSize: 12)),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cerrar sin premio')),
        FilledButton(
            onPressed: falta > 0 ? null : () => Navigator.pop(context, true),
            child: const Text('Recibir premio')),
      ],
    );
  }
}

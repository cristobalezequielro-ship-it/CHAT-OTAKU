import 'dart:async';

import 'package:flutter/material.dart';

import 'estilo.dart';
import 'main.dart';

const textosEstado = {
  'online': 'En línea',
  'offline': 'Desconectado',
  'no_molestar': 'No molestar',
  'durmiendo': 'Durmiendo',
};

/// Pide el estado de varias personas de una vez
Future<Map<String, String>> cargarEstados(List<String> ids) async {
  if (ids.isEmpty) return {};
  try {
    final filas = await db.rpc('estados', params: {'ids': ids}) as List;
    return {
      for (final f in filas) (f as Map)['usuario'] as String: f['estado'] as String
    };
  } catch (_) {
    return {};
  }
}

/// Puntito con animación: pulsa en línea, flota una "z" si duerme
class PuntoEstado extends StatefulWidget {
  const PuntoEstado(this.estado, {super.key, this.lado = 12});
  final String estado;
  final double lado;

  @override
  State<PuntoEstado> createState() => _PuntoEstadoState();
}

class _PuntoEstadoState extends State<PuntoEstado>
    with SingleTickerProviderStateMixin {
  late final AnimationController control = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1900))
    ..repeat();

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lado = widget.lado;
    final borde = Border.all(color: tema.fondo, width: 2);
    return AnimatedBuilder(
      animation: control,
      builder: (context, _) {
        final t = control.value;
        switch (widget.estado) {
          case 'online':
            return SizedBox(
              width: lado * 2,
              height: lado * 2,
              child: Stack(alignment: Alignment.center, children: [
                Container(
                  width: lado * (1 + t),
                  height: lado * (1 + t),
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF4CE07A)
                          .withAlpha((110 * (1 - t)).round())),
                ),
                Container(
                  width: lado,
                  height: lado,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF4CE07A),
                      border: borde),
                ),
              ]),
            );
          case 'no_molestar':
            return Container(
              width: lado,
              height: lado,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFE5233D),
                  border: borde),
              child: Center(
                child: Container(
                    width: lado * 0.5, height: 2, color: Colors.white),
              ),
            );
          case 'durmiendo':
            return SizedBox(
              width: lado * 2.2,
              height: lado * 2.2,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned(
                  left: 0,
                  bottom: 0,
                  child: Icon(Icons.nightlight_round,
                      size: lado * 1.2, color: const Color(0xFFB9A7FF)),
                ),
                for (var i = 0; i < 2; i++)
                  Positioned(
                    left: lado * (0.9 + 0.5 * i),
                    bottom: lado * (0.4 + ((t + i * 0.5) % 1.0) * 1.3),
                    child: Opacity(
                      opacity: (1 - ((t + i * 0.5) % 1.0)).clamp(0.0, 1.0),
                      child: Text('z',
                          style: TextStyle(
                              color: const Color(0xFFB9A7FF),
                              fontSize: lado * (0.7 + 0.25 * i),
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
              ]),
            );
          default:
            return Container(
              width: lado,
              height: lado,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: gris, border: borde),
            );
        }
      },
    );
  }
}

/// Estado de una persona (se actualiza solo cada minuto)
class EstadoVivo extends StatefulWidget {
  const EstadoVivo(this.id,
      {super.key, this.conTexto = true, this.claro = false});
  final String id;
  final bool conTexto;
  final bool claro;

  @override
  State<EstadoVivo> createState() => _EstadoVivoState();
}

class _EstadoVivoState extends State<EstadoVivo> {
  String estado = 'offline';
  bool listo = false;
  Timer? reloj;

  @override
  void initState() {
    super.initState();
    cargar();
    reloj = Timer.periodic(const Duration(seconds: 60), (_) {
      if (appActiva()) cargar();
    });
  }

  @override
  void dispose() {
    reloj?.cancel();
    super.dispose();
  }

  Future<void> cargar() async {
    final r = await cargarEstados([widget.id]);
    if (mounted) {
      setState(() {
        estado = r[widget.id] ?? 'offline';
        listo = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!listo) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      PuntoEstado(estado, lado: 9),
      if (widget.conTexto) ...[
        const SizedBox(width: 4),
        Text(textosEstado[estado] ?? '',
            style: TextStyle(
                fontSize: 12, color: widget.claro ? Colors.white70 : gris)),
      ],
    ]);
  }
}

/// Dialogo para elegir cómo apareces
Future<void> elegirMiEstado(BuildContext context) async {
  String actual = 'auto';
  try {
    actual = await db.rpc('mi_modo') as String;
  } catch (_) {}
  if (!context.mounted) return;
  const opciones = {
    'auto': ['Automático', 'Te ven en línea cuando usas la app'],
    'no_molestar': ['No molestar', 'No te llegan avisos de mensajes privados'],
    'durmiendo': ['Durmiendo', 'Se ve que estás durmiendo'],
    'invisible': ['Desconectado', 'Nadie te ve en línea'],
  };
  final elegido = await showDialog<String>(
    context: context,
    builder: (dialogo) => SimpleDialog(
      title: const Text('Mi estado'),
      children: [
        for (final o in opciones.entries)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogo, o.key),
            child: Row(children: [
              Icon(o.key == actual
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(o.value[0]),
                      Text(o.value[1],
                          style: TextStyle(color: gris, fontSize: 12)),
                    ]),
              ),
            ]),
          ),
      ],
    ),
  );
  if (elegido == null || elegido == actual) return;
  try {
    await db.rpc('poner_modo', params: {'m': elegido});
    if (context.mounted) avisar(context, 'Estado cambiado');
  } catch (e) {
    if (context.mounted) avisar(context, textoError(e));
  }
}

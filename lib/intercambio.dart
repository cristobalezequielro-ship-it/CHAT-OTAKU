import 'dart:async';

import 'package:flutter/material.dart';

import 'adornos.dart' show animaciones;
import 'estilo.dart';
import 'main.dart';

String _nombreCosa(String tipo, String clave, int cantidad) {
  switch (tipo) {
    case 'monedas':
      return '$cantidad monedas';
    case 'adorno':
      final i = clave.indexOf(':');
      final k = clave.substring(i + 1);
      final base = clave.startsWith('anim:')
          ? 'Animación ${animaciones[k] ?? k}'
          : 'Marco $k';
      return base;
    case 'accesorio':
      return 'Accesorio: $clave';
    default:
      return 'Mascota: $clave';
  }
}

IconData _icono(String tipo) {
  switch (tipo) {
    case 'monedas':
      return Icons.monetization_on;
    case 'adorno':
      return Icons.auto_awesome;
    case 'accesorio':
      return Icons.checkroom;
    default:
      return Icons.pets;
  }
}

/// Barrita arriba del chat privado: botón de intercambiar y aviso si hay uno abierto
class BarraIntercambio extends StatefulWidget {
  const BarraIntercambio({super.key, required this.otro});
  final String otro;

  @override
  State<BarraIntercambio> createState() => _BarraIntercambioState();
}

class _BarraIntercambioState extends State<BarraIntercambio> {
  int? abierto;
  Timer? reloj;

  @override
  void initState() {
    super.initState();
    revisar();
    reloj = Timer.periodic(const Duration(seconds: 15), (_) {
      if (appActiva()) revisar();
    });
  }

  @override
  void dispose() {
    reloj?.cancel();
    super.dispose();
  }

  Future<void> revisar() async {
    try {
      final r = await db.rpc('intercambio_abierto', params: {'otro': widget.otro});
      final nuevo = r == null ? null : (r as num).toInt();
      if (mounted && nuevo != abierto) setState(() => abierto = nuevo);
    } catch (_) {}
  }

  Future<void> abrirPantalla() async {
    try {
      final i = (await db.rpc('intercambio_abrir', params: {'otro': widget.otro}) as num).toInt();
      if (!mounted) return;
      await abrir<void>(context, PantallaIntercambio(id: i));
      revisar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
        child: TextButton.icon(
          onPressed: abrirPantalla,
          icon: Icon(abierto != null ? Icons.notifications_active : Icons.swap_horiz, size: 18),
          label: Text(abierto != null ? 'Intercambio abierto' : 'Intercambiar'),
        ),
      ),
    );
  }
}

class PantallaIntercambio extends StatefulWidget {
  const PantallaIntercambio({super.key, required this.id});
  final int id;

  @override
  State<PantallaIntercambio> createState() => _PantallaIntercambioState();
}

class _PantallaIntercambioState extends State<PantallaIntercambio> {
  Map<String, dynamic>? e;
  Timer? reloj;
  bool ocupado = false;
  bool terminoMostrado = false;

  @override
  void initState() {
    super.initState();
    cargar();
    reloj = Timer.periodic(const Duration(seconds: 2), (_) => cargar());
  }

  @override
  void dispose() {
    reloj?.cancel();
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final r = await db.rpc('intercambio_estado', params: {'i': widget.id});
      final nuevo = Map<String, dynamic>.from(r as Map);
      if (!mounted) return;
      setState(() => e = nuevo);
      if (nuevo['estado'] != 'abierto' && !terminoMostrado) {
        terminoMostrado = true;
        reloj?.cancel();
        final ok = nuevo['estado'] == 'aceptado';
        await showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
            title: Text(ok ? '¡Intercambio completo!' : 'Intercambio cancelado'),
            content: Text(ok
                ? 'Las cosas ya están en tu cuenta.'
                : 'Ya no está abierto.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(d), child: const Text('Cerrar'))
            ],
          ),
        );
        if (mounted) Navigator.pop(context);
      }
    } catch (_) {}
  }

  Future<void> llamar(String fn, Map<String, dynamic> params) async {
    if (ocupado) return;
    setState(() => ocupado = true);
    try {
      await db.rpc(fn, params: params);
    } catch (err) {
      if (mounted) avisar(context, textoError(err));
    }
    await cargar();
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> agregar() async {
    List<Map<String, dynamic>> cosas;
    try {
      final r = await db.rpc('intercambio_mis_cosas') as List;
      cosas = [for (final x in r) Map<String, dynamic>.from(x as Map)];
    } catch (err) {
      if (mounted) avisar(context, textoError(err));
      return;
    }
    if (!mounted) return;
    final ya = {
      for (final i in (e?['mis_items'] as List? ?? []))
        '${i['tipo']}|${i['clave']}'
    };
    final eleccion = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (hoja) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('¿Qué quieres poner?')),
          for (final c in cosas)
            if (!ya.contains('${c['tipo']}|${c['clave']}') || c['tipo'] == 'monedas')
              ListTile(
                leading: Icon(_icono(c['tipo'] as String)),
                title: Text(c['tipo'] == 'monedas'
                    ? 'Monedas (tienes ${c['cantidad']})'
                    : _nombreCosa(c['tipo'] as String, c['clave'] as String, 1)),
                onTap: () => Navigator.pop(hoja, c),
              ),
          if (cosas.isEmpty)
            const ListTile(title: Text('No tienes nada que se pueda intercambiar')),
        ]),
      ),
    );
    if (eleccion == null || !mounted) return;
    var n = 1;
    if (eleccion['tipo'] == 'monedas') {
      final t = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('¿Cuántas monedas? (máx. 5000)'),
          content: TextField(
              controller: t,
              keyboardType: TextInputType.number,
              autofocus: true),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('Cancelar')),
            TextButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('Poner')),
          ],
        ),
      );
      n = int.tryParse(t.text.trim()) ?? 0;
      t.dispose();
      if (ok != true || n < 1) return;
    }
    await llamar('intercambio_poner', {
      'i': widget.id,
      't': eleccion['tipo'],
      'c': eleccion['clave'],
      'n': n,
    });
  }

  Widget columna(String titulo, List items, bool mios) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.all(6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.15),
            borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Text('Nada todavía', style: TextStyle(color: gris, fontSize: 12)),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Icon(_icono(i['tipo'] as String), size: 16),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(
                        _nombreCosa(i['tipo'] as String, i['clave'] as String,
                            (i['cantidad'] as num).toInt()),
                        style: const TextStyle(fontSize: 13))),
                if (mios)
                  InkWell(
                    onTap: ocupado
                        ? null
                        : () => llamar('intercambio_quitar',
                            {'i': widget.id, 't': i['tipo'], 'c': i['clave']}),
                    child: const Icon(Icons.close, size: 16),
                  ),
              ]),
            ),
          if (mios)
            TextButton.icon(
                onPressed: ocupado ? null : agregar,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Agregar')),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final x = e;
    if (x == null) {
      return Scaffold(
          appBar: barra('Intercambio'),
          body: const Center(child: CircularProgressIndicator()));
    }
    final seg = (x['segundos'] as num).toInt();
    final falta = (5 - seg).clamp(0, 5);
    final yo = x['yo_acepto'] == true;
    final otro = x['otro_acepto'] == true;
    final nombre = x['otro_nombre'] ?? 'La otra persona';
    final puede = falta == 0 && !yo && !ocupado;
    return Scaffold(
      appBar: barra('Intercambio con $nombre'),
      body: Column(children: [
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            columna('Tú das', x['mis_items'] as List, true),
            columna('$nombre da', x['sus_items'] as List, false),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Text(
                otro
                    ? '$nombre ya aceptó'
                    : (yo ? 'Esperando a $nombre...' : 'Revisen bien antes de aceptar'),
                style: TextStyle(color: gris)),
            if (falta > 0)
              Text('Cualquier cambio reinicia el contador: $falta s',
                  style: TextStyle(color: gris, fontSize: 12)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                    onPressed: ocupado
                        ? null
                        : () => llamar('intercambio_cancelar', {'i': widget.id}),
                    child: const Text('Cancelar')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                    onPressed: puede
                        ? () => llamar('intercambio_aceptar', {'i': widget.id})
                        : null,
                    child: Text(yo ? 'Aceptaste' : 'Aceptar')),
              ),
            ]),
            const SizedBox(height: 6),
            Text('Cuidado con las estafas: nunca des cosas fuera de aquí ni pagues con dinero real.',
                textAlign: TextAlign.center,
                style: TextStyle(color: gris, fontSize: 11)),
          ]),
        ),
      ]),
    );
  }
}

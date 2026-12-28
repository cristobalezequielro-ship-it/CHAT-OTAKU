import 'package:flutter/material.dart';

import 'adornos.dart' show animaciones;
import 'anuncios.dart';
import 'estilo.dart';
import 'main.dart';

const _nivelNombre = {
  'basico': 'Básico',
  'normal': 'Normal',
  'mejor': 'Mejor',
  'epico': 'Épico',
  'exclusivo': 'Exclusivo',
};

const _nivelColor = {
  'basico': Color(0xFF9AA0A6),
  'normal': Color(0xFF5CD68A),
  'mejor': Color(0xFF5CA8FF),
  'epico': Color(0xFFB36BFF),
  'exclusivo': Color(0xFFFFC53D),
};

/// Tienda de animaciones y marcos: se desbloquean con anuncios, monedas o (los exclusivos) gemas
class SeccionAdornos extends StatefulWidget {
  const SeccionAdornos({super.key, required this.alCambiar});
  final Future<void> Function() alCambiar;

  @override
  State<SeccionAdornos> createState() => _SeccionAdornosState();
}

class _SeccionAdornosState extends State<SeccionAdornos> {
  List<Map<String, dynamic>>? filas;
  bool ocupado = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final r = await db.rpc('adornos_lista') as List;
      filas = [for (final x in r) Map<String, dynamic>.from(x as Map)];
    } catch (e) {
      filas ??= [];
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() {});
  }

  String nombre(String clave) {
    final i = clave.indexOf(':');
    final tipo = clave.substring(0, i);
    final k = clave.substring(i + 1);
    if (tipo == 'anim') return animaciones[k] ?? k;
    if (tipo == 'tema') return 'Estilo ${temaPorId(k).nombre}';
    return k[0].toUpperCase() + k.substring(1);
  }

  Future<void> accion(Future<String?> Function() hacer) async {
    if (ocupado) return;
    setState(() => ocupado = true);
    try {
      final msg = await hacer();
      if (msg != null && mounted) avisar(context, msg);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    await cargar();
    await widget.alCambiar();
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> anuncioMonedas() => accion(() async {
        if (!await verAnuncio(context)) return null;
        final n = await db.rpc('anuncio_monedas') as int;
        return '¡Ganaste $n monedas!';
      });

  Future<void> anuncioAdorno(Map<String, dynamic> f) => accion(() async {
        if (!await verAnuncio(context)) return null;
        final r = Map<String, dynamic>.from(
            await db.rpc('adorno_anuncio', params: {'c': f['clave']}) as Map);
        if (r['desbloqueado'] == true) {
          return '¡Desbloqueaste ${nombre(f['clave'] as String)}! Ya puedes ponértelo en tu perfil';
        }
        return '${r['progreso']} de ${r['necesita']} anuncios';
      });

  Future<void> comprar(Map<String, dynamic> f) async {
    final gem = f['nivel'] == 'exclusivo';
    final precio = gem ? f['gemas'] : f['monedas'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(nombre(f['clave'] as String)),
        content: Text('¿Comprar por $precio ${gem ? 'gemas' : 'monedas'}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('No')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Comprar')),
        ],
      ),
    );
    if (ok != true) return;
    await accion(() async {
      await db.rpc('adorno_comprar', params: {'c': f['clave']});
      return '¡Listo! Ya es tuyo. Ponlo en Editar perfil';
    });
  }

  Widget fila(Map<String, dynamic> f) {
    final nivel = f['nivel'] as String;
    final color = _nivelColor[nivel]!;
    final tengo = f['tengo'] == true;
    final necesita = (f['anuncios'] as num).toInt();
    final progreso = (f['progreso'] as num).toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(nombre(f['clave'] as String),
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
                color: color.withOpacity(0.2),
                borderRadius: BorderRadius.circular(10)),
            child: Text(_nivelNombre[nivel]!,
                style: TextStyle(
                    color: color, fontSize: 11, fontWeight: FontWeight.bold)),
          ),
          if (tengo)
            const Padding(
                padding: EdgeInsets.only(left: 8),
                child: Icon(Icons.check_circle, color: Colors.greenAccent, size: 20)),
        ]),
        if (!tengo && nivel == 'exclusivo')
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: ocupado ? null : () => comprar(f),
              icon: const Icon(Icons.diamond, size: 16),
              label: Text('${f['gemas']}'),
            ),
          ),
        if (!tengo && nivel != 'exclusivo') ...[
          const SizedBox(height: 4),
          LinearProgressIndicator(
              value: necesita == 0 ? 0 : progreso / necesita,
              color: color,
              backgroundColor: color.withOpacity(0.15)),
          Row(children: [
            Expanded(
                child: Text('$progreso de $necesita anuncios',
                    style: TextStyle(color: gris, fontSize: 12))),
            TextButton.icon(
              onPressed: ocupado ? null : () => anuncioAdorno(f),
              icon: const Icon(Icons.smart_display, size: 16),
              label: const Text('Ver anuncio'),
            ),
            TextButton.icon(
              onPressed: ocupado ? null : () => comprar(f),
              icon: const Icon(Icons.monetization_on, size: 16),
              label: Text('${f['monedas']}'),
            ),
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = filas;
    if (l == null) {
      return const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.15),
            borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          const Icon(Icons.smart_display),
          const SizedBox(width: 10),
          const Expanded(child: Text('Mira un anuncio y gana 10 monedas')),
          FilledButton(
              onPressed: ocupado ? null : anuncioMonedas,
              child: const Text('Ver')),
        ]),
      ),
      const SizedBox(height: 10),
      Text(
          'Los básicos son gratis. Los demás se desbloquean con anuncios o monedas (el progreso se guarda). Los exclusivos solo con gemas.',
          style: TextStyle(color: gris, fontSize: 12)),
      for (final tipo in ['anim', 'marco', 'tema']) ...[
        const SizedBox(height: 12),
        Text(
            tipo == 'anim'
                ? 'Animaciones de perfil'
                : (tipo == 'marco' ? 'Marcos de foto' : 'Estilos de perfil'),
            style: titulo(16)),
        for (final f in l.where((x) => x['tipo'] == tipo && x['nivel'] != 'basico'))
          fila(f),
      ],
    ]);
  }
}

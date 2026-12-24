import 'package:flutter/material.dart';

import 'adornos.dart';
import 'estilo.dart';
import 'main.dart';
import 'marcos.dart';

/// Encuesta: ¿cuáles animaciones y marcos te gustan y cuáles quitarías?
class PantallaEncuesta extends StatefulWidget {
  const PantallaEncuesta({super.key});

  @override
  State<PantallaEncuesta> createState() => _PantallaEncuestaState();
}

class _PantallaEncuestaState extends State<PantallaEncuesta> {
  final votos = <String, String>{};
  bool listo = false;
  bool mega = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final r = await db.rpc('encuesta_mis_votos') as List;
      for (final x in r) {
        final m = Map<String, dynamic>.from(x as Map);
        votos[m['clave'] as String] = m['voto'] as String;
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    try {
      mega = (await db.rpc('soy_mega')) == true;
    } catch (_) {}
    if (mounted) setState(() => listo = true);
  }

  Future<void> votar(String clave, String v) async {
    final antes = votos[clave];
    final nuevo = antes == v ? null : v; // tocar de nuevo quita el voto
    setState(() {
      if (nuevo == null) {
        votos.remove(clave);
      } else {
        votos[clave] = nuevo;
      }
    });
    try {
      await db.rpc('encuesta_votar', params: {'c': clave, 'v': nuevo ?? ''});
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (antes == null) {
          votos.remove(clave);
        } else {
          votos[clave] = antes;
        }
      });
      avisar(context, textoError(e));
    }
  }

  Widget fila(String clave, String nombre) {
    final v = votos[clave];
    return ListTile(
      dense: true,
      title: Text(nombre),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Me gusta',
          onPressed: () => votar(clave, 'gusta'),
          icon: Icon(v == 'gusta' ? Icons.thumb_up : Icons.thumb_up_outlined,
              color: v == 'gusta' ? Colors.greenAccent : gris),
        ),
        IconButton(
          tooltip: 'Quitar',
          onPressed: () => votar(clave, 'quitar'),
          icon: Icon(
              v == 'quitar' ? Icons.thumb_down : Icons.thumb_down_outlined,
              color: v == 'quitar' ? Colors.redAccent : gris),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Encuesta de adornos', acciones: [
        if (mega)
          IconButton(
              tooltip: 'Resultados',
              onPressed: () => abrir<void>(context, const _Resultados()),
              icon: const Icon(Icons.bar_chart)),
      ]),
      body: !listo
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(12), children: [
              Text(
                  'Dinos cuáles te gustan y cuáles quitarías. Así dejamos lo mejor y quitamos lo que nadie usa.',
                  style: TextStyle(color: gris)),
              const SizedBox(height: 10),
              Text('Animaciones de fondo', style: titulo(17)),
              for (final a in animaciones.entries)
                if (a.key != 'ninguna') fila('anim:${a.key}', a.value),
              const SizedBox(height: 14),
              Text('Marcos de foto', style: titulo(17)),
              for (final m in marcos)
                if (m != 'ninguno')
                  fila('marco:$m', m[0].toUpperCase() + m.substring(1)),
            ]),
    );
  }
}

/// Solo mega admin
class _Resultados extends StatefulWidget {
  const _Resultados();

  @override
  State<_Resultados> createState() => _ResultadosState();
}

class _ResultadosState extends State<_Resultados> {
  List<Map<String, dynamic>>? filas;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final r = await db.rpc('encuesta_resultados') as List;
        filas = [for (final x in r) Map<String, dynamic>.from(x as Map)];
        filas!.sort((a, b) => ((b['gustan'] as num) - (b['quitar'] as num))
            .compareTo((a['gustan'] as num) - (a['quitar'] as num)));
      } catch (e) {
        filas = [];
        if (mounted) avisar(context, textoError(e));
      }
      if (mounted) setState(() {});
    }();
  }

  @override
  Widget build(BuildContext context) {
    final l = filas;
    return Scaffold(
      appBar: barra('Resultados'),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              for (final f in l)
                ListTile(
                  dense: true,
                  title: Text('${f['clave']}'),
                  subtitle: Text('Lo usan: ${f['usan']}',
                      style: TextStyle(color: gris)),
                  trailing: Text('👍 ${f['gustan']}   👎 ${f['quitar']}'),
                ),
            ]),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';

/// Buscar personas por nombre o por ID
class BuscarPersonas extends StatefulWidget {
  const BuscarPersonas({super.key, required this.usuario});
  final User usuario;

  @override
  State<BuscarPersonas> createState() => _BuscarPersonasState();
}

class _BuscarPersonasState extends State<BuscarPersonas> {
  final campo = TextEditingController();
  List<Map<String, dynamic>> resultados = [];
  Timer? espera;
  bool buscando = false;
  String ultima = '';

  @override
  void dispose() {
    espera?.cancel();
    campo.dispose();
    super.dispose();
  }

  void cambio(String texto) {
    espera?.cancel();
    espera = Timer(const Duration(milliseconds: 350), () => buscar(texto));
  }

  Future<void> buscar(String texto) async {
    final q = texto.trim();
    ultima = q;
    if (q.length < 2) {
      if (mounted) setState(() => resultados = []);
      return;
    }
    setState(() => buscando = true);
    try {
      final filas = await db.rpc('buscar_personas', params: {'q': q}) as List;
      if (mounted && q == ultima) {
        setState(() => resultados = [
              for (final f in filas) Map<String, dynamic>.from(f as Map)
            ]);
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => buscando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Buscar personas'),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: campo,
            autofocus: true,
            onChanged: cambio,
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Nombre o ID de 8 números'),
          ),
        ),
        if (buscando) const LinearProgressIndicator(),
        Expanded(
          child: resultados.isEmpty
              ? Center(
                  child: Text(
                      ultima.length < 2
                          ? 'Escribe al menos 2 letras'
                          : (buscando ? '' : 'No encontré a nadie'),
                      style: TextStyle(color: gris)))
              : ListView.builder(
                  itemCount: resultados.length,
                  itemBuilder: (_, i) {
                    final r = resultados[i];
                    final color = colorDe(r['color'] as num);
                    return ListTile(
                      leading: Avatar(
                          ruta: r['foto'] as String?, color: color, radio: 20),
                      title: Text(r['nombre'] as String,
                          style: TextStyle(
                              color: color, fontWeight: FontWeight.bold)),
                      subtitle: Text('ID ${r['codigo']}',
                          style: TextStyle(color: gris, fontSize: 12)),
                      trailing: Text('★ ${r['estrellas']}',
                          style: TextStyle(color: gris)),
                      onTap: () => abrir<void>(
                          context,
                          VerPerfil(
                              id: r['id'] as String,
                              usuario: widget.usuario)),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// Elegir varias personas: primero tus contactos, y buscando salen más.
/// Devuelve {'nombre': ..., 'ids': [...]}
class ElegirPersonas extends StatefulWidget {
  const ElegirPersonas(
      {super.key,
      required this.titulo,
      required this.boton,
      this.pedirNombre = false,
      this.excluir = const {}});
  final Set<String> excluir;
  final String titulo;
  final String boton;
  final bool pedirNombre;

  @override
  State<ElegirPersonas> createState() => _ElegirPersonasState();
}

class _ElegirPersonasState extends State<ElegirPersonas> {
  final nombre = TextEditingController();
  final campo = TextEditingController();
  List<Map<String, dynamic>> contactos = [];
  List<Map<String, dynamic>> encontrados = [];
  final elegidos = <String, Map<String, dynamic>>{};
  Timer? espera;
  bool cargando = true;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    espera?.cancel();
    nombre.dispose();
    campo.dispose();
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final filas = await db.rpc('contactos') as List;
      if (mounted) {
        setState(() {
          contactos = [
            for (final f in filas) Map<String, dynamic>.from(f as Map)
          ];
          cargando = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => cargando = false);
        avisar(context, textoError(e));
      }
    }
  }

  void cambio(String texto) {
    espera?.cancel();
    espera = Timer(const Duration(milliseconds: 350), () async {
      final q = texto.trim();
      if (q.length < 2) {
        if (mounted) setState(() => encontrados = []);
        return;
      }
      try {
        final filas = await db.rpc('buscar_personas', params: {'q': q}) as List;
        if (mounted && q == campo.text.trim()) {
          setState(() => encontrados = [
                for (final f in filas) Map<String, dynamic>.from(f as Map)
              ]);
        }
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    final buscando = campo.text.trim().length >= 2;
    final lista = [
      for (final p in (buscando ? encontrados : contactos))
        if (!widget.excluir.contains(p['id'])) p
    ];
    return Scaffold(
      appBar: barra(widget.titulo),
      body: Column(children: [
        if (widget.pedirNombre)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              controller: nombre,
              maxLength: 30,
              decoration: const InputDecoration(labelText: 'Nombre del grupo'),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: TextField(
            controller: campo,
            onChanged: (t) {
              setState(() {});
              cambio(t);
            },
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar por nombre o ID'),
          ),
        ),
        if (elegidos.isNotEmpty)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final e in elegidos.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InputChip(
                      label: Text(e['nombre'] as String),
                      onDeleted: () =>
                          setState(() => elegidos.remove(e['id'])),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: cargando
              ? const Center(child: CircularProgressIndicator())
              : lista.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                            buscando
                                ? 'No encontré a nadie'
                                : 'Aquí salen las personas a las que les diste '
                                    'estrella o con quienes ya hablaste.\n'
                                    'También puedes buscar por nombre o ID.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: gris)),
                      ),
                    )
                  : ListView.builder(
                      itemCount: lista.length,
                      itemBuilder: (_, i) {
                        final p = lista[i];
                        final id = p['id'] as String;
                        final color = colorDe(p['color'] as num);
                        return CheckboxListTile(
                          value: elegidos.containsKey(id),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              elegidos[id] = p;
                            } else {
                              elegidos.remove(id);
                            }
                          }),
                          secondary: Avatar(
                              ruta: p['foto'] as String?,
                              color: color,
                              radio: 20),
                          title: Text(p['nombre'] as String,
                              style: TextStyle(
                                  color: color, fontWeight: FontWeight.bold)),
                          subtitle: Text(
                              '${p['estrella'] == true ? '★ ' : ''}ID ${p['codigo']}',
                              style: TextStyle(color: gris, fontSize: 12)),
                        );
                      },
                    ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: SafeArea(
            top: false,
            child: Boton(
                '${widget.boton} (${elegidos.length})',
                () {
                  if (widget.pedirNombre && nombre.text.trim().isEmpty) {
                    avisar(context, 'Ponle nombre al grupo');
                    return;
                  }
                  Navigator.pop(context, {
                    'nombre': nombre.text.trim(),
                    'ids': elegidos.keys.toList(),
                  });
                }),
          ),
        ),
      ]),
    );
  }
}

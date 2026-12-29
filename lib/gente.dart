import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estado.dart';
import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';

Widget _fila(BuildContext context, User usuario, Map<String, dynamic> p,
    {String? estado}) {
  final color = colorDe(p['color'] as num);
  return ListTile(
    leading: Stack(clipBehavior: Clip.none, children: [
      Avatar(ruta: p['foto'] as String?, color: color, radio: 21),
      if (estado != null)
        Positioned(right: -4, bottom: -4, child: PuntoEstado(estado, lado: 10)),
    ]),
    title: Text(p['nombre'] as String,
        style: TextStyle(color: color, fontWeight: FontWeight.bold)),
    subtitle: Text(
        estado == null
            ? 'ID ${p['codigo']}'
            : '${textosEstado[estado] ?? ''} · ID ${p['codigo']}',
        style: TextStyle(color: gris, fontSize: 12)),
    onTap: () => abrir<void>(
        context, VerPerfil(id: p['id'] as String, usuario: usuario)),
  );
}

/// Una lista que se llena con una función del servidor
class _Cargada extends StatefulWidget {
  const _Cargada(
      {required this.rpc,
      required this.vacio,
      required this.usuario,
      this.refrescar = false});
  final String rpc;
  final String vacio;
  final User usuario;
  final bool refrescar;

  @override
  State<_Cargada> createState() => _CargadaState();
}

class _CargadaState extends State<_Cargada>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? datos;
  bool fallo = false;
  Timer? reloj;
  String filtro = 'todos';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    cargar();
    if (widget.refrescar) {
      reloj = Timer.periodic(const Duration(seconds: 30), (_) {
        if (appActiva()) cargar();
      });
    }
  }

  @override
  void dispose() {
    reloj?.cancel();
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final filas = await db.rpc(widget.rpc) as List;
      if (mounted) {
        setState(() {
          datos = [for (final f in filas) Map<String, dynamic>.from(f as Map)];
          fallo = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => fallo = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final todos = datos;
    if (todos == null) {
      return Center(
          child: fallo
              ? TextButton(
                  onPressed: cargar,
                  child: const Text('No se pudo cargar. Reintentar'))
              : const CircularProgressIndicator());
    }
    final conectados = todos.where((p) => p['estado'] != 'offline').length;
    final lista = filtro == 'todos' || !widget.refrescar
        ? todos
        : todos
            .where((p) => filtro == 'on'
                ? p['estado'] != 'offline'
                : p['estado'] == 'offline')
            .toList();
    return RefreshIndicator(
      onRefresh: cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (widget.refrescar)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Wrap(spacing: 8, children: [
                ChoiceChip(
                    label: Text('Todos (${todos.length})'),
                    selected: filtro == 'todos',
                    onSelected: (_) => setState(() => filtro = 'todos')),
                ChoiceChip(
                    label: Text('Conectados ($conectados)'),
                    selected: filtro == 'on',
                    onSelected: (_) => setState(() => filtro = 'on')),
                ChoiceChip(
                    label: Text('Desconectados (${todos.length - conectados})'),
                    selected: filtro == 'off',
                    onSelected: (_) => setState(() => filtro = 'off')),
              ]),
            ),
          if (lista.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(widget.vacio,
                  textAlign: TextAlign.center, style: TextStyle(color: gris)),
            ),
          for (final p in lista)
            _fila(context, widget.usuario, p,
                estado: widget.refrescar ? p['estado'] as String : null),
        ],
      ),
    );
  }
}

/// Quién te dio estrella y a quién se la diste
class ListaEstrellas extends StatelessWidget {
  const ListaEstrellas({super.key, required this.usuario});
  final User usuario;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: barra('Estrellas',
            abajo: TabBar(
              indicatorColor: morado,
              tabs: const [
                Tab(text: 'Te dieron estrella'),
                Tab(text: 'Les diste estrella'),
              ],
            )),
        body: TabBarView(children: [
          _Cargada(
              rpc: 'mis_seguidores',
              usuario: usuario,
              vacio: 'Todavía nadie te da estrella. ¡Habla en el chat!'),
          _Cargada(
              rpc: 'mis_seguidos',
              usuario: usuario,
              vacio: 'Todavía no le diste estrella a nadie'),
        ]),
      ),
    );
  }
}

/// Todas las personas, con quién está conectado
class Conectados extends StatelessWidget {
  const Conectados({super.key, required this.usuario});
  final User usuario;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Personas'),
      body: _Cargada(
          rpc: 'personas',
          usuario: usuario,
          refrescar: true,
          vacio: 'No hay nadie por aquí todavía'),
    );
  }
}

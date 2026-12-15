import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'conversacion.dart';
import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';

class ListaPrivados extends StatefulWidget {
  const ListaPrivados({super.key, required this.usuario});
  final User usuario;

  @override
  State<ListaPrivados> createState() => _ListaPrivadosState();
}

class _ListaPrivadosState extends State<ListaPrivados>
    with AutomaticKeepAliveClientMixin {
  StreamSubscription<List<Map<String, dynamic>>>? cambios;
  List<Map<String, dynamic>>? chats;
  bool fallo = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    cambios = db
        .from('privados')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(1)
        .listen((_) => cargar(), onError: (_) => cargar());
    cambiosBloqueo.addListener(cargar);
    cargar();
  }

  @override
  void dispose() {
    cambios?.cancel();
    cambiosBloqueo.removeListener(cargar);
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final filas = await db.rpc('mis_privados') as List;
      if (!mounted) return;
      setState(() {
        chats = [for (final f in filas) Map<String, dynamic>.from(f as Map)];
        fallo = false;
      });
    } catch (e) {
      if (mounted) setState(() => fallo = true);
    }
  }

  String cuando(String iso) {
    final f = DateTime.parse(iso).toLocal();
    final hoy = DateTime.now();
    if (f.year == hoy.year && f.month == hoy.month && f.day == hoy.day) {
      return TimeOfDay.fromDateTime(f).format(context);
    }
    return '${f.day}/${f.month}';
  }

  Future<void> entrar(Map<String, dynamic> c) async {
    await abrir<void>(
        context,
        ChatPrivado(
            usuario: widget.usuario,
            otro: c['otro'] as String,
            nombre: c['nombre'] as String,
            foto: c['foto'] as String?));
    if (mounted) await cargar();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final filas = chats;
    if (filas == null) {
      return Center(
        child: fallo
            ? TextButton(
                onPressed: cargar,
                child: const Text('No se pudo cargar. Toca para reintentar'))
            : const CircularProgressIndicator(),
      );
    }
    if (filas.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
              'Todavía no tienes privados.\nToca a alguien en el chat general '
              'y elige "Mensaje privado".',
              textAlign: TextAlign.center,
              style: TextStyle(color: gris)),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: cargar,
      child: ListView.separated(
        itemCount: filas.length,
        separatorBuilder: (_, __) => Divider(height: 1, color: tema.linea),
        itemBuilder: (_, i) {
          final c = filas[i];
          final sin = (c['sin_leer'] as num).toInt();
          final racha = (c['racha'] as num).toInt();
          final color = colorDe(c['color'] as num);
          return ListTile(
            onTap: () => entrar(c),
            leading: Avatar(
                ruta: c['foto'] as String?, color: color, radio: 22),
            title: Text(c['nombre'] as String,
                style: TextStyle(color: color, fontWeight: FontWeight.bold)),
            subtitle: Text(c['ultimo'] as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: sin > 0 ? plata : gris)),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(cuando(c['creado'] as String),
                    style: TextStyle(color: gris, fontSize: 11)),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (racha > 0) Text('🔥 $racha '),
                  if (sin > 0) Badge(label: Text('$sin')),
                ]),
              ],
            ),
          );
        },
      ),
    );
  }
}

class ChatPrivado extends StatelessWidget {
  const ChatPrivado(
      {super.key,
      required this.usuario,
      required this.otro,
      required this.nombre,
      this.foto});
  final User usuario;
  final String otro;
  final String nombre;
  final String? foto;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra(nombre,
          logo: Avatar(ruta: foto, color: morado, radio: 16),
          acciones: [
        IconButton(
          tooltip: 'Ver perfil',
          onPressed: () => abrir<void>(
              context, VerPerfil(id: otro, usuario: usuario)),
          icon: const Icon(Icons.person),
        ),
      ]),
      body: SafeArea(child: Conversacion(usuario: usuario, otro: otro)),
    );
  }
}

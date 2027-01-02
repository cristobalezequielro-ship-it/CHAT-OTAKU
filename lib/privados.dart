import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'conversacion.dart';
import 'estado.dart';
import 'estilo.dart';
import 'grupos.dart';
import 'aviso_pv.dart';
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
  List<Map<String, dynamic>> grupos = [];
  Map<String, String> estados = {};
  Set<String> silenciados = {};
  Set<String> amigos = {};
  StreamSubscription<List<Map<String, dynamic>>>? cambiosGrupos;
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
    cambiosGrupos = db
        .from('grupo_mensajes')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(1)
        .listen((_) => cargar(), onError: (_) {});
    cambiosBloqueo.addListener(cargar);
    cargar();
  }

  @override
  void dispose() {
    cambios?.cancel();
    cambiosGrupos?.cancel();
    cambiosBloqueo.removeListener(cargar);
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final filas = await db.rpc('mis_privados') as List;
      final deGrupos = await db.rpc('mis_grupos') as List;
      final mudos = await db.from('silenciados').select('otro');
      final quienes = [for (final f in filas) (f as Map)['otro'] as String];
      final losEstados = await cargarEstados(quienes);
      if (!mounted) return;
      silenciados = {for (final f in mudos) f['otro'] as String};
      amigos = {for (final f in await db.from('mejores_amigos').select('amigo')) f['amigo'] as String};
      estados = losEstados;
      setState(() {
        grupos = [
          for (final f in deGrupos) Map<String, dynamic>.from(f as Map)
        ];
        final todos = [for (final f in filas) Map<String, dynamic>.from(f as Map)];
        // tus mejores amigos salen primero (sin cambiar el orden de los demás)
        chats = [
          for (final c in todos) if (amigos.contains(c['otro'])) c,
          for (final c in todos) if (!amigos.contains(c['otro'])) c,
        ];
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
    return RefreshIndicator(
      onRefresh: cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(children: [
              Text('Grupos', style: titulo(18)),
              const Spacer(),
              TextButton.icon(
                onPressed: nuevoGrupo,
                icon: const Icon(Icons.group_add),
                label: const Text('Nuevo grupo'),
              ),
            ]),
          ),
          if (grupos.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Crea un grupo con tus amigos', style: TextStyle(color: gris)),
            ),
          for (final g in grupos) filaGrupo(g),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text('Privados', style: titulo(18)),
          ),
          if (filas.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                  'Todavía no tienes privados.\nToca a alguien en el chat '
                  'general y elige "Mensaje privado".',
                  style: TextStyle(color: gris)),
            ),
          for (final c in filas) filaPrivado(c),
        ],
      ),
    );
  }

  Future<void> nuevoGrupo() async {
    final g = await crearGrupo(context);
    if (g == null || !mounted) return;
    await abrirGrupo(g);
  }

  Future<void> abrirGrupo(Map<String, dynamic> g) async {
    await abrir<void>(
        context,
        ChatGrupo(
            usuario: widget.usuario,
            id: (g['id'] as num).toInt(),
            nombre: g['nombre'] as String,
            foto: g['foto'] as String?));
    if (mounted) await cargar();
  }

  Widget filaGrupo(Map<String, dynamic> g) {
    final sin = (g['sin_leer'] as num).toInt();
    return ListTile(
      onTap: () => abrirGrupo(g),
      leading: Avatar(ruta: g['foto'] as String?, color: morado, radio: 22),
      title: Text(g['nombre'] as String,
          style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
      subtitle: Text(g['ultimo'] as String,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: sin > 0 ? plata : gris)),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(cuando(g['creado'] as String),
              style: TextStyle(color: gris, fontSize: 11)),
          if (sin > 0) Badge(label: Text('$sin')),
        ],
      ),
    );
  }

  Future<void> opcionesChat(Map<String, dynamic> c) async {
    final accion = await showModalBottomSheet<String>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Eliminar chat'),
            subtitle: const Text('Solo para ti; la otra persona lo conserva'),
            onTap: () => Navigator.pop(hoja, 'borrar'),
          ),
        ]),
      ),
    );
    if (accion != 'borrar' || !mounted) return;
    final seguro = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text('¿Eliminar el chat con ${c['nombre']}?'),
        content: const Text(
            'Se borran los mensajes de tu lista. La otra persona no pierde nada.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Eliminar')),
        ],
      ),
    );
    if (seguro != true) return;
    try {
      await db.rpc('borrar_chat', params: {'con': c['otro']});
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Widget filaPrivado(Map<String, dynamic> c) {
    final sin = (c['sin_leer'] as num).toInt();
    final racha = (c['racha'] as num).toInt();
    final color = colorDe(c['color'] as num);
    return ListTile(
      onTap: () => entrar(c),
      onLongPress: () => opcionesChat(c),
      leading: Stack(clipBehavior: Clip.none, children: [
        Avatar(ruta: c['foto'] as String?, color: color, radio: 22),
        Positioned(
          right: -4,
          bottom: -4,
          child: PuntoEstado(estados[c['otro']] ?? 'offline', lado: 10),
        ),
      ]),
      title: Text('${amigos.contains(c['otro']) ? '💖 ' : ''}${c['nombre']}',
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
            if (silenciados.contains(c['otro']))
              Icon(Icons.notifications_off, size: 14, color: gris),
            if (racha > 0) Text('🔥 $racha '),
            if (sin > 0)
              Badge(
                  label: Text('$sin'),
                  backgroundColor:
                      silenciados.contains(c['otro']) ? gris : null),
          ]),
        ],
      ),
    );
  }
}

class ChatPrivado extends StatefulWidget {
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
  State<ChatPrivado> createState() => _ChatPrivadoState();
}

class _ChatPrivadoState extends State<ChatPrivado> {
  bool silenciado = false;

  @override
  void initState() {
    super.initState();
    chatAbierto.value = widget.otro;
    cargar();
  }

  @override
  void dispose() {
    if (chatAbierto.value == widget.otro) chatAbierto.value = null;
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final filas = await db
          .from('silenciados')
          .select('otro')
          .eq('otro', widget.otro);
      if (mounted) setState(() => silenciado = filas.isNotEmpty);
    } catch (_) {}
  }

  Future<void> alternar() async {
    try {
      if (silenciado) {
        await db.from('silenciados').delete().eq('otro', widget.otro);
      } else {
        await db.from('silenciados').insert({'otro': widget.otro});
      }
      if (!mounted) return;
      setState(() => silenciado = !silenciado);
      avisar(context,
          silenciado ? 'Chat silenciado' : 'Ya no está silenciado');
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra(widget.nombre,
          logo: Avatar(ruta: widget.foto, color: morado, radio: 16),
          subtitulo: EstadoVivo(widget.otro),
          acciones: [
            IconButton(
              tooltip: silenciado ? 'Quitar silencio' : 'Silenciar chat',
              onPressed: alternar,
              icon: Icon(silenciado
                  ? Icons.notifications_off
                  : Icons.notifications_active_outlined),
            ),
            IconButton(
              tooltip: 'Ver perfil',
              onPressed: () => abrir<void>(
                  context, VerPerfil(id: widget.otro, usuario: widget.usuario)),
              icon: const Icon(Icons.person),
            ),
          ]),
      body: SafeArea(
          child: Conversacion(usuario: widget.usuario, otro: widget.otro)),
    );
  }
}

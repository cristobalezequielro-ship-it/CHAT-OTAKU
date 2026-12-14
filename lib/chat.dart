import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';

const motivos = [
  'Insultos',
  'Spam',
  'Acoso',
  'Contenido sexual',
  'Abuso infantil o zoofilia',
];

String textoError(Object e) => e is PostgrestException ? e.message : '$e';

class Chat extends StatefulWidget {
  const Chat({super.key, required this.miId});
  final String miId;

  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final texto = TextEditingController();
  final bloqueados = <String, String>{};
  late Stream<List<Map<String, dynamic>>> mensajes;
  bool enviando = false;

  @override
  void initState() {
    super.initState();
    conectar();
    cargarBloqueos();
  }

  @override
  void dispose() {
    texto.dispose();
    super.dispose();
  }

  void conectar() {
    mensajes = db
        .from('mensajes')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(100);
  }

  Future<void> cargarBloqueos() async {
    try {
      final filas = await db.from('bloqueos').select();
      if (!mounted) return;
      setState(() {
        bloqueados.clear();
        for (final f in filas) {
          bloqueados[f['bloqueado'] as String] = f['nombre'] as String;
        }
      });
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> enviar() async {
    final mensaje = texto.text.trim();
    if (mensaje.isEmpty || enviando) return;
    setState(() => enviando = true);
    try {
      await db.from('mensajes').insert({'texto': mensaje});
      texto.clear();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  Future<void> reportar(int id) async {
    final motivo = await showDialog<String>(
      context: context,
      builder: (dialogo) => SimpleDialog(
        title: const Text('¿Por qué lo reportas?'),
        children: [
          for (final m in motivos)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogo, m),
              child: Text(m),
            ),
        ],
      ),
    );
    if (motivo == null) return;
    try {
      await db.from('reportes').insert({'mensaje': id, 'motivo': motivo});
      if (mounted) avisar(context, 'Reporte enviado');
    } catch (e) {
      if (!mounted) return;
      final repetido = e is PostgrestException && e.code == '23505';
      avisar(context, repetido ? 'Ya lo habías reportado' : textoError(e));
    }
  }

  Future<void> bloquear(String id, String nombre) async {
    try {
      await db.from('bloqueos').insert({'bloqueado': id, 'nombre': nombre});
      if (mounted) avisar(context, 'Bloqueaste a $nombre');
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    await cargarBloqueos();
  }

  void opciones(Map<String, dynamic> m) {
    showModalBottomSheet<void>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.flag),
            title: const Text('Reportar mensaje'),
            onTap: () {
              Navigator.pop(hoja);
              reportar((m['id'] as num).toInt());
            },
          ),
          ListTile(
            leading: const Icon(Icons.block),
            title: Text('Bloquear a ${m['nombre']}'),
            onTap: () {
              Navigator.pop(hoja);
              bloquear(m['autor'] as String, m['nombre'] as String);
            },
          ),
        ]),
      ),
    );
  }

  void verBloqueados() {
    showModalBottomSheet<void>(
      context: context,
      builder: (hoja) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          if (bloqueados.isEmpty)
            const ListTile(title: Text('No has bloqueado a nadie')),
          for (final entrada in bloqueados.entries)
            ListTile(
              title: Text(entrada.value),
              trailing: TextButton(
                child: const Text('Desbloquear'),
                onPressed: () async {
                  Navigator.pop(hoja);
                  try {
                    await db
                        .from('bloqueos')
                        .delete()
                        .eq('bloqueado', entrada.key);
                  } catch (e) {
                    if (mounted) avisar(context, textoError(e));
                  }
                  await cargarBloqueos();
                  if (mounted) setState(conectar);
                },
              ),
            ),
        ]),
      ),
    );
  }

  Widget burbuja(Map<String, dynamic> m) {
    final mio = m['autor'] == widget.miId;
    final color = Color((m['color'] as num).toInt());
    final ruta = m['foto'] as String?;
    final oculto = m['oculto'] as bool;
    final hora = TimeOfDay.fromDateTime(
        DateTime.parse(m['creado'] as String).toLocal());
    return GestureDetector(
      onLongPress: mio ? null : () => opciones(m),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
            backgroundColor: color,
            child: CircleAvatar(
              radius: 18,
              backgroundImage: ruta == null
                  ? null
                  : NetworkImage(db.storage.from('fotos').getPublicUrl(ruta)),
              child: ruta == null ? const Icon(Icons.person) : null,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              decoration: BoxDecoration(
                color: const Color(0x0DFFFFFF),
                border: Border.all(color: color),
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${m['nombre']}  ${hora.format(context)}',
                      style: const TextStyle(color: gris, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(
                    oculto ? 'Mensaje oculto en revisión' : m['texto'] as String,
                    style: TextStyle(color: oculto ? gris : plata),
                  ),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title:
            const Text('CHAT GENERAL', style: TextStyle(letterSpacing: 4)),
        actions: [
          IconButton(
            tooltip: 'Bloqueados',
            onPressed: verBloqueados,
            icon: const Icon(Icons.block),
          ),
        ],
      ),
      body: Column(children: [
        const Text('Deja presionado un mensaje para reportar o bloquear',
            style: TextStyle(color: gris, fontSize: 11)),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: mensajes,
            builder: (context, estado) {
              if (estado.hasError && !estado.hasData) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(conectar),
                    child: const Text('Sin conexión. Toca para reintentar'),
                  ),
                );
              }
              if (!estado.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final lista = estado.data!
                  .where((m) => !bloqueados.containsKey(m['autor']))
                  .toList();
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(12),
                itemCount: lista.length,
                itemBuilder: (_, i) => burbuja(lista[i]),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: texto,
                maxLength: 500,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: 'Escribe algo...',
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Enviar',
              onPressed: enviando ? null : enviar,
              icon: const Icon(Icons.send),
            ),
          ]),
        ),
      ]),
    );
  }
}

class Principal extends StatefulWidget {
  const Principal({super.key, required this.usuario});
  final User usuario;

  @override
  State<Principal> createState() => _PrincipalState();
}

class _PrincipalState extends State<Principal> {
  int pestana = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: pestana, children: [
        Chat(miId: widget.usuario.id),
        Perfil(usuario: widget.usuario),
      ]),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF0D0C12),
        selectedIndex: pestana,
        onDestinationSelected: (i) {
          FocusScope.of(context).unfocus();
          setState(() => pestana = i);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.forum), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }
}

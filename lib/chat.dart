import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'avisos.dart';
import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';

const motivos = [
  'Insultos',
  'Spam',
  'Acoso',
  'Contenido sexual',
  'Abuso infantil o zoofilia',
];

const colores = [0xFFE8ECF5, 0xFFA98BEA, 0xFF6F4FB8, 0xFFA3263F, 0xFF5D6678];

class Chat extends StatefulWidget {
  const Chat({super.key, required this.usuario});
  final User usuario;

  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final texto = TextEditingController();
  final foco = FocusNode();
  final bloqueados = <String, String>{};
  late Stream<List<Map<String, dynamic>>> mensajes;
  late final Stream<List<Map<String, dynamic>>> avisos;
  Map<String, dynamic>? respondiendo;
  bool enviando = false;

  @override
  void initState() {
    super.initState();
    conectar();
    avisos = db
        .from('avisos')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(50);
    cambiosBloqueo.addListener(recargar);
    cargarBloqueos();
  }

  @override
  void dispose() {
    cambiosBloqueo.removeListener(recargar);
    texto.dispose();
    foco.dispose();
    super.dispose();
  }

  void conectar() {
    mensajes = db
        .from('mensajes')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(100);
  }

  Future<void> recargar() async {
    await cargarBloqueos();
    if (mounted) setState(conectar);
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
      await db.from('mensajes').insert({
        'texto': mensaje,
        if (respondiendo != null) 'respuesta_a': respondiendo!['id'],
      });
      texto.clear();
      respondiendo = null;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  void responder(Map<String, dynamic> m) {
    if (m['oculto'] as bool) return;
    setState(() => respondiendo = m);
    foco.requestFocus();
  }

  void verPerfil(String id) {
    FocusScope.of(context).unfocus();
    abrir<void>(context, VerPerfil(id: id, usuario: widget.usuario));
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
      cambiosBloqueo.value++;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  void opciones(Map<String, dynamic> m) {
    final mio = m['autor'] == widget.usuario.id;
    showModalBottomSheet<void>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.reply),
            title: const Text('Responder'),
            onTap: () {
              Navigator.pop(hoja);
              responder(m);
            },
          ),
          if (!mio) ...[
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
          ],
        ]),
      ),
    );
  }

  Future<void> ponerColor(int color) async {
    try {
      final filas = await db
          .from('perfiles')
          .update({'color': color})
          .eq('id', widget.usuario.id)
          .select('id');
      if (mounted) {
        avisar(
            context,
            filas.isEmpty
                ? 'Primero crea tu perfil'
                : 'Se usará en tus próximos mensajes');
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  void ajustesChat() {
    showModalBottomSheet<void>(
      context: context,
      builder: (hoja) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('Color de tu burbuja')),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            for (final c in colores)
              GestureDetector(
                onTap: () {
                  Navigator.pop(hoja);
                  ponerColor(c);
                },
                child: Avatar(color: Color(c), radio: 18),
              ),
          ]),
          const Divider(),
          const ListTile(title: Text('Personas bloqueadas')),
          if (bloqueados.isEmpty)
            const ListTile(
                title: Text('Nadie', style: TextStyle(color: gris))),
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
                    cambiosBloqueo.value++;
                  } catch (e) {
                    if (mounted) avisar(context, textoError(e));
                  }
                },
              ),
            ),
        ]),
      ),
    );
  }

  Widget burbuja(Map<String, dynamic> m) {
    final mio = m['autor'] == widget.usuario.id;
    final color = Color((m['color'] as num).toInt());
    final oculto = m['oculto'] as bool;
    final creado = DateTime.parse(m['creado'] as String).toLocal();
    final hora = TimeOfDay.fromDateTime(creado).format(context);
    final reciente = DateTime.now().difference(creado).inSeconds.abs() < 6;
    final cita = m['respuesta_texto'] as String?;
    final ancho = min(MediaQuery.of(context).size.width * 0.64, 340.0);

    final cuerpo = GestureDetector(
      onTap: () => verPerfil(m['autor'] as String),
      onLongPress: () => opciones(m),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ancho),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color.withAlpha(60), const Color(0xEE12111A)],
            ),
            border: Border.all(color: color.withAlpha(190)),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(mio ? 16 : 3),
              topRight: Radius.circular(mio ? 3 : 16),
              bottomLeft: const Radius.circular(16),
              bottomRight: const Radius.circular(16),
            ),
            boxShadow: const [
              BoxShadow(
                  color: Colors.black54, blurRadius: 6, offset: Offset(2, 3)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mio)
                Text(m['nombre'] as String,
                    style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              if (cita != null && !oculto)
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0x22FFFFFF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('${m['respuesta_nombre'] ?? ''}: $cita',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: gris, fontSize: 12)),
                ),
              Text(
                oculto ? 'Mensaje oculto en revisión' : m['texto'] as String,
                style: TextStyle(color: oculto ? gris : plata),
              ),
              Text(hora, style: const TextStyle(color: gris, fontSize: 10)),
            ],
          ),
        ),
      ),
    );

    return Dismissible(
      key: ValueKey(m['id']),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        responder(m);
        return false;
      },
      background: const Align(
        alignment: Alignment.centerLeft,
        child: Icon(Icons.reply, color: morado),
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reciente ? 0.0 : 1.0, end: 1.0),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutBack,
        builder: (_, avance, hijo) => Opacity(
          opacity: avance.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset((mio ? 40 : -40) * (1 - avance), 0),
            child: hijo,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment:
                mio ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mio) ...[
                GestureDetector(
                  onTap: () => verPerfil(m['autor'] as String),
                  child: Avatar(
                      ruta: m['foto'] as String?,
                      color: color,
                      radio: 16,
                      marco: m['marco'] as String? ?? 'ninguno'),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(child: cuerpo),
            ],
          ),
        ),
      ),
    );
  }

  Widget campana() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: avisos,
      builder: (context, estado) {
        final nuevos =
            estado.data?.where((a) => a['leido'] == false).length ?? 0;
        return IconButton(
          tooltip: 'Notificaciones',
          onPressed: () {
            FocusScope.of(context).unfocus();
            abrir<void>(context, Avisos(usuario: widget.usuario));
          },
          icon: Badge(
            isLabelVisible: nuevos > 0,
            label: Text('$nuevos'),
            child: const Icon(Icons.notifications),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        titleSpacing: 8,
        title: const Row(children: [
          Sigilo(ancho: 46, alto: 34, semilla: 5, puas: 4),
          SizedBox(width: 8),
          Text('CHAT', style: TextStyle(letterSpacing: 4)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Ajustes del chat',
            onPressed: ajustesChat,
            icon: const Icon(Icons.settings),
          ),
          campana(),
        ],
      ),
      body: Column(children: [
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
                padding: const EdgeInsets.all(10),
                itemCount: lista.length,
                itemBuilder: (_, i) => burbuja(lista[i]),
              );
            },
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: respondiendo == null
              ? const SizedBox(width: double.infinity)
              : ListTile(
                  dense: true,
                  leading: const Icon(Icons.reply, color: morado),
                  title: Text('${respondiendo!['nombre']}'),
                  subtitle: Text('${respondiendo!['texto']}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    onPressed: () => setState(() => respondiendo = null),
                    icon: const Icon(Icons.close),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: texto,
                focusNode: foco,
                maxLength: 500,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: 'Escribe algo...',
                  counterText: '',
                  filled: true,
                  fillColor: const Color(0xFF12111A),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24)),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Enviar',
              onPressed: enviando ? null : enviar,
              icon: const Icon(Icons.send, color: morado),
            ),
          ]),
        ),
      ]),
    );
  }
}

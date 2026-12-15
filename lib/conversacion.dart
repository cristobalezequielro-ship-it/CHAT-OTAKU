import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';
import 'stickers.dart';

const motivos = [
  'Insultos',
  'Spam',
  'Acoso',
  'Contenido sexual',
  'Abuso infantil o zoofilia',
];

/// Mensajes del chat general (otro == null) o de un chat privado
class Conversacion extends StatefulWidget {
  const Conversacion({super.key, required this.usuario, this.otro});
  final User usuario;
  final String? otro;

  @override
  State<Conversacion> createState() => _ConversacionState();
}

class _ConversacionState extends State<Conversacion>
    with AutomaticKeepAliveClientMixin {
  final texto = TextEditingController();
  final foco = FocusNode();
  final bloqueados = <String>{};
  late Stream<List<Map<String, dynamic>>> mensajes;
  Map<String, dynamic>? respondiendo;
  bool enviando = false;
  bool conStickers = false;
  int ultimoLeido = 0;

  bool get privado => widget.otro != null;
  String get tabla => privado ? 'privados' : 'mensajes';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    conectar();
    cambiosBloqueo.addListener(recargar);
    cargarBloqueos();
    foco.addListener(() {
      if (foco.hasFocus && mounted) setState(() => conStickers = false);
    });
  }

  @override
  void dispose() {
    cambiosBloqueo.removeListener(recargar);
    texto.dispose();
    foco.dispose();
    super.dispose();
  }

  void conectar() {
    if (privado) {
      final par = [widget.usuario.id, widget.otro!]..sort();
      mensajes = db
          .from('privados')
          .stream(primaryKey: ['id'])
          .eq('par', par.join(':'))
          .order('id', ascending: false)
          .limit(100);
    } else {
      mensajes = db
          .from('mensajes')
          .stream(primaryKey: ['id'])
          .order('id', ascending: false)
          .limit(100);
    }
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
        bloqueados
          ..clear()
          ..addAll(filas.map((f) => f['bloqueado'] as String));
      });
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<bool> insertar(Map<String, dynamic> datos) async {
    if (enviando) return false;
    setState(() => enviando = true);
    var bien = false;
    try {
      await db.from(tabla).insert({
        ...datos,
        if (privado) 'para': widget.otro,
        if (respondiendo != null) 'respuesta_a': respondiendo!['id'],
      });
      respondiendo = null;
      bien = true;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
    return bien;
  }

  Future<void> enviar() async {
    final mensaje = texto.text.trim();
    if (mensaje.isEmpty) return;
    if (await insertar({'texto': mensaje})) texto.clear();
  }

  String autorDe(Map<String, dynamic> m) =>
      (privado ? m['de'] : m['autor']) as String;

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
      await db
          .from(privado ? 'reportes_privado' : 'reportes')
          .insert({'mensaje': id, 'motivo': motivo});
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
    final autor = autorDe(m);
    final mio = autor == widget.usuario.id;
    final nombre = m['nombre'] as String;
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
              title: Text('Bloquear a $nombre'),
              onTap: () {
                Navigator.pop(hoja);
                bloquear(autor, nombre);
              },
            ),
          ],
        ]),
      ),
    );
  }

  Widget burbuja(Map<String, dynamic> m) {
    final autor = autorDe(m);
    final mio = autor == widget.usuario.id;
    final color = Color((m['color'] as num).toInt());
    final oculto = m['oculto'] as bool;
    final creado = DateTime.parse(m['creado'] as String).toLocal();
    final hora = TimeOfDay.fromDateTime(creado).format(context);
    final reciente = DateTime.now().difference(creado).inSeconds.abs() < 6;
    final cita = m['respuesta_texto'] as String?;
    final sticker = oculto ? null : m['sticker'] as String?;
    final ancho = min(MediaQuery.of(context).size.width * 0.64, 340.0);

    final cuerpo = GestureDetector(
      onTap: privado ? null : () => verPerfil(autor),
      onLongPress: () => opciones(m),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ancho),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          decoration: BoxDecoration(
            color: mio
                ? Color.alphaBlend(tema.acento.withAlpha(60), tema.carta)
                : tema.carta,
            border: Border.all(color: mio ? tema.acento : tema.linea),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(mio ? 16 : 3),
              topRight: Radius.circular(mio ? 3 : 16),
              bottomLeft: const Radius.circular(16),
              bottomRight: const Radius.circular(16),
            ),
            boxShadow: mio
                ? [BoxShadow(color: tema.acento.withAlpha(110), blurRadius: 10)]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mio && !privado)
                Text(m['nombre'] as String,
                    style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              if (cita != null && !oculto)
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.fromLTRB(8, 2, 6, 2),
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: color, width: 2)),
                  ),
                  child: Text('${m['respuesta_nombre'] ?? ''}: $cita',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: gris, fontSize: 12)),
                ),
              if (sticker != null)
                StickerImagen(sticker, lado: 120)
              else
                Text(
                  oculto ? 'Mensaje oculto en revisión' : m['texto'] as String,
                  style: TextStyle(color: oculto ? gris : plata),
                ),
              Text(hora, style: TextStyle(color: gris, fontSize: 10)),
            ],
          ),
        ),
      ),
    );

    return Deslizable(
      key: ValueKey(m['id']),
      alDeslizar: () => responder(m),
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
              if (!mio && !privado) ...[
                GestureDetector(
                  onTap: () => verPerfil(autor),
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

  Widget lista() {
    return StreamBuilder<List<Map<String, dynamic>>>(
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
        final filas = estado.data!
            .where((m) => !bloqueados.contains(autorDe(m)))
            .toList();
        if (privado && filas.isNotEmpty) {
          final nuevo = (filas.first['id'] as num).toInt();
          if (nuevo != ultimoLeido) {
            ultimoLeido = nuevo;
            db.rpc('leer_privado', params: {'otro': widget.otro}).then((_) {},
                onError: (_) {});
          }
        }
        if (filas.isEmpty) {
          return Center(
              child: Text('Todavía no hay mensajes',
                  style: TextStyle(color: gris)));
        }
        return ListView.builder(
          reverse: true,
          padding: const EdgeInsets.all(10),
          itemCount: filas.length,
          itemBuilder: (_, i) => burbuja(filas[i]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cita = respondiendo;
    return Column(children: [
      Expanded(child: lista()),
      if (cita != null)
        ListTile(
          dense: true,
          leading: Icon(Icons.reply, color: morado),
          title: Text('${cita['nombre']}'),
          subtitle: Text(
              cita['sticker'] != null ? 'Sticker' : '${cita['texto']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            onPressed: () => setState(() => respondiendo = null),
            icon: const Icon(Icons.close),
          ),
        ),
      Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          IconButton(
            tooltip: 'Stickers',
            onPressed: () {
              FocusScope.of(context).unfocus();
              setState(() => conStickers = !conStickers);
            },
            icon: Icon(Icons.emoji_emotions_outlined,
                color: conStickers ? morado : gris),
          ),
          Expanded(
            child: TextField(
              controller: texto,
              focusNode: foco,
              maxLength: 500,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: 'Mensaje',
                counterText: '',
                filled: true,
                fillColor: tema.carta,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18)),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Enviar',
            onPressed: enviando ? null : enviar,
            icon: Icon(Icons.send, color: morado),
          ),
        ]),
      ),
      if (conStickers)
        PanelStickers(
          usuario: widget.usuario,
          alElegir: (s) => insertar({'sticker': s}),
        ),
    ]);
  }
}

/// Deslizar un mensaje a la derecha para responder, sin estorbar al
/// cambio entre chat general y privados
class Deslizable extends StatefulWidget {
  const Deslizable(
      {super.key, required this.child, required this.alDeslizar});
  final Widget child;
  final VoidCallback alDeslizar;

  @override
  State<Deslizable> createState() => _DeslizableState();
}

class _DeslizableState extends State<Deslizable> {
  Offset? inicio;
  double avance = 0;

  void soltar(bool cuenta) {
    final listo = cuenta && avance > 55;
    inicio = null;
    if (avance != 0) setState(() => avance = 0);
    if (listo) widget.alDeslizar();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) => inicio = e.position,
      onPointerMove: (e) {
        final desde = inicio;
        if (desde == null) return;
        final d = e.position - desde;
        if (avance == 0 && d.dy.abs() > 16) {
          inicio = null;
        } else if (avance > 0 || (d.dx > 16 && d.dx > d.dy.abs() * 2)) {
          setState(() => avance = d.dx.clamp(0.0, 80.0));
        }
      },
      onPointerUp: (_) => soltar(true),
      onPointerCancel: (_) => soltar(false),
      child: Stack(children: [
        if (avance > 0)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Icon(Icons.reply, color: morado),
            ),
          ),
        Transform.translate(offset: Offset(avance, 0), child: widget.child),
      ]),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import 'archivos.dart';
import 'diario.dart';
import 'estilo.dart';
import 'main.dart';
import 'extras.dart';
import 'intercambio.dart';
import 'musica.dart';
import 'notas.dart';
import 'retos.dart';
import 'fx_texto.dart';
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
/// Sube de número cuando se toca el botón de reiniciar el chat general
final reiniciarChat = ValueNotifier<int>(0);

class Conversacion extends StatefulWidget {
  const Conversacion({super.key, required this.usuario, this.otro, this.grupo});
  final User usuario;
  final String? otro;
  final int? grupo;

  @override
  State<Conversacion> createState() => _ConversacionState();
}

class _ConversacionState extends State<Conversacion>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  DateTime? pausadoEn;
  bool reconectando = false;

  final texto = TextEditingController();
  final foco = FocusNode();
  final bloqueados = <String>{};
  late Stream<List<Map<String, dynamic>>> mensajes;
  Map<String, dynamic>? respondiendo;
  int desde = 0; // mensajes anteriores a esto están eliminados (chat privado)
  bool enviando = false;
  bool conStickers = false;
  int ultimoLeido = 0;
  AudioRecorder? grabadora;
  Timer? limite;
  bool grabando = false;
  bool subiendo = false;
  Uint8List? vistaPrevia;
  final listaCtrl = ScrollController();
  final claves = <int, GlobalKey>{};
  List<Map<String, dynamic>> filasVisibles = [];
  int? resaltado;
  Map<String, String> actividades = {};
  Timer? relojAct;

  bool get privado => widget.otro != null;
  bool get esGrupo => widget.grupo != null;
  String get tabla =>
      privado ? 'privados' : (esGrupo ? 'grupo_mensajes' : 'mensajes');

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!privado && !esGrupo) reiniciarChat.addListener(reconectar);
    conectar();
    cargarDesde();
    cambiosBloqueo.addListener(recargar);
    cargarBloqueos();
    foco.addListener(() {
      if (foco.hasFocus && mounted) setState(() => conStickers = false);
    });
    if (!privado && !esGrupo) {
      relojAct = Timer.periodic(const Duration(seconds: 40), (_) {
        if (appActiva()) cargarActividades();
      });
      Future<void>.delayed(const Duration(seconds: 3), cargarActividades);
    }
  }

  /// Quién está jugando (se ve junto al nombre en el chat general)
  Future<void> cargarActividades() async {
    final ids = {for (final m in filasVisibles.take(40)) autorDe(m)}.toList();
    if (ids.isEmpty || !mounted) return;
    try {
      final r = await db.rpc('actividades', params: {'ids': ids}) as List;
      if (!mounted) return;
      setState(() => actividades = {
            for (final x in r) (x as Map)['usuario'] as String: x['actividad'] as String
          });
    } catch (_) {}
  }

  /// Al tocar una respuesta, ir al mensaje original
  Future<void> irAlMensaje(int id) async {
    final i = filasVisibles.indexWhere((m) => (m['id'] as num).toInt() == id);
    if (i < 0) {
      avisar(context, 'Ese mensaje ya no está aquí');
      return;
    }
    BuildContext? ctx = claves[id]?.currentContext;
    for (final alto in const [90.0, 70.0, 120.0]) {
      if (ctx != null || !listaCtrl.hasClients) break;
      await listaCtrl.animateTo(min(i * alto, listaCtrl.position.maxScrollExtent),
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      await Future<void>.delayed(const Duration(milliseconds: 90));
      ctx = claves[id]?.currentContext;
    }
    if (ctx == null || !ctx.mounted) return;
    await Scrollable.ensureVisible(ctx,
        alignment: 0.5, duration: const Duration(milliseconds: 250));
    if (!mounted) return;
    setState(() => resaltado = id);
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (mounted && resaltado == id) setState(() => resaltado = null);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.paused) pausadoEn = DateTime.now();
    if (estado == AppLifecycleState.resumed) {
      final t = pausadoEn;
      pausadoEn = null;
      // Si estuviste fuera un rato, la conexión en vivo pudo caerse: se vuelve a abrir
      if (t != null && DateTime.now().difference(t).inSeconds > 15) reconectar();
    }
  }

  /// Vuelve a abrir la conexión en vivo y recarga los mensajes
  Future<void> reconectar() async {
    if (!mounted || reconectando) return;
    setState(() => reconectando = true);
    await recargar();
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (mounted) setState(() => reconectando = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    reiniciarChat.removeListener(reconectar);
    cambiosBloqueo.removeListener(recargar);
    limite?.cancel();
    relojAct?.cancel();
    listaCtrl.dispose();
    grabadora?.dispose();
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
    } else if (esGrupo) {
      mensajes = db
          .from('grupo_mensajes')
          .stream(primaryKey: ['id'])
          .eq('grupo', widget.grupo!)
          .order('id', ascending: false)
          .limit(100);
    } else {
      mensajes = db
          .from('mensajes')
          .stream(primaryKey: ['id'])
          .order('id', ascending: false)
          .limit(60);
    }
  }

  Future<void> cargarDesde() async {
    if (!privado) return;
    try {
      final f = await db
          .from('chats_borrados')
          .select('hasta')
          .eq('otro', widget.otro!);
      if (f.isNotEmpty && mounted) {
        setState(() => desde = (f.first['hasta'] as num).toInt());
      }
    } catch (_) {}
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

  /// Le avisa a la función de notificaciones (sin esperar respuesta ni mostrar errores)
  void empujarAviso(String t, dynamic id) {
    if (id == null) return;
    db.functions
        .invoke('enviar-push', body: {'tabla': t, 'id': id})
        .then((_) {}, onError: (_) {});
  }

  Future<bool> insertar(Map<String, dynamic> datos) async {
    if (enviando) return false;
    setState(() => enviando = true);
    var bien = false;
    try {
      final fila = await db.from(tabla).insert({
        ...datos,
        if (privado) 'para': widget.otro,
        if (esGrupo) 'grupo': widget.grupo,
        if (respondiendo != null) 'respuesta_a': respondiendo!['id'],
      }).select('id').single();
      if (!esGrupo) empujarAviso(tabla, fila['id']);
      respondiendo = null;
      bien = true;
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
    return bien;
  }

  /// Manda un texto repetido que "cubre" el mensaje (como en las apps de antes)
  Future<void> decorar() async {
    final campo = TextEditingController();
    final base = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Decorar'),
        content: TextField(
          controller: campo,
          autofocus: true,
          maxLength: 10,
          decoration: const InputDecoration(
              hintText: 'Ej: ✦ o uwu o ❤', helperText: 'Se repite para llenar el mensaje'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(d, campo.text.trim()),
              child: const Text('Enviar')),
        ],
      ),
    );
    campo.dispose();
    if (base == null || base.isEmpty || !mounted) return;
    final renglones = <String>[];
    for (var i = 0; i < 4; i++) {
      var linea = '';
      while (linea.length < 24) {
        linea += '$base ';
      }
      renglones.add(linea.trim());
    }
    await insertar({'texto': renglones.join('\n')});
  }

  Future<void> enviar() async {
    final mensaje = texto.text.trim();
    if (mensaje.isEmpty) return;
    if (await insertar({'texto': mensaje})) texto.clear();
  }

  /// Revisa en el servidor si a esta persona se le pueden mandar archivos
  Future<bool> sePuedenArchivos() async {
    try {
      final razon = await db
          .rpc('archivos_privado', params: {'otro': widget.otro}) as String;
      if (razon.isEmpty) return true;
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogo) => AlertDialog(
            content: Text(razon),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogo),
                  child: const Text('Entendido')),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    return false;
  }

  Future<void> subir(
      Uint8List bytes, String extension, String clase, String tipo) async {
    if (bytes.length > 8 * 1024 * 1024) {
      avisar(context, 'El archivo pesa más de 8 MB');
      return;
    }
    setState(() => subiendo = true);
    try {
      final general = !privado && !esGrupo;
      final ruta = general
          ? '${widget.usuario.id}/${DateTime.now().millisecondsSinceEpoch}.$extension'
          : '${widget.usuario.id}/${widget.otro}/'
              '${DateTime.now().millisecondsSinceEpoch}.$extension';
      if (tipo == 'foto') {
        recientes[ruta] = bytes;
        setState(() => vistaPrevia = bytes);
      }
      await db.storage.from(general ? 'general' : 'privados').uploadBinary(ruta, bytes,
          fileOptions: FileOptions(contentType: clase));
      await insertar({'tipo': tipo, 'archivo': ruta});
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) {
      setState(() {
        subiendo = false;
        vistaPrevia = null;
      });
    }
  }

  Future<void> adjuntar() async {
    FocusScope.of(context).unfocus();
    final general = !privado && !esGrupo;
    if (!general && (!await sePuedenArchivos() || !mounted)) return;
    final video = general
        ? false
        : await showModalBottomSheet<bool>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.photo),
              title: const Text('Foto'),
              onTap: () => Navigator.pop(hoja, false)),
          ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Video'),
              onTap: () => Navigator.pop(hoja, true)),
        ]),
      ),
    );
    if (video == null) return;
    try {
      final selector = ImagePicker();
      final archivo = video
          ? await selector.pickVideo(
              source: ImageSource.gallery,
              maxDuration: const Duration(seconds: 60))
          : await selector.pickImage(
              source: ImageSource.gallery,
              maxWidth: 1024,
              maxHeight: 1024,
              imageQuality: 70);
      if (archivo == null || !mounted) return;
      final nombre = archivo.path.toLowerCase();
      var extension = video ? 'mp4' : 'jpg';
      var clase = video ? 'video/mp4' : 'image/jpeg';
      if (nombre.endsWith('.png')) {
        extension = 'png';
        clase = 'image/png';
      } else if (nombre.endsWith('.mov')) {
        extension = 'mov';
        clase = 'video/quicktime';
      } else if (nombre.endsWith('.webm')) {
        extension = 'webm';
        clase = 'video/webm';
      }
      await subir(await archivo.readAsBytes(), extension, clase,
          video ? 'video' : 'foto');
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> compartirMusica() async {
    FocusScope.of(context).unfocus();
    if (privado) {
      final c = await elegirCancion(context);
      if (c == null || !mounted) return;
      await insertar({
        'tipo': 'cancion',
        'texto': jsonEncode({
          't': c.titulo,
          'a': c.artista,
          'p': c.portada ?? '',
          'u': c.preview ?? '',
          'e': c.enlace ?? '',
        }),
      });
      return;
    }
    final enlace = await pedirEnlaceMusica(context);
    if (enlace == null || enlace.isEmpty || !mounted) return;
    await insertar({'tipo': 'musica', 'texto': enlace});
  }

  Future<void> grabar() async {
    FocusScope.of(context).unfocus();
    if (!await sePuedenArchivos() || !mounted) return;
    try {
      final nueva = grabadora ??= AudioRecorder();
      if (!await nueva.hasPermission()) {
        if (mounted) avisar(context, 'Falta el permiso del micrófono');
        return;
      }
      final carpeta = await getTemporaryDirectory();
      await nueva.start(const RecordConfig(encoder: AudioEncoder.aacLc),
          path: '${carpeta.path}/audio.m4a');
      limite = Timer(const Duration(minutes: 2), () => terminarAudio(true));
      if (mounted) setState(() => grabando = true);
    } catch (e) {
      if (mounted) avisar(context, 'No se pudo grabar: $e');
    }
  }

  Future<void> terminarAudio(bool mandar) async {
    limite?.cancel();
    if (!grabando) return;
    setState(() => grabando = false);
    try {
      final ruta = await grabadora?.stop();
      if (ruta == null || !mandar) return;
      await subir(await File(ruta).readAsBytes(), 'm4a', 'audio/mp4', 'audio');
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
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
          .from(privado
              ? 'reportes_privado'
              : (esGrupo ? 'reportes_grupo' : 'reportes'))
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

  Future<void> borrar(Map<String, dynamic> m) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('¿Borrar este mensaje?'),
        content: const Text('Se borra para todos y no se puede deshacer.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Borrar')),
        ],
      ),
    );
    if (seguro != true) return;
    try {
      await db.rpc('borrar_mensaje',
          params: {'t': tabla, 'i': (m['id'] as num).toInt()});
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> accionAdmin(Map<String, dynamic> m) async {
    final motivo = TextEditingController();
    final mega = esMega.value;
    final opcionesAdmin = <(String, String, int)>[
      ('Advertir', 'advertir', 0),
      ('Silenciar 10 min', 'silenciar', 10),
      ('Silenciar 1 h', 'silenciar', 60),
      if (mega) ('Silenciar 24 h', 'silenciar', 1440),
      if (mega) ('Silenciar 7 días', 'silenciar', 10080),
      if (mega) ('Para siempre', 'silenciar', 0),
      if (mega) ('Strike (2 h)', 'strike', 0),
    ];
    final r = await showDialog<(String, int)>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${m['nombre']}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: motivo,
                maxLength: 150,
                decoration: const InputDecoration(labelText: 'Motivo (lo verá la persona)')),
            Wrap(spacing: 6, children: [
              for (final o in opcionesAdmin)
                ActionChip(
                    label: Text(o.$1),
                    onPressed: () => Navigator.pop(d, (o.$2, o.$3))),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
        ],
      ),
    );
    final texto = motivo.text;
    motivo.dispose();
    if (r == null) return;
    try {
      final msg = await db.rpc('admin_actuar', params: {
        'u': autorDe(m),
        'accion': r.$1,
        'minutos': r.$2,
        'm': texto,
      }) as String;
      if (mounted) avisar(context, msg);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  void opciones(Map<String, dynamic> m) {
    final autor = autorDe(m);
    final mio = autor == widget.usuario.id;
    final nombre = m['nombre'] as String;
    final sistema = m['sistema'] == true;
    final puedeBorrar = m['borrado'] != true &&
        (mio || (!privado && !esGrupo && esAdmin.value));
    if (sistema && !puedeBorrar) return;
    showModalBottomSheet<void>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!sistema)
            ListTile(
              leading: const Icon(Icons.reply),
              title: const Text('Responder'),
              onTap: () {
                Navigator.pop(hoja);
                responder(m);
              },
            ),
          if (m['borrado'] != true &&
              m['tipo'] == null &&
              m['sticker'] == null &&
              ((m['texto'] as String?)?.isNotEmpty ?? false))
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copiar'),
              onTap: () async {
                Navigator.pop(hoja);
                await Clipboard.setData(
                    ClipboardData(text: m['texto'] as String));
                if (mounted) avisar(context, 'Copiado');
              },
            ),
          if (!mio &&
              !sistema &&
              m['borrado'] != true &&
              (m['sticker'] as String?)?.startsWith('c:') == true)
            ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: const Text('Guardar sticker'),
              onTap: () async {
                Navigator.pop(hoja);
                try {
                  await db.rpc('guardar_sticker', params: {
                    'r': (m['sticker'] as String).substring(2)
                  });
                  if (mounted) {
                    avisar(context, 'Guardado en tus stickers');
                  }
                } catch (e) {
                  if (mounted) avisar(context, textoError(e));
                }
              },
            ),
          if (puedeBorrar)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Borrar mensaje'),
              onTap: () {
                Navigator.pop(hoja);
                borrar(m);
              },
            ),
          if (!mio && !sistema && !privado && !esGrupo && esAdmin.value)
            ListTile(
              leading: const Icon(Icons.shield, color: Color(0xFFFFB84D)),
              title: Text(esMega.value ? 'Mega admin: sancionar' : 'Admin: sancionar'),
              onTap: () {
                Navigator.pop(hoja);
                accionAdmin(m);
              },
            ),
          if (!mio && !sistema) ...[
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

  bool oculto(Map<String, dynamic> m) => m['oculto'] as bool;

  Widget burbuja(Map<String, dynamic> m) {
    if (m['sistema'] == true) {
      return GestureDetector(
        onLongPress: () => opciones(m),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: tema.carta,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: tema.linea),
              ),
              child: Text(m['texto'] as String,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: gris, fontSize: 12.5)),
            ),
          ),
        ),
      );
    }
    if (m['borrado'] == true) {
      final suyo = autorDe(m) == widget.usuario.id;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment:
              suyo ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            Text('Mensaje eliminado',
                style: TextStyle(
                    color: gris, fontSize: 12, fontStyle: FontStyle.italic)),
            if (privado && !suyo && m['una_vez'] == true)
              TextButton(
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6)),
                  onPressed: () => reportar((m['id'] as num).toInt()),
                  child: const Text('Reportar', style: TextStyle(fontSize: 12))),
          ],
        ),
      );
    }
    final autor = autorDe(m);
    final mio = autor == widget.usuario.id;
    final elegido = colorMio;
    final guardado = (m['color'] as num).toInt();
    final color = mio
        ? (elegido == null ? tema.acento : Color(elegido))
        : colorDe(guardado);
    final tipo = oculto(m) ? null : m['tipo'] as String?;
    final archivo = oculto(m) ? null : m['archivo'] as String?;
    final tapado = oculto(m);
    final creado = DateTime.parse(m['creado'] as String).toLocal();
    final hora = TimeOfDay.fromDateTime(creado).format(context);
    final reciente = !modoLigero.value &&
        DateTime.now().difference(creado).inSeconds.abs() < 6 &&
        _yaAnimados.add(m['id']);
    final cita = m['respuesta_texto'] as String?;
    final sticker = tapado ? null : m['sticker'] as String?;
    final ancho = min(MediaQuery.of(context).size.width * 0.64, 340.0);
    final estilo = estiloBurbuja.value;
    final relleno = estilo == 'filo'
        ? EdgeInsets.fromLTRB(mio ? 14 : 18, 7, mio ? 18 : 14, 7)
        : estilo == 'barra'
            ? EdgeInsets.fromLTRB(mio ? 8 : 14, 5, mio ? 14 : 8, 5)
            : const EdgeInsets.fromLTRB(13, 8, 13, 6);

    final cuerpo = GestureDetector(
      onTap: sticker != null
          ? () => opciones(m)
          : (privado ? null : () => verPerfil(autor)),
      onLongPress: () => opciones(m),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ancho),
        child: burbujaFxWidget(
            (privado || esGrupo) ? 'ninguno' : (m['burbuja_fx'] as String? ?? 'ninguno'),
            color,
            CustomPaint(
          painter: _PintorMensaje(color, mio, estilo),
          child: Padding(
            padding: relleno,
            child: Column(
              crossAxisAlignment:
                  mio ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                if (!mio && !privado)
                  (!esGrupo && (m['nombre_fx'] ?? 'ninguno') != 'ninguno')
                      ? NombreFx(m['nombre'] as String,
                          titulo(14).copyWith(color: color), m['nombre_fx'] as String)
                      : Text(m['nombre'] as String,
                          style: titulo(14).copyWith(color: color)),
                if (!mio && !privado && !esGrupo && actividades[autor] != null)
                  Text('🎮 ${actividades[autor]}',
                      style: TextStyle(color: gris, fontSize: 11)),
                if (cita != null && !tapado)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      final a = m['respuesta_a'];
                      if (a is num) irAlMensaje(a.toInt());
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.fromLTRB(8, 3, 6, 3),
                      decoration: BoxDecoration(
                        border: Border(left: BorderSide(color: color, width: 3)),
                        color: Colors.black.withOpacity(0.12),
                      ),
                      child: Text('${m['respuesta_nombre'] ?? ''}: $cita',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: gris, fontSize: 12)),
                    ),
                  ),
                if (archivo != null && tipo != null && m['una_vez'] == true)
                  FotoUnaVez(
                      key: ValueKey('uv${m['id']}'),
                      id: (m['id'] as num).toInt(),
                      mio: mio,
                      tipo: tipo,
                      abierta: m['abierta_en'] != null)
                else if (archivo != null && tipo != null)
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ArchivoPrivado(
                            key: ValueKey(archivo),
                            tipo: tipo,
                            ruta: archivo,
                            bucket: (!privado && !esGrupo) ? 'general' : 'privados'),
                        if (m['aprobado'] == false)
                          Text('En revisión: solo tú la ves hasta que se apruebe',
                              style: TextStyle(
                                  color: gris,
                                  fontSize: 11,
                                  fontStyle: FontStyle.italic)),
                      ])
                else if (tipo == 'cancion' && !tapado)
                  TarjetaCancion(datos: m['texto'] as String)
                else if (tipo == 'musica' && !tapado)
                  TarjetaMusica(url: m['texto'] as String)
                else if (sticker != null)
                  StickerImagen(sticker, lado: 120)
                else
                  TextoLargo(
                    tapado
                        ? 'Mensaje oculto en revisión'
                        : m['texto'] as String,
                    TextStyle(color: tapado ? gris : plata, fontSize: 15),
                  ),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(hora, style: TextStyle(color: gris, fontSize: 10)),
                  if (privado && mio && !tapado) ...[
                    const SizedBox(width: 4),
                    Icon(
                        m['entregado'] == true || m['visto'] == true
                            ? Icons.done_all
                            : Icons.done,
                        size: 14,
                        color: m['visto'] == true
                            ? Colors.lightBlueAccent
                            : gris),
                  ],
                ]),
              ],
            ),
          ),
        ),
        ),
      ),
    );

    return Deslizable(
      key: ValueKey(m['id']),
      alDeslizar: () => responder(m),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reciente ? 0.0 : 1.0, end: 1.0),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        builder: (_, avance, hijo) => Opacity(
          opacity: avance.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset((mio ? 40 : -40) * (1 - avance), 0),
            child: hijo,
          ),
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: resaltado == m['id'] ? morado.withOpacity(0.25) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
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
            .where((m) =>
                !bloqueados.contains(autorDe(m)) &&
                (m['id'] as num).toInt() > desde)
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
        filasVisibles = filas;
        return ListView.builder(
          controller: listaCtrl,
          reverse: true,
          padding: const EdgeInsets.all(10),
          itemCount: filas.length,
          itemBuilder: (_, i) => RepaintBoundary(
              key: claves.putIfAbsent(
                  (filas[i]['id'] as num).toInt(), () => GlobalKey()),
              child: burbuja(filas[i])),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cita = respondiendo;
    return Column(children: [
      AnimatedSize(
        duration: const Duration(milliseconds: 250),
        child: reconectando
            ? Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 6),
                color: morado.withOpacity(0.15),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: morado)),
                  const SizedBox(width: 10),
                  Text('Reconectando el chat...', style: TextStyle(color: gris, fontSize: 12)),
                ]),
              )
            : const SizedBox(width: double.infinity),
      ),
      if (privado) BarraSolicitud(otro: widget.otro!),
      if (privado) BarraIntercambio(otro: widget.otro!),
      if (!privado && !esGrupo) FranjaRetos(usuario: widget.usuario),
      Expanded(child: lista()),
      if (cita != null)
        ListTile(
          dense: true,
          leading: Icon(Icons.reply, color: morado),
          title: Text('${cita['nombre']}'),
          subtitle: Text(
              cita['tipo'] != null
                  ? 'Archivo'
                  : cita['sticker'] != null
                      ? 'Sticker'
                      : '${cita['texto']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            onPressed: () => setState(() => respondiendo = null),
            icon: const Icon(Icons.close),
          ),
        ),
      if (vistaPrevia != null)
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Opacity(
              opacity: 0.6,
              child: Image.memory(vistaPrevia!, height: 90),
            ),
          ),
        ),
      if (subiendo) const LinearProgressIndicator(),
      if (grabando)
        ListTile(
          leading: const Icon(Icons.mic, color: Colors.redAccent),
          title: const Text('Grabando... (máximo 2 minutos)'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                tooltip: 'Borrar',
                onPressed: () => terminarAudio(false),
                icon: const Icon(Icons.delete_outline)),
            IconButton(
                tooltip: 'Enviar audio',
                onPressed: () => terminarAudio(true),
                icon: Icon(Icons.send, color: morado)),
          ]),
        )
      else
        Padding(
          padding: const EdgeInsets.all(6),
          child: Row(children: [
            IconButton(
              tooltip: 'Stickers',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                FocusScope.of(context).unfocus();
                setState(() => conStickers = !conStickers);
              },
              icon: Icon(Icons.emoji_emotions_outlined,
                  color: conStickers ? morado : gris),
            ),
            if (privado || esGrupo)
              IconButton(
                tooltip: 'Compartir música',
                visualDensity: VisualDensity.compact,
                onPressed: enviando ? null : compartirMusica,
                icon: Icon(Icons.music_note_outlined, color: gris),
              ),
            IconButton(
              tooltip: 'Decorar',
              visualDensity: VisualDensity.compact,
              onPressed: enviando ? null : decorar,
              icon: Icon(Icons.auto_awesome_outlined, color: gris),
            ),
            if (privado && !esGrupo) BotonUnaVez(otro: widget.otro!),
            if (!esGrupo)
              IconButton(
                tooltip: privado ? 'Foto o video' : 'Foto (la revisa un admin)',
                visualDensity: VisualDensity.compact,
                onPressed: subiendo ? null : adjuntar,
                icon: Icon(Icons.add_photo_alternate_outlined, color: gris),
              ),
            Expanded(
              child: TextField(
                controller: texto,
                focusNode: foco,
                maxLength: privado ? 2000 : 300,
                inputFormatters: [LimiteRenglones(privado ? 39 : 5)],
                minLines: 1,
                maxLines: privado ? 6 : 4,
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
            if (privado)
              IconButton(
                tooltip: 'Audio',
                visualDensity: VisualDensity.compact,
                onPressed: subiendo ? null : grabar,
                icon: Icon(Icons.mic_none, color: gris),
              ),
            IconButton(
              tooltip: 'Enviar',
              visualDensity: VisualDensity.compact,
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

class LimiteRenglones extends TextInputFormatter {
  LimiteRenglones([this.saltos = 5]);
  final int saltos;

  @override
  TextEditingValue formatEditUpdate(
          TextEditingValue oldValue, TextEditingValue newValue) =>
      '\n'.allMatches(newValue.text).length > saltos ? oldValue : newValue;
}

/// Mensajes que ya hicieron su animación de entrada (para que no se repita)
final _yaAnimados = <Object?>{};

/// Decorado de cada mensaje según el estilo de burbuja elegido
class _PintorMensaje extends CustomPainter {
  _PintorMensaje(this.color, this.mio, this.estilo);
  final Color color;
  final bool mio;
  final String estilo;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    if (mio) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    if (estilo == 'limpia') {
      final forma = RRect.fromRectAndCorners(Offset.zero & size,
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(18),
          bottomLeft: const Radius.circular(18),
          bottomRight: const Radius.circular(18));
      canvas.drawRRect(forma, Paint()..color = color.withAlpha(mio ? 58 : 40));
      canvas.drawRRect(
          forma.deflate(0.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = color.withAlpha(130));
      return;
    }
    if (estilo == 'barra') {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(0, 2, 3, h - 4), const Radius.circular(2)),
          Paint()..color = color);
      return;
    }
    if (estilo == 'neon') {
      final forma = RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(14));
      canvas.drawRRect(forma, Paint()..color = color.withAlpha(20));
      canvas.drawRRect(
          forma,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = color.withAlpha(130)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawRRect(
          forma,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = color);
      return;
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          colors: [color.withAlpha(48), color.withAlpha(0)],
        ).createShader(Offset.zero & size),
    );
    final pintura = Paint()..color = color;
    canvas.drawPath(
        hoja([11, -2, 0, h * 0.2, 0, h * 0.8, 11, h + 2], 5), pintura);
    canvas.drawPath(hoja([3, 7, 8, -1, 24, 2, 40, -1], 3.5, 0.2), pintura);
  }

  @override
  bool shouldRepaint(_PintorMensaje old) =>
      old.color != color || old.mio != mio || old.estilo != estilo;
}

/// Foto, video o audio de un privado. No se carga hasta que lo tocas
class ArchivoPrivado extends StatefulWidget {
  const ArchivoPrivado(
      {super.key, required this.tipo, required this.ruta, this.bucket = 'privados'});
  final String bucket;
  final String tipo;
  final String ruta;

  @override
  State<ArchivoPrivado> createState() => _ArchivoPrivadoState();
}

class _ArchivoPrivadoState extends State<ArchivoPrivado> {
  VideoPlayerController? audio;
  bool cargando = false;

  @override
  void dispose() {
    audio?.dispose();
    super.dispose();
  }

  Future<void> tocar() async {
    if (cargando) return;
    final actual = audio;
    if (actual != null) {
      if (actual.value.isPlaying) {
        await actual.pause();
      } else {
        if (actual.value.position >= actual.value.duration) {
          await actual.seekTo(Duration.zero);
        }
        await actual.play();
      }
      return;
    }
    setState(() => cargando = true);
    try {
      final direccion = await urlFirmada(widget.bucket, widget.ruta);
      if (!mounted) return;
      if (widget.tipo == 'audio') {
        final nuevo = VideoPlayerController.networkUrl(Uri.parse(direccion));
        audio = nuevo;
        await nuevo.initialize();
        nuevo.addListener(() {
          if (mounted) setState(() {});
        });
        await nuevo.play();
      } else {
        abrir<void>(context,
            Visor(direccion: direccion, video: widget.tipo == 'video'));
      }
    } catch (e) {
      if (mounted) avisar(context, 'No se pudo abrir');
    }
    if (mounted) setState(() => cargando = false);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tipo != 'audio') {
      return GestureDetector(
        onTap: tocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 210,
              height: 240,
              child: Miniatura(
                  key: ValueKey(widget.ruta),
                  bucket: widget.bucket,
                  ruta: widget.ruta,
                  video: widget.tipo == 'video'),
            ),
          ),
        ),
      );
    }
    final a = audio;
    final sonando = a != null && a.value.isPlaying;
    final nombre = a != null && a.value.isInitialized
        ? '${a.value.position.inSeconds} / ${a.value.duration.inSeconds} s'
        : 'Audio';
    final icono = sonando ? Icons.pause_circle : Icons.play_circle;
    return InkWell(
      onTap: tocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          cargando
              ? const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(icono, color: morado, size: 30),
          const SizedBox(width: 8),
          Flexible(child: Text(nombre, style: TextStyle(color: plata))),
        ]),
      ),
    );
  }
}

/// Texto que se corta a 8 renglones, con "Ver más" para leerlo completo
/// Las @menciones se ven resaltadas
TextSpan menciones(String texto, TextStyle estilo) {
  final regla = RegExp(r'@[\p{L}\p{N}_]{2,24}', unicode: true);
  final partes = <InlineSpan>[];
  var desde = 0;
  for (final m in regla.allMatches(texto)) {
    if (m.start > desde) partes.add(TextSpan(text: texto.substring(desde, m.start)));
    partes.add(TextSpan(
        text: m.group(0),
        style: TextStyle(color: tema.acento, fontWeight: FontWeight.bold)));
    desde = m.end;
  }
  if (desde < texto.length) partes.add(TextSpan(text: texto.substring(desde)));
  return TextSpan(style: estilo, children: partes);
}

class TextoLargo extends StatefulWidget {
  const TextoLargo(this.texto, this.estilo, {super.key});
  final String texto;
  final TextStyle estilo;

  @override
  State<TextoLargo> createState() => _TextoLargoState();
}

class _TextoLargoState extends State<TextoLargo> {
  bool abierto = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, caja) {
      final medida = TextPainter(
        text: TextSpan(text: widget.texto, style: widget.estilo),
        textDirection: TextDirection.ltr,
        maxLines: 8,
      )..layout(maxWidth: caja.maxWidth);
      final largo = medida.didExceedMaxLines;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(menciones(widget.texto, widget.estilo),
              maxLines: abierto || !largo ? null : 8,
              overflow: abierto || !largo
                  ? TextOverflow.visible
                  : TextOverflow.fade,
              style: widget.estilo),
          if (largo)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => abierto = !abierto),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(abierto ? 'Ver menos' : 'Ver más',
                    style: TextStyle(
                        color: tema.acento,
                        fontSize: 13,
                        fontWeight: FontWeight.bold)),
              ),
            ),
        ],
      );
    });
  }
}

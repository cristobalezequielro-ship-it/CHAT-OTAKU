import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'archivos.dart';
import 'diario.dart';
import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';

String _cuando(String iso) {
  final f = DateTime.parse(iso).toLocal();
  final h = f.hour.toString().padLeft(2, '0');
  final m = f.minute.toString().padLeft(2, '0');
  final hoy = DateTime.now();
  final esHoy = f.year == hoy.year && f.month == hoy.month && f.day == hoy.day;
  return esHoy ? '$h:$m' : '${f.day}/${f.month} $h:$m';
}

class TituloSeccion extends StatelessWidget {
  const TituloSeccion(this.texto, {super.key, this.accion});
  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Row(children: [
        Text(texto, style: titulo(19)),
        const Spacer(),
        if (accion != null) accion!,
      ]),
      const Separador(),
      const SizedBox(height: 8),
    ]);
  }
}

Future<String?> _elegirMotivo(
    BuildContext context, String pregunta, List<String> motivos) {
  return showDialog<String>(
    context: context,
    builder: (dialogo) => SimpleDialog(
      title: Text(pregunta),
      children: [
        for (final m in motivos)
          SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogo, m), child: Text(m)),
      ],
    ),
  );
}

/// Fotos y videos del perfil
class Galeria extends StatefulWidget {
  const Galeria(
      {super.key, required this.dueno, required this.mio, required this.vez});
  /// Cambia cuando el perfil se refresca
  final int vez;
  final String dueno;
  final bool mio;

  @override
  State<Galeria> createState() => _GaleriaState();
}

class _GaleriaState extends State<Galeria> {
  List<Map<String, dynamic>> medios = [];
  bool subiendo = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void didUpdateWidget(Galeria antes) {
    super.didUpdateWidget(antes);
    if (antes.vez != widget.vez) cargar();
  }

  Future<void> cargar() async {
    try {
      final filas =
          await db.rpc('medios_de', params: {'u': widget.dueno}) as List;
      if (mounted) {
        setState(() => medios = [
              for (final f in filas) Map<String, dynamic>.from(f as Map)
            ]);
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> agregar() async {
    final video = await showModalBottomSheet<bool>(
      context: context,
      builder: (hojaMenu) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.photo),
              title: const Text('Foto (máximo 6)'),
              onTap: () => Navigator.pop(hojaMenu, false)),
          ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Video (máximo 2)'),
              onTap: () => Navigator.pop(hojaMenu, true)),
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
      if (await archivo.length() > 8 * 1024 * 1024) {
        throw 'El archivo pesa más de 8 MB';
      }
      setState(() => subiendo = true);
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
      final ruta = '${db.auth.currentUser!.id}/'
          '${DateTime.now().millisecondsSinceEpoch}.$extension';
      final bytes = await archivo.readAsBytes();
      await db.storage.from('medios').uploadBinary(ruta, bytes,
          fileOptions: FileOptions(contentType: clase));
      await db
          .from('medios')
          .insert({'tipo': video ? 'video' : 'foto', 'ruta': ruta});
      if (!video) recientes[ruta] = bytes;
      if (mounted) {
        avisar(context, 'Subido. Los demás lo verán cuando lo aprueben');
      }
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => subiendo = false);
  }

  Future<void> abrirMedio(Map<String, dynamic> m) async {
    try {
      final direccion = await urlFirmada('medios', m['ruta'] as String);
      if (!mounted) return;
      abrir<void>(
          context, Visor(direccion: direccion, video: m['tipo'] == 'video'));
    } catch (e) {
      if (mounted) avisar(context, 'No se pudo abrir');
    }
  }

  Future<void> gustar(Map<String, dynamic> m) async {
    final puesto = m['me_gusta'] as bool;
    setState(() {
      m['me_gusta'] = !puesto;
      m['gustas'] = (m['gustas'] as num).toInt() + (puesto ? -1 : 1);
    });
    try {
      if (puesto) {
        await db.from('me_gusta').delete().eq('medio', m['id'] as int);
      } else {
        await db.from('me_gusta').insert({'medio': m['id']});
      }
    } catch (e) {
      await cargar();
    }
  }

  Future<void> opciones(Map<String, dynamic> m) async {
    if (widget.mio) {
      final seguro = await showDialog<bool>(
        context: context,
        builder: (dialogo) => AlertDialog(
          title: const Text('¿Borrar de tu perfil?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogo, false),
                child: const Text('No')),
            TextButton(
                onPressed: () => Navigator.pop(dialogo, true),
                child: const Text('Borrar')),
          ],
        ),
      );
      if (seguro != true) return;
      try {
        await db.from('medios').delete().eq('id', m['id'] as int);
        await db.storage.from('medios').remove([m['ruta'] as String]);
        await cargar();
      } catch (e) {
        if (mounted) avisar(context, textoError(e));
      }
      return;
    }
    final motivo = await _elegirMotivo(context, '¿Por qué lo reportas?', const [
      'Contenido sexual o porno',
      'Abuso infantil o zoofilia',
      'Acoso',
      'Spam'
    ]);
    if (motivo == null) return;
    try {
      await db
          .from('reportes_medio')
          .insert({'medio': m['id'], 'motivo': motivo});
      if (mounted) avisar(context, 'Reporte enviado');
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Widget casilla(Map<String, dynamic> m) {
    final aprobado = m['aprobado'] as bool;
    final puesto = m['me_gusta'] as bool;
    return ClipRRect(
      key: ValueKey(m['id']),
      borderRadius: BorderRadius.circular(12),
      child: GestureDetector(
        onTap: () => abrirMedio(m),
        onLongPress: () => opciones(m),
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: tema.carta),
          Miniatura(
              key: ValueKey(m['ruta']),
              bucket: 'medios',
              ruta: m['ruta'] as String,
              video: m['tipo'] == 'video'),
          if (!aprobado)
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ColoredBox(
                color: Color(0xAA000000),
                child: Text('En revisión',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ),
          Positioned(
            left: 4,
            bottom: 4,
            child: GestureDetector(
              onTap: () => gustar(m),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: const Color(0x99000000),
                    borderRadius: BorderRadius.circular(12)),
                child: Text('${puesto ? '♥' : '♡'} ${m['gustas']}',
                    style: TextStyle(
                        color: puesto ? morado : Colors.white, fontSize: 13)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      TituloSeccion('Fotos y videos',
          accion: widget.mio
              ? TextButton.icon(
                  onPressed: subiendo ? null : agregar,
                  icon: const Icon(Icons.add),
                  label: const Text('Añadir'))
              : null),
      if (subiendo) const LinearProgressIndicator(),
      if (medios.isEmpty)
        Text(widget.mio ? 'Sube tu primera foto' : 'Todavía no hay nada',
            style: TextStyle(color: gris))
      else
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 0.8,
          children: [for (final m in medios) casilla(m)],
        ),
      if (widget.mio && medios.isNotEmpty)
        Text('Mantén presionada una para borrarla',
            style: TextStyle(color: gris, fontSize: 11)),
    ]);
  }
}

/// Comentarios públicos
class Comentarios extends StatefulWidget {
  const Comentarios(
      {super.key,
      required this.perfil,
      required this.usuario,
      required this.permitidos,
      required this.vez,
      this.alEstrella});
  final VoidCallback? alEstrella;
  final int vez;
  final String perfil;
  final User usuario;
  final bool permitidos;

  @override
  State<Comentarios> createState() => _ComentariosState();
}

class _ComentariosState extends State<Comentarios> {
  final texto = TextEditingController();
  List<Map<String, dynamic>> lista = [];
  bool enviando = false;

  bool get mio => widget.perfil == widget.usuario.id;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    texto.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(Comentarios antes) {
    super.didUpdateWidget(antes);
    if (antes.vez != widget.vez) cargar();
  }

  Future<void> cargar() async {
    try {
      final filas = await db
          .from('comentarios_perfil')
          .select()
          .eq('perfil', widget.perfil)
          .order('id', ascending: false)
          .limit(30);
      if (mounted) setState(() => lista = filas);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> enviar() async {
    final valor = texto.text.trim();
    if (valor.isEmpty || enviando) return;
    setState(() => enviando = true);
    try {
      await db
          .from('comentarios_perfil')
          .insert({'perfil': widget.perfil, 'texto': valor});
      texto.clear();
      final quiereStar = RegExp(r'(\b(stars?|estrellas?)\b|⭐)',
              caseSensitive: false, unicode: true)
          .hasMatch(valor);
      if (!mio && quiereStar) {
        widget.alEstrella?.call();
      }
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  Future<void> borrar(int id) async {
    try {
      await db.from('comentarios_perfil').delete().eq('id', id);
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> borrarTodo() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Borrar todos los comentarios de tu muro?'),
        content: const Text('No se puede deshacer.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Borrar todo')),
        ],
      ),
    );
    if (si != true) return;
    try {
      await db.from('comentarios_perfil').delete().eq('perfil', widget.perfil);
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> reportar(int id) async {
    final motivo = await _elegirMotivo(context, '¿Por qué lo reportas?', const [
      'Insultos',
      'Spam',
      'Acoso',
      'Contenido sexual',
      'Abuso infantil o zoofilia'
    ]);
    if (motivo == null) return;
    try {
      await db
          .from('reportes_comentario')
          .insert({'comentario': id, 'motivo': motivo});
      if (mounted) avisar(context, 'Reporte enviado');
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      TituloSeccion('Comentarios',
          accion: mio && lista.isNotEmpty
              ? TextButton(onPressed: borrarTodo, child: const Text('Borrar todo'))
              : null),
      if (widget.permitidos || mio)
        Row(children: [
          Expanded(
            child: TextField(
              controller: texto,
              maxLength: 200,
              decoration: const InputDecoration(
                  hintText: 'Escribe un comentario', counterText: ''),
            ),
          ),
          IconButton(
              onPressed: enviando ? null : enviar,
              icon: Icon(Icons.send, color: morado)),
        ])
      else
        Text('Esta persona no recibe comentarios',
            style: TextStyle(color: gris)),
      for (final c in lista)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: GestureDetector(
            onTap: () => abrir<void>(
                context,
                VerPerfil(
                    id: c['autor'] as String, usuario: widget.usuario)),
            child: Avatar(
                ruta: c['foto'] as String?,
                color: colorDe(c['color'] as num),
                radio: 18),
          ),
          title: Text(c['nombre'] as String,
              style: titulo(15).copyWith(color: colorDe(c['color'] as num))),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c['texto'] as String,
                style: TextStyle(color: (c['oculto'] as bool) ? gris : plata)),
            if (c['creado'] is String)
              Text(_cuando(c['creado'] as String),
                  style: TextStyle(color: gris, fontSize: 11)),
          ]),
          onLongPress: c['autor'] == widget.usuario.id
              ? null
              : () => reportar((c['id'] as num).toInt()),
          trailing: mio || c['autor'] == widget.usuario.id
              ? IconButton(
                  onPressed: () => borrar((c['id'] as num).toInt()),
                  icon: Icon(Icons.delete_outline, color: gris))
              : null,
        ),
    ]);
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import 'estilo.dart';
import 'main.dart';

/// Barra de "solicitud de mensaje" arriba del chat privado
class BarraSolicitud extends StatefulWidget {
  const BarraSolicitud({super.key, required this.otro});
  final String otro;

  @override
  State<BarraSolicitud> createState() => _BarraSolicitudState();
}

class _BarraSolicitudState extends State<BarraSolicitud> {
  String estado = '';
  Timer? reloj;

  @override
  void initState() {
    super.initState();
    revisar();
    reloj = Timer.periodic(const Duration(seconds: 20), (_) {
      if (appActiva()) revisar();
    });
  }

  @override
  void dispose() {
    reloj?.cancel();
    super.dispose();
  }

  Future<void> revisar() async {
    try {
      final nuevo = await db
          .rpc('estado_solicitud', params: {'otro': widget.otro}) as String;
      if (mounted && nuevo != estado) setState(() => estado = nuevo);
    } catch (_) {}
  }

  Future<void> responder(bool aceptar) async {
    try {
      await db.rpc('responder_solicitud',
          params: {'otro': widget.otro, 'aceptar': aceptar});
      await revisar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (estado.isEmpty) return const SizedBox.shrink();
    final textos = {
      'recibida': 'Quiere mandarte mensajes. ¿Aceptas?',
      'rechazaste': 'Rechazaste sus mensajes.',
      'enviada': 'Solicitud enviada. Puedes mandar máximo 3 mensajes.',
      'rechazada': 'No aceptó tus mensajes.',
    };
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Text(textos[estado] ?? '', textAlign: TextAlign.center),
          if (estado == 'recibida' || estado == 'rechazaste')
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (estado == 'recibida')
                TextButton(
                    onPressed: () => responder(false),
                    child: const Text('Rechazar')),
              const SizedBox(width: 12),
              FilledButton(
                  onPressed: () => responder(true),
                  child: const Text('Aceptar')),
            ]),
        ]),
      ),
    );
  }
}

/// Botón para mandar una foto que solo se ve una vez
class BotonUnaVez extends StatefulWidget {
  const BotonUnaVez({super.key, required this.otro});
  final String otro;

  @override
  State<BotonUnaVez> createState() => _BotonUnaVezState();
}

class _BotonUnaVezState extends State<BotonUnaVez> {
  bool subiendo = false;

  Future<void> mandar() async {
    FocusScope.of(context).unfocus();
    final eleccion = await showModalBottomSheet<String>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.photo),
              title: const Text('Foto de una sola vez'),
              onTap: () => Navigator.pop(hoja, 'foto')),
          ListTile(
              leading: const Icon(Icons.mic),
              title: const Text('Audio de una sola vez'),
              onTap: () => Navigator.pop(hoja, 'audio')),
        ]),
      ),
    );
    if (eleccion == null || !mounted) return;
    try {
      // Las mismas reglas de edad y estrellas que las fotos normales
      final razon = await db
          .rpc('archivos_privado', params: {'otro': widget.otro}) as String;
      if (razon.isNotEmpty) {
        if (mounted) avisar(context, razon);
        return;
      }
      final yo = db.auth.currentUser!.id;
      final ahora = DateTime.now().millisecondsSinceEpoch;
      Uint8List bytes;
      String ext, clase;
      if (eleccion == 'foto') {
        final foto = await ImagePicker().pickImage(
            source: ImageSource.gallery,
            maxWidth: 1024,
            maxHeight: 1024,
            imageQuality: 70);
        if (foto == null || !mounted) return;
        bytes = await foto.readAsBytes();
        ext = 'jpg';
        clase = 'image/jpeg';
      } else {
        final grabado = await showDialog<Uint8List>(
            context: context,
            barrierDismissible: false,
            builder: (_) => const _GrabarUnaVez());
        if (grabado == null || !mounted) return;
        bytes = grabado;
        ext = 'm4a';
        clase = 'audio/mp4';
      }
      setState(() => subiendo = true);
      final ruta = '$yo/${widget.otro}/$ahora.$ext';
      await db.storage.from('privados').uploadBinary(ruta, bytes,
          fileOptions: FileOptions(contentType: clase));
      await db.from('privados').insert({
        'para': widget.otro,
        'tipo': eleccion,
        'archivo': ruta,
        'una_vez': true,
      });
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => subiendo = false);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Foto o audio de una sola vez',
      visualDensity: VisualDensity.compact,
      onPressed: subiendo ? null : mandar,
      icon: Icon(subiendo ? Icons.hourglass_top : Icons.looks_one_outlined,
          color: gris),
    );
  }
}

/// Lo que se ve dentro de la burbuja
class FotoUnaVez extends StatefulWidget {
  const FotoUnaVez(
      {super.key,
      required this.id,
      required this.mio,
      required this.abierta,
      this.tipo = 'foto'});
  final String tipo;
  final int id;
  final bool mio;
  final bool abierta;

  @override
  State<FotoUnaVez> createState() => _FotoUnaVezState();
}

class _FotoUnaVezState extends State<FotoUnaVez> {
  bool usada = false;
  bool cargando = false;

  Future<void> abrirFoto() async {
    setState(() => cargando = true);
    try {
      final ruta = await db
          .rpc('abrir_una_vez', params: {'i': widget.id}) as String;
      final Uint8List bytes = await db.storage.from('privados').download(ruta);
      if (!mounted) return;
      setState(() => usada = true);
      if (widget.tipo == 'audio') {
        final carpeta = await getTemporaryDirectory();
        final archivo = File('${carpeta.path}/uv_${widget.id}.m4a');
        await archivo.writeAsBytes(bytes);
        if (!mounted) return;
        await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => _ReproducirUnaVez(archivo: archivo));
        try {
          await archivo.delete();
        } catch (_) {}
      } else {
        final imagen = MemoryImage(bytes);
        await showDialog<void>(
          context: context,
          builder: (dialogo) => GestureDetector(
            onTap: () => Navigator.pop(dialogo),
            child: InteractiveViewer(child: Image(image: imagen)),
          ),
        );
        await imagen.evict();
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => cargando = false);
  }

  @override
  Widget build(BuildContext context) {
    final vista = usada || widget.abierta;
    final puede = !widget.mio && !vista && !cargando;
    return TextButton.icon(
      onPressed: puede ? abrirFoto : null,
      icon: Icon(vista ? Icons.visibility_off : Icons.looks_one),
      label: Text(widget.tipo == 'audio'
          ? (vista
              ? 'Audio escuchado'
              : (widget.mio
                  ? 'Audio de una vez enviado'
                  : 'Escuchar audio (1 vez)'))
          : (vista
              ? 'Foto abierta'
              : (widget.mio ? 'Foto de una vez enviada' : 'Ver foto (1 vez)'))),
    );
  }
}

/// Ventana para grabar el audio de una sola vez (máximo 60 segundos)
class _GrabarUnaVez extends StatefulWidget {
  const _GrabarUnaVez();

  @override
  State<_GrabarUnaVez> createState() => _GrabarUnaVezState();
}

class _GrabarUnaVezState extends State<_GrabarUnaVez> {
  final grabadora = AudioRecorder();
  Timer? limite;
  bool grabando = false;
  String? ruta;

  Future<void> empezar() async {
    try {
      if (!await grabadora.hasPermission()) {
        if (mounted) {
          avisar(context, 'Falta el permiso del micrófono');
          Navigator.pop(context);
        }
        return;
      }
      final carpeta = await getTemporaryDirectory();
      ruta = '${carpeta.path}/uv_envio.m4a';
      await grabadora.start(const RecordConfig(encoder: AudioEncoder.aacLc),
          path: ruta!);
      limite = Timer(const Duration(seconds: 60), () => terminar(true));
      if (mounted) setState(() => grabando = true);
    } catch (e) {
      if (mounted) {
        avisar(context, 'No se pudo grabar: $e');
        Navigator.pop(context);
      }
    }
  }

  Future<void> terminar(bool mandar) async {
    limite?.cancel();
    if (!grabando) return;
    grabando = false;
    Uint8List? datos;
    try {
      final r = await grabadora.stop();
      if (r != null) {
        final f = File(r);
        if (mandar) datos = await f.readAsBytes();
        await f.delete();
      }
    } catch (_) {}
    if (mounted) Navigator.pop(context, datos);
  }

  @override
  void initState() {
    super.initState();
    empezar();
  }

  @override
  void dispose() {
    limite?.cancel();
    grabadora.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Audio de una sola vez'),
      content: Row(children: [
        const Icon(Icons.mic, color: Colors.redAccent),
        const SizedBox(width: 10),
        Expanded(
            child: Text(
                grabando ? 'Grabando... (máximo 60 segundos)' : 'Preparando...')),
      ]),
      actions: [
        TextButton(
            onPressed: () => terminar(false), child: const Text('Cancelar')),
        FilledButton(
            onPressed: grabando ? () => terminar(true) : null,
            child: const Text('Enviar')),
      ],
    );
  }
}

/// Reproduce el audio una sola vez y no se puede repetir
class _ReproducirUnaVez extends StatefulWidget {
  const _ReproducirUnaVez({required this.archivo});
  final File archivo;

  @override
  State<_ReproducirUnaVez> createState() => _ReproducirUnaVezState();
}

class _ReproducirUnaVezState extends State<_ReproducirUnaVez> {
  VideoPlayerController? control;
  bool termino = false;

  @override
  void initState() {
    super.initState();
    final c = VideoPlayerController.file(widget.archivo);
    control = c;
    c.initialize().then((_) {
      if (!mounted) return;
      c.play();
      c.addListener(() {
        final v = c.value;
        if (mounted &&
            !termino &&
            v.isInitialized &&
            v.position >= v.duration) {
          setState(() => termino = true);
        }
      });
      setState(() {});
    }).catchError((Object e) {
      if (mounted) {
        avisar(context, 'No se pudo reproducir');
        Navigator.pop(context);
      }
    });
  }

  @override
  void dispose() {
    control?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Audio de una sola vez'),
      content: Row(children: [
        Icon(termino ? Icons.check_circle : Icons.volume_up),
        const SizedBox(width: 10),
        Expanded(
            child: Text(termino
                ? 'Listo. Ya no se puede volver a escuchar.'
                : 'Reproduciendo...')),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(termino ? 'Cerrar' : 'Parar y cerrar')),
      ],
    );
  }
}

/// Botón para volver a abrir la conexión del chat general (gira al tocarlo)
class BotonReiniciarChat extends StatefulWidget {
  const BotonReiniciarChat({super.key, required this.alTocar});
  final VoidCallback alTocar;

  @override
  State<BotonReiniciarChat> createState() => _BotonReiniciarChatState();
}

class _BotonReiniciarChatState extends State<BotonReiniciarChat> {
  double vueltas = 0;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Reiniciar el chat',
      onPressed: () {
        setState(() => vueltas += 1);
        widget.alTocar();
      },
      icon: AnimatedRotation(
        turns: vueltas,
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeInOutCubic,
        child: const Icon(Icons.sync),
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'estilo.dart';
import 'main.dart';

/// Lo que acabas de subir se muestra al instante, sin descargarlo otra vez
final recientes = <String, Uint8List>{};

final _firmadas = <String, ({String url, DateTime hasta})>{};

/// Dirección temporal de un archivo privado (se guarda para que no parpadee)
Future<String> urlFirmada(String bucket, String ruta) async {
  final clave = '$bucket/$ruta';
  final guardada = _firmadas[clave];
  if (guardada != null && guardada.hasta.isAfter(DateTime.now())) {
    return guardada.url;
  }
  final url = await db.storage.from(bucket).createSignedUrl(ruta, 3600);
  _firmadas[clave] =
      (url: url, hasta: DateTime.now().add(const Duration(minutes: 50)));
  return url;
}

/// Imagen que aparece suavemente
Widget suave(BuildContext _, Widget hijo, int? cuadro, bool deUna) {
  if (deUna) return hijo;
  return AnimatedOpacity(
    opacity: cuadro == null ? 0 : 1,
    duration: const Duration(milliseconds: 350),
    child: hijo,
  );
}

/// Foto o primer cuadro de un video, visible sin tener que tocar
class Miniatura extends StatefulWidget {
  const Miniatura(
      {super.key,
      required this.bucket,
      required this.ruta,
      required this.video});
  final String bucket;
  final String ruta;
  final bool video;

  @override
  State<Miniatura> createState() => _MiniaturaState();
}

class _MiniaturaState extends State<Miniatura> {
  String? url;
  VideoPlayerController? control;
  bool fallo = false;
  String motivo = '';

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    control?.dispose();
    super.dispose();
  }

  Future<void> cargar() async {
    if (!widget.video && recientes.containsKey(widget.ruta)) return;
    try {
      final direccion = await urlFirmada(widget.bucket, widget.ruta);
      if (!mounted) return;
      if (widget.video) {
        final nuevo = VideoPlayerController.networkUrl(Uri.parse(direccion));
        control = nuevo;
        await nuevo.initialize();
      }
      if (mounted) setState(() => url = direccion);
    } catch (e) {
      final t = e.toString();
      if (mounted) {
        setState(() {
          fallo = true;
          motivo = t.length > 70 ? t.substring(0, 70) : t;
        });
      }
    }
  }

  void reintentar() {
    _firmadas.remove('${widget.bucket}/${widget.ruta}');
    setState(() {
      fallo = false;
      url = null;
      motivo = '';
    });
    cargar();
  }

  Widget roto() => GestureDetector(
        onTap: reintentar,
        child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.broken_image, color: gris),
          const SizedBox(height: 4),
          Text('Toca para reintentar',
              style: TextStyle(color: gris, fontSize: 11)),
          if (motivo.isNotEmpty)
            Padding(
                padding: const EdgeInsets.all(4),
                child: Text(motivo,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: gris, fontSize: 9))),
        ])),
      );

  @override
  Widget build(BuildContext context) {
    final espera = fallo
        ? roto()
        : const Center(child: CircularProgressIndicator(strokeWidth: 2));
    final guardada = recientes[widget.ruta];
    if (!widget.video) {
      if (guardada != null) {
        return Image.memory(guardada, fit: BoxFit.cover, gaplessPlayback: true);
      }
      final direccion = url;
      if (direccion == null) return espera;
      return Image.network(direccion,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: suave,
          errorBuilder: (_, e, ___) {
            final t = e.toString();
            motivo = t.length > 70 ? t.substring(0, 70) : t;
            return roto();
          });
    }
    final c = control;
    return Stack(fit: StackFit.expand, children: [
      if (c != null && c.value.isInitialized)
        FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
              width: c.value.size.width,
              height: c.value.size.height,
              child: VideoPlayer(c)),
        )
      else
        espera,
      const Center(
          child: Icon(Icons.play_circle_fill, size: 48, color: Colors.white)),
    ]);
  }
}

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;

import 'estilo.dart';
import 'main.dart';

/// Pasa un PNG a JPEG si no tiene transparencia (en otro hilo, para no trabar la app)
Uint8List _aliviar(Uint8List png) {
  try {
    final imagen = img.decodePng(png);
    if (imagen == null) return png;
    for (final p in imagen) {
      if (p.a < 255) return png;
    }
    final jpg = img.encodeJpg(imagen, quality: 85);
    return jpg.length < png.length ? Uint8List.fromList(jpg) : png;
  } catch (_) {
    return png;
  }
}

/// ¿Estos bytes son un JPEG?
bool esJpeg(Uint8List b) => b.length > 2 && b[0] == 0xFF && b[1] == 0xD8;

/// Mueve y acerca la imagen para elegir qué parte se ve.
/// Devuelve lo que quedó dentro del cuadro: un JPEG (pesa mucho menos) o,
/// si la imagen tiene partes transparentes, un PNG.
class Recortar extends StatefulWidget {
  const Recortar(
      {super.key,
      required this.bytes,
      required this.proporcion,
      this.redondo = false,
      this.anchoFinal = 720});
  final Uint8List bytes;
  final double proporcion;
  final bool redondo;
  final double anchoFinal;

  @override
  State<Recortar> createState() => _RecortarState();
}

class _RecortarState extends State<Recortar> {
  final cuadro = GlobalKey();
  final control = TransformationController();
  Size? imagen;
  Size? colocado;
  bool guardando = false;

  @override
  void initState() {
    super.initState();
    medir();
  }

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  Future<void> medir() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final dato = await codec.getNextFrame();
      final medida = Size(
          dato.image.width.toDouble(), dato.image.height.toDouble());
      dato.image.dispose();
      if (mounted) setState(() => imagen = medida);
    } catch (e) {
      if (mounted) {
        avisar(context, 'No se pudo abrir esa imagen');
        Navigator.pop(context);
      }
    }
  }

  Future<void> listo() async {
    if (guardando) return;
    setState(() => guardando = true);
    try {
      final borde =
          cuadro.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final foto = await borde.toImage(
          pixelRatio: widget.anchoFinal / borde.size.width);
      final datos = await foto.toByteData(format: ui.ImageByteFormat.png);
      foto.dispose();
      final aliviada = await compute(_aliviar, datos!.buffer.asUint8List());
      if (mounted) Navigator.pop(context, aliviada);
    } catch (e) {
      if (mounted) {
        avisar(context, 'No se pudo recortar: $e');
        setState(() => guardando = false);
      }
    }
  }

  Widget marco(Size disponible) {
    final medida = imagen!;
    var ancho = disponible.width - 32;
    var alto = ancho / widget.proporcion;
    if (alto > disponible.height - 16) {
      alto = disponible.height - 16;
      ancho = alto * widget.proporcion;
    }
    final escala = max(ancho / medida.width, alto / medida.height);
    final grande = Size(medida.width * escala, medida.height * escala);
    final ventana = Size(ancho, alto);
    if (colocado != ventana) {
      colocado = ventana;
      control.value = Matrix4.identity()
        ..setTranslationRaw(
            (ancho - grande.width) / 2, (alto - grande.height) / 2, 0);
    }
    return SizedBox(
      width: ancho,
      height: alto,
      child: Stack(children: [
        RepaintBoundary(
          key: cuadro,
          child: ClipRect(
            child: SizedBox(
              width: ancho,
              height: alto,
              child: InteractiveViewer(
                transformationController: control,
                constrained: false,
                minScale: 1,
                maxScale: 6,
                child: Image.memory(widget.bytes,
                    width: grande.width,
                    height: grande.height,
                    fit: BoxFit.fill),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              shape: widget.redondo ? BoxShape.circle : BoxShape.rectangle,
              border: Border.all(color: morado, width: 2),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Recortar'),
      body: SafeArea(
        child: imagen == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, limites) =>
                        Center(child: marco(limites.biggest)),
                  ),
                ),
                Text('Arrastra para mover y usa dos dedos para acercar',
                    style: TextStyle(color: gris)),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Boton('Usar esta parte', guardando ? null : listo,
                      icono: Icons.crop),
                ),
              ]),
      ),
    );
  }
}

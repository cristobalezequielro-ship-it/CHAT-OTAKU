import 'package:cached_network_image/cached_network_image.dart';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';

/// Stickers que ya trae la app
const stickersApp = [
  'oti_hola',
  'oti_jaja',
  'oti_amor',
  'oti_gracias',
  'oti_sip',
  'oti_nop',
  'oti_ok',
  'oti_gg',
  'oti_triste',
  'oti_enojo',
  'oti_sorpresa',
  'oti_pensando',
  'oti_pena',
  'oti_cringe',
  'oti_ayuda',
  'oti_f',
  'oti_fiesta',
  'oti_dia',
  'oti_noche',
  'oti_zzz',
  'corazon_roto',
  'fantasma',
  'gato',
  'murcielago',
  'calavera',
  'lagrima',
  'estrella',
  'luna',
  'holi',
  'xd',
  'ntp',
  'zzz',
];

/// Baja la calidad: máximo 256 px; PNG solo si tiene transparencia
Uint8List _comprimirSticker(Uint8List datos) {
  try {
    final imagen = img.decodeImage(datos);
    if (imagen == null) return datos;
    final chica = imagen.width > 256 || imagen.height > 256
        ? img.copyResize(imagen,
            width: imagen.width >= imagen.height ? 256 : null,
            height: imagen.height > imagen.width ? 256 : null)
        : imagen;
    var alfa = false;
    for (final p in chica) {
      if (p.a < 255) {
        alfa = true;
        break;
      }
    }
    return alfa
        ? Uint8List.fromList(img.encodePng(chica, level: 9))
        : Uint8List.fromList(img.encodeJpg(chica, quality: 70));
  } catch (_) {
    return datos;
  }
}

/// 'b:nombre' es de la app; 'c:ruta' es personalizado
class StickerImagen extends StatelessWidget {
  const StickerImagen(this.sticker, {super.key, required this.lado});
  final String sticker;
  final double lado;

  @override
  Widget build(BuildContext context) {
    final valor = sticker.substring(2);
    Widget roto(BuildContext _, Object __, StackTrace? ___) =>
        Icon(Icons.broken_image, size: lado / 2, color: gris);
    return SizedBox(
      width: lado,
      height: lado,
      child: sticker.startsWith('b:')
          ? Image.asset('assets/stickers/$valor.png', errorBuilder: roto)
          : Image(
              image: ResizeImage.resizeIfNeeded(
                  (lado * 2.5).round(),
                  null,
                  CachedNetworkImageProvider(
                      db.storage.from('stickers').getPublicUrl(valor))),
              fit: BoxFit.contain,
              errorBuilder: roto),
    );
  }
}

class PanelStickers extends StatefulWidget {
  const PanelStickers(
      {super.key, required this.usuario, required this.alElegir});
  final User usuario;
  final void Function(String) alElegir;

  @override
  State<PanelStickers> createState() => _PanelStickersState();
}

class _PanelStickersState extends State<PanelStickers> {
  List<Map<String, dynamic>> mios = [];
  List<Map<String, dynamic>> guardados = [];
  bool subiendo = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final filas = await db
          .from('stickers')
          .select()
          .eq('dueno', widget.usuario.id)
          .order('id', ascending: false);
      final g = await db.rpc('mis_stickers_guardados') as List;
      if (mounted) {
        setState(() {
          mios = filas;
          guardados = [for (final x in g) Map<String, dynamic>.from(x as Map)];
        });
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> crear() async {
    if (subiendo) return;
    setState(() => subiendo = true);
    try {
      final imagen = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 80);
      if (imagen != null) {
        final bytes =
            await compute(_comprimirSticker, await imagen.readAsBytes());
        final png = bytes.length > 2 && bytes[0] == 0x89;
        final ruta = '${widget.usuario.id}/'
            '${DateTime.now().millisecondsSinceEpoch}.${png ? 'png' : 'jpg'}';
        final bodega = db.storage.from('stickers');
        await bodega.uploadBinary(ruta, bytes,
            fileOptions: FileOptions(
                contentType: png ? 'image/png' : 'image/jpeg',
                cacheControl: '31536000'));
        await db.from('stickers').insert({'ruta': ruta});
        if (mounted) {
          avisar(context, 'Listo. Podrás usarlo cuando lo aprueben');
        }
        await cargar();
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => subiendo = false);
  }

  Future<void> borrar(Map<String, dynamic> s) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('¿Borrar este sticker?'),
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
      // La imagen se queda para que no se rompan los mensajes ya enviados
      await db.from('stickers').delete().eq('id', s['id'] as int);
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 230,
      color: tema.carta,
      child: GridView.count(
        crossAxisCount: 4,
        padding: const EdgeInsets.all(8),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        children: [
          InkWell(
            onTap: crear,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: tema.linea),
                borderRadius: BorderRadius.circular(12),
              ),
              child: subiendo
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                          Icon(Icons.add_photo_alternate, color: morado),
                          Text('Crear',
                              style: TextStyle(color: gris, fontSize: 11)),
                        ]),
            ),
          ),
          for (final s in mios)
            InkWell(
              onTap: () {
                if (s['aprobado'] == true) {
                  widget.alElegir('c:${s['id']}');
                } else {
                  avisar(context, 'Todavía está en revisión');
                }
              },
              onLongPress: () => borrar(s),
              child: Stack(alignment: Alignment.center, children: [
                Opacity(
                  opacity: s['aprobado'] == true ? 1 : 0.35,
                  child: StickerImagen('c:${s['ruta']}', lado: 80),
                ),
                if (s['aprobado'] != true)
                  const Icon(Icons.schedule, color: Colors.white),
              ]),
            ),
          for (final g in guardados)
            InkWell(
              onTap: () => widget.alElegir('c:${g['id']}'),
              onLongPress: () async {
                try {
                  await db.rpc('quitar_sticker_guardado',
                      params: {'i': (g['id'] as num).toInt()});
                  await cargar();
                } catch (e) {
                  if (mounted) avisar(context, textoError(e));
                }
              },
              child: StickerImagen('c:${g['ruta']}', lado: 80),
            ),
        ],
      ),
    );
  }
}

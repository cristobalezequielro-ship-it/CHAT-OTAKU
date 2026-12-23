import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
    reloj = Timer.periodic(const Duration(seconds: 20), (_) => revisar());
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
    try {
      // Las mismas reglas de edad y estrellas que las fotos normales
      final razon = await db
          .rpc('archivos_privado', params: {'otro': widget.otro}) as String;
      if (razon.isNotEmpty) {
        if (mounted) avisar(context, razon);
        return;
      }
      final foto = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1280,
          maxHeight: 1280,
          imageQuality: 80);
      if (foto == null || !mounted) return;
      setState(() => subiendo = true);
      final yo = db.auth.currentUser!.id;
      final ruta =
          '$yo/${widget.otro}/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await db.storage.from('privados').uploadBinary(
          ruta, await foto.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
      await db.from('privados').insert({
        'para': widget.otro,
        'tipo': 'foto',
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
      tooltip: 'Foto de una sola vez',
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
      {super.key, required this.id, required this.mio, required this.abierta});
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
      final imagen = MemoryImage(bytes);
      await showDialog<void>(
        context: context,
        builder: (dialogo) => GestureDetector(
          onTap: () => Navigator.pop(dialogo),
          child: InteractiveViewer(child: Image(image: imagen)),
        ),
      );
      await imagen.evict();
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
      label: Text(vista
          ? 'Foto abierta'
          : (widget.mio ? 'Foto de una vez enviada' : 'Ver foto (1 vez)')),
    );
  }
}

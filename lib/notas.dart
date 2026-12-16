import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';
import 'musica.dart';
import 'perfil.dart';

/// Pide recargar las notas (por ejemplo al jalar la lista hacia abajo)
final cambiosNotas = ValueNotifier<int>(0);

/// Notas de música de 24 horas, una por persona, como en Instagram
class BarraNotas extends StatefulWidget {
  const BarraNotas({super.key, required this.usuario});
  final User usuario;

  @override
  State<BarraNotas> createState() => _BarraNotasState();
}

class _BarraNotasState extends State<BarraNotas> {
  List<Map<String, dynamic>> notas = [];
  Timer? reloj;

  @override
  void initState() {
    super.initState();
    cambiosNotas.addListener(cargar);
    cargar();
    reloj = Timer.periodic(const Duration(minutes: 2), (_) => cargar());
  }

  @override
  void dispose() {
    reloj?.cancel();
    cambiosNotas.removeListener(cargar);
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final r = await db.rpc('notas_activas') as List;
      if (mounted) {
        setState(() => notas = r.cast<Map<String, dynamic>>());
      }
    } catch (_) {}
  }

  Map<String, dynamic>? get mia {
    for (final n in notas) {
      if (n['usuario'] == widget.usuario.id) return n;
    }
    return null;
  }

  Future<void> escribir() async {
    final enlace = TextEditingController(text: mia?['enlace'] as String? ?? '');
    final texto = TextEditingController(text: mia?['texto'] as String? ?? '');
    final listo = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Tu nota de música'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Dura 24 horas. Pega el enlace de una canción '
              '(Spotify, YouTube...) y escribe algo corto.'),
          TextField(
            controller: enlace,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://...'),
          ),
          TextField(
            controller: texto,
            maxLength: 40,
            decoration: const InputDecoration(hintText: 'Lo que escuchas hoy'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Publicar')),
        ],
      ),
    );
    if (listo != true) return;
    try {
      await db.rpc('poner_nota',
          params: {'e': enlace.text.trim(), 't': texto.text.trim()});
      await cargar();
    } catch (e) {
      if (mounted) {
        avisar(
            context,
            e is PostgrestException && e.code == '23514'
                ? 'Pega un enlace que empiece con https://'
                : textoError(e));
      }
    }
  }

  Future<void> quitar() async {
    try {
      await db.rpc('quitar_nota');
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  String restante(String creado) {
    final fin = DateTime.parse(creado).add(const Duration(hours: 24));
    final falta = fin.difference(DateTime.now());
    if (falta.inMinutes <= 0) return 'Termina pronto';
    if (falta.inHours >= 1) return 'Quedan ${falta.inHours} h';
    return 'Quedan ${falta.inMinutes} min';
  }

  void abrirNota(Map<String, dynamic> n) {
    final suya = n['usuario'] == widget.usuario.id;
    showDialog<void>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Row(children: [
          Avatar(
              ruta: n['foto'] as String?,
              color: colorDe(n['color'] as num),
              radio: 18),
          const SizedBox(width: 10),
          Expanded(
              child: Text(n['nombre'] as String,
                  overflow: TextOverflow.ellipsis)),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if ((n['texto'] as String).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(n['texto'] as String,
                  style: const TextStyle(fontSize: 16)),
            ),
          TarjetaMusica(url: n['enlace'] as String),
          const SizedBox(height: 6),
          Text(restante(n['creado'] as String),
              style: TextStyle(color: gris, fontSize: 12)),
        ]),
        actions: [
          if (suya) ...[
            TextButton(
                onPressed: () {
                  Navigator.pop(dialogo);
                  quitar();
                },
                child: const Text('Quitar')),
            TextButton(
                onPressed: () {
                  Navigator.pop(dialogo);
                  escribir();
                },
                child: const Text('Cambiar')),
          ] else
            TextButton(
                onPressed: () {
                  Navigator.pop(dialogo);
                  abrir<void>(
                      context,
                      VerPerfil(
                          id: n['usuario'] as String,
                          usuario: widget.usuario));
                },
                child: const Text('Ver perfil')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo),
              child: const Text('Cerrar')),
        ],
      ),
    );
  }

  Widget globo(String texto, {bool vacio = false}) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 78),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tema.carta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tema.linea),
      ),
      child: Text(texto,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: 11, color: vacio ? gris : plata, height: 1.1)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final yo = mia;
    final otras =
        notas.where((n) => n['usuario'] != widget.usuario.id).toList();
    return SizedBox(
      height: 112,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        children: [
          GestureDetector(
            onTap: yo == null ? escribir : () => abrirNota(yo),
            child: SizedBox(
              width: 84,
              child: Column(children: [
                globo(
                    yo == null
                        ? 'Nota de música'
                        : ((yo['texto'] as String).isEmpty
                            ? '♪'
                            : '♪ ${yo['texto']}'),
                    vacio: yo == null),
                const SizedBox(height: 4),
                Stack(clipBehavior: Clip.none, children: [
                  Avatar(
                      ruta: yo?['foto'] as String?,
                      color: tema.acento,
                      radio: 22),
                  if (yo == null)
                    Positioned(
                      right: -4,
                      bottom: -4,
                      child: CircleAvatar(
                          radius: 9,
                          backgroundColor: tema.acento,
                          child: const Icon(Icons.add,
                              size: 14, color: Colors.white)),
                    ),
                ]),
                const SizedBox(height: 2),
                Text('Tu nota',
                    style: TextStyle(fontSize: 11, color: gris),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ]),
            ),
          ),
          for (final n in otras)
            GestureDetector(
              onTap: () => abrirNota(n),
              child: SizedBox(
                width: 84,
                child: Column(children: [
                  globo((n['texto'] as String).isEmpty
                      ? '♪'
                      : '♪ ${n['texto']}'),
                  const SizedBox(height: 4),
                  Avatar(
                      ruta: n['foto'] as String?,
                      color: colorDe(n['color'] as num),
                      radio: 22),
                  const SizedBox(height: 2),
                  Text(n['nombre'] as String,
                      style: TextStyle(fontSize: 11, color: gris),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

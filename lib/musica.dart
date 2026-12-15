import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'estilo.dart';
import 'main.dart';

class _Datos {
  const _Datos(this.titulo, this.autor, this.imagen, this.servicio);
  final String? titulo;
  final String? autor;
  final String? imagen;
  final String servicio;
}

final _guardados = <String, _Datos>{};

String _servicio(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  if (host.contains('spotify')) return 'Spotify';
  if (host.contains('music.youtube')) return 'YouTube Music';
  if (host.contains('youtu')) return 'YouTube';
  if (host.contains('apple')) return 'Apple Music';
  if (host.contains('soundcloud')) return 'SoundCloud';
  if (host.contains('deezer')) return 'Deezer';
  return 'Música';
}

/// Pide el título y la portada al servicio (sin claves, es público)
Future<_Datos> _buscar(String url) async {
  final guardado = _guardados[url];
  if (guardado != null) return guardado;
  final servicio = _servicio(url);
  final codigo = Uri.encodeComponent(url);
  final direccion = switch (servicio) {
    'Spotify' => 'https://open.spotify.com/oembed?url=$codigo',
    'YouTube' || 'YouTube Music' =>
      'https://www.youtube.com/oembed?format=json&url=$codigo',
    'SoundCloud' => 'https://soundcloud.com/oembed?format=json&url=$codigo',
    _ => null,
  };
  var datos = _Datos(null, null, null, servicio);
  if (direccion != null) {
    final cliente = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final respuesta = await (await cliente.getUrl(Uri.parse(direccion)))
          .close()
          .timeout(const Duration(seconds: 10));
      if (respuesta.statusCode == 200) {
        final json = jsonDecode(await utf8.decodeStream(respuesta))
            as Map<String, dynamic>;
        datos = _Datos(json['title'] as String?, json['author_name'] as String?,
            json['thumbnail_url'] as String?, servicio);
      }
    } catch (_) {
      // sin título, se muestra solo el servicio
    } finally {
      cliente.close();
    }
  }
  _guardados[url] = datos;
  return datos;
}

Future<void> abrirEnlace(BuildContext context, String url) async {
  try {
    final bien =
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!bien && context.mounted) avisar(context, 'No se pudo abrir el enlace');
  } catch (e) {
    if (context.mounted) avisar(context, 'No se pudo abrir el enlace');
  }
}

/// Canción compartida: portada, título y toque para abrirla
class TarjetaMusica extends StatelessWidget {
  const TarjetaMusica({super.key, required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Datos>(
      future: _buscar(url),
      builder: (context, estado) {
        final d = estado.data;
        final servicio = d?.servicio ?? _servicio(url);
        return InkWell(
          onTap: () => abrirEnlace(context, url),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: d?.imagen != null
                      ? Image.network(d!.imagen!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const _Nota())
                      : const _Nota(),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(d?.titulo ?? (estado.hasData ? 'Canción' : '...'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: plata, fontWeight: FontWeight.bold)),
                    if (d?.autor != null)
                      Text(d!.autor!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: gris, fontSize: 12)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.play_circle_fill, size: 16, color: morado),
                      const SizedBox(width: 4),
                      Text('Abrir en $servicio',
                          style: TextStyle(color: morado, fontSize: 12)),
                    ]),
                  ],
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota();

  @override
  Widget build(BuildContext context) => ColoredBox(
      color: tema.linea, child: Icon(Icons.music_note, color: morado));
}

/// Pide el enlace de una canción y devuelve el texto, o null
Future<String?> pedirEnlaceMusica(BuildContext context) {
  final campo = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dialogo) => AlertDialog(
      title: const Text('Compartir música'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('En Spotify, YouTube o similar, toca "Compartir" > '
            '"Copiar enlace" y pégalo aquí.'),
        TextField(
          controller: campo,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://...'),
        ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialogo),
            child: const Text('Cancelar')),
        TextButton(
            onPressed: () => Navigator.pop(dialogo, campo.text.trim()),
            child: const Text('Enviar')),
      ],
    ),
  );
}

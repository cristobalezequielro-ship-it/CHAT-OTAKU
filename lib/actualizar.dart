import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'estilo.dart';
import 'main.dart';
import 'musica.dart';

/// Dónde se publican las versiones (el repositorio debe ser público)
const repositorio = 'cristobalezequielro-ship-it/CHAT-OTAKU';

class Novedad {
  const Novedad(this.version, this.url, this.notas);
  final String version;
  final String url;
  final String notas;
}

final novedad = ValueNotifier<Novedad?>(null);
DateTime? _ultimaRevision;

List<int>? _partes(String texto) {
  final m = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(texto);
  if (m == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
}

bool _esMasNueva(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

/// Devuelve 'nueva', 'al_dia' o 'error'
Future<String> buscarActualizacion({bool forzar = false}) async {
  if (esPlay) return 'al_dia'; // Google Play se encarga de las actualizaciones
  final ahora = DateTime.now();
  if (!forzar &&
      _ultimaRevision != null &&
      ahora.difference(_ultimaRevision!).inMinutes < 20) {
    return novedad.value == null ? 'al_dia' : 'nueva';
  }
  _ultimaRevision = ahora;
  final mia = _partes(version);
  if (mia == null) return 'al_dia'; // versión de desarrollo
  final cliente = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final pedido = await cliente.getUrl(
        Uri.parse('https://api.github.com/repos/$repositorio/releases/latest'));
    pedido.headers
      ..set('Accept', 'application/vnd.github+json')
      ..set('User-Agent', 'chat-otaku');
    final respuesta = await pedido.close().timeout(const Duration(seconds: 10));
    if (respuesta.statusCode != 200) return 'error';
    final json = jsonDecode(await utf8.decodeStream(respuesta))
        as Map<String, dynamic>;
    final tag = json['tag_name'] as String? ?? '';
    final suya = _partes(tag);
    if (suya == null) return 'error';
    final archivos = (json['assets'] as List?) ?? [];
    String? direccion;
    for (final a in archivos) {
      final u = (a as Map)['browser_download_url'] as String?;
      if (u != null && u.endsWith('.apk')) direccion = u;
    }
    if (direccion != null && _esMasNueva(suya, mia)) {
      novedad.value = Novedad(
          tag, direccion, ((json['body'] as String?) ?? '').trim());
      return 'nueva';
    }
    novedad.value = null;
    return 'al_dia';
  } catch (_) {
    return 'error';
  } finally {
    cliente.close();
  }
}

/// Franja que avisa cuando hay una versión nueva
class BannerActualizar extends StatelessWidget {
  const BannerActualizar({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Novedad?>(
      valueListenable: novedad,
      builder: (context, n, _) {
        if (n == null) return const SizedBox.shrink();
        return Material(
          color: tema.acento.withAlpha(70),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(children: [
                const Icon(Icons.system_update, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hay una versión nueva (${n.version})',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (n.notas.isNotEmpty)
                        Text(n.notas.split('\n').first,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: gris, fontSize: 12)),
                    ],
                  ),
                ),
                FilledButton(
                    onPressed: () => abrirEnlace(context, n.url),
                    child: const Text('Actualizar')),
              ]),
            ),
          ),
        );
      },
    );
  }
}

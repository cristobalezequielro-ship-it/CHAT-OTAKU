import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import 'estilo.dart';
import 'main.dart';

/// Una canción encontrada en el buscador de música
class Cancion {
  const Cancion(this.titulo, this.artista, this.portada, this.preview, this.enlace);
  final String titulo, artista;
  final String? portada, preview, enlace;
}

Future<dynamic> _pedirJson(Uri direccion) async {
  final cliente = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final pedido = await cliente.getUrl(direccion);
    final respuesta = await pedido.close().timeout(const Duration(seconds: 10));
    if (respuesta.statusCode != 200) throw 'Sin respuesta (${respuesta.statusCode})';
    return jsonDecode(await utf8.decodeStream(respuesta));
  } finally {
    cliente.close();
  }
}

Future<List<Cancion>> _desdeApple(String texto, String pais) async {
  final json = await _pedirJson(Uri.https('itunes.apple.com', '/search', {
    'term': texto,
    'media': 'music',
    'entity': 'song',
    'limit': '40',
    'country': pais,
  })) as Map;
  final salida = <Cancion>[];
  for (final r in (json['results'] as List?) ?? []) {
    final m = r as Map;
    final preview = m['previewUrl'] as String?;
    if (preview == null || m['trackName'] == null) continue;
    salida.add(Cancion(
      m['trackName'] as String,
      (m['artistName'] as String?) ?? '',
      (m['artworkUrl100'] as String?)?.replaceAll('100x100', '300x300'),
      preview,
      m['trackViewUrl'] as String?,
    ));
  }
  return salida;
}

Future<List<Cancion>> _desdeDeezer(String texto) async {
  final json = await _pedirJson(
      Uri.https('api.deezer.com', '/search', {'q': texto, 'limit': '40'})) as Map;
  final salida = <Cancion>[];
  for (final r in (json['data'] as List?) ?? []) {
    final m = r as Map;
    final preview = m['preview'] as String?;
    if (preview == null || preview.isEmpty || m['title'] == null) continue;
    final album = (m['album'] as Map?) ?? {};
    final artista = (m['artist'] as Map?) ?? {};
    salida.add(Cancion(
      m['title'] as String,
      (artista['name'] as String?) ?? '',
      (album['cover_big'] ?? album['cover_medium']) as String?,
      preview,
      m['link'] as String?,
    ));
  }
  return salida;
}

/// Busca canciones (sin pegar enlaces) en varios catálogos públicos a la vez
/// (Apple Music en México, EE. UU. y Japón, y Deezer) y junta los resultados
Future<List<Cancion>> buscarCanciones(String texto) async {
  final fuentes = <Future<List<Cancion>>>[
    _desdeApple(texto, 'MX'),
    _desdeApple(texto, 'US'),
    _desdeApple(texto, 'JP'),
    _desdeDeezer(texto),
  ];
  final listas = <List<Cancion>>[];
  Object? ultimoError;
  await Future.wait(fuentes.map((f) async {
    try {
      listas.add(await f);
    } catch (e) {
      ultimoError = e;
    }
  }));
  if (listas.isEmpty && ultimoError != null) throw ultimoError!;
  // se intercalan para que salgan variadas, sin repetir título + artista
  final vistas = <String>{};
  final salida = <Cancion>[];
  final mas = listas.fold<int>(0, (a, l) => l.length > a ? l.length : a);
  for (var i = 0; i < mas; i++) {
    for (final l in listas) {
      if (i >= l.length) continue;
      final c = l[i];
      final clave = '${c.titulo}|${c.artista}'.toLowerCase().trim();
      if (vistas.add(clave)) salida.add(c);
    }
  }
  return salida;
}

/// Abre el buscador y devuelve la canción elegida (para mandarla en un chat)
Future<Cancion?> elegirCancion(BuildContext context) {
  return showModalBottomSheet<Cancion>(
    context: context,
    isScrollControlled: true,
    backgroundColor: tema.fondo,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const _BuscadorCanciones(enviar: true),
  );
}

/// Tarjeta de una canción mandada en un chat (portada, título y 30 s de preview)
class TarjetaCancion extends StatefulWidget {
  const TarjetaCancion({super.key, required this.datos});
  final String datos;

  @override
  State<TarjetaCancion> createState() => _TarjetaCancionState();
}

class _TarjetaCancionState extends State<TarjetaCancion> {
  VideoPlayerController? audio;
  bool sonando = false;
  Map<String, dynamic> d = {};

  @override
  void initState() {
    super.initState();
    try {
      d = Map<String, dynamic>.from(jsonDecode(widget.datos) as Map);
    } catch (_) {}
  }

  @override
  void dispose() {
    audio?.dispose();
    super.dispose();
  }

  Future<void> alternar() async {
    final url = (d['u'] as String?) ?? '';
    if (url.isEmpty) return;
    try {
      if (audio == null) {
        final c = VideoPlayerController.networkUrl(Uri.parse(url));
        audio = c;
        await c.initialize();
        c.addListener(() {
          final fin = c.value.position >= c.value.duration &&
              c.value.duration > Duration.zero;
          if (fin && sonando && mounted) setState(() => sonando = false);
        });
      }
      final c = audio!;
      if (sonando) {
        await c.pause();
        if (mounted) setState(() => sonando = false);
      } else {
        if (c.value.position >= c.value.duration) await c.seekTo(Duration.zero);
        await c.play();
        if (mounted) setState(() => sonando = true);
      }
    } catch (_) {
      if (mounted) avisar(context, 'No se pudo reproducir la canción');
    }
  }

  @override
  Widget build(BuildContext context) {
    final portada = (d['p'] as String?) ?? '';
    return GestureDetector(
      onTap: alternar,
      child: Container(
        width: 230,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0x66000000),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Stack(alignment: Alignment.center, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: portada.isEmpty
                  ? Container(
                      width: 52,
                      height: 52,
                      color: Colors.white12,
                      child: const Icon(Icons.music_note, color: Colors.white70))
                  : Image.network(portada,
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          width: 52, height: 52, color: Colors.white12)),
            ),
            Icon(sonando ? Icons.pause_circle : Icons.play_circle,
                color: Colors.white, size: 26),
          ]),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((d['t'] as String?) ?? 'Canción',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
              Text((d['a'] as String?) ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Abre el buscador para elegir la canción de tu nota. Devuelve true si publicó.
Future<bool> elegirNota(BuildContext context) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: tema.fondo,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const _BuscadorCanciones(),
  );
  return r == true;
}

class _BuscadorCanciones extends StatefulWidget {
  const _BuscadorCanciones({this.enviar = false});
  final bool enviar;

  @override
  State<_BuscadorCanciones> createState() => _BuscadorCancionesState();
}

class _BuscadorCancionesState extends State<_BuscadorCanciones> {
  final busqueda = TextEditingController();
  final texto = TextEditingController();
  Timer? espera;
  List<Cancion> resultados = [];
  Cancion? elegida;
  bool buscando = false;
  bool publicando = false;
  String? error;

  static const sugerencias = [
    'Anime openings',
    'Anime endings',
    'J-pop',
    'J-rock',
    'Vocaloid',
    'Reggaeton',
    'Corridos',
    'Phonk',
    'Rock en español',
    'K-pop',
    'Pop',
    'Lo-fi',
    'Rap',
    'Metal',
    'Electrónica',
    'Banda',
    'Cumbia',
    'Baladas',
  ];

  @override
  void dispose() {
    espera?.cancel();
    busqueda.dispose();
    texto.dispose();
    super.dispose();
  }

  void escribio(String v) {
    espera?.cancel();
    if (v.trim().length < 2) {
      setState(() => resultados = []);
      return;
    }
    espera = Timer(const Duration(milliseconds: 500), () => buscar(v.trim()));
  }

  Future<void> buscar(String v) async {
    setState(() {
      buscando = true;
      error = null;
    });
    try {
      final r = await buscarCanciones(v);
      if (mounted) setState(() => resultados = r);
    } catch (e) {
      if (mounted) setState(() => error = 'No se pudo buscar. Revisa tu internet');
    }
    if (mounted) setState(() => buscando = false);
  }

  Future<void> publicar() async {
    final c = elegida;
    if (c == null || publicando) return;
    setState(() => publicando = true);
    try {
      await db.rpc('poner_nota', params: {
        't': texto.text.trim(),
        'ti': c.titulo,
        'ar': c.artista,
        'po': c.portada ?? '',
        'pr': c.preview ?? '',
        'en': c.enlace ?? '',
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        avisar(context, textoError(e));
        setState(() => publicando = false);
      }
    }
  }

  Widget portada(String? url, double lado) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: url == null
            ? Container(
                width: lado,
                height: lado,
                color: tema.carta,
                child: const Icon(Icons.music_note))
            : Image.network(url,
                width: lado,
                height: lado,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                    width: lado,
                    height: lado,
                    color: tema.carta,
                    child: const Icon(Icons.music_note))),
      );

  @override
  Widget build(BuildContext context) {
    final alto = MediaQuery.of(context).size.height * 0.85;
    final teclado = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: teclado),
      child: SizedBox(
        height: alto - teclado > 260 ? alto - teclado : 260,
        child: elegida != null ? paso2() : paso1(),
      ),
    );
  }

  Widget paso1() {
    return Column(children: [
      const SizedBox(height: 10),
      Container(
          width: 44,
          height: 4,
          decoration: BoxDecoration(
              color: tema.linea, borderRadius: BorderRadius.circular(2))),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: TextField(
          controller: busqueda,
          autofocus: false,
          onChanged: escribio,
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => buscar(v.trim()),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Busca una canción o artista',
            filled: true,
            fillColor: tema.carta,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
          ),
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final s in sugerencias)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ActionChip(
                  label: Text(s),
                  onPressed: () {
                    busqueda.text = s;
                    buscar(s);
                  },
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: buscando
            ? const Center(child: CircularProgressIndicator())
            : error != null
                ? Center(child: Text(error!, style: TextStyle(color: gris)))
                : resultados.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                              'Busca la canción que quieres poner en tu nota. Se escucha un fragmento de 30 segundos.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: gris)),
                        ),
                      )
                    : ListView.builder(
                        itemCount: resultados.length,
                        itemBuilder: (_, i) {
                          final c = resultados[i];
                          return ListTile(
                            leading: portada(c.portada, 48),
                            title: Text(c.titulo,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(c.artista,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () {
                              if (widget.enviar) {
                                Navigator.pop(context, c);
                              } else {
                                setState(() => elegida = c);
                              }
                            },
                          );
                        },
                      ),
      ),
    ]);
  }

  Widget paso2() {
    final c = elegida!;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(children: [
        const SizedBox(height: 6),
        portada(c.portada, 140),
        const SizedBox(height: 12),
        Text(c.titulo,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        Text(c.artista, style: TextStyle(color: gris)),
        const SizedBox(height: 16),
        TextField(
          controller: texto,
          maxLength: 40,
          textAlign: TextAlign.center,
          decoration: InputDecoration(
            hintText: 'Escribe algo (opcional)',
            filled: true,
            fillColor: tema.carta,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
          ),
        ),
        Text('Tu nota dura 24 horas', style: TextStyle(color: gris, fontSize: 12)),
        const Spacer(),
        Row(children: [
          Expanded(
            child: OutlinedButton(
                onPressed: publicando ? null : () => setState(() => elegida = null),
                child: const Text('Cambiar canción')),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
                onPressed: publicando ? null : publicar,
                child: Text(publicando ? 'Publicando...' : 'Publicar')),
          ),
        ]),
      ]),
    );
  }
}

/// Nota de música pequeña sobre la foto del perfil (como las notas de Instagram)
class NotaPerfil extends StatefulWidget {
  const NotaPerfil({super.key, required this.id, required this.mio});
  final String id;
  final bool mio;

  @override
  State<NotaPerfil> createState() => _NotaPerfilState();
}

class _NotaPerfilState extends State<NotaPerfil> {
  Map<String, dynamic>? nota;
  VideoPlayerController? audio;
  bool sonando = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    audio?.dispose();
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final r = await db.rpc('nota_de', params: {'u': widget.id}) as List;
      if (mounted) {
        setState(() =>
            nota = r.isEmpty ? null : Map<String, dynamic>.from(r.first as Map));
      }
    } catch (_) {}
  }

  Future<void> alternar() async {
    final n = nota;
    if (n == null) return;
    final url = n['preview'] as String?;
    if (url == null) return;
    try {
      if (audio == null) {
        final c = VideoPlayerController.networkUrl(Uri.parse(url));
        audio = c;
        await c.initialize();
        c.addListener(() {
          final fin = c.value.position >= c.value.duration &&
              c.value.duration > Duration.zero;
          if (fin && sonando && mounted) setState(() => sonando = false);
        });
      }
      final c = audio!;
      if (sonando) {
        await c.pause();
        if (mounted) setState(() => sonando = false);
      } else {
        if (c.value.position >= c.value.duration) await c.seekTo(Duration.zero);
        await c.play();
        if (mounted) setState(() => sonando = true);
      }
    } catch (_) {
      if (mounted) avisar(context, 'No se pudo reproducir la canción');
    }
  }

  Future<void> crear() async {
    final hecho = await elegirNota(context);
    if (hecho) {
      await audio?.dispose();
      audio = null;
      sonando = false;
      await cargar();
    }
  }

  Future<void> opciones() async {
    final accion = await showModalBottomSheet<String>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Cambiar canción'),
              onTap: () => Navigator.pop(hoja, 'cambiar')),
          ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Quitar nota'),
              onTap: () => Navigator.pop(hoja, 'quitar')),
        ]),
      ),
    );
    if (accion == 'cambiar') {
      await crear();
    } else if (accion == 'quitar') {
      try {
        await db.rpc('quitar_nota');
        await audio?.dispose();
        audio = null;
        sonando = false;
        await cargar();
      } catch (e) {
        if (mounted) avisar(context, textoError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = nota;
    if (n == null) {
      if (!widget.mio) return const SizedBox.shrink();
      return GestureDetector(
        onTap: crear,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0x99000000),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white24),
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.add, size: 14, color: Colors.white70),
            SizedBox(width: 4),
            Text('Nota de música',
                style: TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
      );
    }
    final portada = n['portada'] as String?;
    final texto = (n['texto'] as String?) ?? '';
    return GestureDetector(
      onTap: alternar,
      onLongPress: widget.mio ? opciones : null,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 200),
        padding: const EdgeInsets.fromLTRB(5, 5, 10, 5),
        decoration: BoxDecoration(
          color: const Color(0xB3000000),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Stack(alignment: Alignment.center, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: portada == null
                  ? Container(
                      width: 30,
                      height: 30,
                      color: Colors.white12,
                      child: const Icon(Icons.music_note,
                          size: 16, color: Colors.white70))
                  : Image.network(portada,
                      width: 30,
                      height: 30,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          width: 30, height: 30, color: Colors.white12)),
            ),
            Icon(sonando ? Icons.pause : Icons.play_arrow,
                size: 16, color: Colors.white),
          ]),
          const SizedBox(width: 7),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (texto.isNotEmpty)
                  Text(texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                Text(
                    '${n['titulo']}${(n['artista'] as String?)?.isNotEmpty == true ? ' · ${n['artista']}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: Colors.white70,
                        fontSize: texto.isEmpty ? 12 : 10.5)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

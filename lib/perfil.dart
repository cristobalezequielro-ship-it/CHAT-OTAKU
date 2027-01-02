import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'adornos.dart';
import 'anuncios.dart';
import 'admin.dart';
import 'apoyo.dart';
import 'archivos.dart';
import 'buscar.dart';
import 'estado.dart';
import 'gente.dart';
import 'diario.dart';
import 'estilo.dart';
import 'grupos.dart';
import 'main.dart';
import 'marcos.dart';
import 'muro.dart';
import 'mundo.dart';
import 'notificaciones.dart';
import 'notas.dart';
import 'fx_texto.dart';
import 'paises.dart';
import 'privados.dart';
import 'recortar.dart';

const generos = ['Hombre', 'Mujer', 'Otro', 'Prefiero no decir'];
const motivosPerfil = [
  'Acoso',
  'Contenido sexual o porno',
  'Insultos',
  'Spam',
  'Nombre o foto ofensiva',
  'Abuso infantil o zoofilia',
];

/// El perfil tal como lo ven las demás personas
/// Estilo del perfil propio (lo usa la pestaña Perfil para pintarse con él)
final miTemaPerfil = ValueNotifier<String?>(null);

class VerPerfil extends StatefulWidget {
  const VerPerfil(
      {super.key, required this.id, required this.usuario, this.refrescar});
  /// Cambia cuando hay que volver a leer el perfil, sin parpadear
  final ValueNotifier<int>? refrescar;
  final String id;
  final User usuario;

  @override
  State<VerPerfil> createState() => _VerPerfilState();
}

class _VerPerfilState extends State<VerPerfil> {
  Map<String, dynamic>? datos;
  bool cargando = true;
  bool fallo = false;
  bool ocupado = false;

  bool get mio => widget.id == widget.usuario.id;

  @override
  void initState() {
    super.initState();
    widget.refrescar?.addListener(cargar);
    temaActual.addListener(repintar);
    cargar();
  }

  // Cuando cambia el estilo (el del perfil que abriste), la pantalla se vuelve a dibujar
  // con los colores nuevos. Antes solo pasaba al dar estrella o recargar.
  void repintar() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    temaActual.removeListener(repintar);
    widget.refrescar?.removeListener(cargar);
    if (widget.id != widget.usuario.id) quitarTemaTemporal('perfil:${widget.id}');
    disparo.dispose();
    super.dispose();
  }

  int vez = 0;
  bool bloqueado = false;
  bool mejorAmigo = false;

  Future<void> alternarMejorAmigo() async {
    try {
      if (mejorAmigo) {
        await db.from('mejores_amigos').delete().eq('amigo', widget.id);
      } else {
        await db.from('mejores_amigos').insert({'amigo': widget.id});
      }
      if (mounted) {
        setState(() => mejorAmigo = !mejorAmigo);
        avisar(context,
            mejorAmigo ? '💖 Ahora es tu mejor amigo' : 'Lo quitaste de tus mejores amigos');
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }
  final disparo = ValueNotifier<int>(0);

  Future<void> cargar() async {
    vez++;
    try {
      if (widget.id != widget.usuario.id) {
        final b = await db
            .from('bloqueos')
            .select('bloqueado')
            .eq('bloqueado', widget.id);
        bloqueado = b.isNotEmpty;
        final ma = await db
            .from('mejores_amigos')
            .select('amigo')
            .eq('amigo', widget.id);
        mejorAmigo = ma.isNotEmpty;
      }
      final filas =
          await db.rpc('perfil_publico', params: {'u': widget.id}) as List;
      datos = filas.isEmpty
          ? null
          : Map<String, dynamic>.from(filas.first as Map);
      fallo = false;
      final estilo = datos?['tema_perfil'] as String?;
      if (widget.id == widget.usuario.id) {
        miTemaPerfil.value = estilo;
      } else if (estilo != null) {
        temaTemporal('perfil:${widget.id}', temaPorId(estilo));
      } else {
        quitarTemaTemporal('perfil:${widget.id}');
      }
    } catch (e) {
      fallo = true;
    }
    if (mounted) setState(() => cargando = false);
  }

  Future<void> editar() async {
    await abrir<void>(context, EditarPerfil(usuario: widget.usuario));
    if (mounted) await cargar();
  }

  Future<void> estrella(bool quitar) async {
    setState(() => ocupado = true);
    try {
      if (quitar) {
        await db.from('seguidores').delete().eq('seguido', widget.id);
      } else {
        await db.from('seguidores').insert({'seguido': widget.id});
        HapticFeedback.mediumImpact();
        disparo.value++;
      }
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> desbloquearA(String nombre) async {
    try {
      await db.from('bloqueos').delete().eq('bloqueado', widget.id);
      cambiosBloqueo.value++;
      if (mounted) {
        setState(() => bloqueado = false);
        avisar(context, 'Desbloqueaste a $nombre');
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> bloquear(String nombre) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text('¿Bloquear a $nombre?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('No')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Bloquear')),
        ],
      ),
    );
    if (seguro != true) return;
    try {
      await db
          .from('bloqueos')
          .insert({'bloqueado': widget.id, 'nombre': nombre});
      cambiosBloqueo.value++;
      if (mounted) {
        setState(() => bloqueado = true);
        avisar(context, 'Bloqueaste a $nombre. Aquí mismo puedes desbloquearlo');
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> reportar() async {
    final motivo = await showDialog<String>(
      context: context,
      builder: (dialogo) => SimpleDialog(
        title: const Text('¿Por qué reportas este perfil?'),
        children: [
          for (final m in motivosPerfil)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogo, m),
              child: Text(m),
            ),
        ],
      ),
    );
    if (motivo == null) return;
    try {
      await db
          .from('reportes_perfil')
          .insert({'reportado': widget.id, 'motivo': motivo});
      if (mounted) avisar(context, 'Reporte enviado');
      await cargar();
    } catch (e) {
      if (!mounted) return;
      final repetido = e is PostgrestException && e.code == '23505';
      avisar(context,
          repetido ? 'Ya habías reportado este perfil' : textoError(e));
    }
  }

  Future<void> buscarPorId() async {
    await abrir<void>(context, BuscarPersonas(usuario: widget.usuario));
  }

  Widget contenido() {
    if (cargando) return const Center(child: CircularProgressIndicator());
    if (fallo) {
      return Center(
        child: TextButton(
            onPressed: cargar,
            child: const Text('No se pudo cargar. Toca para reintentar')),
      );
    }
    final p = datos;
    if (p == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: mio
              ? Boton('Crear mi perfil', editar)
              : const Text('Este perfil no está disponible'),
        ),
      );
    }
    final color = colorDe(p['color'] as num);
    final nombre = p['nombre'] as String;
    final genero = p['genero'] as String;
    final descripcion = p['descripcion'] as String;
    final sigo = p['la_sigo'] as bool;
    final fotoGoogle =
        mio ? (widget.usuario.userMetadata?['avatar_url'] as String?) : null;
    final edad = p['edad'] as int?;
    final pais = p['pais'] as String?;
    final foto = p['foto'] as String?;
    final fondo = p['fondo'] as String?;
    final animacion = p['animacion'] as String? ?? 'ninguna';
    final tono = (p['color_animacion'] as num?)?.toInt() ?? colorAuto;
    final codigo = p['codigo'] as String?;
    final portadaPerfil = Stack(fit: StackFit.expand, children: [
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        child: PortadaPerfil(
            key: ValueKey('$fondo/$animacion/$tono'),
            fondo: fondo,
            animacion: animacion,
            tono: tono),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xE6000000)],
            stops: [0.45, 1],
          ),
        ),
      ),
      Positioned(
        left: 14,
        bottom: 122,
        child: NotaPerfil(key: ValueKey('nota$vez'), id: widget.id, mio: mio),
      ),
      Positioned(
        left: 18,
        right: 18,
        bottom: 14,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Avatar(
                ruta: foto,
                url: fotoGoogle,
                color: color,
                radio: 36,
                ampliable: true,
                marco: p['marco'] as String? ?? 'ninguno'),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nombre,
                      style: titulo(26).copyWith(color: Colors.white)),
                  Text(
                      [
                        if (edad != null) '$edad años',
                        if (genero != 'Prefiero no decir') genero,
                        if (pais != null && pais.isNotEmpty) bandera(pais),
                      ].join(' · '),
                      style: const TextStyle(color: Colors.white70)),
                  EstadoVivo(widget.id, claro: true),
                  if (codigo != null)
                    GestureDetector(
                      onTap: () => copiarId(context, codigo),
                      child: Text('ID $codigo  ⧉',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12)),
                    ),
                ],
              ),
            ),
            Estrella(
              cuantas: (p['estrellas'] as num).toInt(),
              encendida: mio || sigo,
              alTocar: mio
                  ? () => abrir<void>(
                      context, ListaEstrellas(usuario: widget.usuario))
                  : ocupado
                      ? null
                      : () => estrella(sigo),
            ),
          ],
        ),
      ),
    ]);
    return RefreshIndicator(
      onRefresh: cargar,
      child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
        SizedBox(
          height: 320,
          // Con animación se quitan las esquinas para que no se encimen
          child: animacion == 'ninguna'
              ? Esquinas(child: portadaPerfil)
              : portadaPerfil,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: mio
                  ? [
                      Sello(Icons.draw, 'Editar', editar),
                      Sello(
                          Icons.palette,
                          'Estilo',
                          () => abrir<void>(context, const ElegirEstilo())),
                      if (!esPlay)
                        Sello(Icons.favorite, 'Apoyar',
                            () => abrir<void>(context, const Apoyo())),
                    ]
                  : [
                      Sello(
                          Icons.mail,
                          'Mensaje',
                          () => abrir<void>(
                              context,
                              ChatPrivado(
                                  usuario: widget.usuario,
                                  otro: widget.id,
                                  nombre: nombre,
                                  foto: foto))),
                      Sello(mejorAmigo ? Icons.favorite : Icons.favorite_border,
                          mejorAmigo ? 'Mejor amigo' : 'Mejor amigo', alternarMejorAmigo),
                      Sello(Icons.flag, 'Reportar', reportar),
                      bloqueado
                          ? Sello(Icons.lock_open, 'Desbloquear',
                              () => desbloquearA(nombre))
                          : Sello(Icons.block, 'Bloquear',
                              () => bloquear(nombre)),
                    ],
            ),
            if (descripcion.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(descripcion,
                  textAlign: TextAlign.center,
                  style: titulo(16).copyWith(color: plata)),
            ],
            GustosPerfil(key: ValueKey('gus$vez${widget.id}'), id: widget.id),
            InsigniasPerfil(key: ValueKey('ins$vez${widget.id}'), id: widget.id),
            MascotaPerfil(
                key: ValueKey('mascota$vez${widget.id}'),
                id: widget.id,
                nombre: nombre,
                mio: mio),
            const SizedBox(height: 18),
            Galeria(dueno: widget.id, mio: mio, vez: vez),
            const SizedBox(height: 18),
            Comentarios(
                alEstrella: () {
                  if (datos?['la_sigo'] != true) {
                    HapticFeedback.mediumImpact();
                    disparo.value++;
                  }
                  cargar();
                },
                vez: vez,
                perfil: widget.id,
                usuario: widget.usuario,
                permitidos: p['comentarios'] as bool? ?? true),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tema.fondo,
      appBar: barra(mio ? 'Mi perfil' : 'Perfil', acciones: [
        if (mio)
          ValueListenableBuilder<bool>(
            valueListenable: esAdmin,
            builder: (context, soy, _) => !soy
                ? const SizedBox.shrink()
                : ValueListenableBuilder<int>(
                    valueListenable: conteoAdmin,
                    builder: (context, n, _) => IconButton(
                      tooltip: 'Panel de admin',
                      onPressed: () async {
                        await abrir<void>(context, const PanelAdmin());
                        revisarAdmin();
                      },
                      icon: Badge(
                          isLabelVisible: n > 0,
                          label: Text('$n'),
                          child: const Icon(Icons.admin_panel_settings)),
                    ),
                  ),
          ),
        if (mio)
          IconButton(
            tooltip: 'Buscar personas',
            onPressed: buscarPorId,
            icon: const Icon(Icons.person_search),
          ),
        if (mio)
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: () async {
              await quitarNotificaciones();
              await db.auth.signOut();
            },
            icon: const Icon(Icons.logout),
          ),
      ]),
      body: Stack(children: [
        contenido(),
        if (datos != null)
          Positioned.fill(
            child: RafagaEstrella(disparo,
                animacion: datos!['animacion'] as String? ?? 'ninguna',
                tono: (datos!['color_animacion'] as num?)?.toInt() ?? colorAuto),
          ),
      ]),
    );
  }
}

/// Botón redondo con anillo de espinas
class Sello extends StatelessWidget {
  const Sello(this.icono, this.nombre, this.alTocar, {super.key});
  final IconData icono;
  final String nombre;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      onTap: alTocar,
      radius: 46,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(
          painter: _PintorSello(tema.brillo, tema.acento),
          child: SizedBox(
              width: 70,
              height: 70,
              child: Icon(icono, color: plata, size: 25)),
        ),
        Text(nombre, style: titulo(14)),
      ]),
    );
  }
}

class _PintorSello extends CustomPainter {
  _PintorSello(this.claro, this.fuerte);
  final Color claro;
  final Color fuerte;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(
        c,
        23,
        Paint()
          ..color = fuerte.withAlpha(90)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.translate(c.dx, c.dy);
    final pintura = Paint()..color = claro;
    for (var i = 0; i < 4; i++) {
      canvas.drawPath(hoja([-3, -34, 24, -30, 34, -10, 25, 14], 5), pintura);
      canvas.drawPath(hoja([12, -25, 20, -30, 26, -30, 30, -32], 3, 0.3),
          pintura);
      canvas.rotate(1.5707963);
    }
  }

  @override
  bool shouldRepaint(_PintorSello old) =>
      old.claro != claro || old.fuerte != fuerte;
}

/// Fondo del perfil: imagen propia (o el logo) y su animación
class PortadaPerfil extends StatelessWidget {
  const PortadaPerfil(
      {super.key,
      this.fondo,
      required this.animacion,
      this.tono = colorAuto});
  final String? fondo;
  final String animacion;
  final int tono;

  @override
  Widget build(BuildContext context) {
    final ruta = fondo;
    return Stack(fit: StackFit.expand, children: [
      if (ruta != null)
        Image(
            image: CachedNetworkImageProvider(
                db.storage.from('fotos').getPublicUrl(ruta)),
            fit: BoxFit.cover,
            frameBuilder: suave,
            errorBuilder: (_, __, ___) => const SizedBox())
      else
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.alphaBlend(tema.acento.withAlpha(110), tema.fondo),
                tema.fondo
              ],
            ),
          ),
          child: animacion == 'ninguna'
              ? const Center(child: LogoTribal(lado: 150))
              : null,
        ),
      if (animacion != 'ninguna') FondoAnimado(animacion, color: tono),
    ]);
  }
}

/// La estrella de seguir: se ilumina cuando sigues a alguien
class Estrella extends StatelessWidget {
  const Estrella(
      {super.key,
      required this.cuantas,
      required this.encendida,
      this.alTocar});
  final int cuantas;
  final bool encendida;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    const oro = Color(0xFFFFD76A);
    return GestureDetector(
      onTap: alTocar,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TweenAnimationBuilder<double>(
          key: ValueKey(encendida),
          tween: Tween(begin: 0.5, end: 1),
          duration: const Duration(milliseconds: 500),
          curve: Curves.elasticOut,
          builder: (_, escala, hijo) =>
              Transform.scale(scale: escala, child: hijo),
          child: Icon(
            encendida ? Icons.star_rounded : Icons.star_outline_rounded,
            size: 46,
            color: encendida ? oro : Colors.white70,
            shadows: encendida
                ? const [
                    Shadow(color: oro, blurRadius: 18),
                    Shadow(color: Colors.white, blurRadius: 4),
                  ]
                : null,
          ),
        ),
        Text('$cuantas', style: const TextStyle(color: Colors.white)),
      ]),
    );
  }
}

class EditarPerfil extends StatefulWidget {
  const EditarPerfil({super.key, required this.usuario});
  final User usuario;

  @override
  State<EditarPerfil> createState() => _EditarPerfilState();
}

class _EditarPerfilState extends State<EditarPerfil> {
  final nombre = TextEditingController();
  final descripcion = TextEditingController();
  final gustos = TextEditingController();
  String genero = 'Prefiero no decir';
  String? pais;
  String? temaPerfil;
  Set<String>? mios; // adornos desbloqueados (null = todavía no se sabe)

  Set<String> catalogo = {};

  // Lo que no está en el catálogo (ninguna, ninguno...) siempre se puede usar
  bool tengo(String clave) =>
      mios == null || !catalogo.contains(clave) || mios!.contains(clave);

  Future<void> cargarMios() async {
    try {
      final r = await db.rpc('adornos_lista') as List;
      final ok = <String>{};
      final todo = <String>{};
      for (final x in r) {
        todo.add(x['clave'] as String);
        if (x['tengo'] == true) ok.add(x['clave'] as String);
      }
      if (mounted) {
        setState(() {
          catalogo = todo;
          mios = ok;
        });
      }
    } catch (_) {}
  }

  String nombreFx = 'ninguno', burbujaFx = 'ninguno';
  String origNombreFx = 'ninguno', origBurbujaFx = 'ninguno';
  String origAnim = 'ninguna', origMarco = 'ninguno';
  String? origTema;

  /// Vista previa de algo bloqueado + opción de desbloquearlo aquí mismo
  Future<void> bloqueado(String clave, String nombreBonito, VoidCallback aplicar) async {
    aplicar();
    Map<String, dynamic>? info;
    var monedas = 0, gemas = 0;
    var pedido = false;
    var ocupado = false;
    String? msg;
    Future<void> leer(StateSetter setS) async {
      try {
        final r = await db.rpc('adornos_lista') as List;
        for (final x in r) {
          if (x['clave'] == clave) info = Map<String, dynamic>.from(x as Map);
        }
        final p = await db
            .from('perfiles')
            .select('monedas, gemas')
            .eq('id', widget.usuario.id)
            .maybeSingle();
        monedas = (p?['monedas'] as num?)?.toInt() ?? 0;
        gemas = (p?['gemas'] as num?)?.toInt() ?? 0;
      } catch (_) {}
      if (mounted) setS(() {});
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (d) => StatefulBuilder(builder: (d, setS) {
        if (!pedido) {
          pedido = true;
          leer(setS);
        }
        final f = info;
        final niv = (f == null ? null : f['nivel'] as String?) ?? '';
        final gem = niv == 'exclusivo';
        final num? precioN = gem ? (f == null ? null : f['gemas'] as num?) : (f == null ? null : f['monedas'] as num?);
        final precio = precioN?.toInt() ?? 0;
        final necesita = (f == null ? null : f['anuncios'] as num?)?.toInt() ?? 0;
        final prog = (f == null ? null : f['progreso'] as num?)?.toInt() ?? 0;
        final suyo = f != null && f['tengo'] == true;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(nombreBonito, style: titulo(20)),
            const SizedBox(height: 4),
            Text(
                suyo
                    ? '¡Ya es tuyo! Toca el botón Guardar cambios para ponértelo.'
                    : 'Vista previa: lo estás viendo en tu perfil. Solo se guarda si lo desbloqueas.',
                textAlign: TextAlign.center,
                style: TextStyle(color: gris)),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.monetization_on, size: 18, color: Colors.amber),
              Text(' $monedas   '),
              const Icon(Icons.diamond, size: 18, color: Colors.lightBlue),
              Text(' $gemas'),
            ]),
            const SizedBox(height: 12),
            if (f == null)
              const Text('Cargando...')
            else if (!suyo) ...[
              if (!gem && necesita > 0) ...[
                LinearProgressIndicator(value: (prog / necesita).clamp(0, 1).toDouble()),
                const SizedBox(height: 4),
                Text('Anuncios: $prog de $necesita'),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Ver anuncio'),
                  onPressed: ocupado
                      ? null
                      : () async {
                          setS(() => ocupado = true);
                          try {
                            if (await verAnuncio(context)) {
                              await db.rpc('adorno_anuncio', params: {'c': clave});
                              msg = 'Avanzaste 1 anuncio';
                            }
                          } catch (e) {
                            msg = textoError(e);
                          }
                          ocupado = false;
                          await leer(setS);
                          await cargarMios();
                        },
                ),
              ],
              const SizedBox(height: 6),
              FilledButton.icon(
                icon: Icon(gem ? Icons.diamond : Icons.monetization_on),
                label: Text('Comprar por $precio ${gem ? 'gemas' : 'monedas'}'),
                onPressed: ocupado || (gem ? gemas : monedas) < precio
                    ? null
                    : () async {
                        setS(() => ocupado = true);
                        try {
                          await db.rpc('adorno_comprar', params: {'c': clave});
                          msg = '¡Desbloqueado!';
                        } catch (e) {
                          msg = textoError(e);
                        }
                        ocupado = false;
                        await leer(setS);
                        await cargarMios();
                      },
              ),
              if ((gem ? gemas : monedas) < precio)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      'Te faltan ${precio - (gem ? gemas : monedas)} ${gem ? 'gemas' : 'monedas'}',
                      style: TextStyle(color: gris)),
                ),
            ],
            if (msg != null)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(msg!)),
          ]),
        );
      }),
    );
  }
  String? rutaFoto;
  DateTime? nacimiento;
  Color color = const Color(0xFFDCD9D4);
  String marco = 'ninguno';
  String? fondo;
  String animacion = 'ninguna';
  int tono = colorAuto;
  bool comentarios = true;
  bool recibos = true;
  bool nuevo = true;
  bool corregido = true;
  bool privados = true;
  bool cargando = true;
  bool fallo = false;
  bool guardando = false;
  bool subiendo = false;
  bool recienGuardado = false;
  String _base = '';
  Timer? _relojGuardado;

  String firma() => [
        nombre.text.trim(),
        descripcion.text.trim(),
        gustos.text.trim(),
        genero,
        pais,
        temaPerfil,
        marco,
        nombreFx,
        burbujaFx,
        privados,
        animacion,
        tono,
        comentarios,
        recibos,
        nacimiento?.toIso8601String(),
      ].join('|');

  bool get hayCambios => nuevo || firma() != _base;

  @override
  void initState() {
    super.initState();
    nombre.addListener(_cambioTexto);
    descripcion.addListener(_cambioTexto);
    gustos.addListener(_cambioTexto);
    cargar();
  }

  void _cambioTexto() {
    if (mounted && !cargando) setState(() {});
  }

  @override
  void dispose() {
    quitarTemaTemporal('editar');
    _relojGuardado?.cancel();
    nombre.dispose();
    descripcion.dispose();
    gustos.dispose();
    super.dispose();
  }

  Future<void> cargar() async {
    setState(() {
      cargando = true;
      fallo = false;
    });
    try {
      cargarMios();
      final fila = await db
          .from('perfiles')
          .select()
          .eq('id', widget.usuario.id)
          .maybeSingle();
      if (fila != null) {
        nuevo = false;
        corregido = fila['nacimiento_corregido'] as bool? ?? true;
        nombre.text = fila['nombre'] as String;
        nacimiento = DateTime.parse(fila['nacimiento'] as String);
        color = colorDe(fila['color'] as num);
        descripcion.text = fila['descripcion'] as String? ?? '';
        gustos.text = fila['gustos'] as String? ?? '';
        genero = fila['genero'] as String? ?? genero;
        pais = fila['pais'] as String?;
        temaPerfil = fila['tema_perfil'] as String?;
        origTema = temaPerfil;
        if (temaPerfil != null) temaTemporal('editar', temaPorId(temaPerfil));
        rutaFoto = fila['foto'] as String?;
        marco = fila['marco'] as String? ?? 'ninguno';
        origMarco = marco;
        nombreFx = fila['nombre_fx'] as String? ?? 'ninguno';
        burbujaFx = fila['burbuja_fx'] as String? ?? 'ninguno';
        origNombreFx = nombreFx;
        origBurbujaFx = burbujaFx;
        privados = fila['privados'] as bool? ?? true;
        fondo = fila['fondo'] as String?;
        animacion = fila['animacion'] as String? ?? 'ninguna';
        origAnim = animacion;
        tono = (fila['color_animacion'] as num?)?.toInt() ?? colorAuto;
        comentarios = fila['comentarios'] as bool? ?? true;
        recibos = fila['recibos'] as bool? ?? true;
      }
    } catch (e) {
      fallo = true;
    }
    _base = firma();
    if (mounted) setState(() => cargando = false);
  }

  Future<void> elegirFecha() async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: DateTime(2005),
      firstDate: DateTime(1930),
      lastDate: DateTime.now(),
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (fecha != null && mounted) setState(() => nacimiento = fecha);
  }

  void cambiarEstiloPerfil(String? id) {
    setState(() => temaPerfil = id);
    temaTemporal('editar', id == null ? null : temaPorId(id));
  }

  Future<void> corregirFecha() async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: nacimiento ?? DateTime(2005),
      firstDate: DateTime(1930),
      lastDate: DateTime.now(),
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (fecha == null || !mounted) return;
    final texto = '${fecha.day}/${fecha.month}/${fecha.year}';
    final seguro = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Cambiar tu fecha?'),
        content: Text('Tu nueva fecha será $texto. Solo puedes corregirla UNA vez, '
            'y debe seguir en tu mismo grupo de edad (menor de 16, 16-17 o mayor de 18).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Cambiar')),
        ],
      ),
    );
    if (seguro != true || !mounted) return;
    try {
      await db.rpc('corregir_nacimiento',
          params: {'f': fecha.toIso8601String().substring(0, 10)});
      if (mounted) {
        setState(() {
          nacimiento = fecha;
          corregido = true;
        });
        avisar(context, 'Fecha corregida');
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> guardar() async {
    if (nombre.text.trim().isEmpty || nacimiento == null) {
      avisar(context, 'Pon tu nombre y tu fecha de nacimiento');
      return;
    }
    setState(() => guardando = true);
    try {
      final datos = {
        'nombre': nombre.text.trim(),
        'descripcion': descripcion.text.trim(),
        'gustos': gustos.text.trim(),
        'genero': genero,
        'pais': pais,
        // lo que solo estás probando (sin desbloquear) no se guarda
        'tema_perfil': temaPerfil == null || tengo('tema:$temaPerfil') ? temaPerfil : origTema,
        'marco': tengo('marco:$marco') ? marco : origMarco,
        'nombre_fx': tengo('nombre:$nombreFx') ? nombreFx : origNombreFx,
        'burbuja_fx': tengo('burbuja:$burbujaFx') ? burbujaFx : origBurbujaFx,
        'privados': privados,
        'animacion': tengo('anim:$animacion') ? animacion : origAnim,
        'color_animacion': tono,
        'comentarios': comentarios,
        'recibos': recibos,
      };
      if (nuevo) {
        await db.from('perfiles').insert({
          ...datos,
          'id': widget.usuario.id,
          'nacimiento': nacimiento!.toIso8601String().substring(0, 10),
        });
        if (mounted) setState(() => nuevo = false);
      } else {
        await db.from('perfiles').update(datos).eq('id', widget.usuario.id);
      }
      _base = firma();
      if (mounted) {
        setState(() => recienGuardado = true);
        _relojGuardado?.cancel();
        _relojGuardado = Timer(const Duration(milliseconds: 1800), () {
          if (mounted) setState(() => recienGuardado = false);
        });
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => guardando = false);
  }

  /// Elige una imagen, deja recortarla y la sube. Devuelve su ruta
  Future<String?> subirRecortada(String columna, double proporcion,
      {bool redondo = false, double ancho = 720}) async {
    final imagen = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85);
    if (imagen == null || !mounted) return null;
    final original = await imagen.readAsBytes();
    if (!mounted) return null;
    final recorte = await abrir<Uint8List>(
        context,
        Recortar(
            bytes: original,
            proporcion: proporcion,
            redondo: redondo,
            anchoFinal: ancho));
    if (recorte == null || !mounted) return null;
    setState(() => subiendo = true);
    final ruta = '${widget.usuario.id}/'
        '$columna${DateTime.now().millisecondsSinceEpoch}.${esJpeg(recorte) ? 'jpg' : 'png'}';
    String? viejo;
    try {
      final f = await db
          .from('perfiles')
          .select(columna)
          .eq('id', widget.usuario.id)
          .maybeSingle();
      viejo = f?[columna] as String?;
    } catch (_) {}
    await db.storage.from('fotos').uploadBinary(ruta, recorte,
        fileOptions: FileOptions(
            contentType: esJpeg(recorte) ? 'image/jpeg' : 'image/png',
            cacheControl: '31536000'));
    if (columna == 'foto') await subirMini(ruta, recorte);
    await db
        .from('perfiles')
        .update({columna: ruta}).eq('id', widget.usuario.id);
    // La imagen anterior se borra del servidor: no guardamos fotos viejas
    if (viejo != null &&
        viejo != ruta &&
        !viejo.startsWith('http') &&
        viejo.startsWith('${widget.usuario.id}/')) {
      try {
        await db.storage.from('fotos').remove([viejo, rutaMini(viejo)]);
      } catch (_) {}
    }
    return ruta;
  }

  Future<void> cambiarFoto() async {
    if (nuevo) {
      avisar(context, 'Primero guarda tu perfil y después pon tu foto');
      return;
    }
    try {
      final ruta = await subirRecortada('foto', 1, redondo: true, ancho: 512);
      if (ruta != null && mounted) setState(() => rutaFoto = ruta);
    } catch (e) {
      if (mounted) avisar(context, 'No se pudo cambiar la foto: $e');
    }
    if (mounted) setState(() => subiendo = false);
  }

  Future<void> cambiarFondo() async {
    if (nuevo) {
      avisar(context, 'Primero guarda tu perfil y después pon tu fondo');
      return;
    }
    try {
      // La misma forma que se ve en el perfil
      final proporcion = MediaQuery.of(context).size.width / 320;
      final ruta = await subirRecortada('fondo', proporcion);
      if (ruta != null && mounted) setState(() => fondo = ruta);
    } catch (e) {
      if (mounted) avisar(context, 'No se pudo cambiar el fondo: $e');
    }
    if (mounted) setState(() => subiendo = false);
  }

  Future<void> quitarFondo() async {
    try {
      await db
          .from('perfiles')
          .update({'fondo': null}).eq('id', widget.usuario.id);
      if (mounted) setState(() => fondo = null);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Widget formulario() {
    final fotoGoogle = widget.usuario.userMetadata?['avatar_url'] as String?;
    return ListView(padding: const EdgeInsets.all(24), children: [
      Center(
          child: Avatar(
              ruta: rutaFoto,
              url: fotoGoogle,
              color: color,
              radio: 54,
              marco: marco)),
      TextButton.icon(
        onPressed: subiendo ? null : cambiarFoto,
        icon: const Icon(Icons.photo_camera),
        label: Text(subiendo ? 'Subiendo...' : 'Cambiar foto'),
      ),
      TextField(
        controller: nombre,
        maxLength: 24,
        decoration: const InputDecoration(labelText: 'Tu nombre'),
      ),
      TextField(
        controller: descripcion,
        maxLength: 200,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'Descripción'),
      ),
      TextField(
        controller: gustos,
        maxLength: 100,
        decoration: const InputDecoration(
            labelText: 'Gustos musicales',
            hintText: 'Ej: Yoasobi, openings, lo-fi',
            prefixIcon: Icon(Icons.music_note)),
      ),
      Text('Género', style: TextStyle(color: gris)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final g in generos)
          ChoiceChip(
            label: Text(g),
            selected: genero == g,
            onSelected: (_) => setState(() => genero = g),
          ),
      ]),
      const SizedBox(height: 12),
      Text('¿De dónde eres? (opcional, se ve una banderita)',
          style: TextStyle(color: gris)),
      DropdownButton<String?>(
        isExpanded: true,
        value: pais,
        hint: const Text('Prefiero no decir'),
        items: [
          const DropdownMenuItem<String?>(
              value: null, child: Text('Prefiero no decir')),
          for (final e in paises.entries)
            DropdownMenuItem<String?>(
                value: e.key, child: Text('${bandera(e.key)}  ${e.value}')),
        ],
        onChanged: (v) => setState(() => pais = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Permitir mensajes privados'),
        value: privados,
        onChanged: (v) => setState(() => privados = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Confirmación de lectura'),
        subtitle: const Text('Si la apagas, no se ve cuando lees un mensaje'),
        value: recibos,
        onChanged: (v) => setState(() => recibos = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Permitir comentarios'),
        value: comentarios,
        onChanged: (v) => setState(() => comentarios = v),
      ),
      const SizedBox(height: 16),
      if (nuevo) ...[
        OutlinedButton(
          onPressed: elegirFecha,
          child: Text(nacimiento == null
              ? 'Fecha de nacimiento'
              : '${nacimiento!.day}/${nacimiento!.month}/${nacimiento!.year}'),
        ),
        Text('Revísala bien, después no se puede cambiar.',
            textAlign: TextAlign.center, style: TextStyle(color: gris)),
      ] else ...[
        OutlinedButton(
          onPressed: corregido ? null : corregirFecha,
          child: Text(corregido
              ? 'Fecha de nacimiento ya corregida'
              : 'Corregir fecha de nacimiento (solo 1 vez)'),
        ),
      ],
      const SizedBox(height: 16),
      Text('Fondo de tu perfil', style: titulo(18)),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
            height: 200,
            child: PortadaPerfil(
                key: ValueKey('$fondo/$animacion/$tono/$temaPerfil'),
                fondo: fondo,
                animacion: animacion,
                tono: tono)),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton.icon(
            onPressed: subiendo ? null : cambiarFondo,
            icon: const Icon(Icons.wallpaper),
            label: const Text('Elegir imagen')),
        if (fondo != null)
          TextButton(onPressed: quitarFondo, child: const Text('Quitar')),
      ]),
      const SizedBox(height: 12),
      Text('Animación', style: TextStyle(color: gris)),
      Wrap(spacing: 8, children: [
        for (final a in animaciones.entries)
          ChoiceChip(
            avatar: tengo('anim:${a.key}') ? null : const Icon(Icons.lock, size: 14),
            label: Text(a.value),
            selected: animacion == a.key,
            onSelected: (_) => tengo('anim:${a.key}')
                ? setState(() => animacion = a.key)
                : bloqueado('anim:${a.key}', a.value, () => setState(() => animacion = a.key)),
          ),
      ]),
      const SizedBox(height: 8),
      Text('Color de la animación (el primero sigue tu estilo)',
          style: TextStyle(color: gris)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final c in coloresAnimacion)
          GestureDetector(
            onTap: () => setState(() => tono = c),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c == colorTornasol ? null : colorDe(c),
                gradient: c == colorTornasol
                    ? const SweepGradient(colors: gradienteTornasol)
                    : null,
                border: Border.all(
                    width: 3,
                    color: tono == c ? Colors.white : Colors.transparent),
              ),
              child: c == colorAuto
                  ? const Icon(Icons.auto_awesome,
                      size: 16, color: Colors.black)
                  : null,
            ),
          ),
      ]),
      const SizedBox(height: 16),
      Text('Marco de tu foto', style: titulo(18)),
      Wrap(alignment: WrapAlignment.center, children: [
        for (final m in marcos)
          GestureDetector(
            onTap: () => tengo('marco:$m')
                ? setState(() => marco = m)
                : bloqueado('marco:$m', 'Marco $m', () => setState(() => marco = m)),
            child: Container(
              width: 100,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: marco == m ? morado : Colors.transparent),
              ),
              child: Column(children: [
                SizedBox(
                  height: 70,
                  child: Center(
                      child: Avatar(color: color, radio: 22, marco: m)),
                ),
                Text(m, style: TextStyle(fontSize: 11, color: gris)),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 16),
      Text('Tu nombre en el chat general', style: titulo(18)),
      Text('Así se ve tu nombre y tu burbuja cuando escribes en el chat general.',
          style: TextStyle(color: gris, fontSize: 12)),
      const SizedBox(height: 8),
      Center(
        child: burbujaFxWidget(
          burbujaFx,
          color,
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            decoration: BoxDecoration(
                color: color.withOpacity(0.14),
                borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              NombreFx(nombre.text.trim().isEmpty ? 'Tu nombre' : nombre.text.trim(),
                  titulo(15).copyWith(color: color), nombreFx),
              Text('¡Hola a todos!', style: TextStyle(color: plata)),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text('Nombre', style: TextStyle(color: gris)),
      Wrap(spacing: 8, children: [
        for (final n in nombresFx.entries)
          ChoiceChip(
            avatar: tengo('nombre:${n.key}') ? null : const Icon(Icons.lock, size: 14),
            label: Text(n.value),
            selected: nombreFx == n.key,
            onSelected: (_) => tengo('nombre:${n.key}')
                ? setState(() => nombreFx = n.key)
                : bloqueado('nombre:${n.key}', 'Nombre ${n.value}', () => setState(() => nombreFx = n.key)),
          ),
      ]),
      const SizedBox(height: 8),
      Text('Burbuja', style: TextStyle(color: gris)),
      Wrap(spacing: 8, children: [
        for (final n in burbujasFx.entries)
          ChoiceChip(
            avatar: tengo('burbuja:${n.key}') ? null : const Icon(Icons.lock, size: 14),
            label: Text(n.value),
            selected: burbujaFx == n.key,
            onSelected: (_) => tengo('burbuja:${n.key}')
                ? setState(() => burbujaFx = n.key)
                : bloqueado('burbuja:${n.key}', 'Burbuja ${n.value}', () => setState(() => burbujaFx = n.key)),
          ),
      ]),
      const SizedBox(height: 16),
      Text('Estilo de tu perfil (así lo ven los demás)', style: titulo(18)),
      Text('Al elegirlo, toda la pantalla cambia para que lo veas al momento.',
          style: TextStyle(color: gris, fontSize: 12)),
      Wrap(spacing: 8, children: [
        ChoiceChip(
          label: const Text('El de cada persona'),
          selected: temaPerfil == null,
          onSelected: (_) => cambiarEstiloPerfil(null),
        ),
        for (final t in temas)
          ChoiceChip(
            avatar: tengo('tema:${t.id}') ? null : const Icon(Icons.lock, size: 14),
            label: Text(t.nombre),
            selected: temaPerfil == t.id,
            onSelected: (_) =>
                tengo('tema:${t.id}')
                    ? cambiarEstiloPerfil(t.id)
                    : bloqueado('tema:${t.id}', t.nombre, () => cambiarEstiloPerfil(t.id)),
          ),
      ]),
      const SizedBox(height: 16),
      Text('v$version',
          textAlign: TextAlign.center,
          style: TextStyle(color: gris, fontSize: 12)),
      const SizedBox(height: 90),
    ]);
  }

  /// Botón flotante: te sigue mientras hay cambios; al guardar se pone verde con palomita
  Widget botonGuardar() {
    final visible = !cargando && !fallo && (hayCambios || recienGuardado || guardando);
    final verde = recienGuardado && !guardando;
    final color = verde ? const Color(0xFF2EAD5B) : morado;
    final texto = guardando
        ? 'Guardando...'
        : verde
            ? '¡Guardado!'
            : nuevo
                ? 'Crear perfil'
                : 'Guardar cambios';
    return AnimatedSlide(
      offset: visible ? Offset.zero : const Offset(0, 2),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutBack,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: IgnorePointer(
          ignoring: !visible || guardando || verde,
          child: GestureDetector(
            onTap: guardar,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 15),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                      color: color.withOpacity(0.55),
                      blurRadius: 18,
                      spreadRadius: 1,
                      offset: const Offset(0, 5)),
                ],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: guardando
                      ? const SizedBox(
                          key: ValueKey('g'),
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.4, color: Colors.white))
                      : Icon(verde ? Icons.check_circle : Icons.save_rounded,
                          key: ValueKey(verde), color: Colors.white, size: 22),
                ),
                const SizedBox(width: 10),
                Text(texto,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: botonGuardar(),
      appBar: barra('Editar perfil'),
      body: cargando
          ? const Center(child: CircularProgressIndicator())
          : fallo
              ? Center(
                  child: TextButton(
                      onPressed: cargar,
                      child: const Text('No se pudo cargar. Reintentar')))
              : formulario(),
    );
  }
}


/// "Gustos musicales" en el perfil de alguien
class GustosPerfil extends StatefulWidget {
  const GustosPerfil({super.key, required this.id});
  final String id;

  @override
  State<GustosPerfil> createState() => _GustosPerfilState();
}

class _GustosPerfilState extends State<GustosPerfil> {
  String texto = '';

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final r = await db.rpc('ver_gustos', params: {'u': widget.id});
      if (mounted) setState(() => texto = (r as String?) ?? '');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (texto.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.music_note, size: 16, color: morado),
        const SizedBox(width: 6),
        Flexible(
            child: Text(texto,
                textAlign: TextAlign.center,
                style: TextStyle(color: gris, fontSize: 14))),
      ]),
    );
  }
}

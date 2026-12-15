import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'adornos.dart';
import 'diario.dart';
import 'estilo.dart';
import 'main.dart';
import 'marcos.dart';
import 'privados.dart';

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
class VerPerfil extends StatefulWidget {
  const VerPerfil({super.key, required this.id, required this.usuario});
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
    cargar();
  }

  Future<void> cargar() async {
    try {
      final filas =
          await db.rpc('perfil_publico', params: {'u': widget.id}) as List;
      datos = filas.isEmpty
          ? null
          : Map<String, dynamic>.from(filas.first as Map);
      fallo = false;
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
      }
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => ocupado = false);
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
      if (mounted) Navigator.pop(context);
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
    final foto = p['foto'] as String?;
    final fondo = p['fondo'] as String?;
    final animacion = p['animacion'] as String? ?? 'ninguna';
    final comparte = p['comparte_diario'] as bool? ?? false;
    return ListView(children: [
      SizedBox(
        height: 320,
        child: Esquinas(
          child: Stack(fit: StackFit.expand, children: [
            PortadaPerfil(fondo: fondo, animacion: animacion),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xE6000000)],
                  stops: [0.35, 1],
                ),
              ),
            ),
            Positioned(
              left: 22,
              right: 22,
              bottom: 22,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Avatar(
                      ruta: foto,
                      url: fotoGoogle,
                      color: color,
                      radio: 36,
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
                            ].join(' · '),
                            style: const TextStyle(color: Colors.white70)),
                      ],
                    ),
                  ),
                  Estrella(
                    cuantas: (p['estrellas'] as num).toInt(),
                    encendida: mio || sigo,
                    alTocar:
                        mio || ocupado ? null : () => estrella(sigo),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          if (descripcion.isNotEmpty) ...[
            Text(descripcion,
                textAlign: TextAlign.center, style: TextStyle(color: plata)),
            const SizedBox(height: 20),
          ],
          const Separador(),
          const SizedBox(height: 20),
          if (mio) ...[
            Boton('Mi diario', () => abrir<void>(context, Diario(miId: widget.id)),
                icono: Icons.lock),
            const SizedBox(height: 12),
            Boton('Editar perfil', editar, icono: Icons.edit),
            const SizedBox(height: 12),
            Boton('Elegir estilo',
                () => abrir<void>(context, const ElegirEstilo()),
                icono: Icons.palette),
          ] else ...[
            Boton(
                'Mensaje privado',
                () => abrir<void>(
                    context,
                    ChatPrivado(
                        usuario: widget.usuario,
                        otro: widget.id,
                        nombre: nombre,
                        foto: foto)),
                icono: Icons.mail),
            if (comparte) ...[
              const SizedBox(height: 12),
              Boton(
                  'Ver su diario',
                  () => abrir<void>(
                      context, DiarioAjeno(dueno: widget.id, nombre: nombre)),
                  icono: Icons.menu_book),
            ],
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: reportar,
              icon: const Icon(Icons.flag),
              label: const Text('Reportar perfil'),
            ),
            TextButton.icon(
              onPressed: () => bloquear(nombre),
              icon: const Icon(Icons.block),
              label: const Text('Bloquear'),
            ),
          ],
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra(mio ? 'Mi perfil' : 'Perfil', acciones: [
        if (mio)
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: () => db.auth.signOut(),
            icon: const Icon(Icons.logout),
          ),
      ]),
      body: contenido(),
    );
  }
}

/// Fondo del perfil: imagen propia (o el logo) y su animación
class PortadaPerfil extends StatelessWidget {
  const PortadaPerfil({super.key, this.fondo, required this.animacion});
  final String? fondo;
  final String animacion;

  @override
  Widget build(BuildContext context) {
    final ruta = fondo;
    return Stack(fit: StackFit.expand, children: [
      if (ruta != null)
        Image.network(db.storage.from('fotos').getPublicUrl(ruta),
            fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())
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
      if (animacion != 'ninguna') FondoAnimado(animacion),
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
  String genero = 'Prefiero no decir';
  String? rutaFoto;
  DateTime? nacimiento;
  Color color = const Color(0xFFDCD9D4);
  String marco = 'ninguno';
  String? fondo;
  String animacion = 'ninguna';
  bool nuevo = true;
  bool privados = true;
  bool cargando = true;
  bool fallo = false;
  bool guardando = false;
  bool subiendo = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    nombre.dispose();
    descripcion.dispose();
    super.dispose();
  }

  Future<void> cargar() async {
    setState(() {
      cargando = true;
      fallo = false;
    });
    try {
      final fila = await db
          .from('perfiles')
          .select()
          .eq('id', widget.usuario.id)
          .maybeSingle();
      if (fila != null) {
        nuevo = false;
        nombre.text = fila['nombre'] as String;
        nacimiento = DateTime.parse(fila['nacimiento'] as String);
        color = colorDe(fila['color'] as num);
        descripcion.text = fila['descripcion'] as String? ?? '';
        genero = fila['genero'] as String? ?? genero;
        rutaFoto = fila['foto'] as String?;
        marco = fila['marco'] as String? ?? 'ninguno';
        privados = fila['privados'] as bool? ?? true;
        fondo = fila['fondo'] as String?;
        animacion = fila['animacion'] as String? ?? 'ninguna';
      }
    } catch (e) {
      fallo = true;
    }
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
        'genero': genero,
        'marco': marco,
        'privados': privados,
        'animacion': animacion,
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
      if (mounted) avisar(context, 'Guardado');
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => guardando = false);
  }

  Future<void> cambiarFoto() async {
    if (nuevo) {
      avisar(context, 'Primero guarda tu perfil y después pon tu foto');
      return;
    }
    setState(() => subiendo = true);
    try {
      final imagen = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 80);
      if (imagen != null) {
        final png = imagen.path.toLowerCase().endsWith('.png');
        final ruta = '${widget.usuario.id}/'
            '${DateTime.now().millisecondsSinceEpoch}.${png ? 'png' : 'jpg'}';
        final fotos = db.storage.from('fotos');
        await fotos.uploadBinary(ruta, await imagen.readAsBytes(),
            fileOptions:
                FileOptions(contentType: png ? 'image/png' : 'image/jpeg'));
        await db
            .from('perfiles')
            .update({'foto': ruta}).eq('id', widget.usuario.id);
        if (mounted) setState(() => rutaFoto = ruta);
      }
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
    setState(() => subiendo = true);
    try {
      final imagen = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1080,
          maxHeight: 1080,
          imageQuality: 75);
      if (imagen != null) {
        final png = imagen.path.toLowerCase().endsWith('.png');
        final ruta = '${widget.usuario.id}/'
            'fondo${DateTime.now().millisecondsSinceEpoch}.'
            '${png ? 'png' : 'jpg'}';
        await db.storage.from('fotos').uploadBinary(
            ruta, await imagen.readAsBytes(),
            fileOptions:
                FileOptions(contentType: png ? 'image/png' : 'image/jpeg'));
        await db
            .from('perfiles')
            .update({'fondo': ruta}).eq('id', widget.usuario.id);
        if (mounted) setState(() => fondo = ruta);
      }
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
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Permitir mensajes privados'),
        value: privados,
        onChanged: (v) => setState(() => privados = v),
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
      ],
      const SizedBox(height: 16),
      Text('Fondo de tu perfil', style: titulo(18)),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
            height: 200,
            child: PortadaPerfil(fondo: fondo, animacion: animacion)),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton.icon(
            onPressed: subiendo ? null : cambiarFondo,
            icon: const Icon(Icons.wallpaper),
            label: const Text('Elegir imagen')),
        if (fondo != null)
          TextButton(onPressed: quitarFondo, child: const Text('Quitar')),
      ]),
      Text('Animación', style: TextStyle(color: gris)),
      Wrap(spacing: 8, children: [
        for (final a in animaciones.entries)
          ChoiceChip(
            label: Text(a.value),
            selected: animacion == a.key,
            onSelected: (_) => setState(() => animacion = a.key),
          ),
      ]),
      const SizedBox(height: 16),
      Text('Marco de tu foto', style: titulo(18)),
      Wrap(alignment: WrapAlignment.center, children: [
        for (final m in marcos)
          GestureDetector(
            onTap: () => setState(() => marco = m),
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
      Boton('Guardar', guardando ? null : guardar),
      const SizedBox(height: 16),
      Text('v$version',
          textAlign: TextAlign.center,
          style: TextStyle(color: gris, fontSize: 12)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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

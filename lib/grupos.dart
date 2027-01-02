import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'buscar.dart';
import 'conversacion.dart';
import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';
import 'recortar.dart';

/// Elige nombre y personas, crea el grupo. Devuelve sus datos o null
Future<Map<String, dynamic>?> crearGrupo(BuildContext context) async {
  final r = await abrir<Map<String, dynamic>>(
      context,
      const ElegirPersonas(
          titulo: 'Nuevo grupo', boton: 'Crear grupo', pedirNombre: true));
  if (r == null || !context.mounted) return null;
  try {
    final nombre = r['nombre'] as String;
    final id = await db.rpc('crear_grupo_con', params: {
      'n': nombre,
      'm': r['ids'],
    }) as num;
    return {'id': id.toInt(), 'nombre': nombre, 'foto': null};
  } catch (e) {
    if (context.mounted) avisar(context, textoError(e));
    return null;
  }
}

class ChatGrupo extends StatefulWidget {
  const ChatGrupo(
      {super.key,
      required this.usuario,
      required this.id,
      required this.nombre,
      this.foto});
  final User usuario;
  final int id;
  final String nombre;
  final String? foto;

  @override
  State<ChatGrupo> createState() => _ChatGrupoState();
}

class _ChatGrupoState extends State<ChatGrupo> {
  late String nombre = widget.nombre;
  late String? foto = widget.foto;

  @override
  void initState() {
    super.initState();
    leer();
  }

  @override
  void dispose() {
    leer();
    super.dispose();
  }

  void leer() {
    db.rpc('leer_grupo', params: {'g': widget.id}).then((_) {},
        onError: (_) {});
  }

  Future<void> info() async {
    FocusScope.of(context).unfocus();
    final salio = await abrir<bool>(
        context, InfoGrupo(usuario: widget.usuario, id: widget.id));
    if (!mounted) return;
    if (salio == true) {
      Navigator.pop(context);
      return;
    }
    try {
      final fila = await db
          .from('grupos')
          .select('nombre, foto')
          .eq('id', widget.id)
          .maybeSingle();
      if (fila != null && mounted) {
        setState(() {
          nombre = fila['nombre'] as String;
          foto = fila['foto'] as String?;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra(nombre,
          logo: Avatar(ruta: foto, color: morado, radio: 16),
          acciones: [
            IconButton(
              tooltip: 'Info del grupo',
              onPressed: info,
              icon: const Icon(Icons.groups),
            ),
          ]),
      body: SafeArea(
          child: Conversacion(usuario: widget.usuario, grupo: widget.id)),
    );
  }
}

class InfoGrupo extends StatefulWidget {
  const InfoGrupo({super.key, required this.usuario, required this.id});
  final User usuario;
  final int id;

  @override
  State<InfoGrupo> createState() => _InfoGrupoState();
}

class _InfoGrupoState extends State<InfoGrupo> {
  Map<String, dynamic>? grupo;
  List<Map<String, dynamic>> miembros = [];
  bool cargando = true;
  bool ocupado = false;

  bool get soyAdmin => miembros.any(
      (m) => m['usuario'] == widget.usuario.id && m['rol'] == 'admin');
  bool get soyCreador => grupo?['creador'] == widget.usuario.id;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final g = await db
          .from('grupos')
          .select()
          .eq('id', widget.id)
          .maybeSingle();
      final filas =
          await db.rpc('miembros_grupo', params: {'g': widget.id}) as List;
      if (!mounted) return;
      setState(() {
        grupo = g;
        miembros = [
          for (final f in filas) Map<String, dynamic>.from(f as Map)
        ];
        cargando = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => cargando = false);
        avisar(context, textoError(e));
      }
    }
  }

  Future<void> accion(Future<void> Function() hacer, [String? ok]) async {
    if (ocupado) return;
    setState(() => ocupado = true);
    try {
      await hacer();
      if (ok != null && mounted) avisar(context, ok);
      await cargar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => ocupado = false);
  }

  Future<String?> preguntar(String titulo, String etiqueta,
      {String inicial = '', int largo = 30, bool numero = false}) async {
    final campo = TextEditingController(text: inicial);
    final r = await showDialog<String>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: campo,
          autofocus: true,
          maxLength: largo,
          keyboardType: numero ? TextInputType.number : TextInputType.text,
          decoration: InputDecoration(labelText: etiqueta),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, campo.text.trim()),
              child: const Text('Aceptar')),
        ],
      ),
    );
    campo.dispose();
    return r;
  }

  Future<bool> confirmar(String pregunta) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text(pregunta),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('No')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Sí')),
        ],
      ),
    );
    return r == true;
  }

  Future<void> editarNombre() async {
    final g = grupo!;
    final n = await preguntar('Nombre del grupo', 'Nombre',
        inicial: g['nombre'] as String);
    if (n == null || n.isEmpty) return;
    await accion(() async {
      await db.rpc('grupo_editar', params: {
        'g': widget.id,
        'n': n,
        'd': g['descripcion'],
        'f': null,
        'cambiar_foto': false,
      });
    });
  }

  Future<void> editarDescripcion() async {
    final g = grupo!;
    final d = await preguntar('Descripción', 'De qué trata el grupo',
        inicial: g['descripcion'] as String, largo: 120);
    if (d == null) return;
    await accion(() async {
      await db.rpc('grupo_editar', params: {
        'g': widget.id,
        'n': g['nombre'],
        'd': d,
        'f': null,
        'cambiar_foto': false,
      });
    });
  }

  Future<void> cambiarFoto() async {
    final g = grupo!;
    try {
      final imagen = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1200,
          maxHeight: 1200,
          imageQuality: 90);
      if (imagen == null || !mounted) return;
      final original = await imagen.readAsBytes();
      if (!mounted) return;
      final recorte = await abrir<Uint8List>(
          context,
          Recortar(
              bytes: original, proporcion: 1, redondo: true, anchoFinal: 512));
      if (recorte == null) return;
      await accion(() async {
        final ruta = '${widget.usuario.id}/'
            'grupo${DateTime.now().millisecondsSinceEpoch}.${esJpeg(recorte) ? 'jpg' : 'png'}';
        await db.storage.from('fotos').uploadBinary(ruta, recorte,
            fileOptions: FileOptions(
                contentType: esJpeg(recorte) ? 'image/jpeg' : 'image/png',
                cacheControl: '31536000'));
        await subirMini(ruta, recorte);
        await db.rpc('grupo_editar', params: {
          'g': widget.id,
          'n': g['nombre'],
          'd': g['descripcion'],
          'f': ruta,
          'cambiar_foto': true,
        });
      });
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> agregar() async {
    final r = await abrir<Map<String, dynamic>>(context,
        ElegirPersonas(
            titulo: 'Agregar al grupo',
            boton: 'Agregar',
            excluir: {for (final m in miembros) m['usuario'] as String}));
    final ids = (r?['ids'] as List?)?.cast<String>() ?? [];
    if (ids.isEmpty) return;
    await accion(() async {
      var bien = 0;
      String? error;
      for (final u in ids) {
        try {
          await db.rpc('grupo_agregar_usuario',
              params: {'g': widget.id, 'u': u});
          bien++;
        } catch (e) {
          error = textoError(e);
        }
      }
      if (mounted) {
        avisar(context,
            error == null ? 'Agregaste $bien' : '$bien agregados. $error');
      }
    });
  }

  Future<void> opcionesMiembro(Map<String, dynamic> m) async {
    final id = m['usuario'] as String;
    final esAdmin = m['rol'] == 'admin';
    final nombre = m['nombre'] as String;
    final eleccion = await showModalBottomSheet<String>(
      context: context,
      builder: (hoja) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.person),
              title: const Text('Ver perfil'),
              onTap: () => Navigator.pop(hoja, 'perfil')),
          if (soyAdmin && id != widget.usuario.id) ...[
            if (id != grupo?['creador'])
              ListTile(
                  leading: Icon(esAdmin ? Icons.remove_moderator : Icons.shield),
                  title: Text(esAdmin ? 'Quitar admin' : 'Hacer admin'),
                  onTap: () => Navigator.pop(hoja, 'rol')),
            ListTile(
                leading: const Icon(Icons.person_remove),
                title: Text('Quitar a $nombre del grupo'),
                onTap: () => Navigator.pop(hoja, 'quitar')),
          ],
        ]),
      ),
    );
    if (eleccion == null || !mounted) return;
    if (eleccion == 'perfil') {
      await abrir<void>(
          context, VerPerfil(id: id, usuario: widget.usuario));
    } else if (eleccion == 'rol') {
      await accion(() async {
        await db.rpc('grupo_rol',
            params: {'g': widget.id, 'u': id, 'es_admin': !esAdmin});
      });
    } else if (eleccion == 'quitar') {
      if (await confirmar('¿Quitar a $nombre?')) {
        await accion(() async {
          await db.rpc('grupo_quitar', params: {'g': widget.id, 'u': id});
        });
      }
    }
  }

  Future<void> salir() async {
    if (!await confirmar('¿Salir del grupo?')) return;
    try {
      await db.rpc('salir_grupo', params: {'g': widget.id});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> borrar() async {
    if (!await confirmar('¿Borrar el grupo para todos?')) return;
    try {
      await db.rpc('borrar_grupo', params: {'g': widget.id});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = grupo;
    return Scaffold(
      appBar: barra('Info del grupo'),
      body: cargando
          ? const Center(child: CircularProgressIndicator())
          : g == null
              ? const Center(child: Text('Ya no estás en este grupo'))
              : ListView(padding: const EdgeInsets.all(20), children: [
                  if (ocupado) const LinearProgressIndicator(),
                  Center(
                    child: GestureDetector(
                      onTap: soyAdmin ? cambiarFoto : null,
                      child: Avatar(
                          ruta: g['foto'] as String?,
                          color: morado,
                          radio: 52),
                    ),
                  ),
                  if (soyAdmin)
                    TextButton.icon(
                        onPressed: cambiarFoto,
                        icon: const Icon(Icons.photo_camera),
                        label: const Text('Foto del grupo')),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(g['nombre'] as String,
                        textAlign: TextAlign.center, style: titulo(26)),
                    onTap: soyAdmin ? editarNombre : null,
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        (g['descripcion'] as String).isEmpty
                            ? (soyAdmin ? 'Toca para poner descripción' : '')
                            : g['descripcion'] as String,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: gris)),
                    onTap: soyAdmin ? editarDescripcion : null,
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Text('${miembros.length} personas', style: titulo(19)),
                    const Spacer(),
                    if (soyAdmin)
                      TextButton.icon(
                          onPressed: ocupado ? null : agregar,
                          icon: const Icon(Icons.person_add),
                          label: const Text('Agregar')),
                  ]),
                  const Separador(),
                  for (final m in miembros)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => opcionesMiembro(m),
                      leading: Avatar(
                          ruta: m['foto'] as String?,
                          color: colorDe(m['color'] as num),
                          radio: 20),
                      title: Text(m['nombre'] as String,
                          style: TextStyle(
                              color: colorDe(m['color'] as num),
                              fontWeight: FontWeight.bold)),
                      subtitle: Text('ID ${m['codigo']}',
                          style: TextStyle(color: gris, fontSize: 12)),
                      trailing: m['rol'] == 'admin'
                          ? Chip(
                              label: Text(
                                  m['usuario'] == g['creador']
                                      ? 'Creador'
                                      : 'Admin',
                                  style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact)
                          : null,
                    ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: salir,
                    icon: const Icon(Icons.logout),
                    label: const Text('Salir del grupo'),
                  ),
                  if (soyCreador)
                    TextButton.icon(
                      onPressed: borrar,
                      icon: const Icon(Icons.delete_forever,
                          color: Color(0xFFFF8095)),
                      label: const Text('Borrar grupo',
                          style: TextStyle(color: Color(0xFFFF8095))),
                    ),
                ]),
    );
  }
}

/// Para copiar el ID desde cualquier parte
Future<void> copiarId(BuildContext context, String id) async {
  await Clipboard.setData(ClipboardData(text: id));
  if (context.mounted) avisar(context, 'ID copiado');
}

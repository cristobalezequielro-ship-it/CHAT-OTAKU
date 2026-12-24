import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import 'archivos.dart';
import 'estilo.dart';
import 'main.dart';

class Diario extends StatefulWidget {
  const Diario({super.key, required this.miId});
  final String miId;

  @override
  State<Diario> createState() => _DiarioState();
}

class _DiarioState extends State<Diario> {
  final clave = TextEditingController();
  final nota = TextEditingController();
  bool? tieneClave;
  bool abierto = false;
  bool ocupado = false;
  bool fallo = false;
  bool compartido = false;
  List<Map<String, dynamic>> entradas = [];

  @override
  void initState() {
    super.initState();
    revisar();
  }

  @override
  void dispose() {
    // Al salir del diario se vuelve a cerrar
    db.rpc('cerrar_diario').then((_) {}, onError: (_) {});
    clave.dispose();
    nota.dispose();
    super.dispose();
  }

  Future<void> revisar() async {
    try {
      final respuesta = await db.rpc('diario_tiene_clave');
      if (mounted) {
        setState(() {
          tieneClave = respuesta == true;
          fallo = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => fallo = true);
    }
  }

  Future<void> hacer(Future<void> Function() accion) async {
    if (ocupado) return;
    setState(() => ocupado = true);
    try {
      await accion();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> entrar() => hacer(() async {
        if (clave.text.length != 4) {
          avisar(context, 'La contraseña son 4 números');
          return;
        }
        if (tieneClave == false) {
          await db.rpc('crear_clave_diario', params: {'c': clave.text});
          tieneClave = true;
        }
        final respuesta =
            await db.rpc('abrir_diario', params: {'c': clave.text});
        if (respuesta == 'ok') {
          clave.clear();
          abierto = true;
          db.rpc('cancelar_reinicio_diario').then((_) {}, onError: (_) {});
          compartido = await db.rpc('diario_compartido') == true;
          await cargar();
        } else if (mounted) {
          avisar(
              context,
              respuesta == 'espera'
                  ? 'Demasiados intentos. Espera 5 minutos'
                  : 'Contraseña incorrecta');
        }
      });

  String _fecha(DateTime f) {
    final l = f.toLocal();
    String d(int n) => n.toString().padLeft(2, '0');
    return '${d(l.day)}/${d(l.month)} a las ${d(l.hour)}:${d(l.minute)}';
  }

  /// La contraseña está cifrada y no se puede ver: se pide un reinicio de 15 min
  Future<void> olvide() async {
    DateTime? cuando;
    try {
      final r = await db.rpc('diario_reinicio');
      cuando = r == null ? null : DateTime.parse('$r');
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
      return;
    }
    if (!mounted) return;
    Future<void> aviso(String titulo, String texto,
        {String si = 'Aceptar', Future<void> Function()? alSi}) async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogo) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogo, false),
                child: const Text('Cerrar')),
            if (alSi != null)
              TextButton(
                  onPressed: () => Navigator.pop(dialogo, true),
                  child: Text(si)),
          ],
        ),
      );
      if (ok == true && alSi != null) await alSi();
    }

    if (cuando == null) {
      await aviso('¿Olvidaste tu contraseña?',
          'Tu contraseña está cifrada y nadie puede verla, ni yo. Puedes pedir reiniciarla: tendrás que esperar 15 minutos y luego crear una nueva. Tus notas NO se borran.',
          si: 'Pedir reinicio', alSi: () => hacer(() async {
        final r = await db.rpc('pedir_reinicio_diario');
        if (mounted && r != null) {
          avisar(context,
              'Listo. Podrás crear otra el ${_fecha(DateTime.parse('$r'))}');
        }
      }));
    } else if (cuando.isAfter(DateTime.now())) {
      await aviso('Reinicio pedido',
          'Podrás crear tu nueva contraseña el ${_fecha(cuando)}. Si te acuerdas antes, escríbela y se cancela solo, o cancélalo aquí.',
          si: 'Cancelar reinicio', alSi: () => hacer(() async {
        await db.rpc('cancelar_reinicio_diario');
      }));
    } else {
      var valor = '';
      final nueva = await showDialog<String>(
        context: context,
        builder: (dialogo) => AlertDialog(
          title: const Text('Crea tu nueva contraseña'),
          content: CampoPin(
              alCambiar: (v) => valor = v,
              alEnviar: () => Navigator.pop(dialogo, valor)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogo),
                child: const Text('Cancelar')),
            TextButton(
                onPressed: () => Navigator.pop(dialogo, valor),
                child: const Text('Guardar')),
          ],
        ),
      );
      if (nueva == null) return;
      await hacer(() async {
        await db.rpc('reiniciar_clave_diario', params: {'c': nueva});
        if (mounted) avisar(context, 'Listo, ya puedes abrir tu diario con la nueva');
      });
    }
  }

  Future<void> cargar() async {
    final filas =
        await db.from('diario').select().order('id', ascending: false);
    if (mounted) setState(() => entradas = filas);
  }

  Future<void> cerrar() => hacer(() async {
        await db.rpc('cerrar_diario');
        abierto = false;
        entradas = [];
      });

  Future<void> guardarNota() => hacer(() async {
        if (nota.text.trim().isEmpty) return;
        await db.from('diario').insert({'nota': nota.text.trim()});
        nota.clear();
        await cargar();
      });

  Future<void> subir(bool video) => hacer(() async {
        final selector = ImagePicker();
        final archivo = video
            ? await selector.pickVideo(
                source: ImageSource.gallery,
                maxDuration: const Duration(seconds: 60))
            : await selector.pickImage(
                source: ImageSource.gallery,
                maxWidth: 1280,
                maxHeight: 1280,
                imageQuality: 80);
        if (archivo == null) return;
        if (await archivo.length() > 8 * 1024 * 1024) {
          throw 'El archivo pesa más de 8 MB';
        }
        final nombre = archivo.path.toLowerCase();
        var extension = video ? 'mp4' : 'jpg';
        var clase = video ? 'video/mp4' : 'image/jpeg';
        if (nombre.endsWith('.png')) {
          extension = 'png';
          clase = 'image/png';
        } else if (nombre.endsWith('.mov')) {
          extension = 'mov';
          clase = 'video/quicktime';
        } else if (nombre.endsWith('.webm')) {
          extension = 'webm';
          clase = 'video/webm';
        }
        final ruta =
            '${widget.miId}/${DateTime.now().millisecondsSinceEpoch}.$extension';
        final bodega = db.storage.from('diario');
        await bodega.uploadBinary(ruta, await archivo.readAsBytes(),
            fileOptions: FileOptions(contentType: clase));
        try {
          await db.from('diario').insert({
            'nota': nota.text.trim(),
            'tipo': video ? 'video' : 'foto',
            'archivo': ruta,
          });
        } catch (e) {
          await bodega.remove([ruta]);
          rethrow;
        }
        nota.clear();
        await cargar();
      });

  Future<void> borrar(Map<String, dynamic> entrada) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('¿Borrar para siempre?'),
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
    await hacer(() async {
      final ruta = entrada['archivo'] as String?;
      if (ruta != null) await db.storage.from('diario').remove([ruta]);
      await db.from('diario').delete().eq('id', entrada['id'] as int);
      await cargar();
    });
  }

  Future<void> verArchivo(Map<String, dynamic> entrada) => hacer(() async {
        final direccion = await db.storage
            .from('diario')
            .createSignedUrl(entrada['archivo'] as String, 600);
        if (!mounted) return;
        abrir<void>(context,
            Visor(direccion: direccion, video: entrada['tipo'] == 'video'));
      });

  Widget candado() {
    final nueva = tieneClave == false;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(children: [
          const LogoTribal(lado: 170),
          const SizedBox(height: 16),
          Text(
              nueva
                  ? 'Crea tu contraseña de 4 números'
                  : 'Tu diario está cerrado',
              textAlign: TextAlign.center,
              style: titulo(20)),
          const SizedBox(height: 16),
          TextField(
            controller: clave,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, letterSpacing: 16),
            onSubmitted: (_) => entrar(),
            decoration: const InputDecoration(
                counterText: '', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Boton(nueva ? 'Crear' : 'Abrir', ocupado ? null : entrar,
              icono: Icons.lock_open),
          if (!nueva)
            TextButton(
                onPressed: ocupado ? null : olvide,
                child: const Text('Olvidé mi contraseña')),
        ]),
      ),
    );
  }

  Future<void> compartir(bool si) => hacer(() async {
        await db.rpc('compartir_diario', params: {'si': si});
        compartido = si;
      });

  Future<void> cambiarClave() async {
    final nueva = await showDialog<String>(
      context: context,
      builder: (dialogo) {
        var valor = '';
        return AlertDialog(
          title: const Text('Nueva contraseña'),
          content: CampoPin(
              alCambiar: (v) => valor = v,
              alEnviar: () => Navigator.pop(dialogo, valor)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogo),
                child: const Text('Cancelar')),
            TextButton(
                onPressed: () => Navigator.pop(dialogo, valor),
                child: const Text('Cambiar')),
          ],
        );
      },
    );
    if (nueva == null) return;
    await hacer(() async {
      await db.rpc('cambiar_clave_diario', params: {'c': nueva});
      if (mounted) avisar(context, 'Contraseña cambiada');
    });
  }

  static const maxPublicaciones = 8;

  String fechaBonita(String iso) {
    final f = DateTime.parse(iso).toLocal();
    const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    final hora = '${f.hour.toString().padLeft(2, '0')}:${f.minute.toString().padLeft(2, '0')}';
    return '${f.day} ${meses[f.month - 1]} ${f.year} · $hora';
  }

  Widget tarjetaEntrada(Map<String, dynamic> e) {
    final tipo = e['tipo'] as String;
    final nota = e['nota'] as String;
    final tieneArchivo = e['archivo'] != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: tema.carta,
        borderRadius: BorderRadius.circular(18),
        border: Border(left: BorderSide(color: morado, width: 4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (tieneArchivo)
          GestureDetector(
            onTap: () => verArchivo(e),
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(18), topLeft: Radius.circular(4)),
              child: SizedBox(
                height: 190,
                width: double.infinity,
                child: Stack(fit: StackFit.expand, children: [
                  Miniatura(
                      key: ValueKey(e['archivo']),
                      bucket: 'diario',
                      ruta: e['archivo'] as String,
                      video: tipo == 'video'),
                  if (tipo == 'video')
                    const Center(
                        child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 54)),
                ]),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(fechaBonita(e['creado'] as String),
                    style: TextStyle(color: morado, fontSize: 12, fontWeight: FontWeight.bold)),
                if (nota.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(nota, style: TextStyle(color: plata, fontSize: 15)),
                ],
              ]),
            ),
            IconButton(
                onPressed: () => borrar(e),
                icon: Icon(Icons.delete_outline, color: gris)),
          ]),
        ),
      ]),
    );
  }

  Widget paginas() {
    final lleno = entradas.length >= maxPublicaciones;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
              colors: [morado.withOpacity(0.4), tema.carta],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.auto_stories),
            const SizedBox(width: 8),
            Text('Mi diario', style: titulo(20)),
            const Spacer(),
            Text('${entradas.length} de $maxPublicaciones',
                style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
                value: entradas.length / maxPublicaciones, minHeight: 8),
          ),
          const SizedBox(height: 6),
          Text(
              lleno
                  ? 'Llegaste al máximo. Borra una publicación para escribir otra.'
                  : 'Máximo $maxPublicaciones publicaciones (hasta 2 videos) para cuidar el espacio.',
              style: TextStyle(color: gris, fontSize: 12)),
        ]),
      ),
      const SizedBox(height: 10),
      Card(
        color: tema.carta,
        child: Column(children: [
          SwitchListTile(
            title: const Text('Compartir con quien sepa mi contraseña'),
            subtitle: Text(
                compartido
                    ? 'En tu perfil aparece "Ver su diario"'
                    : 'Ahora solo tú puedes verlo',
                style: TextStyle(color: gris, fontSize: 12)),
            value: compartido,
            onChanged: ocupado ? null : compartir,
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.password),
            title: const Text('Cambiar contraseña'),
            onTap: ocupado ? null : cambiarClave,
          ),
        ]),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: nota,
        maxLength: 2000,
        minLines: 2,
        maxLines: 6,
        enabled: !lleno,
        decoration: InputDecoration(
            hintText: lleno ? 'Diario lleno' : '¿Qué pasó hoy?',
            filled: true,
            fillColor: tema.carta,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
      ),
      Row(children: [
        IconButton(
            tooltip: 'Subir foto',
            onPressed: ocupado || lleno ? null : () => subir(false),
            icon: const Icon(Icons.photo)),
        IconButton(
            tooltip: 'Subir video (máximo 2)',
            onPressed: ocupado || lleno ? null : () => subir(true),
            icon: const Icon(Icons.videocam)),
        const Spacer(),
        FilledButton.icon(
            onPressed: ocupado || lleno ? null : guardarNota,
            icon: const Icon(Icons.save),
            label: const Text('Guardar')),
      ]),
      if (ocupado) const LinearProgressIndicator(),
      const SizedBox(height: 8),
      if (entradas.isEmpty)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Todavía no escribes nada. Este espacio es solo tuyo.',
              textAlign: TextAlign.center, style: TextStyle(color: gris)),
        ),
      for (final e in entradas) tarjetaEntrada(e),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    Widget cuerpo;
    if (fallo) {
      cuerpo = Center(
          child: TextButton(
              onPressed: revisar,
              child: const Text('No se pudo cargar. Reintentar')));
    } else if (tieneClave == null) {
      cuerpo = const Center(child: CircularProgressIndicator());
    } else {
      cuerpo = abierto ? paginas() : candado();
    }
    return Scaffold(
      appBar: barra('Mi diario', acciones: [
        if (abierto)
          IconButton(
              tooltip: 'Cerrar diario',
              onPressed: cerrar,
              icon: const Icon(Icons.lock)),
      ]),
      body: cuerpo,
    );
  }
}

class Visor extends StatefulWidget {
  const Visor({super.key, required this.direccion, required this.video});
  final String direccion;
  final bool video;

  @override
  State<Visor> createState() => _VisorState();
}

class _VisorState extends State<Visor> {
  VideoPlayerController? control;
  bool fallo = false;

  @override
  void initState() {
    super.initState();
    if (widget.video) preparar();
  }

  Future<void> preparar() async {
    final nuevo =
        VideoPlayerController.networkUrl(Uri.parse(widget.direccion));
    control = nuevo;
    try {
      await nuevo.initialize();
      await nuevo.play();
    } catch (e) {
      fallo = true;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    control?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = control;
    Widget cuerpo;
    if (!widget.video) {
      cuerpo = InteractiveViewer(child: Image.network(widget.direccion));
    } else if (fallo) {
      cuerpo = const Text('No se pudo reproducir el video');
    } else if (c == null || !c.value.isInitialized) {
      cuerpo = const CircularProgressIndicator();
    } else {
      cuerpo = GestureDetector(
        onTap: () =>
            setState(() => c.value.isPlaying ? c.pause() : c.play()),
        child:
            AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
      );
    }
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: Center(child: cuerpo),
    );
  }
}

class CampoPin extends StatelessWidget {
  const CampoPin(
      {super.key, this.control, this.alCambiar, required this.alEnviar});
  final TextEditingController? control;
  final void Function(String)? alCambiar;
  final VoidCallback alEnviar;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: control,
      obscureText: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 4,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 28, letterSpacing: 16),
      onChanged: alCambiar,
      onSubmitted: (_) => alEnviar(),
      decoration: const InputDecoration(
          counterText: '', border: OutlineInputBorder()),
    );
  }
}

/// El diario de otra persona, solo para leer, si sabes su contraseña
class DiarioAjeno extends StatefulWidget {
  const DiarioAjeno({super.key, required this.dueno, required this.nombre});
  final String dueno;
  final String nombre;

  @override
  State<DiarioAjeno> createState() => _DiarioAjenoState();
}

class _DiarioAjenoState extends State<DiarioAjeno> {
  final clave = TextEditingController();
  List<Map<String, dynamic>>? entradas;
  bool ocupado = false;

  @override
  void dispose() {
    clave.dispose();
    super.dispose();
  }

  Future<void> entrar() async {
    if (ocupado || clave.text.length != 4) return;
    setState(() => ocupado = true);
    try {
      final respuesta = await db.rpc('abrir_diario_de',
          params: {'u': widget.dueno, 'c': clave.text});
      clave.clear();
      if (respuesta == 'ok') {
        final filas = await db
            .rpc('leer_diario_de', params: {'u': widget.dueno}) as List;
        entradas = [
          for (final f in filas) Map<String, dynamic>.from(f as Map)
        ];
      } else if (mounted) {
        avisar(
            context,
            respuesta == 'mal'
                ? 'Contraseña incorrecta'
                : respuesta == 'espera'
                    ? 'Demasiados intentos. Prueba más tarde'
                    : respuesta == 'perfil'
                        ? 'Primero guarda tu perfil'
                        : 'Este diario no está disponible');
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> ver(Map<String, dynamic> e) async {
    try {
      final direccion = await db.storage
          .from('diario')
          .createSignedUrl(e['archivo'] as String, 600);
      if (!mounted) return;
      abrir<void>(
          context, Visor(direccion: direccion, video: e['tipo'] == 'video'));
    } catch (error) {
      if (mounted) avisar(context, 'No se pudo abrir');
    }
  }

  Future<void> reportar() async {
    final motivo = await showDialog<String>(
      context: context,
      builder: (dialogo) => SimpleDialog(
        title: const Text('¿Por qué reportas este diario?'),
        children: [
          for (final m in const [
            'Contenido sexual o porno',
            'Abuso infantil o zoofilia',
            'Acoso'
          ])
            SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogo, m), child: Text(m)),
        ],
      ),
    );
    if (motivo == null) return;
    try {
      await db
          .from('reportes_perfil')
          .insert({'reportado': widget.dueno, 'motivo': motivo});
      if (!mounted) return;
      avisar(context, 'Reporte enviado');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final filas = entradas;
    return Scaffold(
      appBar: barra('Diario de ${widget.nombre}', acciones: [
        IconButton(
            tooltip: 'Reportar',
            onPressed: reportar,
            icon: const Icon(Icons.flag)),
      ]),
      body: filas == null
          ? ListView(padding: const EdgeInsets.all(32), children: [
              const Center(child: LogoTribal(lado: 150)),
              Text('Escribe su contraseña de 4 números',
                  textAlign: TextAlign.center, style: titulo(18)),
              const SizedBox(height: 16),
              CampoPin(control: clave, alEnviar: entrar),
              const SizedBox(height: 16),
              Boton('Abrir', ocupado ? null : entrar, icono: Icons.lock_open),
              const SizedBox(height: 12),
              Text('Le llegará una notificación de que lo abriste.',
                  textAlign: TextAlign.center, style: TextStyle(color: gris)),
            ])
          : filas.isEmpty
              ? Center(
                  child: Text('Todavía no ha escrito nada',
                      style: TextStyle(color: gris)))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  for (final e in filas)
                    Card(
                      color: tema.carta,
                      child: ListTile(
                        leading: Icon(
                            e['tipo'] == 'video'
                                ? Icons.play_circle
                                : e['tipo'] == 'foto'
                                    ? Icons.image
                                    : Icons.notes,
                            color: morado),
                        title: Text((e['nota'] as String).isEmpty
                            ? (e['tipo'] == 'video' ? 'Video' : 'Foto')
                            : e['nota'] as String),
                        subtitle: Text(MaterialLocalizations.of(context)
                            .formatMediumDate(
                                DateTime.parse(e['creado'] as String)
                                    .toLocal())),
                        onTap: e['archivo'] == null ? null : () => ver(e),
                      ),
                    ),
                ]),
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'admin_usuarios.dart';
import 'archivos.dart';
import 'diario.dart';
import 'estilo.dart';
import 'main.dart';

String fechaCorta(String? iso) {
  if (iso == null) return '';
  if (iso.startsWith('infinity')) return 'para siempre';
  final f = DateTime.parse(iso).toLocal();
  final minutos = f.minute.toString().padLeft(2, '0');
  return '${f.day}/${f.month} ${f.hour}:$minutos';
}

/// Lo que ve solo quien tiene admin = true (y tres pestañas extra solo para el mega admin)
class PanelAdmin extends StatefulWidget {
  const PanelAdmin({super.key});

  @override
  State<PanelAdmin> createState() => _PanelAdminState();
}

class _PanelAdminState extends State<PanelAdmin> {
  bool? mega;

  @override
  void initState() {
    super.initState();
    cargarMega();
  }

  Future<void> cargarMega() async {
    bool v = false;
    try {
      v = (await db.rpc('soy_mega')) == true;
    } catch (_) {}
    if (mounted) setState(() => mega = v);
  }

  @override
  Widget build(BuildContext context) {
    final esMega = mega;
    if (esMega == null) {
      return Scaffold(
          appBar: barra('Admin'),
          body: const Center(child: CircularProgressIndicator()));
    }
    return DefaultTabController(
      length: esMega ? 9 : 6,
      child: Scaffold(
        appBar: barra('Admin',
            abajo: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: morado,
              tabs: [
                const Tab(text: 'Pendientes'),
                const Tab(text: 'Alertas'),
                const Tab(text: 'Reportes'),
                const Tab(text: 'Suspendidos'),
                const Tab(text: 'Sugerencias'),
                const Tab(text: 'Usuarios'),
                if (esMega) const Tab(text: 'En línea'),
                if (esMega) const Tab(text: 'Admins'),
                if (esMega) const Tab(text: 'Registro'),
              ],
            )),
        body: TabBarView(children: [
          const _Pendientes(),
          const _Alertas(),
          const _Reportes(),
          const _Suspendidos(),
          const _Sugerencias(),
          PestanaUsuarios(mega: esMega),
          if (esMega) const _EnLinea(),
          if (esMega) const _Admins(),
          if (esMega) const _Registro(),
        ]),
      ),
    );
  }
}

/// Lista que se llena con una función del servidor
class _Lista extends StatefulWidget {
  const _Lista(
      {super.key,
      required this.rpc,
      required this.vacio,
      required this.fila,
      this.alCargar,
      this.arriba,
      this.params,
      this.encabezado});
  final String rpc;
  final String vacio;
  final Widget Function(BuildContext, Map<String, dynamic>, Future<void> Function())
      fila;
  final Future<void> Function()? alCargar;
  final Widget? arriba;
  final Map<String, dynamic>? params;
  final Widget Function(List<Map<String, dynamic>>)? encabezado;

  @override
  State<_Lista> createState() => _ListaState();
}

class _ListaState extends State<_Lista> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? datos;
  bool fallo = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final filas = await db.rpc(widget.rpc, params: widget.params) as List;
      if (!mounted) return;
      setState(() {
        datos = [for (final f in filas) Map<String, dynamic>.from(f as Map)];
        fallo = false;
      });
      await widget.alCargar?.call();
    } catch (e) {
      if (mounted) setState(() => fallo = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final filas = datos;
    if (filas == null) {
      return Center(
        child: fallo
            ? TextButton(
                onPressed: cargar,
                child: const Text('No se pudo cargar. Reintentar'))
            : const CircularProgressIndicator(),
      );
    }
    return RefreshIndicator(
      onRefresh: cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          if (widget.arriba != null) widget.arriba!,
          if (widget.encabezado != null) widget.encabezado!(filas),
          if (filas.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(widget.vacio,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: gris)),
            ),
          for (final f in filas) widget.fila(context, f, cargar),
        ],
      ),
    );
  }
}

Future<void> _actualizarConteo() => revisarAdmin();

class _Pendientes extends StatelessWidget {
  const _Pendientes();

  Future<void> decidir(BuildContext context, Map<String, dynamic> f, bool ok,
      Future<void> Function() recargar) async {
    try {
      await db.rpc('admin_decidir', params: {
        'clase': f['clase'],
        'i': f['id'],
        'ok': ok,
      });
      await recargar();
      await _actualizarConteo();
    } catch (e) {
      if (context.mounted) avisar(context, textoError(e));
    }
  }

  Future<void> ver(BuildContext context, Map<String, dynamic> f) async {
    try {
      final direccion = await urlFirmada(f['clase'] == 'general' ? 'general' : 'medios', f['ruta'] as String);
      if (context.mounted) {
        abrir<void>(
            context, Visor(direccion: direccion, video: f['tipo'] == 'video'));
      }
    } catch (e) {
      if (context.mounted) avisar(context, 'No se pudo abrir');
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Lista(
      rpc: 'admin_pendientes',
      vacio: 'No hay nada pendiente',
      fila: (context, f, recargar) {
        final sticker = f['clase'] == 'sticker';
        return Card(
          color: tema.carta,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              GestureDetector(
                onTap: sticker ? null : () => ver(context, f),
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: sticker
                        ? Image(
                            image: CachedNetworkImageProvider(db.storage
                                .from('stickers')
                                .getPublicUrl(f['ruta'] as String)),
                            fit: BoxFit.contain)
                        : Miniatura(
                            key: ValueKey(f['ruta']),
                            bucket: f['clase'] == 'general' ? 'general' : 'medios',
                            ruta: f['ruta'] as String,
                            video: f['tipo'] == 'video'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${sticker ? 'Sticker' : f['tipo']} de ${f['nombre']}',
                        style: TextStyle(
                            color: plata, fontWeight: FontWeight.bold)),
                    Text('ID ${f['codigo']} · ${fechaCorta(f['creado'] as String?)}',
                        style: TextStyle(color: gris, fontSize: 12)),
                    const SizedBox(height: 6),
                    Row(children: [
                      FilledButton(
                          onPressed: () => decidir(context, f, true, recargar),
                          child: const Text('Aprobar')),
                      const SizedBox(width: 8),
                      OutlinedButton(
                          onPressed: () => decidir(context, f, false, recargar),
                          child: const Text('Borrar')),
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

class _Alertas extends StatelessWidget {
  const _Alertas();

  @override
  Widget build(BuildContext context) {
    return _Lista(
      rpc: 'admin_alertas',
      vacio: 'Sin alertas. Aquí sale quien reciba un strike automático '
          '(10 personas lo reportan o bloquean en 10 minutos).',
      alCargar: () async {
        await db.rpc('admin_visto');
        await _actualizarConteo();
      },
      fila: (context, f, recargar) => Card(
        color: tema.carta,
        child: ListTile(
          leading: Icon(Icons.warning_amber_rounded,
              color: f['visto'] == true ? gris : const Color(0xFFFFB84D)),
          title: Text('${f['nombre'] ?? 'Cuenta borrada'}  ·  ID ${f['codigo'] ?? '-'}',
              style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
          subtitle: Text(
              '${f['motivo']}\n${fechaCorta(f['creado'] as String?)} · '
              'strikes: ${f['strikes']}'
              '${f['hasta'] != null ? '\nSuspendido hasta ${fechaCorta(f['hasta'] as String?)}' : ''}',
              style: TextStyle(color: gris, fontSize: 12)),
          isThreeLine: true,
        ),
      ),
    );
  }
}

class _Reportes extends StatefulWidget {
  const _Reportes();

  @override
  State<_Reportes> createState() => _ReportesState();
}

class _ReportesState extends State<_Reportes> {
  bool pendientes = true;
  int vez = 0;

  Future<void> hacer(Future<dynamic> Function() f, [String? ok]) async {
    try {
      final r = await f();
      if (!mounted) return;
      if (r is String) {
        avisar(context, r);
      } else if (ok != null) {
        avisar(context, ok);
      }
      setState(() => vez++);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> marcar(Map<String, dynamic> f, String accion) =>
      db.rpc('admin_reporte_revisado',
          params: {'t': f['tabla'], 'i': f['id'], 'a': accion});

  Future<void> suspender(Map<String, dynamic> f) async {
    final horas = TextEditingController(text: '1');
    final motivo = TextEditingController(text: '${f['motivo']}');
    final seguir = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text('Suspender a ${f['nombre']}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: horas,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Horas (admins: máx. 1; mega admin: 0 = para siempre)')),
          TextField(
              controller: motivo,
              decoration: const InputDecoration(labelText: 'Motivo')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Suspender')),
        ],
      ),
    );
    final h = int.tryParse(horas.text) ?? 1;
    final m = motivo.text;
    horas.dispose();
    motivo.dispose();
    if (seguir != true) return;
    await hacer(() async {
      await db.rpc('admin_suspender',
          params: {'c': f['codigo'], 'horas': h, 'm': m});
      await marcar(f, 'suspendido');
      return '${f['nombre']} suspendido';
    });
  }

  Future<void> advertir(Map<String, dynamic> f) async {
    final motivo = TextEditingController(text: '${f['motivo']}');
    final seguir = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text('Advertir a ${f['nombre']}'),
        content: TextField(
            controller: motivo,
            maxLength: 200,
            decoration:
                const InputDecoration(labelText: 'Motivo (lo verá la persona)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Advertir')),
        ],
      ),
    );
    final m = motivo.text;
    motivo.dispose();
    if (seguir != true) return;
    await hacer(() async {
      final r = await db
          .rpc('admin_advertir', params: {'c': f['codigo'], 'm': m}) as String;
      await marcar(f, 'advertido');
      return r;
    });
  }

  Future<void> falso(Map<String, dynamic> f) async {
    final r = await showDialog<String>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Reporte falso'),
        content: Text(
            'Se borra el reporte. Si lo sancionas, ${f['de_nombre']} recibe '
            '1 minuto de suspensión y una advertencia.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, 'no'),
              child: const Text('Solo borrar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, 'si'),
              child: const Text('Borrar y sancionar')),
        ],
      ),
    );
    if (r == null) return;
    await hacer(() => db.rpc('admin_reporte_falso',
        params: {'t': f['tabla'], 'i': f['id'], 'sancionar': r == 'si'}));
  }

  Future<void> borrar(Map<String, dynamic> f) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('¿Borrar este reporte?'),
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
    await hacer(
        () => db.rpc('admin_reporte_borrar',
            params: {'t': f['tabla'], 'i': f['id']}),
        'Reporte borrado');
  }

  Widget tarjeta(Map<String, dynamic> f) {
    final grave = f['motivo'] == 'Abuso infantil o zoofilia' ||
        (f['motivo'] as String).startsWith('Contenido sexual');
    final texto = (f['texto'] as String?) ?? '';
    final falsos = (f['de_falsos'] as int?) ?? 0;
    final revision = f['revision'] as String?;
    final hayReportado = f['codigo'] != null;
    return Card(
      color: tema.carta,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                  color: (grave ? Colors.redAccent : morado).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(20)),
              child: Text('${f['motivo']}',
                  style: TextStyle(
                      color: grave ? Colors.redAccent : plata,
                      fontSize: 12,
                      fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 8),
            Expanded(
                child: Text('${f['clase']}',
                    style: TextStyle(color: gris, fontSize: 12))),
            Text(fechaCorta(f['creado'] as String?),
                style: TextStyle(color: gris, fontSize: 12)),
          ]),
          const SizedBox(height: 8),
          Text('Reportado: ${f['nombre'] ?? '?'} · ID ${f['codigo'] ?? '-'}',
              style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.18),
                borderRadius: BorderRadius.circular(8)),
            child: Text(texto.isEmpty ? '(sin texto)' : texto,
                style: TextStyle(color: gris, fontSize: 13)),
          ),
          if (f['archivo'] != null && f['bucket'] != null) _MediaReporte(f),
          const SizedBox(height: 6),
          Text(
              'Lo reportó: ${f['de_nombre'] ?? '?'} · ID ${f['de_codigo'] ?? '-'}'
              '${falsos > 0 ? '  ·  $falsos reporte${falsos == 1 ? '' : 's'} falso${falsos == 1 ? '' : 's'} antes' : ''}',
              style: TextStyle(
                  color: falsos > 0 ? const Color(0xFFFFB84D) : gris,
                  fontSize: 12)),
          if (revision != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Revisado: $revision',
                  style: const TextStyle(color: Colors.greenAccent, fontSize: 12)),
            ),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 0, children: [
            if (hayReportado)
              FilledButton.tonalIcon(
                  onPressed: () => suspender(f),
                  icon: const Icon(Icons.gavel, size: 16),
                  label: const Text('Suspender')),
            if (hayReportado)
              OutlinedButton.icon(
                  onPressed: () => advertir(f),
                  icon: const Icon(Icons.warning_amber, size: 16),
                  label: const Text('Advertir')),
            if (revision == null)
              TextButton(
                  onPressed: () => hacer(
                      () => marcar(f, 'revisado'), 'Marcado como revisado'),
                  child: const Text('Revisado')),
            TextButton(
                onPressed: () => falso(f), child: const Text('Falso')),
            TextButton(
                onPressed: () => borrar(f), child: const Text('Borrar')),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Lista(
      key: ValueKey('$pendientes-$vez'),
      rpc: 'admin_reportes2',
      params: {'solo_pendientes': pendientes},
      vacio: pendientes ? 'No hay reportes pendientes' : 'Todavía no hay reportes',
      arriba: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          ChoiceChip(
              label: const Text('Pendientes'),
              selected: pendientes,
              onSelected: (_) => setState(() => pendientes = true)),
          const SizedBox(width: 8),
          ChoiceChip(
              label: const Text('Todos'),
              selected: !pendientes,
              onSelected: (_) => setState(() => pendientes = false)),
        ]),
      ),
      fila: (context, f, recargar) => tarjeta(f),
    );
  }
}

class _Suspendidos extends StatefulWidget {
  const _Suspendidos();

  @override
  State<_Suspendidos> createState() => _SuspendidosState();
}

class _SuspendidosState extends State<_Suspendidos> {
  int vez = 0;

  Future<void> advertir() async {
    final id = TextEditingController();
    final motivo = TextEditingController();
    final seguir = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Advertir por ID'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: id,
              keyboardType: TextInputType.number,
              maxLength: 8,
              decoration: const InputDecoration(labelText: 'ID de 8 números')),
          TextField(
              controller: motivo,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Motivo (lo verá la persona)')),
          const Text('3 advertencias en menos de 7 horas = suspensión de 72 horas.',
              style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogo, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(dialogo, true), child: const Text('Advertir')),
        ],
      ),
    );
    final c = id.text;
    final m = motivo.text;
    id.dispose();
    motivo.dispose();
    if (seguir != true) return;
    try {
      final r = await db.rpc('admin_advertir', params: {'c': c, 'm': m}) as String;
      if (mounted) {
        avisar(context, r);
        setState(() => vez++);
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> suspender() async {
    final id = TextEditingController();
    final horas = TextEditingController(text: '24');
    final motivo = TextEditingController();
    final seguir = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Suspender por ID'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: id,
              keyboardType: TextInputType.number,
              maxLength: 8,
              decoration: const InputDecoration(labelText: 'ID de 8 números')),
          TextField(
              controller: horas,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Horas (admins: máximo 1; mega admin: 0 = para siempre)')),
          TextField(
              controller: motivo,
              decoration: const InputDecoration(labelText: 'Motivo')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Suspender')),
        ],
      ),
    );
    final c = id.text;
    final h = int.tryParse(horas.text) ?? 24;
    final m = motivo.text;
    id.dispose();
    horas.dispose();
    motivo.dispose();
    if (seguir != true) return;
    try {
      final nombre = await db.rpc('admin_suspender',
          params: {'c': c, 'horas': h, 'm': m}) as String;
      if (mounted) {
        avisar(context, '$nombre suspendido');
        setState(() => vez++);
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Lista(
      key: ValueKey(vez),
      rpc: 'admin_suspendidos',
      vacio: 'Nadie está suspendido',
      arriba: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(children: [
          Boton('Suspender por ID', suspender, icono: Icons.gavel),
          const SizedBox(height: 8),
          Boton('Advertir por ID', advertir, icono: Icons.warning_amber),
        ]),
      ),
      fila: (context, f, recargar) => Card(
        color: tema.carta,
        child: ListTile(
          title: Text('${f['nombre'] ?? '?'}  ·  ID ${f['codigo'] ?? '-'}',
              style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
          subtitle: Text(
              '${f['motivo']}\nHasta: ${fechaCorta(f['hasta'] as String?)}',
              style: TextStyle(color: gris, fontSize: 12)),
          isThreeLine: true,
          trailing: TextButton(
            onPressed: () async {
              try {
                await db.rpc('admin_levantar', params: {'u': f['usuario']});
                await recargar();
              } catch (e) {
                if (context.mounted) avisar(context, textoError(e));
              }
            },
            child: const Text('Levantar'),
          ),
        ),
      ),
    );
  }
}

class _Sugerencias extends StatelessWidget {
  const _Sugerencias();

  @override
  Widget build(BuildContext context) {
    return _Lista(
      rpc: 'admin_sugerencias',
      vacio: 'Todavía no hay sugerencias ni bugs',
      fila: (context, f, recargar) {
        final bug = f['tipo'] == 'bug';
        final estado = f['estado'] as String;
        return Card(
          color: tema.carta,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(bug ? Icons.bug_report : Icons.lightbulb,
                    size: 18, color: bug ? Colors.redAccent : morado),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      '${f['nombre'] ?? 'Alguien'} · ID ${f['codigo'] ?? '?'} · v${f['version']}',
                      style: TextStyle(color: gris, fontSize: 12)),
                ),
                Text(estado, style: TextStyle(color: gris, fontSize: 12)),
              ]),
              const SizedBox(height: 6),
              Text(f['texto'] as String),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (estado == 'nueva')
                  TextButton(
                      onPressed: () async {
                        await db.rpc('admin_sugerencia_estado',
                            params: {'i': f['id'], 'e': 'vista'});
                        await recargar();
                      },
                      child: const Text('Vista')),
                if (estado != 'resuelta')
                  TextButton(
                      onPressed: () async {
                        await db.rpc('admin_sugerencia_estado',
                            params: {'i': f['id'], 'e': 'resuelta'});
                        await recargar();
                      },
                      child: const Text('Resuelta')),
              ]),
            ]),
          ),
        );
      },
    );
  }
}


String _hace(String? iso) {
  if (iso == null) return '';
  final d = DateTime.now().difference(DateTime.parse(iso).toLocal());
  if (d.inSeconds < 60) return 'hace ${d.inSeconds < 0 ? 0 : d.inSeconds} s';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  return 'hace ${d.inHours} h';
}

/// Solo mega admin: quién está conectado ahora mismo, sin importar su modo
class _EnLinea extends StatelessWidget {
  const _EnLinea();

  @override
  Widget build(BuildContext context) {
    return _Lista(
      rpc: 'mega_en_linea',
      vacio: 'Nadie en línea ahora mismo (desliza hacia abajo para actualizar)',
      encabezado: (filas) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
            '${filas.length} en línea · ves también a quien está en '
            '"no molestar", "durmiendo" o invisible',
            style: TextStyle(color: gris, fontSize: 12)),
      ),
      fila: (context, f, recargar) {
        final modo = f['modo'] as String? ?? 'auto';
        final (icono, color, texto) = switch (modo) {
          'invisible' => (Icons.visibility_off, morado, 'invisible'),
          'no_molestar' => (Icons.do_not_disturb_on, Colors.redAccent, 'no molestar'),
          'durmiendo' => (Icons.bedtime, Colors.lightBlueAccent, 'durmiendo'),
          _ => (Icons.circle, Colors.greenAccent, 'en línea'),
        };
        return Card(
          color: tema.carta,
          child: ListTile(
            leading: Icon(icono, color: color),
            title: Text('${f['nombre'] ?? '?'}',
                style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
            subtitle: Text(
                'ID ${f['codigo'] ?? '-'} · $texto · ${_hace(f['visto'] as String?)}',
                style: TextStyle(color: gris, fontSize: 12)),
          ),
        );
      },
    );
  }
}

/// Solo mega admin: lista de admins, nombrar y quitar
class _Admins extends StatefulWidget {
  const _Admins();

  @override
  State<_Admins> createState() => _AdminsState();
}

class _AdminsState extends State<_Admins> {
  int vez = 0;

  Future<void> cambiar(String c, bool valor) async {
    try {
      final nombre = await db.rpc('mega_poner_admin',
          params: {'c': c, 'valor': valor}) as String;
      if (mounted) {
        avisar(context, valor ? '$nombre ahora es admin' : '$nombre ya no es admin');
        setState(() => vez++);
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> nombrar() async {
    final id = TextEditingController();
    final seguir = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Nombrar admin'),
        content: TextField(
            controller: id,
            keyboardType: TextInputType.number,
            maxLength: 8,
            decoration: const InputDecoration(labelText: 'ID de 8 números')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Nombrar')),
        ],
      ),
    );
    final c = id.text;
    id.dispose();
    if (seguir == true) await cambiar(c, true);
  }

  Future<void> quitar(Map<String, dynamic> f) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text('¿Quitar admin a ${f['nombre']}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('No')),
          TextButton(
              onPressed: () => Navigator.pop(dialogo, true),
              child: const Text('Quitar')),
        ],
      ),
    );
    if (seguro == true) await cambiar('${f['codigo']}', false);
  }

  @override
  Widget build(BuildContext context) {
    return _Lista(
      key: ValueKey(vez),
      rpc: 'mega_admins',
      vacio: 'No hay admins',
      arriba: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Boton('Nombrar admin por ID', nombrar,
            icono: Icons.admin_panel_settings),
      ),
      fila: (context, f, recargar) => Card(
        color: tema.carta,
        child: ListTile(
          leading: Icon(f['mega'] == true ? Icons.shield : Icons.security,
              color: f['mega'] == true ? const Color(0xFFFFB84D) : morado),
          title: Text('${f['nombre'] ?? '?'}',
              style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
          subtitle: Text(
              'ID ${f['codigo'] ?? '-'}${f['mega'] == true ? ' · mega admin' : ''}',
              style: TextStyle(color: gris, fontSize: 12)),
          trailing: f['mega'] == true
              ? null
              : TextButton(
                  onPressed: () => quitar(f), child: const Text('Quitar')),
        ),
      ),
    );
  }
}

/// Solo mega admin: qué hizo cada admin
class _Registro extends StatelessWidget {
  const _Registro();

  @override
  Widget build(BuildContext context) {
    return _Lista(
      rpc: 'mega_registro',
      vacio: 'Todavía no hay movimientos',
      fila: (context, f, recargar) {
        final quien = f['admin_nombre'] != null
            ? '${f['admin_nombre']} (ID ${f['admin_codigo']})'
            : 'Sistema';
        final objetivo = f['objetivo_nombre'] != null
            ? ' → ${f['objetivo_nombre']} (ID ${f['objetivo_codigo']})'
            : '';
        final detalle = (f['detalle'] as String?) ?? '';
        return Card(
          color: tema.carta,
          child: ListTile(
            title: Text('$quien: ${f['accion']}$objetivo',
                style: TextStyle(color: plata, fontSize: 14)),
            subtitle: Text(
                '${fechaCorta(f['creado'] as String?)}${detalle.isEmpty ? '' : ' · $detalle'}',
                style: TextStyle(color: gris, fontSize: 12)),
          ),
        );
      },
    );
  }
}


/// Foto, video o sticker del reporte (toca para verlo grande)
class _MediaReporte extends StatelessWidget {
  const _MediaReporte(this.f);
  final Map<String, dynamic> f;

  @override
  Widget build(BuildContext context) {
    final bucket = f['bucket'] as String;
    final ruta = f['archivo'] as String;
    final minus = ruta.toLowerCase();
    final video = minus.endsWith('.mp4') || minus.endsWith('.mov') || minus.endsWith('.webm');
    final audio = minus.endsWith('.m4a') || minus.endsWith('.mp3');
    final publico = bucket == 'stickers' || bucket == 'fotos';
    Future<void> abrirGrande() async {
      try {
        final direccion = publico
            ? db.storage.from(bucket).getPublicUrl(ruta)
            : await urlFirmada(bucket, ruta);
        if (context.mounted) {
          abrir<void>(context, Visor(direccion: direccion, video: video || audio));
        }
      } catch (e) {
        if (context.mounted) avisar(context, 'No se pudo abrir el archivo');
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GestureDetector(
        onTap: abrirGrande,
        child: SizedBox(
          width: 150,
          height: 150,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: audio
                ? Container(
                    color: Colors.black26,
                    child: Icon(Icons.mic, size: 48, color: gris))
                : publico
                ? Image(
                    image: CachedNetworkImageProvider(
                        db.storage.from(bucket).getPublicUrl(ruta)),
                    fit: bucket == 'stickers' ? BoxFit.contain : BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Icon(Icons.broken_image, color: gris))
                : Miniatura(
                    key: ValueKey('$bucket/$ruta'),
                    bucket: bucket,
                    ruta: ruta,
                    video: video),
          ),
        ),
      ),
    );
  }
}

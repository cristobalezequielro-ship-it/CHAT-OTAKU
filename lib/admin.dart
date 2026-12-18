import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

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

/// Lo que ve solo quien tiene admin = true
class PanelAdmin extends StatelessWidget {
  const PanelAdmin({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: barra('Admin',
            abajo: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: morado,
              tabs: const [
                Tab(text: 'Pendientes'),
                Tab(text: 'Alertas'),
                Tab(text: 'Reportes'),
                Tab(text: 'Suspendidos'),
                Tab(text: 'Sugerencias'),
              ],
            )),
        body: const TabBarView(children: [
          _Pendientes(),
          _Alertas(),
          _Reportes(),
          _Suspendidos(),
          _Sugerencias(),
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
      this.arriba});
  final String rpc;
  final String vacio;
  final Widget Function(BuildContext, Map<String, dynamic>, Future<void> Function())
      fila;
  final Future<void> Function()? alCargar;
  final Widget? arriba;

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
      final filas = await db.rpc(widget.rpc) as List;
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

class _Reportes extends StatelessWidget {
  const _Reportes();

  @override
  Widget build(BuildContext context) {
    return _Lista(
      rpc: 'admin_reportes',
      vacio: 'Todavía no hay reportes',
      fila: (context, f, recargar) => Card(
        color: tema.carta,
        child: ListTile(
          title: Text('${f['motivo']} · ${f['clase']}',
              style: TextStyle(color: plata, fontWeight: FontWeight.bold)),
          subtitle: Text(
              'Reportado: ${f['nombre'] ?? '?'} (ID ${f['codigo'] ?? '-'})\n'
              'Lo reportó: ${f['de_nombre'] ?? '?'} (ID ${f['de_codigo'] ?? '-'})\n'
              'Mensaje: ${((f['texto'] as String?) ?? '').isEmpty ? '(sin texto)' : f['texto']}\n'
              '${fechaCorta(f['creado'] as String?)}',
              style: TextStyle(color: gris, fontSize: 12)),
          isThreeLine: true,
        ),
      ),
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

  Future<void> cambiarAdmin() async {
    final id = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Admin por ID'),
        content: TextField(
            controller: id,
            keyboardType: TextInputType.number,
            maxLength: 8,
            decoration: const InputDecoration(labelText: 'ID de 8 números')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogo), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(dialogo, 'si'), child: const Text('Nombrar admin')),
          TextButton(onPressed: () => Navigator.pop(dialogo, 'no'), child: const Text('Quitar admin')),
        ],
      ),
    );
    final c = id.text;
    id.dispose();
    if (r == null) return;
    try {
      final nombre = await db.rpc('mega_poner_admin', params: {'c': c, 'valor': r == 'si'}) as String;
      if (mounted) avisar(context, r == 'si' ? '$nombre ahora es admin' : '$nombre ya no es admin');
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
          const SizedBox(height: 8),
          Boton('Nombrar o quitar admin (solo mega admin)', cambiarAdmin,
              icono: Icons.admin_panel_settings),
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

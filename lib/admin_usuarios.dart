
import 'package:flutter/material.dart';

import 'admin.dart' show fechaCorta;
import 'archivos.dart';
import 'diario.dart';
import 'estilo.dart';
import 'main.dart';

/// Pestaña "Usuarios": busca por ID y muestra su ficha
class PestanaUsuarios extends StatefulWidget {
  const PestanaUsuarios({super.key, required this.mega});
  final bool mega;

  @override
  State<PestanaUsuarios> createState() => _PestanaUsuariosState();
}

class _PestanaUsuariosState extends State<PestanaUsuarios>
    with AutomaticKeepAliveClientMixin {
  final id = TextEditingController();
  Map<String, dynamic>? ficha;
  bool cargando = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    id.dispose();
    super.dispose();
  }

  Future<void> buscar() async {
    final c = id.text.trim();
    if (c.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => cargando = true);
    try {
      final r = await db.rpc('admin_usuario', params: {'c': c});
      ficha = Map<String, dynamic>.from(r as Map);
    } catch (e) {
      ficha = null;
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => cargando = false);
  }

  Future<String?> pedirTexto(String titulo, String etiqueta,
      {String inicial = ''}) async {
    final t = TextEditingController(text: inicial);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(titulo),
        content: TextField(
            controller: t,
            maxLength: 300,
            maxLines: 3,
            decoration: InputDecoration(labelText: etiqueta)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Aceptar')),
        ],
      ),
    );
    final v = t.text.trim();
    t.dispose();
    return ok == true && v.isNotEmpty ? v : null;
  }

  Future<void> nota() async {
    final f = ficha;
    if (f == null) return;
    final t = await pedirTexto('Nota interna', 'Solo la ven los admins');
    if (t == null) return;
    try {
      await db.rpc('admin_nota', params: {'c': f['codigo'], 't': t});
      await buscar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> suspender() async {
    final f = ficha;
    if (f == null) return;
    final horas = TextEditingController(text: '24');
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Suspender a ${f['nombre']}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: horas,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Horas')),
          TextField(
              controller: motivo,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Motivo')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Suspender')),
        ],
      ),
    );
    final h = int.tryParse(horas.text) ?? 1;
    final m = motivo.text;
    horas.dispose();
    motivo.dispose();
    if (ok != true) return;
    try {
      await db.rpc('admin_suspender',
          params: {'c': f['codigo'], 'horas': h, 'm': m});
      await buscar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> banear() async {
    final f = ficha;
    if (f == null) return;
    final m = await pedirTexto('Banear para siempre',
        'Motivo (también se banean otras cuentas del mismo celular)');
    if (m == null || !mounted) return;
    final seguro = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Seguro?'),
        content: Text('${f['nombre']} (${f['codigo']}) quedará suspendido '
            'para siempre, junto con las cuentas del mismo celular.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('No')),
          TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Sí, banear')),
        ],
      ),
    );
    if (seguro != true) return;
    try {
      final n = await db
          .rpc('mega_banear', params: {'c': f['codigo'], 'm': m});
      if (mounted) avisar(context, 'Cuentas baneadas: $n');
      await buscar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> regalar() async {
    final f = ficha!;
    String tipo = 'monedas';
    final clave = TextEditingController();
    final cant = TextEditingController(text: '100');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setS) => AlertDialog(
          title: Text('Regalar a ${f['nombre']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<String>(
              value: tipo,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: 'monedas', child: Text('Monedas')),
                DropdownMenuItem(value: 'gemas', child: Text('Gemas')),
                DropdownMenuItem(value: 'pase', child: Text('Pase de beta (mascota a elegir)')),
                DropdownMenuItem(value: 'mascota', child: Text('Mascota (escribe la clave)')),
                DropdownMenuItem(value: 'accesorio', child: Text('Accesorio (clave)')),
                DropdownMenuItem(value: 'adorno', child: Text('Adorno (clave, ej. anim:vidrio)')),
              ],
              onChanged: (v) => setS(() => tipo = v!),
            ),
            if (['mascota', 'accesorio', 'adorno'].contains(tipo))
              TextField(
                  controller: clave,
                  decoration: const InputDecoration(labelText: 'Clave exacta')),
            if (['monedas', 'gemas', 'pase'].contains(tipo))
              TextField(
                  controller: cant,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: tipo == 'pase' ? 'Cuántos pases (1 a 5)' : 'Cantidad')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Regalar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final n = int.tryParse(cant.text.trim()) ?? 1;
      if (tipo == 'pase') {
        await db.rpc('mega_regalar_pase', params: {'c': f['codigo'], 'n': n});
      } else {
        await db.rpc('mega_regalar', params: {
          'c': f['codigo'],
          't': tipo,
          'k': clave.text.trim().isEmpty ? null : clave.text.trim(),
          'n': n
        });
      }
      if (mounted) avisar(context, 'Regalo enviado');
      await buscar();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Widget dato(String t, Object? v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(t, style: TextStyle(color: gris))),
          Text('$v', style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final f = ficha;
    return ListView(padding: const EdgeInsets.all(14), children: [
      Row(children: [
        Expanded(
          child: TextField(
              controller: id,
              keyboardType: TextInputType.number,
              maxLength: 8,
              onSubmitted: (_) => buscar(),
              decoration: const InputDecoration(
                  labelText: 'ID de 8 números', counterText: '')),
        ),
        const SizedBox(width: 8),
        FilledButton(
            onPressed: cargando ? null : buscar, child: const Text('Buscar')),
      ]),
      if (cargando) const LinearProgressIndicator(),
      if (f != null) ...[
        const SizedBox(height: 14),
        Text('${f['nombre']}  ·  ${f['codigo']}', style: titulo(19)),
        Text(
            '${f['mega'] == true ? 'Mega admin' : (f['admin'] == true ? 'Admin' : 'Usuario')}'
            '${f['edad'] != null ? '  ·  ${f['edad']} años' : ''}',
            style: TextStyle(color: gris)),
        if (f['suspendido_hasta'] != null)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                color: Colors.redAccent.withOpacity(0.15),
                borderRadius: BorderRadius.circular(10)),
            child: Text(
                'Suspendido hasta ${fechaCorta(f['suspendido_hasta'] as String?)}'
                '\n${f['motivo_suspension'] ?? ''}'),
          ),
        const SizedBox(height: 10),
        dato('Cuenta creada', fechaCorta(f['cuenta_creada'] as String?)),
        dato('Advertencias', f['advertencias']),
        dato('Strikes', f['strikes']),
        dato('Reportes recibidos', f['reportes_recibidos']),
        dato('Reportes que hizo', f['reportes_hechos']),
        dato('Reportes suyos marcados falsos', f['reportes_falsos']),
        dato('Otras cuentas en el mismo celular', f['cuentas_mismo_celular']),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          OutlinedButton(onPressed: nota, child: const Text('Agregar nota')),
          OutlinedButton(onPressed: suspender, child: const Text('Suspender')),
          if (widget.mega)
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent),
                onPressed: banear,
                child: const Text('Banear para siempre')),
          if (widget.mega)
            FilledButton(onPressed: regalar, child: const Text('Regalar')),
          if (widget.mega)
            OutlinedButton(
                onPressed: () => abrir<void>(
                    context, _UnaVezMega(codigo: f['codigo'] as String)),
                child: const Text('Mensajes de una vez')),
        ]),
        const SizedBox(height: 14),
        Text('Notas internas', style: titulo(16)),
        if ((f['notas'] as List).isEmpty)
          Text('Sin notas', style: TextStyle(color: gris)),
        for (final n in f['notas'] as List)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${n['texto']}'),
            subtitle: Text(
                '${n['admin']} · ${fechaCorta(n['creado'] as String?)}',
                style: TextStyle(color: gris)),
          ),
        const SizedBox(height: 10),
        Text('Historial de acciones', style: titulo(16)),
        if ((f['historial'] as List).isEmpty)
          Text('Sin acciones', style: TextStyle(color: gris)),
        for (final h in f['historial'] as List)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${h['accion']}'),
            subtitle: Text(
                '${h['detalle'] ?? ''}\n${h['admin']} · ${fechaCorta(h['creado'] as String?)}',
                style: TextStyle(color: gris)),
          ),
      ],
    ]);
  }
}

/// Solo mega admin: lista de fotos/audios "de una vez" de una persona.
/// Para abrir uno hay que escribir un motivo y queda registrado.
class _UnaVezMega extends StatefulWidget {
  const _UnaVezMega({required this.codigo});
  final String codigo;

  @override
  State<_UnaVezMega> createState() => _UnaVezMegaState();
}

class _UnaVezMegaState extends State<_UnaVezMega> {
  List<Map<String, dynamic>>? filas;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final r =
          await db.rpc('mega_una_vez', params: {'c': widget.codigo}) as List;
      filas = [for (final x in r) Map<String, dynamic>.from(x as Map)];
    } catch (e) {
      filas = [];
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() {});
  }

  Future<void> abrirArchivo(Map<String, dynamic> f) async {
    final t = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Por qué lo abres?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'Solo abre esto si hay un reporte o una sospecha seria. '
              'Queda registrado quién lo abrió y por qué.',
              style: TextStyle(fontSize: 13)),
          TextField(
              controller: t,
              maxLength: 200,
              decoration:
                  const InputDecoration(labelText: 'Motivo (mínimo 5 letras)')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Abrir')),
        ],
      ),
    );
    final motivo = t.text.trim();
    t.dispose();
    if (ok != true || !mounted) return;
    try {
      final ruta = await db.rpc('mega_pedir_archivo', params: {
        'i': f['id'],
        'motivo': motivo,
      }) as String;
      final url = await urlFirmada('privados', ruta);
      if (!mounted) return;
      final esAudio = f['tipo'] == 'audio';
      abrir<void>(context, Visor(direccion: url, video: esAudio));
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = filas;
    return Scaffold(
      appBar: barra('Mensajes de una vez'),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : l.isEmpty
              ? Center(child: Text('Nada por aquí', style: TextStyle(color: gris)))
              : ListView(children: [
                  for (final f in l)
                    ListTile(
                      leading: Icon(f['tipo'] == 'audio' ? Icons.mic : Icons.photo),
                      title: Text('${f['de_nombre']} → ${f['para_nombre']}'),
                      subtitle: Text(
                          '${fechaCorta(f['creado'] as String?)}'
                          '${f['abierta_en'] != null ? ' · abierto' : ' · sin abrir'}'
                          '${f['borrado'] == true ? ' · borrado' : ''}'
                          '${f['reportada'] == true ? ' · REPORTADO' : ''}'),
                      onTap: () => abrirArchivo(f),
                    ),
                ]),
    );
  }
}

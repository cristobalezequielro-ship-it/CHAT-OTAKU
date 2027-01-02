import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';

/// Franja del chat general: retos de Gato (tres en raya) entre dos personas
class FranjaRetos extends StatefulWidget {
  const FranjaRetos({super.key, required this.usuario});
  final User usuario;

  @override
  State<FranjaRetos> createState() => _FranjaRetosState();
}

class _FranjaRetosState extends State<FranjaRetos> {
  StreamSubscription<List<Map<String, dynamic>>>? suscripcion;
  List<Map<String, dynamic>> retos = [];
  int? abiertoAhora; // tablero que ya está en pantalla

  String get yo => widget.usuario.id;

  @override
  void initState() {
    super.initState();
    suscripcion = db
        .from('retos')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(30)
        .listen((filas) {
      if (mounted) setState(() => retos = filas);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    suscripcion?.cancel();
    super.dispose();
  }

  bool reciente(Map<String, dynamic> r) {
    final t = DateTime.tryParse(r['actualizado'] as String? ?? '');
    if (t == null) return true;
    final limite = r['estado'] == 'abierto' ? 10 : 30;
    return DateTime.now().difference(t.toLocal()).inMinutes < limite;
  }

  Map<String, dynamic>? get mio {
    for (final r in retos) {
      if (r['estado'] != 'fin' &&
          reciente(r) &&
          (r['creador'] == yo || r['rival'] == yo)) {
        return r;
      }
    }
    return null;
  }

  List<Map<String, dynamic>> get abiertos => [
        for (final r in retos)
          if (r['estado'] == 'abierto' && r['creador'] != yo && reciente(r)) r
      ];

  Future<void> crear() async {
    final eleccion = await showModalBottomSheet<String>(
      context: context,
      builder: (h) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.grid_3x3),
              title: const Text('Gato'),
              subtitle: const Text('Tres en raya contra otra persona'),
              onTap: () => Navigator.pop(h, 'gato')),
          ListTile(
              leading: const Icon(Icons.abc),
              title: const Text('Letras'),
              subtitle: const Text('Una palabra con la letra que toca, cada vez con menos tiempo'),
              onTap: () => Navigator.pop(h, 'letras')),
        ]),
      ),
    );
    if (eleccion == null || !mounted) return;
    String? categoria;
    if (eleccion == 'letras') {
      categoria = await showModalBottomSheet<String>(
        context: context,
        builder: (h) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
                padding: const EdgeInsets.all(14),
                child: Text('¿De qué categoría?', style: titulo(18))),
            for (final c in const [
              'Animes',
              'Personajes de anime',
              'Comida',
              'Países',
              'Animales',
              'Canciones'
            ])
              ListTile(title: Text(c), onTap: () => Navigator.pop(h, c)),
          ]),
        ),
      );
      if (categoria == null || !mounted) return;
    }
    try {
      final id = await db.rpc('reto_crear_juego',
          params: {'j': eleccion, 'cat': categoria}) as int;
      if (mounted) abrirTablero(id, eleccion);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> unirse(int id, String juego) async {
    try {
      await db.rpc('reto_unirse', params: {'i': id});
      if (mounted) abrirTablero(id, juego);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  void abrirTablero(int id, String juego) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => juego == 'letras'
          ? TableroLetras(id: id, usuario: widget.usuario)
          : TableroGato(id: id, usuario: widget.usuario),
    );
  }

  @override
  Widget build(BuildContext context) {
    final propio = mio;
    final lista = abiertos;
    final Widget contenido;
    if (propio != null) {
      final jugando = propio['estado'] == 'jugando';
      final miTurno = propio['turno'] == yo;
      final nj = propio['juego'] == 'letras' ? 'Letras' : 'Gato';
      final texto = !jugando
          ? 'Esperando rival para $nj...'
          : miTurno
              ? '¡Es tu turno en $nj!'
              : '$nj: turno de ${propio['creador'] == yo ? propio['rival_nombre'] : propio['creador_nombre']}';
      contenido = InkWell(
        onTap: () => abrirTablero((propio['id'] as num).toInt(), propio['juego'] as String? ?? 'gato'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(children: [
            Icon(propio['juego'] == 'letras' ? Icons.abc : Icons.grid_3x3,
                color: miTurno ? Colors.amber : morado, size: 20),
            const SizedBox(width: 10),
            Expanded(
                child: Text(texto,
                    style: TextStyle(
                        color: miTurno ? Colors.amber : plata,
                        fontWeight: FontWeight.w600))),
            Icon(Icons.chevron_right, color: gris),
          ]),
        ),
      );
    } else {
      contenido = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Row(children: [
          Expanded(
            child: lista.isEmpty
                ? Text('🎮 Reta a alguien: Gato o Letras',
                    style: TextStyle(color: gris, fontSize: 13))
                : SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final r in lista)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              avatar: Icon(
                                  r['juego'] == 'letras'
                                      ? Icons.abc
                                      : Icons.grid_3x3,
                                  size: 16),
                              label: Text(
                                  '${r['creador_nombre']} te reta a ${r['juego'] == 'letras' ? 'Letras: ${r['categoria']}' : 'Gato'}',
                                  style: const TextStyle(fontSize: 12)),
                              onPressed: () => unirse(
                                  (r['id'] as num).toInt(),
                                  r['juego'] as String? ?? 'gato'),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          TextButton(onPressed: crear, child: const Text('Retar')),
        ]),
      );
    }
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: morado.withOpacity(0.10),
        border: Border(bottom: BorderSide(color: morado.withOpacity(0.25))),
      ),
      child: contenido,
    );
  }
}

/// Tablero de una partida de Gato (se actualiza solo para las dos personas)
class TableroGato extends StatefulWidget {
  const TableroGato({super.key, required this.id, required this.usuario});
  final int id;
  final User usuario;

  @override
  State<TableroGato> createState() => _TableroGatoState();
}

class _TableroGatoState extends State<TableroGato> {
  StreamSubscription<List<Map<String, dynamic>>>? suscripcion;
  Map<String, dynamic>? reto;
  bool ocupado = false;
  bool existio = false;

  String get yo => widget.usuario.id;

  @override
  void initState() {
    super.initState();
    suscripcion = db
        .from('retos')
        .stream(primaryKey: ['id'])
        .eq('id', widget.id)
        .listen((filas) {
      if (!mounted) return;
      setState(() {
        if (filas.isNotEmpty) {
          reto = filas.first;
          existio = true;
        } else {
          reto = null;
        }
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    suscripcion?.cancel();
    super.dispose();
  }

  Future<void> mover(int c) async {
    if (ocupado) return;
    setState(() => ocupado = true);
    try {
      await db.rpc('reto_mover', params: {'i': widget.id, 'c': c});
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> salir() async {
    try {
      await db.rpc('reto_salir', params: {'i': widget.id});
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) Navigator.pop(context);
  }

  Widget casilla(String v, int i, bool puedeJugar) {
    final color = v == 'X' ? const Color(0xFF39D5CB) : const Color(0xFFFF6FAA);
    return GestureDetector(
      onTap: puedeJugar && v == '-' ? () => mover(i) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: v == '-'
              ? Colors.white.withOpacity(puedeJugar ? 0.10 : 0.05)
              : color.withOpacity(0.18),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: v == '-' ? Colors.white12 : color.withOpacity(0.7)),
        ),
        child: Center(
          child: AnimatedScale(
            scale: v == '-' ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: Text(v == '-' ? '' : v,
                style: TextStyle(
                    fontSize: 44, fontWeight: FontWeight.w800, color: color)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = reto;
    if (r == null) {
      return AlertDialog(
        title: const Text('Gato'),
        content: Text(existio ? 'Esta partida ya terminó.' : 'Cargando...'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))
        ],
      );
    }
    final estado = r['estado'] as String;
    final tablero = r['tablero'] as String;
    final soyCreador = r['creador'] == yo;
    final otro = soyCreador ? r['rival_nombre'] : r['creador_nombre'];
    final miTurno = estado == 'jugando' && r['turno'] == yo;
    final mia = soyCreador ? 'X' : 'O';
    String estadoTexto;
    if (estado == 'abierto') {
      estadoTexto = 'Esperando a que alguien acepte tu reto...';
    } else if (estado == 'jugando') {
      estadoTexto = miTurno ? 'Tu turno (eres $mia)' : 'Turno de $otro';
    } else if (r['resultado'] == 'empate') {
      estadoTexto = '¡Empate!';
    } else if (r['ganador'] == yo) {
      estadoTexto = r['resultado'] == 'abandono'
          ? '¡Ganaste! $otro abandonó'
          : '🏆 ¡Ganaste!';
    } else {
      estadoTexto = '$otro ganó esta vez';
    }
    return Dialog(
      backgroundColor: tema.carta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(estado == 'abierto'
              ? 'Gato'
              : 'Gato: ${r['creador_nombre']} (X) vs ${r['rival_nombre']} (O)',
              textAlign: TextAlign.center,
              style: titulo(17)),
          const SizedBox(height: 10),
          Text(estadoTexto,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: miTurno ? Colors.amber : plata,
                  fontWeight: FontWeight.w700,
                  fontSize: 16)),
          const SizedBox(height: 14),
          AspectRatio(
            aspectRatio: 1,
            child: GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (var i = 0; i < 9; i++)
                  casilla(tablero[i], i, miTurno && !ocupado),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (estado == 'fin')
              FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cerrar'))
            else ...[
              TextButton(
                  onPressed: salir,
                  child: Text(estado == 'abierto' ? 'Cancelar reto' : 'Abandonar')),
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Seguir en el chat')),
            ],
          ]),
        ]),
      ),
    );
  }
}


/// Juego de letras: una palabra de la categoría con la letra que toca, cada vez con menos tiempo
class TableroLetras extends StatefulWidget {
  const TableroLetras({super.key, required this.id, required this.usuario});
  final int id;
  final User usuario;

  @override
  State<TableroLetras> createState() => _TableroLetrasState();
}

class _TableroLetrasState extends State<TableroLetras> {
  StreamSubscription<List<Map<String, dynamic>>>? suscripcion;
  Timer? reloj;
  Map<String, dynamic>? reto;
  final palabra = TextEditingController();
  bool ocupado = false;
  bool existio = false;
  bool avisoFin = false;

  String get yo => widget.usuario.id;

  @override
  void initState() {
    super.initState();
    suscripcion = db
        .from('retos')
        .stream(primaryKey: ['id'])
        .eq('id', widget.id)
        .listen((filas) {
      if (!mounted) return;
      setState(() {
        if (filas.isNotEmpty) {
          reto = filas.first;
          existio = true;
          avisoFin = false;
        } else {
          reto = null;
        }
      });
    }, onError: (_) {});
    reloj = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() {});
      final r = reto;
      if (r != null && r['estado'] == 'jugando' && restante(r) <= -1.2 && !avisoFin) {
        avisoFin = true;
        avisarTiempo();
      }
    });
  }

  @override
  void dispose() {
    reloj?.cancel();
    suscripcion?.cancel();
    palabra.dispose();
    super.dispose();
  }

  Future<void> avisarTiempo() async {
    try {
      await db.rpc('reto_tiempo', params: {'i': widget.id});
    } catch (_) {}
  }

  double restante(Map<String, dynamic> r) {
    final desde = DateTime.tryParse(r['turno_desde'] as String? ?? '');
    if (desde == null) return (r['tiempo_seg'] as num?)?.toDouble() ?? 15;
    final total = (r['tiempo_seg'] as num?)?.toDouble() ?? 15;
    return total - DateTime.now().difference(desde.toLocal()).inMilliseconds / 1000;
  }

  Future<void> enviar() async {
    final w = palabra.text.trim();
    if (w.isEmpty || ocupado) return;
    setState(() => ocupado = true);
    try {
      final res = await db.rpc('reto_palabra', params: {'i': widget.id, 'w': w});
      if (res == 'ok') palabra.clear();
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> salir() async {
    try {
      await db.rpc('reto_salir', params: {'i': widget.id});
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final r = reto;
    if (r == null) {
      return AlertDialog(
        title: const Text('Letras'),
        content: Text(existio ? 'Esta partida ya terminó.' : 'Cargando...'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))
        ],
      );
    }
    final estado = r['estado'] as String;
    final soyCreador = r['creador'] == yo;
    final otro = soyCreador ? r['rival_nombre'] : r['creador_nombre'];
    final miTurno = estado == 'jugando' && r['turno'] == yo;
    final letra = (r['letra'] as String? ?? 'a').toUpperCase();
    final falta = estado == 'jugando' ? restante(r).clamp(0, 99).toDouble() : 0.0;
    final total = ((r['tiempo_seg'] as num?) ?? 15).toDouble();
    final palabras = ((r['palabras'] as List?) ?? const []).cast<String>();
    String estadoTexto;
    if (estado == 'abierto') {
      estadoTexto = 'Esperando a que alguien acepte tu reto...';
    } else if (estado == 'jugando') {
      estadoTexto = miTurno ? '¡Tu turno!' : 'Turno de $otro';
    } else if (r['ganador'] == yo) {
      estadoTexto = r['resultado'] == 'abandono'
          ? '¡Ganaste! $otro abandonó'
          : '🏆 ¡Ganaste! A $otro se le acabó el tiempo';
    } else {
      estadoTexto = r['resultado'] == 'abandono'
          ? 'Abandonaste'
          : 'Se te acabó el tiempo. Ganó $otro';
    }
    return Dialog(
      backgroundColor: tema.carta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Letras: ${r['categoria']}', style: titulo(17)),
            if (estado != 'abierto')
              Text('${r['creador_nombre']} vs ${r['rival_nombre']}',
                  style: TextStyle(color: gris, fontSize: 12)),
            const SizedBox(height: 10),
            Text(estadoTexto,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: miTurno ? Colors.amber : plata,
                    fontWeight: FontWeight.w700,
                    fontSize: 16)),
            if (estado == 'jugando') ...[
              const SizedBox(height: 8),
              Text(letra,
                  style: TextStyle(
                      fontSize: 72,
                      fontWeight: FontWeight.w800,
                      color: miTurno ? Colors.amber : morado)),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (falta / total).clamp(0, 1).toDouble(),
                  minHeight: 10,
                  color: falta < 4 ? Colors.redAccent : morado,
                  backgroundColor: Colors.white12,
                ),
              ),
              const SizedBox(height: 4),
              Text('${falta.toStringAsFixed(1)} s',
                  style: TextStyle(color: gris, fontSize: 12)),
              if (miTurno) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: palabra,
                  autofocus: true,
                  maxLength: 30,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => enviar(),
                  decoration: InputDecoration(
                      hintText: 'Algo que empiece con $letra',
                      counterText: '',
                      suffixIcon: IconButton(
                          onPressed: ocupado ? null : enviar,
                          icon: Icon(Icons.send, color: morado))),
                ),
              ],
            ],
            if (palabras.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final w in palabras.reversed.take(8))
                  Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(w, style: const TextStyle(fontSize: 11))),
              ]),
            ],
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (estado == 'fin')
                FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cerrar'))
              else ...[
                TextButton(
                    onPressed: salir,
                    child: Text(estado == 'abierto' ? 'Cancelar reto' : 'Abandonar')),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Seguir en el chat')),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}

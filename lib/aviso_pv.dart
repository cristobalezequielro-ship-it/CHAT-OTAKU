import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';
import 'privados.dart';

/// Chat privado que tienes abierto ahora (para no avisarte de ese mismo chat)
final chatAbierto = ValueNotifier<String?>(null);

/// Aviso animado cuando te escriben en privado
final avisoPrivado = ValueNotifier<Map<String, dynamic>?>(null);

String resumenPrivado(Map<String, dynamic> f) {
  if (f['borrado'] == true || f['oculto'] == true) return 'Mensaje nuevo';
  final tipo = f['tipo'] as String?;
  if (tipo != null) {
    return switch (tipo) {
      'foto' => '📷 Foto',
      'video' => '🎬 Video',
      'audio' => '🎤 Audio',
      'musica' => '🎵 Música',
      _ => 'Archivo',
    };
  }
  if (f['sticker'] != null) return 'Sticker';
  return (f['texto'] as String?) ?? '';
}

class AvisoPrivadoFlotante extends StatefulWidget {
  const AvisoPrivadoFlotante({super.key, required this.usuario});
  final User usuario;

  @override
  State<AvisoPrivadoFlotante> createState() => _AvisoPrivadoFlotanteState();
}

class _AvisoPrivadoFlotanteState extends State<AvisoPrivadoFlotante> {
  Map<String, dynamic>? mostrando;
  Map<String, dynamic>? quien;
  Timer? reloj;

  @override
  void initState() {
    super.initState();
    avisoPrivado.addListener(llego);
  }

  @override
  void dispose() {
    avisoPrivado.removeListener(llego);
    reloj?.cancel();
    super.dispose();
  }

  Future<void> llego() async {
    final f = avisoPrivado.value;
    if (f == null) return;
    avisoPrivado.value = null;
    try {
      final de = f['de'] as String;
      final callado = await db.from('silenciados').select('otro').eq('otro', de);
      if (callado.isNotEmpty) return;
      final p = await db.rpc('perfil_publico', params: {'u': de}) as List;
      if (p.isEmpty) return; // bloqueado
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        mostrando = f;
        quien = Map<String, dynamic>.from(p.first as Map);
      });
      reloj?.cancel();
      reloj = Timer(const Duration(seconds: 5), ocultar);
    } catch (_) {}
  }

  void ocultar() {
    if (mounted) setState(() => mostrando = null);
  }

  @override
  Widget build(BuildContext context) {
    final f = mostrando;
    final p = quien;
    if (f == null || p == null) return const SizedBox.shrink();
    final nombre = p['nombre'] as String;
    return SafeArea(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(f['id']),
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: modoLigero.value ? 150 : 650),
        curve: modoLigero.value ? Curves.easeOut : Curves.elasticOut,
        builder: (_, v, hijo) => Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
              offset: Offset(0, -90 * (1 - v)),
              child: Transform.scale(scale: 0.9 + 0.1 * v, child: hijo)),
        ),
        child: Dismissible(
          key: ValueKey('d${f['id']}'),
          direction: DismissDirection.up,
          onDismissed: (_) => setState(() => mostrando = null),
          child: GestureDetector(
            onTap: () {
              ocultar();
              abrir<void>(
                  context,
                  ChatPrivado(
                      usuario: widget.usuario,
                      otro: f['de'] as String,
                      nombre: nombre,
                      foto: p['foto'] as String?));
            },
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tema.carta.withAlpha(250),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: tema.acento.withAlpha(180), width: 1.4),
                boxShadow: [
                  BoxShadow(
                      color: tema.acento.withAlpha(90),
                      blurRadius: 18,
                      spreadRadius: 1),
                ],
              ),
              child: Row(children: [
                Avatar(
                    ruta: p['foto'] as String?,
                    color: colorDe(p['color'] as num),
                    radio: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(nombre,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: plata, fontWeight: FontWeight.bold)),
                      Text(resumenPrivado(f),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: gris)),
                    ],
                  ),
                ),
                Icon(Icons.mark_chat_unread, color: tema.acento),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

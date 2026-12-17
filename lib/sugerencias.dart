import 'package:flutter/material.dart';

import 'estilo.dart';
import 'main.dart';

/// Pantalla para mandar una sugerencia o avisar de un bug
class PantallaSugerencias extends StatefulWidget {
  const PantallaSugerencias({super.key});

  @override
  State<PantallaSugerencias> createState() => _PantallaSugerenciasState();
}

class _PantallaSugerenciasState extends State<PantallaSugerencias> {
  String tipo = 'sugerencia';
  final texto = TextEditingController();
  bool enviando = false;

  @override
  void dispose() {
    texto.dispose();
    super.dispose();
  }

  Future<void> enviar() async {
    if (enviando) return;
    if (texto.text.trim().length < 5) {
      avisar(context, 'Escribe un poco más (mínimo 5 letras)');
      return;
    }
    setState(() => enviando = true);
    try {
      await db.rpc('enviar_sugerencia',
          params: {'t': tipo, 'x': texto.text.trim(), 'v': version});
      if (!mounted) return;
      texto.clear();
      avisar(context, '¡Gracias! Lo vamos a revisar');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
    if (mounted) setState(() => enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Sugerencias y bugs'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
                value: 'sugerencia',
                icon: Icon(Icons.lightbulb_outline),
                label: Text('Sugerencia')),
            ButtonSegment(
                value: 'bug',
                icon: Icon(Icons.bug_report_outlined),
                label: Text('Bug')),
            ButtonSegment(
                value: 'derechos',
                icon: Icon(Icons.copyright),
                label: Text('Derechos')),
          ],
          selected: {tipo},
          onSelectionChanged: (s) => setState(() => tipo = s.first),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: texto,
          maxLength: 1000,
          minLines: 5,
          maxLines: 10,
          decoration: InputDecoration(
            hintText: tipo == 'bug'
                ? 'Cuéntanos qué pasó y en qué pantalla (por ejemplo: al abrir mi perfil se queda cargando)'
                : (tipo == 'derechos'
                    ? 'Reporte de derechos de autor: di qué contenido es (sticker, foto, canción), quién lo subió si lo sabes, y qué obra tuya o de quién es'
                    : 'Cuéntanos qué te gustaría que tuviera la app'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text('Se manda con la versión de tu app ($version). Máximo 5 al día.',
            style: TextStyle(color: gris, fontSize: 12)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: enviando ? null : enviar,
          icon: const Icon(Icons.send),
          label: Text(enviando ? 'Enviando...' : 'Enviar'),
        ),
      ]),
    );
  }
}

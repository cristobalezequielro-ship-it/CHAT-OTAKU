import 'package:flutter/material.dart';

import 'estilo.dart';
import 'main.dart';
import 'musica.dart';

const urlPrivacidad = 'https://cristobalezequielro-ship-it.github.io/CHAT-OTAKU/privacidad.html';
const urlReglas = 'https://cristobalezequielro-ship-it.github.io/CHAT-OTAKU/reglas.html';

/// Borra tus archivos (lo que se pueda) y luego tu cuenta completa
Future<void> borrarMiCuenta(BuildContext context) async {
  final campo = TextEditingController();
  final seguro = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Borrar mi cuenta'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Se borran para siempre tu perfil, tus mensajes, tu diario, '
            'tus fotos, tus monedas y tus mascotas. No se puede deshacer.\n\n'
            'Para confirmar escribe BORRAR:'),
        TextField(controller: campo, textCapitalization: TextCapitalization.characters),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(d, campo.text.trim().toUpperCase() == 'BORRAR'),
          child: const Text('Borrar todo'),
        ),
      ],
    ),
  );
  campo.dispose();
  if (seguro != true || !context.mounted) return;
  try {
    final id = db.auth.currentUser!.id;
    for (final b in ['fotos', 'privados', 'medios', 'diario', 'general', 'stickers']) {
      await _vaciar(b, id);
    }
    await db.rpc('borrar_mi_cuenta');
    await db.auth.signOut();
  } catch (e) {
    if (context.mounted) avisar(context, textoError(e));
  }
}

// Borra lo que haya dentro de la carpeta de la persona (hasta 2 niveles). Si algo falla, sigue.
Future<void> _vaciar(String bucket, String carpeta, [int nivel = 0]) async {
  try {
    final lista = await db.storage.from(bucket).list(path: carpeta);
    final archivos = <String>[];
    for (final f in lista) {
      if (f.id == null) {
        if (nivel < 2) await _vaciar(bucket, '$carpeta/${f.name}', nivel + 1);
      } else {
        archivos.add('$carpeta/${f.name}');
      }
    }
    if (archivos.isNotEmpty) await db.storage.from(bucket).remove(archivos);
  } catch (_) {}
}

/// Entradas de Ajustes: reglas, privacidad y borrar cuenta
List<Widget> opcionesCuenta(BuildContext context, BuildContext hoja) => [
      ListTile(
        leading: const Icon(Icons.privacy_tip_outlined),
        title: const Text('Política de privacidad'),
        onTap: () => abrirEnlace(context, urlPrivacidad),
      ),
      ListTile(
        leading: const Icon(Icons.rule),
        title: const Text('Reglas de uso'),
        onTap: () => abrirEnlace(context, urlReglas),
      ),
      ListTile(
        leading: const Icon(Icons.delete_forever, color: Colors.redAccent),
        title: const Text('Borrar mi cuenta', style: TextStyle(color: Colors.redAccent)),
        onTap: () {
          Navigator.pop(hoja);
          borrarMiCuenta(context);
        },
      ),
    ];

/// Al abrir la app: muestra las advertencias nuevas del equipo
Future<void> mostrarAdvertencias(BuildContext context) async {
  try {
    final r = await db.rpc('mis_advertencias_nuevas') as List;
    if (r.isEmpty || !context.mounted) return;
    final cuantas = (r.first as Map)['cuantas'];
    final motivos = [for (final x in r) '• ${(x as Map)['motivo']}'].join('\n');
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Advertencia del equipo'),
        content: Text('$motivos\n\nLlevas $cuantas de 3 advertencias en las últimas 7 horas. '
            'Si llegas a 3, tu cuenta se suspende 72 horas.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Entendido')),
        ],
      ),
    );
  } catch (_) {}
}

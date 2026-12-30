import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'configuracion.dart';
import 'main.dart';

const _enlaceGrupo = 'https://groups.google.com/g/testers-chat-anime';
const _enlacePrueba = 'https://play.google.com/apps/testing/com.chatotaku.chat_otaku';
const _enlacePlay = 'https://play.google.com/store/apps/details?id=com.chatotaku.chat_otaku';

bool _yaMostrado = false;

Future<void> _abrir(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Letrero grande para quien usa la versión de GitHub (APK): lo invita a pasarse
/// a Google Play. Se prende y se apaga desde docs/config.json ("migrar_play").
Future<void> avisoMigrarPlay(BuildContext context) async {
  if (esPlay || _yaMostrado || !migrarPlay.value || !context.mounted) return;
  _yaMostrado = true;
  await showDialog<void>(
    context: context,
    builder: (d) => Dialog(
      insetPadding: const EdgeInsets.all(18),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.rocket_launch, size: 56),
          const SizedBox(height: 10),
          const Text('¡Pásate a Google Play!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          const Text(
              'Esta versión (de GitHub) dejará de recibir actualizaciones. '
              'Descarga la oficial desde Google Play. Entras con tu misma cuenta de Google '
              'y conservas tu perfil, monedas y mascotas.',
              textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(
              onPressed: () => _abrir(_enlaceGrupo),
              icon: const Icon(Icons.group_add),
              label: const Text('1. Unirme al grupo')),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
              onPressed: () => _abrir(_enlacePrueba),
              icon: const Icon(Icons.verified_user),
              label: const Text('2. Hacerme verificador')),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
              onPressed: () => _abrir(_enlacePlay),
              icon: const Icon(Icons.shop),
              label: const Text('3. Abrir en Google Play')),
          const SizedBox(height: 14),
          const Text(
              'Antes de instalar la de Play, desinstala esta app. '
              'No pierdes nada: todo está en tu cuenta.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Ahora no')),
        ]),
      ),
    ),
  );
}

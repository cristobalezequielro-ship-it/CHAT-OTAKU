import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'main.dart';

// Datos públicos del proyecto de Firebase (vienen de google-services.json; no son secretos)
const _opciones = FirebaseOptions(
  apiKey: 'AIzaSyC4PQzrwtxCKGRMHuc-_dXEO_8wsrUgIq4',
  appId: '1:309513618431:android:8b1feaf8a3c9ee95041dca',
  messagingSenderId: '309513618431',
  projectId: 'chatotakuradio',
  storageBucket: 'chatotakuradio.firebasestorage.app',
);

bool _listo = false;

/// Texto con el estado de las notificaciones (se muestra en Ajustes > Avisarme)
final estadoNotificaciones = ValueNotifier<String>('Todavía no se ha intentado');

/// Pide permiso, saca el token de este celular y lo guarda en Supabase.
/// Si algo falla (sin permiso, sin internet...) la app sigue normal.
Future<void> iniciarNotificaciones() async {
  if (_listo) return;
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: _opciones);
    final fcm = FirebaseMessaging.instance;
    final permiso = await fcm.requestPermission();
    if (permiso.authorizationStatus == AuthorizationStatus.denied) {
      estadoNotificaciones.value =
          'Sin permiso. Actívalo en Ajustes del celular > Apps > Chat Otaku > Notificaciones';
      return;
    }
    _listo = true;
    final token = await fcm.getToken();
    if (token == null) {
      estadoNotificaciones.value = 'No se pudo obtener el identificador de este celular';
      return;
    }
    await db.rpc('guardar_token', params: {'t': token});
    estadoNotificaciones.value = 'Listo: este celular puede recibir notificaciones';
    fcm.onTokenRefresh.listen((t) async {
      try {
        await db.rpc('guardar_token', params: {'t': t});
      } catch (_) {}
    });
  } catch (e) {
    estadoNotificaciones.value = 'Error: $e';
  }
}

/// Al cerrar sesión: este celular deja de recibir avisos de esa cuenta
Future<void> quitarNotificaciones() async {
  try {
    final t = await FirebaseMessaging.instance.getToken();
    if (t != null) await db.rpc('quitar_token', params: {'t': t});
  } catch (_) {}
}

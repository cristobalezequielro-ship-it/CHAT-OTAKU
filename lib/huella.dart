import 'package:android_id/android_id.dart';

import 'main.dart';

/// Manda a Supabase un identificador del celular (Supabase solo guarda un resumen cifrado).
/// Sirve para que, si una cuenta de este celular está suspendida, no se pueda crear otra nueva enseguida.
Future<void> registrarDispositivo() async {
  try {
    final id = await AndroidId().getId();
    if (id == null || id.isEmpty) return;
    await db.rpc('registrar_dispositivo', params: {'h': id});
  } catch (_) {}
}

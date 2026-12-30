import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A qué servidor conectarse. Se lee de un archivo en la página de GitHub del
/// proyecto (docs/config.json), así se puede cambiar de servidor sin
/// actualizar la app. Solo lleva datos públicos (nunca claves secretas).
const direccionConfiguracion =
    'https://cristobalezequielro-ship-it.github.io/CHAT-OTAKU/config.json';

/// Si es verdadero, la versión de GitHub muestra el letrero "pásate a Google Play"
final migrarPlay = ValueNotifier<bool>(false);

class Configuracion {
  const Configuracion(this.url, this.clave, this.mantenimiento);
  final String url;
  final String clave;

  /// Si trae texto, la app no se conecta y muestra este aviso
  final String mantenimiento;
}

Future<Configuracion> cargarConfiguracion(
    String urlBase, String claveBase) async {
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {}
  var url = prefs?.getString('cfg_url') ?? urlBase;
  var clave = prefs?.getString('cfg_clave') ?? claveBase;
  var mantenimiento = '';
  final cliente = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final pedido = await cliente.getUrl(Uri.parse(
        '$direccionConfiguracion?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'));
    final respuesta = await pedido.close().timeout(const Duration(seconds: 4));
    if (respuesta.statusCode == 200) {
      final json = jsonDecode(await utf8.decodeStream(respuesta)) as Map;
      final u = (json['url'] as String? ?? '').trim();
      final c = (json['clave'] as String? ?? '').trim();
      // Solo se aceptan direcciones seguras
      if (u.startsWith('https://') && c.length > 20) {
        url = u.replaceAll(RegExp(r'/+$'), '');
        clave = c;
        await prefs?.setString('cfg_url', url);
        await prefs?.setString('cfg_clave', clave);
      }
      mantenimiento = (json['mantenimiento'] as String? ?? '').trim();
      migrarPlay.value = json['migrar_play'] == true;
    }
  } catch (_) {
    // sin internet o sin archivo: se usa lo último que funcionó
  } finally {
    cliente.close();
  }
  return Configuracion(url, clave, mantenimiento);
}

/// Pantalla que se muestra mientras se cambia de servidor
class PantallaMantenimiento extends StatelessWidget {
  const PantallaMantenimiento(
      {super.key, required this.texto, required this.reintentar});
  final String texto;
  final VoidCallback reintentar;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.build_circle_outlined, size: 64),
                const SizedBox(height: 16),
                const Text('Chat Otaku está en mantenimiento',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Text(texto, textAlign: TextAlign.center),
                const SizedBox(height: 20),
                FilledButton(
                    onPressed: reintentar, child: const Text('Reintentar')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

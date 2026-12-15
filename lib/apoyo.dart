import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'estilo.dart';
import 'main.dart';
import 'musica.dart';

const clabeApoyo = '722969069689168998';
const paypalApoyo = 'https://www.paypal.com/qrcodes/p2pqrc/J8B76AFKN84M8';

class Apoyo extends StatelessWidget {
  const Apoyo({super.key});

  Future<void> copiar(BuildContext context, String texto, String aviso) async {
    await Clipboard.setData(ClipboardData(text: texto));
    if (context.mounted) avisar(context, aviso);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Apoyar el proyecto'),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        const Center(child: LogoTribal(lado: 120)),
        const SizedBox(height: 12),
        Text('Meta: 25 dólares',
            textAlign: TextAlign.center, style: titulo(26)),
        const SizedBox(height: 10),
        Text(
            'Chat Otaku es un proyecto hecho por una sola persona. Con esos '
            '25 dólares se abre la cuenta de desarrollador para poder '
            'publicar la app y que más gente la use. Cualquier ayuda sirve, '
            'y si no puedes, compartirla ya es mucho. ¡Gracias!',
            textAlign: TextAlign.center,
            style: TextStyle(color: plata)),
        const SizedBox(height: 24),
        Text('Mercado Pago (México)', style: titulo(18)),
        const Separador(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('CLABE'),
          subtitle: SelectableText(clabeApoyo,
              style: TextStyle(color: plata, fontSize: 18, letterSpacing: 1)),
          trailing: IconButton(
            tooltip: 'Copiar',
            icon: Icon(Icons.copy, color: morado),
            onPressed: () => copiar(context, clabeApoyo, 'CLABE copiada'),
          ),
        ),
        const SizedBox(height: 16),
        Text('PayPal', style: titulo(18)),
        const Separador(),
        const SizedBox(height: 8),
        Boton('Abrir PayPal', () => abrirEnlace(context, paypalApoyo),
            icono: Icons.open_in_new),
        TextButton(
          onPressed: () => copiar(context, paypalApoyo, 'Enlace copiado'),
          child: const Text('Copiar enlace'),
        ),
      ]),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';
import 'mundo.dart';
import 'avisos.dart';
import 'buscar.dart';
import 'conversacion.dart';
import 'cuenta.dart';
import 'actualizar.dart';
import 'sugerencias.dart';
import 'encuesta.dart';
import 'extras.dart';
import 'estado.dart';
import 'gente.dart';
import 'estilo.dart';
import 'main.dart';
import 'privados.dart';

const colores = [
  0xFFDCD9D4,
  0xFFB07A84,
  0xFF9AA3AD,
  0xFFA99BB5,
  0xFFC2B8A3,
  0xFF39D5CB,
  0xFFFF6FAA,
  0xFFE0484F,
];

/// Chat general; deslizando se pasa a los privados
class Chat extends StatefulWidget {
  const Chat({super.key, required this.usuario});
  final User usuario;

  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  @override
  void initState() {
    super.initState();
    migrarMiMini();
  }

  final paginas = PageController();
  int pagina = 0;

  @override
  void dispose() {
    paginas.dispose();
    super.dispose();
  }

  Future<void> ponerColor(int? color) async {
    try {
      await ponerColorMio(color);
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> desbloquear() async {
    try {
      final filas = await db.from('bloqueos').select();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogo) => SimpleDialog(
          title: const Text('Personas bloqueadas'),
          children: [
            if (filas.isEmpty) const SimpleDialogOption(child: Text('Nadie')),
            for (final f in filas)
              ListTile(
                title: Text(f['nombre'] as String),
                trailing: TextButton(
                  child: const Text('Desbloquear'),
                  onPressed: () async {
                    Navigator.pop(dialogo);
                    try {
                      await db
                          .from('bloqueos')
                          .delete()
                          .eq('bloqueado', f['bloqueado'] as String);
                      cambiosBloqueo.value++;
                    } catch (e) {
                      if (mounted) avisar(context, textoError(e));
                    }
                  },
                ),
              ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  void ajustes() {
    FocusScope.of(context).unfocus();
    showModalBottomSheet<void>(
      context: context,
      builder: (hoja) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            leading: const Icon(Icons.palette),
            title: const Text('Elegir estilo'),
            onTap: () {
              Navigator.pop(hoja);
              abrir<void>(context, const ElegirEstilo());
            },
          ),
          ListTile(
            leading: const Icon(Icons.circle, color: Color(0xFF4CE07A)),
            title: const Text('Mi estado'),
            subtitle: const Text('En línea, no molestar, durmiendo...'),
            onTap: () {
              Navigator.pop(hoja);
              elegirMiEstado(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.chat_bubble_outline),
            title: const Text('Estilo de burbujas'),
            subtitle: Text(estilosBurbuja[estiloBurbuja.value] ?? ''),
            onTap: () async {
              Navigator.pop(hoja);
              final nuevo = await showDialog<String>(
                context: context,
                builder: (dialogo) => SimpleDialog(
                  title: const Text('Estilo de burbujas'),
                  children: [
                    for (final e in estilosBurbuja.entries)
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(dialogo, e.key),
                        child: Row(children: [
                          Icon(e.key == estiloBurbuja.value
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off),
                          const SizedBox(width: 10),
                          Text(e.value),
                        ]),
                      ),
                  ],
                ),
              );
              if (nuevo != null) ponerEstiloBurbuja(nuevo);
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.speed),
            title: const Text('Modo ligero'),
            subtitle: Text('Sin animaciones: más fluido y gasta menos batería',
                style: TextStyle(color: gris)),
            value: modoLigero.value,
            onChanged: (v) {
              Navigator.pop(hoja);
              ponerLigero(v);
            },
          ),
          ListTile(
            leading: const Icon(Icons.pets),
            title: const Text('Mundo (monedas, mascotas y juegos)'),
            onTap: () {
              Navigator.pop(hoja);
              abrir<void>(context, const PantallaMundo());
            },
          ),
          ListTile(
            leading: const Icon(Icons.share),
            title: const Text('Compartir la app'),
            subtitle: const Text('Copia el link de descarga para mandarlo'),
            onTap: () async {
              Navigator.pop(hoja);
              await Clipboard.setData(ClipboardData(
                  text: 'Descarga Chat Otaku, el chat para otakus: ' +
                      (esPlay
                          ? 'https://play.google.com/store/apps/details?id=com.chatotaku.chat_otaku'
                          : 'https://github.com/cristobalezequielro-ship-it/CHAT-OTAKU/releases/latest')));
              if (!context.mounted) return;
              avisar(context, 'Link copiado. Pégalo en WhatsApp o donde quieras');
            },
          ),
          if (!esPlay)
          ListTile(
            leading: const Icon(Icons.system_update),
            title: const Text('Buscar actualización'),
            subtitle: Text('Versión instalada: $version'),
            onTap: () async {
              Navigator.pop(hoja);
              final r = await buscarActualizacion(forzar: true);
              if (!context.mounted) return;
              avisar(
                  context,
                  r == 'nueva'
                      ? 'Hay una versión nueva, mira arriba'
                      : r == 'al_dia'
                          ? 'Ya tienes la última versión'
                          : 'No se pudo revisar ahora');
            },
          ),
          const ListTile(title: Text('Color de tus mensajes')),
          Wrap(alignment: WrapAlignment.center, spacing: 6, children: [
            ActionChip(
              label: const Text('El de mi estilo'),
              onPressed: () {
                Navigator.pop(hoja);
                ponerColor(null);
              },
            ),
            for (final c in colores)
              GestureDetector(
                onTap: () {
                  Navigator.pop(hoja);
                  ponerColor(c);
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: CircleAvatar(radius: 16, backgroundColor: Color(c)),
                ),
              ),
          ]),
          ...opcionesCuenta(context, hoja),
          ListTile(
            leading: const Icon(Icons.feedback_outlined),
            title: const Text('Sugerencias y bugs'),
            subtitle: Text('Cuéntanos qué mejorar o qué falla',
                style: TextStyle(color: gris)),
            onTap: () {
              Navigator.pop(hoja);
              abrir<void>(context, const PantallaSugerencias());
            },
          ),
          ListTile(
            leading: const Icon(Icons.how_to_vote_outlined),
            title: const Text('Encuesta de adornos'),
            subtitle: Text('Di cuáles animaciones y marcos te gustan',
                style: TextStyle(color: gris)),
            onTap: () {
              Navigator.pop(hoja);
              abrir<void>(context, const PantallaEncuesta());
            },
          ),
          if (!esPlay)
          ListTile(
            leading: const Icon(Icons.favorite),
            title: const Text('Apoyar el proyecto'),
            onTap: () {
              Navigator.pop(hoja);
              abrir<void>(context, const Apoyo());
            },
          ),
          ListTile(
            leading: const Icon(Icons.block),
            title: const Text('Personas bloqueadas'),
            onTap: () {
              Navigator.pop(hoja);
              desbloquear();
            },
          ),
        ]),
      ),
    );
  }

  Widget campana() {
    return ValueListenableBuilder<int>(
      valueListenable: avisosNuevos,
      builder: (context, nuevos, _) => IconButton(
        tooltip: 'Notificaciones',
        onPressed: () {
          FocusScope.of(context).unfocus();
          abrir<void>(context, Avisos(usuario: widget.usuario));
        },
        icon: Badge(
          isLabelVisible: nuevos > 0,
          label: Text('$nuevos'),
          child: const Icon(Icons.notifications),
        ),
      ),
    );
  }

  Widget pestana(int i, String nombre) {
    final activa = pagina == i;
    return Expanded(
      child: InkWell(
        onTap: () => paginas.animateToPage(i,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic),
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                  width: 2,
                  color: activa ? tema.acento : Colors.transparent),
            ),
          ),
          child: ValueListenableBuilder<int>(
            valueListenable: privadosNuevos,
            builder: (context, sin, _) => Badge(
              isLabelVisible: i == 1 && sin > 0,
              label: Text('$sin'),
              offset: const Offset(18, -4),
              child: Text(nombre,
                  style: TextStyle(color: activa ? plata : gris)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra(
        pagina == 0 ? 'Chat general' : (pagina == 1 ? 'Privados' : 'Juegos'),
        logo: const LogoTribal(lado: 40),
        acciones: [
          if (pagina == 0)
            BotonReiniciarChat(alTocar: () => reiniciarChat.value++),
          IconButton(
            tooltip: 'Quién está conectado',
            onPressed: () =>
                abrir<void>(context, Conectados(usuario: widget.usuario)),
            icon: const Icon(Icons.people),
          ),
          IconButton(
            tooltip: 'Buscar personas',
            onPressed: () => abrir<void>(
                context, BuscarPersonas(usuario: widget.usuario)),
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: 'Ajustes',
            onPressed: ajustes,
            icon: const Icon(Icons.settings),
          ),
          campana(),
        ],
        abajo: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Column(children: [
            const Separador(),
            Row(children: [
              pestana(0, 'General'),
              pestana(1, 'Privados'),
              pestana(2, 'Juegos'),
            ]),
          ]),
        ),
      ),
      body: PageView(
        controller: paginas,
        onPageChanged: (i) {
          FocusScope.of(context).unfocus();
          setState(() => pagina = i);
        },
        children: [
          Conversacion(usuario: widget.usuario),
          ListaPrivados(usuario: widget.usuario),
          const PantallaMundo(incrustado: true),
        ],
      ),
    );
  }
}

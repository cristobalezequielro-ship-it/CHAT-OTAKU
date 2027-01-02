import 'package:flutter/material.dart';
import 'notificaciones.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';
import 'privados.dart';
import 'perfil.dart';

const textosAviso = {
  'estrella': 'te dejó una estrella',
  'nombre': 'cambió su nombre',
  'foto': 'cambió su foto',
  'descripcion': 'cambió su descripción',
  'privado': 'te mandó un mensaje privado',
  'diario': 'abrió tu diario',
  'comentario': 'comentó en tu perfil',
  'mencion': 'te mencionó en el chat general',
  'amigo': '💖 (tu mejor amigo) escribió en el chat general',
};

const textosAjuste = {
  'estrella': 'Cuando me dejen una estrella',
  'nombre': 'Cuando alguien que sigo cambie su nombre',
  'foto': 'Cuando alguien que sigo cambie su foto',
  'descripcion': 'Cuando alguien que sigo cambie su descripción',
  'privado': 'Cuando me manden un mensaje privado',
  'comentario': 'Cuando comenten en mi perfil',
  'mencion': 'Cuando me mencionen con @',
  'amigo': 'Cuando un mejor amigo escriba en el chat general',
};

class Avisos extends StatefulWidget {
  const Avisos({super.key, required this.usuario});
  final User usuario;

  @override
  State<Avisos> createState() => _AvisosState();
}

class _AvisosState extends State<Avisos> {
  List<Map<String, dynamic>>? lista;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final respuesta = await db.rpc('mis_avisos') as List;
      final filas = [
        for (final f in respuesta) Map<String, dynamic>.from(f as Map)
      ];
      if (mounted) setState(() => lista = filas);
      await db.from('avisos').update({'leido': true}).eq('leido', false);
    } catch (e) {
      if (mounted) {
        setState(() => lista = []);
        avisar(context, textoError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filas = lista;
    return Scaffold(
      appBar: barra('Notificaciones', acciones: [
        IconButton(
          tooltip: 'Configurar',
          onPressed: () => abrir<void>(context, const AjustesAvisos()),
          icon: const Icon(Icons.tune),
        ),
      ]),
      body: filas == null
          ? const Center(child: CircularProgressIndicator())
          : filas.isEmpty
              ? Center(
                  child: Text('Todavía no tienes notificaciones',
                      style: TextStyle(color: gris)))
              : ListView(children: [
                  for (final a in filas)
                    ListTile(
                      leading: Avatar(
                          ruta: a['foto'] as String?,
                          color: colorDe((a['color'] as num?) ?? colorAuto),
                          radio: 20),
                      title: Text('${a['nombre']} ${textosAviso[a['tipo']]}',
                          style: TextStyle(
                              color: a['leido'] as bool ? gris : plata)),
                      trailing: a['leido'] as bool
                          ? null
                          : Icon(Icons.circle, size: 10, color: morado),
                      onTap: () => abrir<void>(
                          context,
                          a['tipo'] == 'privado'
                              ? ChatPrivado(
                                  usuario: widget.usuario,
                                  otro: a['de'] as String,
                                  nombre: a['nombre'] as String,
                                  foto: a['foto'] as String?)
                              : VerPerfil(
                                  id: a['tipo'] == 'comentario'
                                      ? widget.usuario.id
                                      : a['de'] as String,
                                  usuario: widget.usuario)),
                    ),
                ]),
    );
  }
}

class AjustesAvisos extends StatefulWidget {
  const AjustesAvisos({super.key});

  @override
  State<AjustesAvisos> createState() => _AjustesAvisosState();
}

class _AjustesAvisosState extends State<AjustesAvisos> {
  Map<String, bool>? ajustes;
  bool pushPrivados = true;
  bool pushGeneral = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final fila = await db.from('ajustes_avisos').select().maybeSingle();
      final push = await db.from('ajustes_push').select().maybeSingle();
      if (mounted) {
        pushPrivados = push == null ? true : push['privados'] as bool;
        pushGeneral = push == null ? true : push['general'] as bool;
        setState(() => ajustes = {
              for (final k in textosAjuste.keys)
                k: fila == null ? true : fila[k] as bool,
            });
      }
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> cambiarPush(bool privados, bool general) async {
    setState(() {
      pushPrivados = privados;
      pushGeneral = general;
    });
    try {
      await db.from('ajustes_push').upsert({
        'usuario': db.auth.currentUser!.id,
        'privados': privados,
        'general': general,
      });
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  Future<void> cambiar(String clave, bool valor) async {
    setState(() => ajustes![clave] = valor);
    try {
      await db.from('ajustes_avisos').upsert({
        'usuario': db.auth.currentUser!.id,
        ...ajustes!,
      });
    } catch (e) {
      if (mounted) avisar(context, textoError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = ajustes;
    return Scaffold(
      appBar: barra('Avisarme'),
      body: a == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text('Notificaciones del celular (cuando la app está cerrada)',
                    style: titulo(16)),
              ),
              ValueListenableBuilder<String>(
                valueListenable: estadoNotificaciones,
                builder: (_, estado, __) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(estado, style: TextStyle(color: gris, fontSize: 12)),
                ),
              ),
              SwitchListTile(
                title: const Text('Mensajes privados'),
                value: pushPrivados,
                onChanged: (v) => cambiarPush(v, pushGeneral),
              ),
              SwitchListTile(
                title: const Text('Chat general'),
                subtitle: const Text('Como máximo 1 aviso cada 5 minutos'),
                value: pushGeneral,
                onChanged: (v) => cambiarPush(pushPrivados, v),
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text('Avisos dentro de la app (campana)', style: titulo(16)),
              ),
              for (final entrada in textosAjuste.entries)
                SwitchListTile(
                  title: Text(entrada.value),
                  value: a[entrada.key]!,
                  onChanged: (v) => cambiar(entrada.key, v),
                ),
            ]),
    );
  }
}

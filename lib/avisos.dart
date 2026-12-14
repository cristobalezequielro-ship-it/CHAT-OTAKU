import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'estilo.dart';
import 'main.dart';
import 'perfil.dart';

const textosAviso = {
  'estrella': 'te dejó una estrella',
  'nombre': 'cambió su nombre',
  'foto': 'cambió su foto',
  'descripcion': 'cambió su descripción',
};

const textosAjuste = {
  'estrella': 'Cuando me dejen una estrella',
  'nombre': 'Cuando alguien que sigo cambie su nombre',
  'foto': 'Cuando alguien que sigo cambie su foto',
  'descripcion': 'Cuando alguien que sigo cambie su descripción',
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
      final filas = await db
          .from('avisos')
          .select()
          .order('id', ascending: false)
          .limit(50);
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
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title:
            const Text('NOTIFICACIONES', style: TextStyle(letterSpacing: 3)),
        actions: [
          IconButton(
            tooltip: 'Configurar',
            onPressed: () => abrir<void>(context, const AjustesAvisos()),
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: filas == null
          ? const Center(child: CircularProgressIndicator())
          : filas.isEmpty
              ? const Center(
                  child: Text('Todavía no tienes notificaciones',
                      style: TextStyle(color: gris)))
              : ListView(children: [
                  for (final a in filas)
                    ListTile(
                      leading: Icon(
                        a['tipo'] == 'estrella' ? Icons.star : Icons.edit,
                        color: a['leido'] as bool ? gris : morado,
                      ),
                      title: Text('${a['nombre']} ${textosAviso[a['tipo']]}'),
                      onTap: () => abrir<void>(
                          context,
                          VerPerfil(
                              id: a['de'] as String, usuario: widget.usuario)),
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

  @override
  void initState() {
    super.initState();
    cargar();
  }

  Future<void> cargar() async {
    try {
      final fila = await db.from('ajustes_avisos').select().maybeSingle();
      if (mounted) {
        setState(() => ajustes = {
              for (final k in textosAjuste.keys)
                k: fila == null ? true : fila[k] as bool,
            });
      }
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
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('AVISARME', style: TextStyle(letterSpacing: 4)),
      ),
      body: a == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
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

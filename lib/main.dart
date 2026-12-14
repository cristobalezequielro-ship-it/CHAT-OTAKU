import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat.dart';
import 'diario.dart';
import 'estilo.dart';
import 'perfil.dart';

const urlProyecto = 'https://ftadildzufairflfofqg.supabase.co';
const clavePublica = 'sb_publishable_WrSiiN3Ny4lBPYemUbSNSQ_jlujrQtu';
const regreso = 'com.chatotaku.app://login';
const version = String.fromEnvironment('VERSION', defaultValue: 'local');

SupabaseClient get db => Supabase.instance.client;

/// Sube de número cada vez que se bloquea o desbloquea a alguien
final cambiosBloqueo = ValueNotifier<int>(0);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: urlProyecto, anonKey: clavePublica);
  runApp(const App());
}

void avisar(BuildContext context, String texto) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
}

String textoError(Object e) => e is PostgrestException ? e.message : '$e';

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chat Otaku Radio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: morado,
        scaffoldBackgroundColor: Colors.transparent,
      ),
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => Fondo(child: child!),
      home: StreamBuilder<AuthState>(
        stream: db.auth.onAuthStateChange,
        builder: (context, estado) {
          final sesion = db.auth.currentSession;
          return sesion == null
              ? Inicio(error: estado.error?.toString())
              : Principal(
                  key: ValueKey(sesion.user.id), usuario: sesion.user);
        },
      ),
    );
  }
}

class Inicio extends StatelessWidget {
  const Inicio({super.key, this.error});
  final String? error;

  Future<void> entrar(BuildContext context) async {
    try {
      await db.auth.signInWithOAuth(OAuthProvider.google, redirectTo: regreso);
    } catch (e) {
      if (context.mounted) avisar(context, 'No se pudo entrar: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(children: [
              const Sigilo(ancho: 300, alto: 240),
              const SizedBox(height: 24),
              const Text('CHAT OTAKU\nRADIO',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 28, letterSpacing: 7, color: plata)),
              const SizedBox(height: 8),
              const Text('entra a tu mundo',
                  style: TextStyle(color: gris, letterSpacing: 2)),
              const SizedBox(height: 32),
              Boton('Entrar con Google', () => entrar(context)),
              if (error != null) ...[
                const SizedBox(height: 24),
                SelectableText('No se pudo entrar:\n$error',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFFF8095))),
              ],
              const SizedBox(height: 24),
              const Text('v$version',
                  style: TextStyle(color: gris, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }
}

class Principal extends StatefulWidget {
  const Principal({super.key, required this.usuario});
  final User usuario;

  @override
  State<Principal> createState() => _PrincipalState();
}

class _PrincipalState extends State<Principal> {
  int pestana = 0;
  int visitas = 0;
  int visitasDiario = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: pestana, children: [
        Chat(usuario: widget.usuario),
        visitasDiario == 0
            ? const SizedBox()
            : Diario(
                key: ValueKey('diario$visitasDiario'),
                miId: widget.usuario.id),
        VerPerfil(
            key: ValueKey(visitas),
            id: widget.usuario.id,
            usuario: widget.usuario),
      ]),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF0D0C12),
        selectedIndex: pestana,
        onDestinationSelected: (i) {
          FocusScope.of(context).unfocus();
          setState(() {
            // Al salir del diario se vuelve a cerrar
            if (pestana == 1 && i != 1) {
              db.rpc('cerrar_diario').then((_) {}, onError: (_) {});
              visitasDiario++;
            }
            if (i == 1 && visitasDiario == 0) visitasDiario = 1;
            pestana = i;
            if (i == 2) visitas++;
          });
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.forum), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.lock), label: 'Diario'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Mi perfil'),
        ],
      ),
    );
  }
}

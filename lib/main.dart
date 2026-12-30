import 'dart:async';

import 'package:flutter/material.dart';
import 'cuenta.dart';
import 'huella.dart';
import 'notificaciones.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat.dart';
import 'actualizar.dart';
import 'configuracion.dart';
import 'aviso_pv.dart';
import 'migrar_play.dart';
import 'estilo.dart';
import 'perfil.dart';

const urlProyecto = 'https://ftadildzufairflfofqg.supabase.co';
const clavePublica = 'sb_publishable_WrSiiN3Ny4lBPYemUbSNSQ_jlujrQtu';
const regreso = 'com.chatotaku.app://login';
const version = String.fromEnvironment('VERSION', defaultValue: 'local');

/// Verdadero solo en la versión que se sube a Google Play (sin actualizador de GitHub ni donaciones)
const esPlay = bool.fromEnvironment('PLAY');

SupabaseClient get db => Supabase.instance.client;

/// Sube de número cada vez que se bloquea o desbloquea a alguien
final cambiosBloqueo = ValueNotifier<int>(0);

/// Notificaciones sin leer
final avisosNuevos = ValueNotifier<int>(0);
final privadosNuevos = ValueNotifier<int>(0);

/// Panel de admin: solo aparece para cuentas con admin = true
final esAdmin = ValueNotifier<bool>(false);
final esMega = ValueNotifier<bool>(false);
final conteoAdmin = ValueNotifier<int>(0);

Future<void> revisarAdmin() async {
  try {
    final soy = await db.rpc('soy_admin') as bool;
    esAdmin.value = soy;
    if (soy) {
      try {
        esMega.value = (await db.rpc('soy_mega')) == true;
      } catch (_) {}
      final filas = await db.rpc('admin_conteo') as List;
      if (filas.isNotEmpty) {
        final f = filas.first as Map;
        conteoAdmin.value =
            (f['pendientes'] as num).toInt() + (f['alertas'] as num).toInt();
      }
    }
  } catch (_) {}
}

/// Baja el teclado al entrar o salir de cualquier pantalla o menú
class QuitarTeclado extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      FocusManager.instance.primaryFocus?.unfocus();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      FocusManager.instance.primaryFocus?.unfocus();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final configuracion = await cargarConfiguracion(urlProyecto, clavePublica);
  if (configuracion.mantenimiento.isNotEmpty) {
    runApp(PantallaMantenimiento(
        texto: configuracion.mantenimiento, reintentar: () => main()));
    return;
  }
  await Supabase.initialize(
      url: configuracion.url, anonKey: configuracion.clave);
  await cargarTema();
  runApp(const App());
}

void avisar(BuildContext context, String texto) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
}

String textoError(Object e) {
  if (e is PostgrestException) return e.message;
  final t = '$e';
  if (t.contains('connection abort') ||
      t.contains('SocketException') ||
      t.contains('ClientException') ||
      t.contains('Failed host lookup') ||
      t.contains('TimeoutException') ||
      t.contains('Connection closed') ||
      t.contains('Connection reset')) {
    return 'Sin conexión. Revisa tu internet e inténtalo de nuevo';
  }
  return t;
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Tema>(
      valueListenable: temaActual,
      builder: (context, actual, _) => app(actual),
    );
  }

  Widget app(Tema actual) {
    return MaterialApp(
      title: 'Chat Otaku',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: actual.claro ? Brightness.light : Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: actual.acento,
          brightness: actual.claro ? Brightness.light : Brightness.dark,
          surface: Color.alphaBlend(actual.carta, actual.fondo),
          primary: actual.brillo,
        ),
        scaffoldBackgroundColor: Colors.transparent,
        // Los avisitos salen arriba de todo sin tapar donde escribes
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 140),
        ),
      ),
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      navigatorObservers: [QuitarTeclado()],
      builder: (context, child) => Fondo(
        // Tocar fuera de un campo de texto baja el teclado
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: child!,
        ),
      ),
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
        child: Esquinas(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Column(children: [
                const LogoTribal(lado: 270),
                const SizedBox(height: 16),
                Text('Chat Otaku', style: titulo(38)),
                const SizedBox(height: 6),
                Text('radio · chat · anime',
                    style: TextStyle(color: gris, letterSpacing: 4)),
                const SizedBox(height: 16),
                const SizedBox(width: 260, child: Separador()),
                const SizedBox(height: 28),
                Boton('Entrar con Google', () => entrar(context)),
                if (error != null) ...[
                  const SizedBox(height: 24),
                  SelectableText('No se pudo entrar:\n$error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFFF8095))),
                ],
                const SizedBox(height: 24),
                Text('v$version',
                    style: TextStyle(color: gris, fontSize: 12)),
              ]),
            ),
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

class _PrincipalState extends State<Principal> with WidgetsBindingObserver {
  int pestana = 0;
  final refrescarPerfil = ValueNotifier<int>(0);
  StreamSubscription<List<Map<String, dynamic>>>? avisos;
  Timer? relojAdmin;
  Timer? latido;
  StreamSubscription<List<Map<String, dynamic>>>? entregas;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    buscarActualizacion();
    registrarDispositivo();
    iniciarNotificaciones();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await mostrarAdvertencias(context);
      if (mounted) await avisoMigrarPlay(context);
    });
    latir();
    latido = Timer.periodic(const Duration(seconds: 75), (_) => latir());
    entregas = db
        .from('privados')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(1)
        .listen((filas) {
      entregar();
      revisarNuevoPrivado(filas);
    }, onError: (_) {});
    miTemaPerfil.addListener(sincronizarTema);
    revisarAdmin();
    // Los admins se revisan cada minuto; el resto, cada 5 (menos carga para la base de datos)
    relojAdmin = Timer.periodic(const Duration(seconds: 60), (_) {
      if (esAdmin.value || ++tickAdmin % 5 == 0) revisarAdmin();
    });
    avisos = db
        .from('avisos')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false)
        .limit(50)
        .listen((filas) {
      final nuevas = filas.where((a) => a['leido'] == false);
      avisosNuevos.value = nuevas.where((a) => a['tipo'] != 'privado').length;
      privadosNuevos.value =
          nuevas.where((a) => a['tipo'] == 'privado').length;
    }, onError: (_) {});
  }

  int tickAdmin = 0;
  int? ultimoPv;

  /// Muestra el aviso animado cuando llega un mensaje privado nuevo
  void revisarNuevoPrivado(List<Map<String, dynamic>> filas) {
    if (filas.isEmpty) {
      ultimoPv ??= 0;
      return;
    }
    final f = filas.first;
    final id = (f['id'] as num).toInt();
    if (ultimoPv == null) {
      ultimoPv = id; // la primera lectura son mensajes viejos
      return;
    }
    if (id <= ultimoPv!) return;
    ultimoPv = id;
    if (f['para'] != widget.usuario.id || f['de'] == widget.usuario.id) return;
    if (chatAbierto.value == f['de']) return;
    avisoPrivado.value = f;
  }

  /// En la pestaña Perfil se ve tu estilo de perfil; en las demás, el de tu app
  void sincronizarTema([Object? destino]) {
    final p = destino is int ? destino : pestana;
    if (p == 1 && miTemaPerfil.value != null) {
      temaTemporal('mio', temaPorId(miTemaPerfil.value));
    } else {
      quitarTemaTemporal('mio');
    }
  }

  /// Avisa que sigues en la app y que los mensajes ya te llegaron
  void latir() {
    db.rpc('latir').then((_) {}, onError: (_) {});
    entregar();
  }

  void entregar() {
    db.rpc('entregar_privados').then((_) {}, onError: (_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed) {
      buscarActualizacion();
      latir();
      revisarAdmin();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    miTemaPerfil.removeListener(sincronizarTema);
    quitarTemaTemporal('mio');
    latido?.cancel();
    entregas?.cancel();
    avisos?.cancel();
    relojAdmin?.cancel();
    esAdmin.value = false;
    esMega.value = false;
    conteoAdmin.value = 0;
    avisosNuevos.value = 0;
    privadosNuevos.value = 0;
    super.dispose();
  }

  /// Las pestañas se desvanecen una en otra sin perder lo que había
  Widget capa(int i, Widget hijo) {
    final activa = pestana == i;
    return IgnorePointer(
      ignoring: !activa,
      child: AnimatedOpacity(
        opacity: activa ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        child: TickerMode(enabled: activa, child: hijo),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(fit: StackFit.expand, children: [
        Column(children: [
        const BannerActualizar(),
        Expanded(
            child: Fondo(
                animado: true,
                child: Stack(fit: StackFit.expand, children: [
        capa(0, Chat(usuario: widget.usuario)),
        capa(
            1,
            VerPerfil(
                id: widget.usuario.id,
                usuario: widget.usuario,
                refrescar: refrescarPerfil)),
      ]))),
      ]),
        Align(
            alignment: Alignment.topCenter,
            child: AvisoPrivadoFlotante(usuario: widget.usuario)),
      ]),
      bottomNavigationBar: NavigationBar(
        backgroundColor: tema.fondo,
        indicatorColor: tema.acento.withAlpha(120),
        selectedIndex: pestana,
        onDestinationSelected: (i) {
          FocusScope.of(context).unfocus();
          sincronizarTema(i);
          setState(() {
            pestana = i;
            FocusManager.instance.primaryFocus?.unfocus();
            if (i == 1) refrescarPerfil.value++;
          });
        },
        destinations: [
          NavigationDestination(
              icon: ValueListenableBuilder<int>(
                valueListenable: privadosNuevos,
                builder: (_, sin, __) => Badge(
                  isLabelVisible: sin > 0,
                  label: Text('$sin'),
                  child: const Icon(Icons.forum),
                ),
              ),
              label: 'Chat'),
          const NavigationDestination(
              icon: Icon(Icons.person), label: 'Perfil'),
        ],
      ),
    );
  }
}

import 'dart:math';
import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const urlProyecto = 'https://ftadildzufairflfofqg.supabase.co';
const clavePublica = 'sb_publishable_WrSiiN3Ny4lBPYemUbSNSQ_jlujrQtu';
const regreso = 'com.chatotaku.app://login';

const plata = Color(0xFFE8ECF5);
const gris = Color(0xFF9AA1B2);
const colores = [0xFFE8ECF5, 0xFFA98BEA, 0xFF6F4FB8, 0xFFA3263F, 0xFF5D6678];

SupabaseClient get db => Supabase.instance.client;

const version = String.fromEnvironment('VERSION', defaultValue: 'local');
final regresoRecibido = ValueNotifier<String>('sin regreso de Google');

// Solo muestra los nombres de los datos, nunca los códigos
void anotarRegreso(Uri enlace) {
  final datos = {...enlace.queryParameters};
  if (enlace.fragment.isNotEmpty) {
    datos.addAll(Uri.splitQueryString(enlace.fragment));
  }
  final error = datos['error_description'];
  regresoRecibido.value = 'regreso: ${enlace.scheme}://${enlace.host}\n'
      'datos: ${datos.keys.join(', ')}'
      '${error == null ? '' : '\n$error'}';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: urlProyecto, anonKey: clavePublica);
  AppLinks().uriLinkStream.listen(anotarRegreso);
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chat Otaku Radio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFFA98BEA),
        scaffoldBackgroundColor: Colors.transparent,
      ),
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.5),
            radius: 1.1,
            colors: [Color(0xFF221C33), Color(0xFF060608)],
          ),
        ),
        child: child,
      ),
      home: StreamBuilder<AuthState>(
        stream: db.auth.onAuthStateChange,
        builder: (context, estado) {
          final sesion = db.auth.currentSession;
          return sesion == null
              ? Inicio(error: estado.error?.toString())
              : Perfil(key: ValueKey(sesion.user.id), usuario: sesion.user);
        },
      ),
    );
  }
}

void avisar(BuildContext context, String texto) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
}

class Estrella extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final centro = size.center(Offset.zero);
    final radio = size.shortestSide / 2;
    const largos = [1.0, 0.35, 0.62, 0.3, 0.82, 0.3, 0.62, 0.35];
    final camino = Path();
    for (var i = 0; i < 16; i++) {
      final angulo = -pi / 2 + i * pi / 8;
      final largo = i.isEven ? radio * largos[i ~/ 2] : radio * 0.09;
      final punto = centro + Offset(cos(angulo), sin(angulo)) * largo;
      i == 0
          ? camino.moveTo(punto.dx, punto.dy)
          : camino.lineTo(punto.dx, punto.dy);
    }
    camino.close();
    final pintura = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white, Color(0xFF666D7C), Colors.white, Color(0xFF8D74C9)],
      ).createShader(Offset.zero & size);
    canvas.drawPath(camino, pintura);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class Boton extends StatelessWidget {
  const Boton(this.texto, this.alTocar, {super.key});
  final String texto;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: plata,
          foregroundColor: Colors.black,
          shape: BeveledRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: alTocar,
        child: Text(texto, style: const TextStyle(letterSpacing: 2)),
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
              CustomPaint(size: const Size(260, 260), painter: Estrella()),
              const SizedBox(height: 32),
              const Text('CHAT OTAKU\nRADIO',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28, letterSpacing: 7, color: plata)),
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
              ValueListenableBuilder<String>(
                valueListenable: regresoRecibido,
                builder: (_, texto, __) => SelectableText('v$version\n$texto',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: gris, fontSize: 12)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class Perfil extends StatefulWidget {
  const Perfil({super.key, required this.usuario});
  final User usuario;

  @override
  State<Perfil> createState() => _PerfilState();
}

class _PerfilState extends State<Perfil> {
  final nombre = TextEditingController();
  DateTime? nacimiento;
  int color = colores.first;
  int estrellas = 0;
  bool nuevo = true;
  bool cargando = true;
  bool fallo = false;
  bool guardando = false;

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    nombre.dispose();
    super.dispose();
  }

  Future<void> cargar() async {
    setState(() {
      cargando = true;
      fallo = false;
    });
    try {
      final fila = await db
          .from('perfiles')
          .select()
          .eq('id', widget.usuario.id)
          .maybeSingle();
      if (fila != null) {
        nuevo = false;
        nombre.text = fila['nombre'] as String;
        nacimiento = DateTime.parse(fila['nacimiento'] as String);
        color = (fila['color'] as num).toInt();
        estrellas = (fila['estrellas'] as num).toInt();
      }
    } catch (e) {
      fallo = true;
    }
    if (mounted) setState(() => cargando = false);
  }

  Future<void> elegirFecha() async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: DateTime(2005),
      firstDate: DateTime(1930),
      lastDate: DateTime.now(),
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (fecha != null && mounted) setState(() => nacimiento = fecha);
  }

  Future<void> guardar() async {
    if (nombre.text.trim().isEmpty || nacimiento == null) {
      avisar(context, 'Pon tu nombre y tu fecha de nacimiento');
      return;
    }
    setState(() => guardando = true);
    try {
      final datos = {'nombre': nombre.text.trim(), 'color': color};
      if (nuevo) {
        await db.from('perfiles').insert({
          ...datos,
          'id': widget.usuario.id,
          'nacimiento': nacimiento!.toIso8601String().substring(0, 10),
        });
        nuevo = false;
      } else {
        await db.from('perfiles').update(datos).eq('id', widget.usuario.id);
      }
      if (mounted) avisar(context, 'Guardado');
    } catch (e) {
      if (mounted) avisar(context, 'No se pudo guardar: $e');
    }
    if (mounted) setState(() => guardando = false);
  }

  @override
  Widget build(BuildContext context) {
    if (cargando) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (fallo) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('No se pudo cargar tu perfil'),
              const SizedBox(height: 16),
              Boton('Reintentar', cargar),
            ]),
          ),
        ),
      );
    }
    final foto = widget.usuario.userMetadata?['avatar_url'] as String?;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('MI PERFIL', style: TextStyle(letterSpacing: 5)),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: () => db.auth.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Center(
          child: CustomPaint(
            painter: Estrella(),
            child: Padding(
              padding: const EdgeInsets.all(50),
              child: CircleAvatar(
                radius: 50,
                backgroundColor: Color(color),
                child: CircleAvatar(
                  radius: 47,
                  backgroundImage: foto == null ? null : NetworkImage(foto),
                ),
              ),
            ),
          ),
        ),
        Text('★ $estrellas estrellas',
            textAlign: TextAlign.center, style: const TextStyle(color: gris)),
        const SizedBox(height: 16),
        TextField(
          controller: nombre,
          maxLength: 24,
          decoration: const InputDecoration(labelText: 'Tu nombre'),
        ),
        if (nuevo) ...[
          OutlinedButton(
            onPressed: elegirFecha,
            child: Text(nacimiento == null
                ? 'Fecha de nacimiento'
                : '${nacimiento!.day}/${nacimiento!.month}/${nacimiento!.year}'),
          ),
          const Text('Revísala bien, después no se puede cambiar.',
              textAlign: TextAlign.center, style: TextStyle(color: gris)),
        ],
        const SizedBox(height: 24),
        const Text('Color de tu burbuja', style: TextStyle(color: gris)),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          for (final c in colores)
            GestureDetector(
              onTap: () => setState(() => color = c),
              child: CircleAvatar(
                backgroundColor: Color(c),
                child: color == c
                    ? const Icon(Icons.check, color: Colors.black)
                    : null,
              ),
            ),
        ]),
        const SizedBox(height: 32),
        Boton('Guardar', guardando ? null : guardar),
      ]),
    );
  }
}

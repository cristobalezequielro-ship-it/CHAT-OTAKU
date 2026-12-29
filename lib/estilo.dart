import 'dart:math';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:shared_preferences/shared_preferences.dart';

import 'adornos.dart';
import 'main.dart';
import 'marcos.dart';

/// Los estilos que cada quien puede elegir
class Tema {
  const Tema(this.id, this.nombre, this.detalle, this.fondo, this.carta,
      this.linea, this.texto, this.tenue, this.acento, this.brillo,
      {this.degradado, this.lustre = false, this.claro = false});
  final String id, nombre, detalle;
  final Color fondo, carta, linea, texto, tenue, acento, brillo;

  /// Fondo con franjas de colores (cromo, tornasol, cristal...)
  final List<Color>? degradado;

  /// Brillo de vidrio en la parte de arriba
  final bool lustre;

  /// Estilo claro (pasteles)
  final bool claro;
}

const temas = [
  Tema('emo', 'Emo neutro', 'gris, hueso y vino apagado', Color(0xFF0E0E10),
      Color(0xFF17171A), Color(0xFF2C2C31), Color(0xFFDCD9D4),
      Color(0xFF85828A), Color(0xFF9D5C68), Color(0xFFB9B4AC)),
  Tema('voca', 'Vocaloid', 'turquesa y rosa', Color(0xFF0B0E1A),
      Color(0xFF141A2C), Color(0xFF263355), Color(0xFFEEF4FF),
      Color(0xFF8C97B5), Color(0xFF1FA79E), Color(0xFFFF6FAA)),
  Tema('sangre', 'Rojo y negro', 'oscuro e intenso', Color(0xFF0A0708),
      Color(0xFF161012), Color(0xFF38181D), Color(0xFFF0E6E6),
      Color(0xFF94797D), Color(0xFFA5121F), Color(0xFFE0484F)),
  Tema('lila', 'Lavanda', 'morado suave', Color(0xFF121019),
      Color(0xFF1C1927), Color(0xFF35304A), Color(0xFFECE8F6),
      Color(0xFF948CAB), Color(0xFF7A63B8), Color(0xFFC3B1F0)),
  Tema('cromo', 'Cromo', 'acero pulido con reflejos', Color(0xFF0A0C0F),
      Color(0xD9161A20), Color(0xFF4A5565), Color(0xFFEAF0F7),
      Color(0xFF8A94A3), Color(0xFF9FB3C8), Color(0xFFD6E2F0),
      degradado: [
        Color(0xFF0A0C0F),
        Color(0xFF2A313B),
        Color(0xFF0C0E12),
        Color(0xFF3A4452),
        Color(0xFF0A0C0F)
      ]),
  Tema('matecromo', 'Mate cromo', 'grafito mate, sin brillo', Color(0xFF101112),
      Color(0xFF1A1C1E), Color(0xFF34373A), Color(0xFFE4E6E8),
      Color(0xFF8A8D91), Color(0xFF7A838C), Color(0xFFBCC2C8),
      degradado: [Color(0xFF0F1011), Color(0xFF1D1F21), Color(0xFF121314)]),
  Tema('tornasol', 'Tornasol', 'cambia de color según cómo lo veas',
      Color(0xFF0B0A18), Color(0xCC15112A), Color(0xFF4B3A7A),
      Color(0xFFF0ECFF), Color(0xFF9A92BA), Color(0xFF38C7B8),
      Color(0xFFD79BFF),
      degradado: [
        Color(0xFF0B0A18),
        Color(0xFF2B1B4D),
        Color(0xFF0F3B45),
        Color(0xFF4A1F5E),
        Color(0xFF0B0A18)
      ]),
  Tema('aero', 'Frutiger Aero', 'agua, cielo y brillo de los 2000',
      Color(0xFF04243A), Color(0xB3083A52), Color(0x80A8F0FF),
      Color(0xFFEFFFFF), Color(0xFF9CCBD6), Color(0xFF3DDC97),
      Color(0xFF7FE7FF),
      lustre: true,
      degradado: [
        Color(0xFF04243A),
        Color(0xFF0A5C73),
        Color(0xFF0E8A7A),
        Color(0xFF063A52)
      ]),
  Tema('vidrio', 'Cristal líquido', 'vidrio esmerilado translúcido',
      Color(0xFF14101F), Color(0x33FFFFFF), Color(0x4DFFFFFF),
      Color(0xFFFFFFFF), Color(0xFFC9C5DB), Color(0xFFA9C8FF),
      Color(0xFFE6EEFF),
      lustre: true,
      degradado: [
        Color(0xFF14101F),
        Color(0xFF3A2A6B),
        Color(0xFF1E4F8F),
        Color(0xFF6B2F7E)
      ]),
  Tema('rosa', 'Rosa pastel', 'dulce y claro', Color(0xFFFFF1F5),
      Color(0xFFFFE0EA), Color(0xFFF3BFD0), Color(0xFF4A2F3B),
      Color(0xFF9C7A89), Color(0xFFE88FAE), Color(0xFFC2457A),
      claro: true),
  Tema('menta', 'Menta', 'verde suave y fresco', Color(0xFFF0FBF6),
      Color(0xFFDDF5EA), Color(0xFFB4E2CC), Color(0xFF23443A),
      Color(0xFF6F9A8A), Color(0xFF5CC9A0), Color(0xFF1F9C75),
      claro: true),
  Tema('lavacielo', 'Cielo y lavanda', 'azul y lila pastel', Color(0xFFF4F3FF),
      Color(0xFFE6E4FB), Color(0xFFC9C5F0), Color(0xFF2E2B52),
      Color(0xFF7C79A8), Color(0xFF8E9BFF), Color(0xFF5B5FD6),
      claro: true),
  Tema('durazno', 'Durazno', 'naranja cremoso', Color(0xFFFFF6EE),
      Color(0xFFFFE8D6), Color(0xFFF7CBA8), Color(0xFF4D3425),
      Color(0xFFA3826B), Color(0xFFFFA77A), Color(0xFFD9602B),
      claro: true),
];

/// Modo ligero: sin animaciones, para que todo sea más fluido y gaste menos batería
final modoLigero = ValueNotifier<bool>(false);

/// Falso cuando la app está en segundo plano: los relojes que consultan la
/// base de datos se saltan ese turno (menos batería y menos datos)
bool appActiva() {
  final e = WidgetsBinding.instance.lifecycleState;
  return e == null || e == AppLifecycleState.resumed || e == AppLifecycleState.inactive;
}

void ponerLigero(bool si) {
  modoLigero.value = si;
  SharedPreferences.getInstance()
      .then((p) => p.setBool('ligero', si), onError: (_) => false);
  _repintar();
}

final temaActual = ValueNotifier<Tema>(temas.first);

/// El estilo que tú elegiste para tu app (temaActual puede cambiar un rato
/// mientras ves el perfil de alguien con su propio estilo)
Tema temaBase = temas.first;
final _pilaTemas = <String, Tema?>{};

Tema temaPorId(String? id) =>
    temas.firstWhere((t) => t.id == id, orElse: () => temaBase);

void _aplicarPila() {
  Tema? arriba;
  for (final v in _pilaTemas.values) {
    arriba = v;
  }
  final destino = arriba ?? temaBase;
  if (!identical(temaActual.value, destino)) temaActual.value = destino;
}

void _programarTema() {
  WidgetsBinding.instance.addPostFrameCallback((_) => _aplicarPila());
  WidgetsBinding.instance.scheduleFrame();
}

/// Pone un estilo temporal (null = el de tu app) hasta que se quite con la misma clave
void temaTemporal(String clave, Tema? t) {
  _pilaTemas.remove(clave);
  _pilaTemas[clave] = t;
  _programarTema();
}

void quitarTemaTemporal(String clave) {
  _pilaTemas.remove(clave);
  _programarTema();
}

Tema get tema => temaActual.value;
Color get plata => tema.texto;
Color get gris => tema.tenue;
Color get morado => tema.brillo;

/// Color guardado que significa "el del estilo de cada quien"
const colorAuto = 4293455093;
int? colorMio;

Color colorDe(num valor) =>
    valor.toInt() == colorAuto ? tema.brillo : Color(valor.toInt());

/// Cómo se ven las burbujas del chat (solo en tu celular)
final estiloBurbuja = ValueNotifier<String>('limpia');
const estilosBurbuja = {
  'limpia': 'Limpia (redondeada)',
  'filo': 'Filo cibersigil',
  'barra': 'Barra simple',
  'neon': 'Neón',
};

void ponerEstiloBurbuja(String nuevo) {
  estiloBurbuja.value = nuevo;
  SharedPreferences.getInstance().then((p) => p.setString('burbuja_estilo', nuevo),
      onError: (_) => false);
  _repintar();
}

void _repintar() {
  // Vuelve a pintar todas las pantallas sin perder dónde estabas
  void marcar(Element e) {
    e.markNeedsBuild();
    e.visitChildren(marcar);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(marcar);
}

/// null = el color del estilo
Future<void> ponerColorMio(int? color) async {
  colorMio = color;
  _repintar();
  final p = await SharedPreferences.getInstance();
  if (color == null) {
    await p.remove('burbuja');
  } else {
    await p.setInt('burbuja', color);
  }
  final yo = db.auth.currentUser;
  if (yo != null) {
    await db
        .from('perfiles')
        .update({'color': color ?? colorAuto}).eq('id', yo.id);
  }
}

Future<void> cargarTema() async {
  try {
    final guardado = await SharedPreferences.getInstance();
    colorMio = guardado.getInt('burbuja');
    final id = guardado.getString('tema');
    temaBase = temas.firstWhere((t) => t.id == id, orElse: () => temas.first);
    temaActual.value = temaBase;
    estiloBurbuja.value = guardado.getString('burbuja_estilo') ?? 'limpia';
    modoLigero.value = guardado.getBool('ligero') ?? false;
    fondoAppTipo.value = guardado.getString('fondo_app') ?? 'ninguna';
    fondoAppColor.value = guardado.getInt('fondo_app_color') ?? colorAuto;
  } catch (_) {}
}

void ponerTema(Tema nuevo) {
  temaBase = nuevo;
  _aplicarPila();
  SharedPreferences.getInstance()
      .then((p) => p.setString('tema', nuevo.id), onError: (_) => false);
  // Al cambiar de estilo las burbujas vuelven al color del estilo
  ponerColorMio(null).then((_) {}, onError: (_) {});
}

TextStyle titulo([double tam = 22]) => TextStyle(
    fontFamily: 'serif',
    fontStyle: FontStyle.italic,
    fontSize: tam,
    color: plata);

/// Trazo cibersigil: una hoja curva que termina en punta por los dos lados
Path hoja(List<double> p, double ancho, [double centro = 0.5]) {
  Offset curva(double t) {
    final u = 1 - t;
    return Offset(p[0], p[1]) * (u * u * u) +
        Offset(p[2], p[3]) * (3 * u * u * t) +
        Offset(p[4], p[5]) * (3 * u * t * t) +
        Offset(p[6], p[7]) * (t * t * t);
  }

  final izquierda = <Offset>[];
  final derecha = <Offset>[];
  for (var i = 0; i <= 32; i++) {
    final t = i / 32;
    final d = curva(min(1.0, t + 0.001)) - curva(max(0.0, t - 0.001));
    final largo = d.distance == 0 ? 1.0 : d.distance;
    final s = pow(t, log(0.5) / log(centro)).toDouble();
    final grosor = ancho *
        pow(max(0.0, sin(pi * s)), t < centro ? 0.7 : 0.9).toDouble() /
        2;
    final normal = Offset(-d.dy / largo, d.dx / largo) * grosor;
    izquierda.add(curva(t) + normal);
    derecha.add(curva(t) - normal);
  }
  return Path()..addPolygon([...izquierda, ...derecha.reversed], true);
}

Path _espejo(Path p, double anchoTotal) => p.transform(
    (Matrix4.identity()
          ..setEntry(0, 0, -1)
          ..setEntry(0, 3, anchoTotal))
        .storage);

/// El logo: corazón con audífonos y sonido (lienzo de 400 x 400)
final Path _marcaLogo = () {
  const trazos = <List<double>>[
    [200, 352, 150, 308, 70, 250, 80, 178, 22, .45],
    [80, 178, 86, 122, 160, 108, 200, 168, 18, .55],
    [200, 168, 178, 128, 126, 142, 132, 186, 10, .3],
    [200, 58, 122, 52, 62, 104, 64, 190, 15, .6],
    [72, 162, 30, 178, 32, 240, 84, 264, 30, .5],
    [66, 188, 40, 160, 34, 122, 8, 92, 13, .25],
    [60, 232, 36, 252, 30, 292, 6, 316, 12, .25],
    [104, 268, 82, 296, 84, 330, 58, 366, 11, .3],
    [116, 76, 104, 60, 104, 38, 86, 14, 10, .25],
    [172, 60, 180, 48, 196, 38, 200, 6, 9, .45],
    [200, 352, 194, 362, 188, 372, 200, 398, 9, .5],
  ];
  final todo = Path();
  for (final t in trazos) {
    final h = hoja(t.sublist(0, 8), t[8], t[9]);
    todo.addPath(h, Offset.zero);
    todo.addPath(_espejo(h, 400), Offset.zero);
  }
  return todo;
}();

class PintorLogo extends CustomPainter {
  PintorLogo(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 424);
    canvas.translate(12, 12);
    final forma = Path()..addPath(_marcaLogo, Offset.zero);
    const barras = [
      [152.0, 16.0],
      [176.0, 34.0],
      [200.0, 50.0],
      [224.0, 34.0],
      [248.0, 16.0],
    ];
    for (var i = 0; i < barras.length; i++) {
      final x = barras[i][0];
      final alto = barras[i][1] * (0.72 + 0.28 * sin(2 * pi * (t + i * 0.19)));
      forma.addPath(
        Path()
          ..moveTo(x, 232 - alto)
          ..quadraticBezierTo(x + 7, 232, x, 232 + alto)
          ..quadraticBezierTo(x - 7, 232, x, 232 - alto),
        Offset.zero,
      );
    }
    final pulso = 0.5 - 0.5 * cos(2 * pi * t);
    const area = Rect.fromLTWH(0, 0, 400, 400);
    canvas.drawPath(
      forma,
      Paint()
        ..color = tema.acento.withAlpha(150 + (105 * pulso).round())
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 8 + 10 * pulso),
    );
    canvas.drawPath(
      forma,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white,
            tema.brillo,
            tema.acento,
            tema.brillo,
            Colors.white
          ],
          stops: const [0, .35, .55, .75, 1],
        ).createShader(area),
    );
    // Destello que recorre el metal
    final double avance = min(1.0, t / 0.65);
    final x = -260.0 + 780.0 * avance;
    canvas.drawPath(
      forma,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x00FFFFFF), Color(0xF2FFFFFF), Color(0x00FFFFFF)],
        ).createShader(Rect.fromLTWH(x, 0, 120, 400)),
    );
    const chispas = [
      [58.0, 66.0, 16.0, 0.0],
      [344.0, 128.0, 13.0, 0.33],
      [300.0, 338.0, 15.0, 0.66],
      [200.0, 110.0, 10.0, 0.5],
    ];
    for (final c in chispas) {
      final fase = (t + c[3]) % 1.0;
      final r = c[2] * max(0.0, sin(pi * (fase - 0.5) * 2));
      final cx = c[0];
      final cy = c[1];
      canvas.drawPath(
        Path()
          ..moveTo(cx, cy - r)
          ..quadraticBezierTo(cx, cy, cx + r, cy)
          ..quadraticBezierTo(cx, cy, cx, cy + r)
          ..quadraticBezierTo(cx, cy, cx - r, cy)
          ..quadraticBezierTo(cx, cy, cx, cy - r),
        Paint()..color = Colors.white,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PintorLogo old) => true;
}

class LogoTribal extends StatefulWidget {
  const LogoTribal({super.key, required this.lado});
  final double lado;

  @override
  State<LogoTribal> createState() => _LogoTribalState();
}

class _LogoTribalState extends State<LogoTribal>
    with SingleTickerProviderStateMixin {
  late final AnimationController control = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: control,
        builder: (_, __) => CustomPaint(
          size: Size.square(widget.lado),
          painter: PintorLogo(control.value),
        ),
      ),
    );
  }
}

class _PintorSeparador extends CustomPainter {
  _PintorSeparador(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 330, size.height / 22);
    const trazos = <List<double>>[
      [165, 10, 120, 10, 70, 4, 4, 11, 4, .2],
      [165, 4, 150, 22, 118, 20, 100, 8, 4, .4],
      [158, 9, 140, 0, 122, 2, 116, 10, 3, .5],
      [165, 0, 161, 8, 161, 14, 165, 22, 7, .5],
      [100, 9, 80, 20, 60, 18, 48, 14, 3, .3],
    ];
    final pintura = Paint()..color = color;
    for (final t in trazos) {
      final h = hoja(t.sublist(0, 8), t[8], t[9]);
      canvas.drawPath(h, pintura);
      canvas.drawPath(_espejo(h, 330), pintura);
    }
  }

  @override
  bool shouldRepaint(_PintorSeparador old) => old.color != color;
}

/// Línea tribal que va debajo de los títulos
class Separador extends StatelessWidget {
  const Separador({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
      width: double.infinity,
      height: 18,
      child: CustomPaint(painter: _PintorSeparador(tema.brillo)));
}

class _PintorEsquinas extends CustomPainter {
  _PintorEsquinas(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const trazos = <List<double>>[
      [4, 4, 40, 2, 64, 10, 98, 6, 7, .2],
      [4, 4, 2, 40, 10, 64, 6, 98, 7, .2],
      [8, 8, 36, 14, 40, 36, 24, 44, 5, .3],
      [8, 8, 14, 36, 36, 40, 44, 24, 5, .3],
    ];
    final pintura = Paint()..color = color;
    const lado = 78.0;
    for (final x in [1.0, -1.0]) {
      for (final y in [1.0, -1.0]) {
        canvas.save();
        canvas.translate(
            x > 0 ? 8 : size.width - 8, y > 0 ? 8 : size.height - 8);
        canvas.scale(x * lado / 100, y * lado / 100);
        for (final t in trazos) {
          canvas.drawPath(hoja(t.sublist(0, 8), t[8], t[9]), pintura);
        }
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_PintorEsquinas old) => old.color != color;
}

/// Adornos tribales en las cuatro esquinas
class Esquinas extends StatelessWidget {
  const Esquinas({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
      foregroundPainter: _PintorEsquinas(tema.brillo), child: child);
}

/// Animación de fondo de toda la app (solo se guarda en tu celular)
final fondoAppTipo = ValueNotifier<String>('ninguna');
final fondoAppColor = ValueNotifier<int>(colorAuto);

void ponerFondoApp(String tipo, int color) {
  fondoAppTipo.value = tipo;
  fondoAppColor.value = color;
  SharedPreferences.getInstance().then((p) {
    p.setString('fondo_app', tipo);
    p.setInt('fondo_app_color', color);
  }, onError: (_) {});
}

class Fondo extends StatelessWidget {
  const Fondo({super.key, required this.child, this.animado = false});
  final Widget child;
  final bool animado;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Tema>(
      valueListenable: temaActual,
      child: child,
      builder: (context, actual, hijo) => AnimatedContainer(
        duration: modoLigero.value
            ? Duration.zero
            : const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          gradient: actual.degradado != null
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: actual.degradado!)
              : RadialGradient(
                  center: const Alignment(0, -0.6),
                  radius: 1.2,
                  colors: [
                    Color.alphaBlend(actual.acento.withAlpha(38), actual.fondo),
                    actual.fondo
                  ],
                ),
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (actual.lustre)
            IgnorePointer(
              child: Align(
                alignment: Alignment.topCenter,
                child: FractionallySizedBox(
                  heightFactor: 0.42,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withAlpha(46),
                          Colors.white.withAlpha(0)
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          !animado
            ? hijo!
            : Stack(fit: StackFit.expand, children: [
                ValueListenableBuilder<String>(
                  valueListenable: fondoAppTipo,
                  builder: (context, tipo, _) => tipo == 'ninguna' ||
                          modoLigero.value
                      ? const SizedBox.shrink()
                      : IgnorePointer(
                          child: Opacity(
                            opacity: 0.45,
                            child: ValueListenableBuilder<int>(
                              valueListenable: fondoAppColor,
                              builder: (context, c, _) =>
                                  FondoAnimado(tipo, color: c),
                            ),
                          ),
                        ),
                ),
                hijo!,
              ]),
        ]),
      ),
    );
  }
}

/// Barra de arriba con título y línea tribal
AppBar barra(String texto,
    {List<Widget> acciones = const [],
    Widget? logo,
    Widget? subtitulo,
    PreferredSizeWidget? abajo}) {
  return AppBar(
    backgroundColor: Colors.transparent,
    titleSpacing: logo == null ? null : 12,
    title: Row(children: [
      if (logo != null) ...[logo, const SizedBox(width: 8)],
      Flexible(
        child: subtitulo == null
            ? Text(texto, style: titulo(), overflow: TextOverflow.ellipsis)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(texto, style: titulo(), overflow: TextOverflow.ellipsis),
                  subtitulo,
                ],
              ),
      ),
    ]),
    actions: acciones,
    bottom: abajo ??
        const PreferredSize(
            preferredSize: Size.fromHeight(18), child: Separador()),
  );
}

Future<T?> abrir<T>(BuildContext context, Widget pagina) {
  // Se baja el teclado para que no se quede flotando en la pantalla nueva
  FocusManager.instance.primaryFocus?.unfocus();
  return Navigator.push<T>(
    context,
    PageRouteBuilder<T>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, __, ___) => Fondo(animado: true, child: pagina),
      transitionsBuilder: (_, animacion, __, hijo) {
        final curva =
            CurvedAnimation(parent: animacion, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curva,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.08), end: Offset.zero)
                .animate(curva),
            child: hijo,
          ),
        );
      },
    ),
  );
}

/// Botón con un brillo que lo cruza
class Boton extends StatefulWidget {
  const Boton(this.texto, this.alTocar, {super.key, this.icono});
  final String texto;
  final VoidCallback? alTocar;
  final IconData? icono;

  @override
  State<Boton> createState() => _BotonState();
}

class _BotonState extends State<Boton> with SingleTickerProviderStateMixin {
  late final AnimationController control = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600))
    ..repeat();
  bool hundido = false;

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  void marcar(bool valor) => setState(() => hundido = valor);

  @override
  Widget build(BuildContext context) {
    final activo = widget.alTocar != null;
    return GestureDetector(
      onTap: widget.alTocar,
      onTapDown: (_) => marcar(true),
      onTapUp: (_) => marcar(false),
      onTapCancel: () => marcar(false),
      child: AnimatedScale(
        scale: hundido ? 0.96 : 1,
        duration: const Duration(milliseconds: 90),
        child: Opacity(
          opacity: activo ? 1 : 0.5,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              height: 52,
              color: tema.acento,
              child: Stack(alignment: Alignment.center, children: [
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: control,
                    builder: (_, __) => FractionallySizedBox(
                      alignment: Alignment(-2 + 5 * control.value, 0),
                      widthFactor: 0.25,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [
                            Color(0x00FFFFFF),
                            Color(0x66FFFFFF),
                            Color(0x00FFFFFF),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (widget.icono != null) ...[
                    Icon(widget.icono, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Text(widget.texto,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1)),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Foto de perfil con aro
/// Ruta de la miniatura (128 px) de una foto de la carpeta fotos
String rutaMini(String ruta) {
  final i = ruta.lastIndexOf('.');
  return '${i < 0 ? ruta : ruta.substring(0, i)}_s.jpg';
}

Uint8List _hacerMini(Uint8List datos) {
  final imagen = img.decodeImage(datos);
  if (imagen == null) return datos;
  final chica = img.copyResize(imagen,
      width: imagen.width >= imagen.height ? 128 : null,
      height: imagen.height > imagen.width ? 128 : null);
  return Uint8List.fromList(img.encodeJpg(chica, quality: 70));
}

/// Sube la miniatura junto a la foto: así las listas y el chat gastan ~6 KB en vez de ~300 KB
Future<void> subirMini(String ruta, Uint8List bytes) async {
  try {
    final m = await compute(_hacerMini, bytes);
    await db.storage.from('fotos').uploadBinary(rutaMini(ruta), m,
        fileOptions: const FileOptions(
            contentType: 'image/jpeg', cacheControl: '31536000', upsert: true));
  } catch (_) {}
}

/// Crea la miniatura de mi foto de perfil si todavía no existe (se hace una sola vez)
Future<void> migrarMiMini() async {
  try {
    final id = db.auth.currentUser?.id;
    if (id == null) return;
    final f =
        await db.from('perfiles').select('foto').eq('id', id).maybeSingle();
    final ruta = f?['foto'] as String?;
    if (ruta == null || ruta.startsWith('http') || !ruta.startsWith('$id/')) return;
    final nombre = rutaMini(ruta).substring(id.length + 1);
    final hay = await db.storage.from('fotos').list(path: id);
    if (hay.any((o) => o.name == nombre)) return;
    final bytes = await db.storage.from('fotos').download(ruta);
    await subirMini(ruta, bytes);
  } catch (_) {}
}

class Avatar extends StatelessWidget {
  const Avatar(
      {super.key,
      this.ruta,
      this.url,
      required this.color,
      this.radio = 20,
      this.marco = 'ninguno',
      this.ampliable = false});
  final bool ampliable;
  final String marco;
  final String? ruta;
  final String? url;
  final Color color;
  final double radio;

  @override
  Widget build(BuildContext context) {
    final direccion =
        ruta != null ? db.storage.from('fotos').getPublicUrl(ruta!) : url;
    // Para avatares chicos se usa la miniatura (si existe)
    final miniatura = ruta != null && radio <= 40
        ? db.storage.from('fotos').getPublicUrl(rutaMini(ruta!))
        : null;
    final foto = Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(
            colors: [Colors.white, color, tema.linea, color, Colors.white]),
        boxShadow: [BoxShadow(color: color.withAlpha(90), blurRadius: 8)],
      ),
      child: CircleAvatar(
        radius: radio,
        backgroundColor: tema.carta,
        child: direccion == null
            ? Icon(Icons.person, size: radio, color: gris)
            : ClipOval(
                child: CachedNetworkImage(
                  imageUrl: miniatura ?? direccion,
                  width: radio * 2,
                  height: radio * 2,
                  fit: BoxFit.cover,
                  memCacheWidth: (radio * 5).round(),
                  // Si no hay miniatura todavía, se usa la foto original
                  errorWidget: (_, __, ___) => miniatura == null
                      ? Icon(Icons.person, size: radio, color: gris)
                      : CachedNetworkImage(
                          imageUrl: direccion,
                          width: radio * 2,
                          height: radio * 2,
                          fit: BoxFit.cover,
                          memCacheWidth: (radio * 5).round(),
                          errorWidget: (_, __, ___) =>
                              Icon(Icons.person, size: radio, color: gris)),
                ),
              ),
      ),
    );
    final Widget resultado =
        marco == 'ninguno' ? foto : MarcoAnimado(tipo: marco, radio: radio, child: foto);
    if (!ampliable || direccion == null) return resultado;
    return GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        barrierColor: Colors.black87,
        builder: (d) => GestureDetector(
          onTap: () => Navigator.pop(d),
          child: Center(
            child: InteractiveViewer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image(
                  image: CachedNetworkImageProvider(direccion),
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      const Icon(Icons.broken_image, color: Colors.white54, size: 64),
                ),
              ),
            ),
          ),
        ),
      ),
      child: resultado,
    );
  }
}

class ElegirEstilo extends StatefulWidget {
  const ElegirEstilo({super.key});

  @override
  State<ElegirEstilo> createState() => _ElegirEstiloState();
}

class _ElegirEstiloState extends State<ElegirEstilo> {
  @override
  void initState() {
    super.initState();
    // Mientras eliges, se ve tu estilo y no el de tu perfil
    temaTemporal('elegir', null);
  }

  @override
  void dispose() {
    quitarTemaTemporal('elegir');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Elige tu estilo'),
      body: ValueListenableBuilder<Tema>(
        valueListenable: temaActual,
        builder: (context, actual, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Solo cambia cómo lo ves tú.', style: TextStyle(color: gris)),
            const SizedBox(height: 12),
            for (final t in temas)
              Card(
                color: t.carta,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                      color: t.id == actual.id ? t.brillo : t.linea),
                ),
                child: ListTile(
                  onTap: () => ponerTema(t),
                  leading: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [t.acento, t.acento, t.brillo, t.brillo],
                        stops: const [0, .5, .5, 1],
                      ),
                    ),
                  ),
                  title: Text(t.nombre, style: TextStyle(color: t.texto)),
                  subtitle: Text(t.detalle, style: TextStyle(color: t.tenue)),
                  trailing: t.id == actual.id
                      ? Icon(Icons.check, color: t.texto)
                      : null,
                ),
              ),
            const SizedBox(height: 18),
            Text('Fondo animado de la app', style: titulo(19)),
            const Separador(),
            const SizedBox(height: 6),
            Text('Solo lo ves tú. Gasta un poco más de batería.',
                style: TextStyle(color: gris)),
            const SizedBox(height: 10),
            ValueListenableBuilder<String>(
              valueListenable: fondoAppTipo,
              builder: (context, tipo, _) => Wrap(spacing: 8, children: [
                for (final a in animaciones.entries)
                  ChoiceChip(
                    label: Text(a.value),
                    selected: tipo == a.key,
                    onSelected: (_) => ponerFondoApp(a.key, fondoAppColor.value),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<int>(
              valueListenable: fondoAppColor,
              builder: (context, actualColor, _) =>
                  Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in coloresAnimacion)
                  GestureDetector(
                    onTap: () => ponerFondoApp(fondoAppTipo.value, c),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c == colorTornasol ? null : colorDe(c),
                        gradient: c == colorTornasol
                            ? const SweepGradient(colors: gradienteTornasol)
                            : null,
                        border: Border.all(
                            width: 3,
                            color: actualColor == c
                                ? Colors.white
                                : Colors.transparent),
                      ),
                      child: c == colorAuto
                          ? const Icon(Icons.auto_awesome,
                              size: 16, color: Colors.black)
                          : null,
                    ),
                  ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'firebase_options.dart';
import 'screens/login_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/tickets_screen.dart';
import 'screens/technician_panel_screen.dart';
import 'screens/admin_panel_screen.dart';
import 'utils/theme_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  // Carga los nombres de meses/días en español ("marzo", "lunes"...) para
  // que el calendario (widgets/calendario_tab.dart) los muestre en
  // español en vez de en inglés. Si no se hace esto ANTES de runApp,
  // usar locale: 'es' en el calendario revienta con una excepción.
  await initializeDateFormatting('es', null);
  // Recupera si el usuario dejó activado el modo nocturno la última vez.
  await ThemeController.cargar();
  runApp(const TicketIQApp());
}

// Es StatefulWidget (y no StatelessWidget como antes) porque necesita
// "escuchar" al ThemeController y reaccionar cuando cambia el modo.
class TicketIQApp extends StatefulWidget {
  const TicketIQApp({super.key});

  @override
  State<TicketIQApp> createState() => _TicketIQAppState();
}

class _TicketIQAppState extends State<TicketIQApp> {
  @override
  void initState() {
    super.initState();
    // Nos suscribimos: cada vez que cambie el modo se ejecuta _alCambiarModo.
    ThemeController.modo.addListener(_alCambiarModo);
  }

  @override
  void dispose() {
    // Buena práctica: quitar la suscripción cuando el widget desaparece.
    ThemeController.modo.removeListener(_alCambiarModo);
    super.dispose();
  }

  void _alCambiarModo() {
    // 1) setState redibuja el MaterialApp con el themeMode nuevo.
    setState(() {});
    // 2) Muchas pantallas usan colores de BrandColors (no de Theme), y
    //    Flutter no sabe que deben repintarse. Por eso recorremos TODO el
    //    árbol de widgets y marcamos cada elemento para que se vuelva a
    //    construir, sin perder la sesión ni la pantalla en la que estás.
    void reconstruir(Element el) {
      el.markNeedsBuild();
      el.visitChildren(reconstruir);
    }

    (context as Element).visitChildren(reconstruir);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TicketIQ',
      debugShowCheckedModeBanner: false,
      // themeMode decide cuál de los dos temas de abajo se usa.
      themeMode: ThemeController.modo.value,
      // Tema claro (el que ya tenías).
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2C3539),
          primary: const Color(0xFF2C3539),
          secondary: const Color(0xFFF68B1E),
        ),
        scaffoldBackgroundColor: const Color(0xFFE5E7E9),
        useMaterial3: true,
      ),
      // Tema nocturno: misma marca, fondos oscuros. El "primary" pasa a
      // naranja porque el gris oscuro no se vería sobre fondo negro.
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2C3539),
          brightness: Brightness.dark,
          primary: const Color(0xFFF68B1E),
          secondary: const Color(0xFFF68B1E),
          surface: const Color(0xFF1E2226),
        ),
        scaffoldBackgroundColor: const Color(0xFF121416),
        useMaterial3: true,
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => const SplashScreen(),
        '/login': (context) => const LoginScreen(),
        // '/registro' se quitó: las cuentas las crea el administrador.
        '/tickets': (context) => const TicketsScreen(),
        '/tecnico': (context) => const TechnicianPanelScreen(),
        '/admin': (context) => const AdminPanelScreen(),
      },
    );
  }
}

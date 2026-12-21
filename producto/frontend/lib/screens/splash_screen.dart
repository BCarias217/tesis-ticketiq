import 'package:flutter/material.dart';
import '../models/usuario.dart';
import '../services/auth_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _restaurar();
  }

  Future<void> _restaurar() async {
    final usuario = await AuthService.restaurarSesion();
    if (!mounted) return;

    if (usuario == null) {
      Navigator.of(context).pushReplacementNamed('/login');
      return;
    }

    String ruta;
    switch (usuario.rol) {
      case UserRole.administrador:
        ruta = '/admin';
        break;
      case UserRole.tecnico:
        ruta = '/tecnico';
        break;
      case UserRole.usuario:
        ruta = '/tickets';
        break;
    }
    Navigator.of(context).pushReplacementNamed(ruta);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF2C3539),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/images/logo.png', height: 100),
            const SizedBox(height: 24),
            const CircularProgressIndicator(color: Color(0xFFF68B1E)),
          ],
        ),
      ),
    );
  }
}

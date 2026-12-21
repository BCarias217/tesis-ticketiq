import 'package:flutter/material.dart';
import '../utils/brand_colors.dart';
import '../utils/theme_controller.dart';

/// Botón de luna / sol que alterna entre modo claro y modo nocturno.
///
/// Está en su propio archivo para usarlo en TODAS las pantallas
/// (administrador, técnico y usuario) sin repetir código: si mañana
/// quieres cambiar el ícono, lo cambias solo aquí.
class BotonTema extends StatelessWidget {
  const BotonTema({super.key});

  @override
  Widget build(BuildContext context) {
    // ValueListenableBuilder vuelve a dibujar SOLO este botón cuando
    // cambia el modo, para que el ícono pase de luna a sol.
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.modo,
      builder: (context, modo, _) {
        final esOscuro = modo == ThemeMode.dark;
        return IconButton(
          tooltip: esOscuro ? 'Cambiar a modo claro' : 'Cambiar a modo nocturno',
          onPressed: ThemeController.alternar,
          icon: Icon(
            esOscuro ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            color: esOscuro ? BrandColors.orange : BrandColors.text,
          ),
        );
      },
    );
  }
}

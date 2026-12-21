// ============================================================================
// widgets/avatar_usuario.dart — Círculo con la foto de perfil de alguien.
//
// Si la persona no tiene foto (el backend responde 404), se muestra la
// inicial de su nombre sobre fondo naranja, igual que antes. Así este
// widget puede reemplazar a los CircleAvatar con inicial sin perder nada.
// ============================================================================

import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../services/foto_service.dart';
import '../utils/brand_colors.dart';

class AvatarUsuario extends StatelessWidget {
  final String? usuarioId;
  final String nombre;
  final double radio;

  const AvatarUsuario({super.key, required this.usuarioId, required this.nombre, this.radio = 14});

  Widget _inicial() {
    return CircleAvatar(
      radius: radio,
      backgroundColor: BrandColors.orange,
      child: Text(
        nombre.isNotEmpty ? nombre[0].toUpperCase() : '?',
        style: TextStyle(color: Colors.white, fontSize: radio * 0.85, fontWeight: FontWeight.bold),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = usuarioId;
    if (id == null) return _inicial();
    // Se vuelve a dibujar cuando cambia la "versión" (alguien subió foto).
    return ValueListenableBuilder<int>(
      valueListenable: FotoService.versionFotos,
      builder: (context, version, _) {
        return ClipOval(
          child: Image.network(
            ApiClient.fotoPerfilUrl(id, version),
            width: radio * 2,
            height: radio * 2,
            fit: BoxFit.cover,
            // Sin foto (404) o error de red: se muestra la inicial.
            errorBuilder: (context, error, stack) => _inicial(),
            // Mientras carga también se ve la inicial (no un hueco vacío).
            loadingBuilder: (context, child, progreso) => progreso == null ? child : _inicial(),
          ),
        );
      },
    );
  }
}

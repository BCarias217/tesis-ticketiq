// ============================================================================
// widgets/foto_perfil_dialog.dart — Ventana "Mi foto de perfil".
// Se abre desde el menú del usuario (arriba a la derecha) en las tres
// pantallas: administrador, técnico y usuario.
// ============================================================================

import 'package:flutter/material.dart';
import '../services/foto_service.dart';
import '../services/session.dart';
import 'avatar_usuario.dart';

Future<void> showFotoPerfilDialog(BuildContext context) {
  return showDialog(context: context, builder: (_) => const _FotoPerfilDialog());
}

class _FotoPerfilDialog extends StatefulWidget {
  const _FotoPerfilDialog();

  @override
  State<_FotoPerfilDialog> createState() => _FotoPerfilDialogState();
}

class _FotoPerfilDialogState extends State<_FotoPerfilDialog> {
  bool _trabajando = false;
  String? _error;

  Future<void> _ejecutar(Future<void> Function() accion) async {
    setState(() {
      _trabajando = true;
      _error = null;
    });
    try {
      await accion();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _trabajando = false);
    }
  }

  Future<void> _cambiar() => _ejecutar(() async {
        final elegidas = await FotoService.elegirImagenes();
        if (elegidas.isEmpty) return;
        await FotoService.subirFotoPerfil(elegidas.first);
      });

  Future<void> _quitar() => _ejecutar(FotoService.quitarFotoPerfil);

  @override
  Widget build(BuildContext context) {
    final usuario = AppSession.usuario;
    return AlertDialog(
      title: const Text('Mi foto de perfil'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AvatarUsuario(usuarioId: usuario?.id, nombre: usuario?.nombre ?? '', radio: 56),
            const SizedBox(height: 12),
            Text(usuario?.nombre ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('JPG, PNG, GIF o WEBP · máximo 5 MB', style: TextStyle(fontSize: 12, color: Colors.grey)),
            if (_trabajando) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _trabajando ? null : _quitar, child: const Text('Quitar foto')),
        FilledButton.icon(
          onPressed: _trabajando ? null : _cambiar,
          icon: const Icon(Icons.photo_camera_outlined, size: 18),
          label: const Text('Elegir foto'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar')),
      ],
    );
  }
}

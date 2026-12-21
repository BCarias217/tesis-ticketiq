// ============================================================================
// widgets/app_shell.dart — "Cascarón" (app shell) común de los paneles.
//
// Antes cada panel (Administrador y Técnico) dibujaba su propio encabezado
// blanco y una barra de pestañas arriba. Ahora los dos usan este widget,
// que arma el patrón "App shell":
//
//   * PANTALLA ANCHA (computadora, >= 900 px):
//       ┌──────────┬──────────────────────────────────────┐
//       │  Menú    │  Barra superior (buscador, campana,  │
//       │ lateral  │  modo nocturno, "Nuevo ticket")       │
//       │ (fijo)   ├──────────────────────────────────────┤
//       │          │  Contenido de la sección elegida      │
//       │ Usuario  │                                       │
//       └──────────┴──────────────────────────────────────┘
//
//   * PANTALLA ANGOSTA (teléfono, < 900 px):
//       barra superior compacta arriba, contenido en medio y el menú pasa
//       a una barra inferior (NavigationBar), como en las apps móviles.
//
// El widget NO sabe nada de tickets: solo recibe la lista de secciones
// (destinos), cuál está activa y qué hacer al cambiar. Así el mismo
// cascarón sirve para cualquier rol.
// ============================================================================

import 'package:flutter/material.dart';
import '../services/session.dart';
import '../utils/brand_colors.dart';
import 'avatar_usuario.dart';
import 'boton_tema.dart';
import 'foto_perfil_dialog.dart';

/// Ancho a partir del cual se usa el menú lateral en vez de la barra inferior.
const double kAnchoMenuLateral = 900;

/// Una sección del menú (por ejemplo "Tickets").
class ShellDestino {
  final String etiqueta;
  final IconData icono;
  final IconData iconoActivo;

  /// Nombre corto para la barra de abajo del teléfono, donde no caben
  /// palabras largas (por ejemplo "Avisos" en vez de "Notificaciones").
  final String? etiquetaCorta;

  const ShellDestino({required this.etiqueta, required this.icono, IconData? iconoActivo, this.etiquetaCorta})
      : iconoActivo = iconoActivo ?? icono;
}

class AppShell extends StatelessWidget {
  /// Secciones del menú, en orden.
  final List<ShellDestino> destinos;

  /// Índice de la sección activa.
  final int indice;

  /// Se llama al tocar una sección del menú.
  final ValueChanged<int> onCambiar;

  /// Rol que se muestra bajo el nombre del usuario, por ejemplo "Técnico".
  final String rol;

  /// Buscador de la barra superior.
  final Widget buscador;

  /// Botones extra de la barra superior (campana, reglas IA, etc.).
  final List<Widget> acciones;

  /// Acción del botón naranja "Nuevo ticket" (null = no se muestra).
  final VoidCallback? onNuevoTicket;

  final VoidCallback onCerrarSesion;

  /// Contenido de la sección activa.
  final Widget cuerpo;

  const AppShell({
    super.key,
    required this.destinos,
    required this.indice,
    required this.onCambiar,
    required this.rol,
    required this.buscador,
    required this.cuerpo,
    required this.onCerrarSesion,
    this.acciones = const [],
    this.onNuevoTicket,
  });

  // Colores fijos del menú lateral: el gris oscuro del logo un poco más
  // profundo, para que el menú se distinga del contenido en los dos modos.
  static const Color _fondoMenu = Color(0xFF2C3539);
  static const Color _itemActivo = Color(0xFF3A454B);

  @override
  Widget build(BuildContext context) {
    // LayoutBuilder nos dice cuánto espacio hay. Según el ancho se decide
    // si se dibuja la versión de computadora o la de teléfono.
    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth >= kAnchoMenuLateral;
        // En teléfonos muy angostos se oculta el logo para dejarle espacio al buscador.
        return ancho ? _buildEscritorio(context) : _buildMovil(context, conLogo: constraints.maxWidth >= 520);
      },
    );
  }

  // --------------------------------------------------------------------------
  // Versión de computadora: menú lateral + barra superior + contenido.
  // --------------------------------------------------------------------------
  Widget _buildEscritorio(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildMenuLateral(context),
        Expanded(
          child: Column(
            children: [
              _buildBarraSuperior(context, compacta: false),
              Expanded(child: cuerpo),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMenuLateral(BuildContext context) {
    return Container(
      width: 232,
      color: _fondoMenu,
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // El logo tiene letras gris oscuro, por eso va sobre una
          // tarjetita blanca: así se lee bien encima del menú oscuro.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: Image.asset('assets/images/logo.png', height: 64, fit: BoxFit.contain),
          ),
          const SizedBox(height: 22),
          for (var i = 0; i < destinos.length; i++) _buildItemMenu(i),
          const Spacer(),
          const Divider(color: _itemActivo, height: 24),
          _buildUsuario(context, oscuro: true),
        ],
      ),
    );
  }

  Widget _buildItemMenu(int i) {
    final d = destinos[i];
    final activo = i == indice;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: activo ? _itemActivo : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onCambiar(i),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                // Rayita naranja: marca la sección en la que estás.
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 3,
                  height: activo ? 22 : 0,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(color: BrandColors.orange, borderRadius: BorderRadius.circular(2)),
                ),
                Icon(activo ? d.iconoActivo : d.icono, size: 20, color: activo ? Colors.white : const Color(0xFFC9CFD2)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    d.etiqueta,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: activo ? Colors.white : const Color(0xFFC9CFD2),
                      fontWeight: activo ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Avatar + nombre del usuario, con el menú "Mi foto de perfil" y
  /// "Cerrar sesión" (es el mismo menú que antes estaba en el encabezado).
  Widget _buildUsuario(BuildContext context, {required bool oscuro}) {
    final usuario = AppSession.usuario;
    return PopupMenuButton<String>(
      offset: oscuro ? const Offset(0, -110) : const Offset(0, 46),
      color: BrandColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      tooltip: 'Opciones de la cuenta',
      onSelected: (value) {
        if (value == 'logout') onCerrarSesion();
        if (value == 'foto') showFotoPerfilDialog(context);
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'foto',
          child: Row(children: [
            Icon(Icons.account_circle_outlined, size: 18, color: BrandColors.text),
            const SizedBox(width: 8),
            const Text('Mi foto de perfil'),
          ]),
        ),
        PopupMenuItem(
          value: 'logout',
          child: Row(children: [
            Icon(Icons.logout, size: 18, color: BrandColors.text),
            const SizedBox(width: 8),
            const Text('Cerrar sesión'),
          ]),
        ),
      ],
      child: oscuro
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  AvatarUsuario(usuarioId: usuario?.id, nombre: usuario?.nombre ?? '', radio: 17),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(usuario?.nombre ?? '',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(rol,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFA7AFB2), fontSize: 11.5)),
                      ],
                    ),
                  ),
                  const Icon(Icons.unfold_more, size: 18, color: Color(0xFFA7AFB2)),
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(4),
              child: AvatarUsuario(usuarioId: usuario?.id, nombre: usuario?.nombre ?? '', radio: 16),
            ),
    );
  }

  // --------------------------------------------------------------------------
  // Barra superior (se comparte en todas las secciones).
  // --------------------------------------------------------------------------
  Widget _buildBarraSuperior(BuildContext context, {required bool compacta, bool conLogo = true}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compacta ? 10 : 24, vertical: compacta ? 8 : 12),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        border: Border(bottom: BorderSide(color: Colors.black.withOpacity(0.06))),
      ),
      child: Row(
        children: [
          if (compacta) ...[
            if (conLogo) Image.asset('assets/images/logo.png', height: 30, fit: BoxFit.contain),
            const SizedBox(width: 8),
          ] else ...[
            // Nombre de la sección activa, para ubicarse rápido.
            Text(destinos[indice].etiqueta,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: BrandColors.text)),
            const SizedBox(width: 24),
          ],
          Expanded(child: buscador),
          const SizedBox(width: 8),
          ...acciones,
          const BotonTema(),
          if (compacta) ...[
            _buildUsuario(context, oscuro: false),
            if (onNuevoTicket != null)
              IconButton(
                onPressed: onNuevoTicket,
                tooltip: 'Nuevo ticket',
                style: IconButton.styleFrom(backgroundColor: BrandColors.orange, foregroundColor: Colors.white),
                icon: const Icon(Icons.add),
              ),
          ] else if (onNuevoTicket != null) ...[
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: onNuevoTicket,
              style: ElevatedButton.styleFrom(
                backgroundColor: BrandColors.orange,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nuevo ticket', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ],
      ),
    );
  }

  // --------------------------------------------------------------------------
  // Versión de teléfono: barra superior compacta + contenido + barra inferior.
  // --------------------------------------------------------------------------
  Widget _buildMovil(BuildContext context, {required bool conLogo}) {
    return Column(
      children: [
        _buildBarraSuperior(context, compacta: true, conLogo: conLogo),
        Expanded(child: cuerpo),
        // NavigationBar necesita al menos 2 secciones; con una sola
        // (por ejemplo el panel de usuario) no hace falta la barra.
        if (destinos.length >= 2)
        NavigationBar(
          selectedIndex: indice,
          onDestinationSelected: onCambiar,
          backgroundColor: BrandColors.surface,
          indicatorColor: BrandColors.orange.withOpacity(0.25),
          height: 64,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final d in destinos)
              NavigationDestination(icon: Icon(d.icono), selectedIcon: Icon(d.iconoActivo), label: d.etiquetaCorta ?? d.etiqueta),
          ],
        ),
      ],
    );
  }
}

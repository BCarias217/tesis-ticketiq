// ============================================================================
// widgets/asistente_tecnico_tab.dart — Pestaña "Asistente" del panel de
// Técnico.
//
// Un chat de pantalla completa (a diferencia de dashboard_ia_panel.dart,
// que es un mini-chat embebido dentro de la pestaña Dashboard) donde el
// técnico puede preguntarle a la IA cosas como "¿qué tengo pendiente
// hoy?", "¿qué tengo para mañana?", "¿cuáles son mis tickets más
// críticos?" o "¿qué debo contestar?" — y también pedirle cualquier otra
// ayuda general.
//
// Los DATOS reales (qué tickets tiene, si están vencidos, si vencen hoy o
// mañana) los calcula el backend con código normal, NUNCA la IA — este
// widget solo manda el mensaje y muestra la respuesta ya redactada (ver
// el comentario grande al inicio de services/asistenteTecnicoIA.js en el
// backend para el porqué de esa decisión).
//
// El HISTORIAL de la conversación se guarda aquí, en el estado de este
// widget (no en el backend): cada vez que el técnico manda un mensaje
// nuevo, se reenvía toda la charla anterior junto con él, para que el
// chat "recuerde" lo que ya se habló (por ejemplo, poder preguntar
// "¿y mañana?" después de "¿qué tengo hoy?"). Si el técnico cambia de
// pestaña y vuelve, la conversación sigue ahí (sigue viva en memoria)
// pero si cierra sesión o recarga la app, se pierde — no hay nada
// guardado en la base de datos, a propósito, para mantenerlo simple.
// ============================================================================

import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../services/asistente_tecnico_service.dart';
import '../utils/brand_colors.dart';

class _MensajeAsistente {
  final bool esUsuario;
  final String texto;
  final bool esError;
  // Los mensajes que el propio widget agrega (el saludo inicial) no
  // deben mandarse de vuelta a la IA como si el "asistente" los hubiera
  // redactado — por eso se marcan como "no reales", y se excluyen al
  // armar el historial que se envía en cada pregunta.
  final bool esSaludoInicial;

  const _MensajeAsistente({
    required this.esUsuario,
    required this.texto,
    this.esError = false,
    this.esSaludoInicial = false,
  });
}

/// Preguntas comunes, para que el técnico no tenga que escribir desde
/// cero — tocar una la manda directo, como un atajo.
const List<String> _preguntasRapidas = [
  '¿Qué tengo pendiente hoy?',
  '¿Qué tengo para mañana?',
  '¿Qué tengo esta semana?',
  '¿Cuáles son mis tickets más críticos?',
  '¿Qué debo contestar ya?',
];

class AsistenteTecnicoTab extends StatefulWidget {
  const AsistenteTecnicoTab({super.key});

  @override
  State<AsistenteTecnicoTab> createState() => _AsistenteTecnicoTabState();
}

class _AsistenteTecnicoTabState extends State<AsistenteTecnicoTab> {
  final TextEditingController _controlador = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_MensajeAsistente> _mensajes = [
    _MensajeAsistente(
      esUsuario: false,
      esSaludoInicial: true,
      texto: '¡Hola! Soy tu asistente. Pregúntame qué tienes pendiente hoy, mañana o esta semana, cuáles son tus tickets más urgentes, o cualquier otra duda en la que te pueda ayudar.',
    ),
  ];
  bool _enviando = false;

  @override
  void dispose() {
    _controlador.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Baja el scroll hasta el final, después de que Flutter ya dibujó el
  /// mensaje nuevo (por eso se hace dentro de addPostFrameCallback: si se
  /// intentara antes, la lista todavía no tendría el alto correcto).
  void _bajarAlFinal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  /// Arma el historial en el formato que espera el backend, dejando
  /// afuera el saludo inicial (ver el comentario en _MensajeAsistente) y
  /// cualquier mensaje de error (esos tampoco son parte de "lo que dijo
  /// la IA", son fallos de red que no le sirven de contexto).
  List<Map<String, String>> get _historialParaEnviar {
    return _mensajes
        .where((m) => !m.esSaludoInicial && !m.esError)
        .map((m) => {'rol': m.esUsuario ? 'usuario' : 'asistente', 'texto': m.texto})
        .toList();
  }

  Future<void> _enviarTexto(String texto) async {
    final mensaje = texto.trim();
    if (mensaje.isEmpty || _enviando) return;

    // El historial se arma ANTES de agregar el mensaje nuevo a la lista
    // (así el mensaje nuevo se manda por separado, como "la pregunta de
    // ahora", y el resto queda como "lo que ya se habló antes" — el
    // mismo patrón que separa `ultimo` del resto del historial en
    // asistenteIA.js, del lado del backend).
    final historialPrevio = _historialParaEnviar;

    setState(() {
      _mensajes.add(_MensajeAsistente(esUsuario: true, texto: mensaje));
      _enviando = true;
    });
    _controlador.clear();
    _bajarAlFinal();

    try {
      final respuesta = await AsistenteTecnicoService.preguntar(mensaje, historialPrevio);
      setState(() => _mensajes.add(_MensajeAsistente(esUsuario: false, texto: respuesta)));
    } on ApiException catch (e) {
      setState(() => _mensajes.add(_MensajeAsistente(esUsuario: false, texto: e.message, esError: true)));
    } catch (e) {
      setState(() => _mensajes.add(_MensajeAsistente(esUsuario: false, texto: 'Ocurrió un error inesperado, intenta de nuevo.', esError: true)));
    } finally {
      if (mounted) setState(() => _enviando = false);
      _bajarAlFinal();
    }
  }

  Widget _burbuja(_MensajeAsistente mensaje) {
    if (mensaje.esUsuario) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 480),
          decoration: BoxDecoration(color: BrandColors.slateDark, borderRadius: BorderRadius.circular(14)),
          child: Text(mensaje.texto, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 480),
        decoration: BoxDecoration(
          color: mensaje.esError ? Colors.red.withOpacity(0.06) : BrandColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: mensaje.esError ? Colors.red.withOpacity(0.3) : Colors.black.withOpacity(0.06)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 26,
              height: 26,
              margin: const EdgeInsets.only(right: 8, top: 1),
              decoration: BoxDecoration(color: BrandColors.orange.withOpacity(0.14), borderRadius: BorderRadius.circular(8)),
              alignment: Alignment.center,
              child: Icon(
                mensaje.esError ? Icons.error_outline : Icons.auto_awesome,
                size: 14,
                color: mensaje.esError ? Colors.red : BrandColors.orange,
              ),
            ),
            Flexible(
              child: Text(
                mensaje.texto,
                style: TextStyle(fontSize: 13.5, color: mensaje.esError ? Colors.red.shade700 : BrandColors.text, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _burbujaEscribiendo() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: BrandColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.black.withOpacity(0.06)),
        ),
        child: const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }

  Widget _preguntasRapidasRow() {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _preguntasRapidas.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final pregunta = _preguntasRapidas[index];
          return OutlinedButton(
            onPressed: _enviando ? null : () => _enviarTexto(pregunta),
            style: OutlinedButton.styleFrom(
              foregroundColor: BrandColors.text,
              side: BorderSide(color: Colors.black.withOpacity(0.12)),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            child: Text(pregunta, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          decoration: BoxDecoration(
            color: BrandColors.surface,
            border: Border(bottom: BorderSide(color: Colors.black.withOpacity(0.06))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: BrandColors.orange.withOpacity(0.14), borderRadius: BorderRadius.circular(10)),
                    alignment: Alignment.center,
                    child: const Icon(Icons.auto_awesome, color: BrandColors.orange, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Text('Asistente', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: BrandColors.text)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Pregúntale por tus pendientes, tus tickets más urgentes, o cualquier duda que tengas.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 12),
              _preguntasRapidasRow(),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: BrandColors.background,
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              itemCount: _mensajes.length + (_enviando ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _mensajes.length) return _burbujaEscribiendo();
                return _burbuja(_mensajes[index]);
              },
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: BrandColors.surface,
            border: Border(top: BorderSide(color: Colors.black.withOpacity(0.06))),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controlador,
                  enabled: !_enviando,
                  decoration: InputDecoration(
                    hintText: 'Escribe tu pregunta...',
                    isDense: true,
                    filled: true,
                    fillColor: BrandColors.background,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  onSubmitted: _enviarTexto,
                ),
              ),
              const SizedBox(width: 8),
              _enviando
                  ? const SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                    )
                  : IconButton(
                      onPressed: () => _enviarTexto(_controlador.text),
                      icon: const Icon(Icons.send, color: BrandColors.orange),
                      style: IconButton.styleFrom(backgroundColor: BrandColors.orange.withOpacity(0.12)),
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

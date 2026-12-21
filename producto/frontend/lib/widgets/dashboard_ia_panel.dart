// ============================================================================
// widgets/dashboard_ia_panel.dart — "Pídele un dashboard a la IA"
//
// Un mini-chat embebido en la pestaña Dashboard: el administrador escribe
// en lenguaje natural qué información quiere ver, y por cada pregunta se
// agrega a la lista una "burbuja" con la respuesta de la IA y, casi
// siempre, la gráfica real que generó (dibujada con DashboardChart).
//
// A propósito NO se guarda el historial en el backend (cada pregunta es
// independiente) — así se mantiene simple: no hay conversación multi-turno
// que recordar entre preguntas, solo una lista de resultados en pantalla.
// ============================================================================

import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../services/dashboard_service.dart';
import '../utils/brand_colors.dart';
import 'dashboard_chart.dart';

class _MensajeDashboard {
  final bool esUsuario;
  final String texto;
  final DashboardGrafica? grafica;
  final bool esError;

  const _MensajeDashboard({required this.esUsuario, required this.texto, this.grafica, this.esError = false});
}

class DashboardIAPanel extends StatefulWidget {
  const DashboardIAPanel({super.key});

  @override
  State<DashboardIAPanel> createState() => _DashboardIAPanelState();
}

class _DashboardIAPanelState extends State<DashboardIAPanel> {
  final TextEditingController _controlador = TextEditingController();
  final List<_MensajeDashboard> _mensajes = [];
  bool _enviando = false;

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final pregunta = _controlador.text.trim();
    if (pregunta.isEmpty || _enviando) return;

    setState(() {
      _mensajes.add(_MensajeDashboard(esUsuario: true, texto: pregunta));
      _enviando = true;
    });
    _controlador.clear();

    try {
      final respuesta = await DashboardService.preguntar(pregunta);
      setState(() {
        _mensajes.add(_MensajeDashboard(esUsuario: false, texto: respuesta.texto, grafica: respuesta.grafica));
      });
    } on ApiException catch (e) {
      setState(() => _mensajes.add(_MensajeDashboard(esUsuario: false, texto: e.message, esError: true)));
    } catch (e) {
      setState(() => _mensajes.add(_MensajeDashboard(esUsuario: false, texto: 'Ocurrió un error inesperado', esError: true)));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Widget _burbuja(_MensajeDashboard mensaje) {
    if (mensaje.esUsuario) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: const BoxConstraints(maxWidth: 340),
          decoration: BoxDecoration(color: BrandColors.slateDark, borderRadius: BorderRadius.circular(12)),
          child: Text(mensaje.texto, style: const TextStyle(color: Colors.white, fontSize: 13)),
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: mensaje.esError ? Colors.red.withValues(alpha: 0.06) : BrandColors.field,
        borderRadius: BorderRadius.circular(12),
        border: mensaje.esError ? Border.all(color: Colors.red.withValues(alpha: 0.3)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            mensaje.texto,
            style: TextStyle(fontSize: 13, color: mensaje.esError ? Colors.red.shade700 : BrandColors.text),
          ),
          if (mensaje.grafica != null) ...[
            const SizedBox(height: 10),
            Text(
              mensaje.grafica!.titulo,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: BrandColors.text),
            ),
            const SizedBox(height: 6),
            DashboardChart(tipo: mensaje.grafica!.tipo, datos: mensaje.grafica!.datos),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, color: BrandColors.orange, size: 18),
              SizedBox(width: 6),
              Text('Pídele un dashboard a la IA', style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Ej: "tickets por técnico este mes", "tendencia de la última semana", "incidentes críticos abiertos"',
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 12),
          if (_mensajes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Todavía no has preguntado nada.', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500)),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _mensajes.length,
                separatorBuilder: (context, index) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _burbuja(_mensajes[index]),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controlador,
                  enabled: !_enviando,
                  decoration: InputDecoration(
                    hintText: 'Escribe qué quieres ver...',
                    isDense: true,
                    filled: true,
                    fillColor: BrandColors.background,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  ),
                  onSubmitted: (_) => _enviar(),
                ),
              ),
              const SizedBox(width: 8),
              _enviando
                  ? const SizedBox(
                      width: 40,
                      height: 40,
                      child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                    )
                  : IconButton(
                      onPressed: _enviar,
                      icon: const Icon(Icons.send, color: BrandColors.orange),
                      style: IconButton.styleFrom(backgroundColor: BrandColors.orange.withValues(alpha: 0.12)),
                    ),
            ],
          ),
        ],
      ),
    );
  }
}

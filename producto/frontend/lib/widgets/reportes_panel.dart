// ============================================================================
// widgets/reportes_panel.dart — Tarjeta "Reportes" del Dashboard.
//
// Permite elegir un tipo de reporte y un rango de fechas, y descargarlo en
// PDF o en Excel. El archivo lo genera el backend (routes/reportes.js);
// aquí solo se arma la URL y se abre en una pestaña nueva: como el backend
// responde con "Content-Disposition: attachment", el navegador lo DESCARGA
// en vez de mostrarlo.
//
// Lo que incluye cada reporte depende de quién lo pide (lo decide el
// backend, no la app): el administrador ve toda la empresa y el técnico
// solo sus tickets asignados.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/usuario.dart';
import '../services/api_client.dart';
import '../services/session.dart';
import '../utils/brand_colors.dart';

/// Los mismos tipos que TIPOS_REPORTE en el backend (services/reportes.js).
const Map<String, (String, IconData, String)> kReportes = {
  'tickets': ('Listado de tickets', Icons.list_alt, 'Todos los tickets con su estado, técnico y fechas.'),
  'sla': ('Cumplimiento de SLA', Icons.timer_outlined, 'Qué tickets cumplieron los tiempos de respuesta y resolución.'),
  'tecnicos': ('Rendimiento por técnico', Icons.engineering_outlined, 'Asignados, resueltos, tiempos promedio y % de SLA.'),
  'resumen': ('Resumen por categoría, prioridad y estado', Icons.pie_chart_outline, 'Conteos y porcentajes para ver la distribución.'),
  'pendientes': ('Tickets pendientes por antigüedad', Icons.hourglass_bottom, 'Lo que sigue abierto, ordenado por urgencia y días.'),
  'solicitantes': ('Tickets por solicitante', Icons.people_outline, 'Quién reporta más tickets y cuántos tiene pendientes.'),
};

class ReportesPanel extends StatefulWidget {
  const ReportesPanel({super.key});

  @override
  State<ReportesPanel> createState() => _ReportesPanelState();
}

class _ReportesPanelState extends State<ReportesPanel> {
  String _tipo = 'tickets';
  // Por defecto: los últimos 30 días.
  DateTime? _desde = DateTime.now().subtract(const Duration(days: 30));
  DateTime? _hasta = DateTime.now();

  String _fechaApi(DateTime f) =>
      '${f.year}-${f.month.toString().padLeft(2, '0')}-${f.day.toString().padLeft(2, '0')}';
  String _fechaTexto(DateTime f) =>
      '${f.day.toString().padLeft(2, '0')}/${f.month.toString().padLeft(2, '0')}/${f.year}';

  Future<void> _elegirFecha({required bool esDesde}) async {
    final inicial = (esDesde ? _desde : _hasta) ?? DateTime.now();
    final elegida = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      helpText: esDesde ? 'Desde' : 'Hasta',
    );
    if (elegida == null) return;
    setState(() {
      if (esDesde) {
        _desde = elegida;
      } else {
        _hasta = elegida;
      }
    });
  }

  Future<void> _descargar(String formato) async {
    if (_desde != null && _hasta != null && _desde!.isAfter(_hasta!)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La fecha "Desde" no puede ser mayor que "Hasta"')),
      );
      return;
    }
    // Uri(...queryParameters) se encarga de "escapar" bien cada valor.
    final uri = Uri.parse('${ApiClient.baseUrl}/reportes/$_tipo').replace(queryParameters: {
      'formato': formato,
      if (_desde != null) 'desde': _fechaApi(_desde!),
      if (_hasta != null) 'hasta': _fechaApi(_hasta!),
      'token': AppSession.token ?? '',
    });
    final ok = await launchUrl(uri, webOnlyWindowName: '_blank');
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo abrir la descarga')));
    }
  }

  Widget _botonFecha(String etiqueta, DateTime? valor, bool esDesde) {
    return OutlinedButton.icon(
      onPressed: () => _elegirFecha(esDesde: esDesde),
      icon: const Icon(Icons.event, size: 16),
      label: Text('$etiqueta: ${valor != null ? _fechaTexto(valor) : 'sin límite'}', style: const TextStyle(fontSize: 12.5)),
      style: OutlinedButton.styleFrom(foregroundColor: BrandColors.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final esTecnico = AppSession.usuario?.rol == UserRole.tecnico;
    final seleccionado = kReportes[_tipo]!;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.download_outlined, color: BrandColors.orange),
              const SizedBox(width: 8),
              Text('Reportes descargables', style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text)),
              const Spacer(),
              Text(
                esTecnico ? 'Incluye solo tus tickets asignados' : 'Incluye toda la empresa',
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Un "chip" por cada tipo de reporte; el elegido queda resaltado.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kReportes.entries.map((e) {
              final (nombre, icono, _) = e.value;
              return ChoiceChip(
                avatar: Icon(icono, size: 16, color: _tipo == e.key ? Colors.white : BrandColors.text),
                label: Text(nombre),
                selected: _tipo == e.key,
                selectedColor: BrandColors.orange,
                labelStyle: TextStyle(fontSize: 12.5, color: _tipo == e.key ? Colors.white : BrandColors.text),
                showCheckmark: false,
                onSelected: (_) => setState(() => _tipo = e.key),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Text(seleccionado.$3, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _botonFecha('Desde', _desde, true),
              _botonFecha('Hasta', _hasta, false),
              TextButton(
                onPressed: () => setState(() {
                  _desde = null;
                  _hasta = null;
                }),
                child: const Text('Todo el historial'),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _descargar('pdf'),
                style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Descargar PDF'),
              ),
              FilledButton.icon(
                onPressed: () => _descargar('xlsx'),
                style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: const Text('Descargar Excel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

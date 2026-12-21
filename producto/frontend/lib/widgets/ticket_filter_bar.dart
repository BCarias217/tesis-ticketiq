import 'package:flutter/material.dart';
import '../utils/brand_colors.dart';
import '../services/ticket_service.dart';

const List<String> kCategorias = ['Incidente', 'Solicitud de servicio'];
const List<String> kImpactos = ['Alto', 'Medio', 'Bajo'];
const List<String> kUrgencias = ['Alta', 'Media', 'Baja'];
const List<String> kPrioridades = ['Crítica', 'Alta', 'Media', 'Baja'];
const List<String> kEstadosFiltro = ['Abierto', 'En progreso', 'Resuelto'];

class TicketFilterBar extends StatelessWidget {
  final TicketFilters filters;
  final ValueChanged<TicketFilters> onChanged;

  const TicketFilterBar({super.key, required this.filters, required this.onChanged});

  Widget _dropdown(String label, String? value, List<String> options, ValueChanged<String?> onSelected) {
    return SizedBox(
      width: 170,
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          filled: true,
          fillColor: BrandColors.background,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
        items: [
          const DropdownMenuItem<String>(value: null, child: Text('Todos')),
          ...options.map((o) => DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: onSelected,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _dropdown('Estado', filters.estado, kEstadosFiltro, (v) => onChanged(TicketFilters(
              estado: v,
              categoria: filters.categoria,
              impacto: filters.impacto,
              urgencia: filters.urgencia,
              prioridad: filters.prioridad,
              scope: filters.scope,
            ))),
        _dropdown('Categoría', filters.categoria, kCategorias, (v) => onChanged(TicketFilters(
              estado: filters.estado,
              categoria: v,
              impacto: filters.impacto,
              urgencia: filters.urgencia,
              prioridad: filters.prioridad,
              scope: filters.scope,
            ))),
        _dropdown('Impacto', filters.impacto, kImpactos, (v) => onChanged(TicketFilters(
              estado: filters.estado,
              categoria: filters.categoria,
              impacto: v,
              urgencia: filters.urgencia,
              prioridad: filters.prioridad,
              scope: filters.scope,
            ))),
        _dropdown('Urgencia', filters.urgencia, kUrgencias, (v) => onChanged(TicketFilters(
              estado: filters.estado,
              categoria: filters.categoria,
              impacto: filters.impacto,
              urgencia: v,
              prioridad: filters.prioridad,
              scope: filters.scope,
            ))),
        _dropdown('Prioridad', filters.prioridad, kPrioridades, (v) => onChanged(TicketFilters(
              estado: filters.estado,
              categoria: filters.categoria,
              impacto: filters.impacto,
              urgencia: filters.urgencia,
              prioridad: v,
              scope: filters.scope,
            ))),
      ],
    );
  }
}

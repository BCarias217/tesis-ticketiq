import 'package:flutter/material.dart';
import 'brand_colors.dart';

Color statusColor(String status) {
  switch (status) {
    case 'Abierto':
      return BrandColors.slateLight;
    case 'En progreso':
      return BrandColors.orange;
    case 'Resuelto':
      return Colors.green;
    default:
      return Colors.grey;
  }
}

Color priorityColor(String priority) {
  switch (priority) {
    case 'Crítica':
      return Colors.red;
    case 'Alta':
      return BrandColors.orange;
    case 'Media':
      return Colors.amber.shade800;
    case 'Baja':
      return Colors.green;
    default:
      return Colors.grey;
  }
}

String formatFecha(DateTime? fecha) {
  if (fecha == null) return 'Pendiente';
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${dos(fecha.day)}/${dos(fecha.month)}/${fecha.year} ${dos(fecha.hour)}:${dos(fecha.minute)}';
}
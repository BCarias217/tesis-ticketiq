// ============================================================================
// services/dashboard_service.dart — Cliente del "chat de dashboard" con IA
//
// Le manda al backend una pregunta en texto libre (ej. "tickets por
// técnico este mes") y recibe de vuelta una respuesta ya lista para
// mostrar: un texto corto y, casi siempre, los datos de una gráfica
// (DashboardGrafica) que dashboard_chart.dart sabe dibujar.
// ============================================================================

import 'api_client.dart';

/// Un solo punto de la gráfica: una etiqueta (ej. "Juan Pérez", "Crítica",
/// "2025-05-01") y su conteo.
class GraficaDato {
  final String etiqueta;
  final int valor;

  const GraficaDato({required this.etiqueta, required this.valor});

  factory GraficaDato.fromJson(Map<String, dynamic> json) {
    return GraficaDato(
      etiqueta: json['etiqueta']?.toString() ?? '',
      // Postgres puede devolver el conteo como int o como String según el
      // driver, así que se aceptan ambos casos igual que en Ticket.fromJson.
      valor: json['valor'] is int ? json['valor'] as int : int.tryParse(json['valor'].toString()) ?? 0,
    );
  }
}

/// La gráfica completa que decidió generar la IA: qué tipo es, cómo se
/// llama, y los datos reales que trajo de la base de datos.
class DashboardGrafica {
  final String titulo;
  final String tipo; // 'barra' | 'pastel' | 'linea'
  final List<GraficaDato> datos;

  const DashboardGrafica({required this.titulo, required this.tipo, required this.datos});

  factory DashboardGrafica.fromJson(Map<String, dynamic> json) {
    final lista = (json['datos'] as List?) ?? [];
    return DashboardGrafica(
      titulo: json['titulo']?.toString() ?? 'Resultado',
      tipo: json['tipo']?.toString() ?? 'barra',
      datos: lista.map((d) => GraficaDato.fromJson(d as Map<String, dynamic>)).toList(),
    );
  }
}

/// Lo que regresa el backend por cada pregunta: el texto que redactó la IA
/// y, si aplicó, la gráfica con los datos reales detrás de ese texto.
class DashboardRespuesta {
  final String texto;
  final DashboardGrafica? grafica;

  const DashboardRespuesta({required this.texto, this.grafica});

  factory DashboardRespuesta.fromJson(Map<String, dynamic> json) {
    final graficaJson = json['grafica'];
    return DashboardRespuesta(
      texto: json['texto']?.toString() ?? '',
      grafica: graficaJson == null ? null : DashboardGrafica.fromJson(graficaJson as Map<String, dynamic>),
    );
  }
}

class DashboardService {
  static Future<DashboardRespuesta> preguntar(String pregunta) async {
    final data = await ApiClient.post('/dashboard/preguntar', {'pregunta': pregunta});
    return DashboardRespuesta.fromJson(data as Map<String, dynamic>);
  }
}

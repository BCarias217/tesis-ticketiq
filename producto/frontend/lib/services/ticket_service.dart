import '../models/ticket.dart';
import 'api_client.dart';

class TicketFilters {
  final String? estado;
  final String? categoria;
  final String? impacto;
  final String? urgencia;
  final String? prioridad;
  final String? scope; // 'asignados' | 'todos' (solo aplica a técnicos)

  const TicketFilters({
    this.estado,
    this.categoria,
    this.impacto,
    this.urgencia,
    this.prioridad,
    this.scope,
  });

  Map<String, String> toQuery() {
    final query = <String, String>{};
    if (estado != null) query['estado'] = estado!;
    if (categoria != null) query['categoria'] = categoria!;
    if (impacto != null) query['impacto'] = impacto!;
    if (urgencia != null) query['urgencia'] = urgencia!;
    if (prioridad != null) query['prioridad'] = prioridad!;
    if (scope != null) query['scope'] = scope!;
    return query;
  }
}

class TecnicoResumen {
  final String id;
  final String nombre;

  const TecnicoResumen({required this.id, required this.nombre});

  factory TecnicoResumen.fromJson(Map<String, dynamic> json) {
    return TecnicoResumen(id: json['id'] as String, nombre: json['nombre'] as String);
  }
}

class TicketService {
  static Future<List<Ticket>> listar(TicketFilters filters) async {
    final data = await ApiClient.get('/tickets', query: filters.toQuery());
    return (data as List).map((json) => Ticket.fromJson(json as Map<String, dynamic>)).toList();
  }

  static Future<List<TecnicoResumen>> listarTecnicos() async {
    final data = await ApiClient.get('/tickets/tecnicos');
    return (data as List).map((json) => TecnicoResumen.fromJson(json as Map<String, dynamic>)).toList();
  }

  static Future<Ticket> crear({
    required String titulo,
    required String descripcion,
    required String categoria,
    required String impacto,
    required String urgencia,
    required String prioridad,
    String? tecnicoAsignado,
    String? solicitadoPor,
    int? conversacionId,
  }) async {
    final data = await ApiClient.post('/tickets', {
      'titulo': titulo,
      'descripcion': descripcion,
      'categoria': categoria,
      'impacto': impacto,
      'urgencia': urgencia,
      'prioridad': prioridad,
      'tecnico_asignado': ?tecnicoAsignado,
      'solicitado_por': ?solicitadoPor,
      'conversacion_id': ?conversacionId,
    });
    return Ticket.fromJson(data as Map<String, dynamic>);
  }

  static Future<Ticket> actualizarEstado(int id, String estado) async {
    final data = await ApiClient.patch('/tickets/$id', {'estado': estado});
    return Ticket.fromJson(data as Map<String, dynamic>);
  }

  static Future<Ticket> asignar(int id, String tecnicoId) async {
    final data = await ApiClient.patch('/tickets/$id', {'tecnico_asignado': tecnicoId});
    return Ticket.fromJson(data as Map<String, dynamic>);
  }
}

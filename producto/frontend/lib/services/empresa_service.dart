import 'api_client.dart';

class EmpresaService {
  static Future<String> obtenerCriterios() async {
    final data = await ApiClient.get('/empresa/criterios');
    return (data as Map<String, dynamic>)['criterios'] as String? ?? '';
  }

  static Future<void> guardarCriterios(String criterios) async {
    await ApiClient.patch('/empresa/criterios', {'criterios': criterios});
  }
}

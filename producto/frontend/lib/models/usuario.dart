enum UserRole { administrador, tecnico, usuario }

UserRole userRoleFromString(String value) {
  switch (value) {
    case 'administrador':
      return UserRole.administrador;
    case 'tecnico':
      return UserRole.tecnico;
    default:
      return UserRole.usuario;
  }
}

String userRoleToString(UserRole role) {
  switch (role) {
    case UserRole.administrador:
      return 'administrador';
    case UserRole.tecnico:
      return 'tecnico';
    case UserRole.usuario:
      return 'usuario';
  }
}

class Empresa {
  final String id;
  final String nombre;
  final String? codigo;

  const Empresa({required this.id, required this.nombre, this.codigo});

  factory Empresa.fromJson(Map<String, dynamic> json) {
    return Empresa(
      id: json['id'] as String,
      nombre: json['nombre'] as String,
      codigo: json['codigo'] as String?,
    );
  }
}

class Usuario {
  final String id;
  final String nombre;
  final String correo;
  final UserRole rol;
  final bool activo;
  final Empresa? empresa;

  const Usuario({
    required this.id,
    required this.nombre,
    required this.correo,
    required this.rol,
    this.activo = true,
    this.empresa,
  });

  factory Usuario.fromJson(Map<String, dynamic> json) {
    return Usuario(
      id: json['id'] as String,
      nombre: json['nombre'] as String,
      correo: (json['email'] ?? json['correo']) as String,
      rol: userRoleFromString(json['rol'] as String),
      activo: json['activo'] as bool? ?? true,
      empresa: json['empresa'] != null ? Empresa.fromJson(json['empresa'] as Map<String, dynamic>) : null,
    );
  }
}

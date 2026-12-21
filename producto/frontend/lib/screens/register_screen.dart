import 'package:flutter/material.dart';
import '../utils/brand_colors.dart';
import '../services/auth_service.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear cuenta'),
        backgroundColor: const Color(0xFF2C3539),
        foregroundColor: Colors.white,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFFF68B1E),
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'Mi empresa', icon: Icon(Icons.apartment_outlined)),
            Tab(text: 'Soy empleado', icon: Icon(Icons.badge_outlined)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _EmpresaForm(),
          _EmpleadoForm(),
        ],
      ),
    );
  }
}

InputDecoration _fieldDecoration(String label, IconData icon) {
  return InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, color: BrandColors.textStrong),
    filled: true,
    fillColor: BrandColors.field,
    contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
  );
}

Widget _card(Widget child) {
  return Container(
    padding: const EdgeInsets.all(28),
    decoration: BoxDecoration(
      color: BrandColors.surface,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 24, offset: const Offset(0, 8))],
    ),
    child: child,
  );
}

String? _validarEmail(String? v) {
  if (v == null || v.trim().isEmpty) return 'Ingresa tu correo';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) return 'Correo inválido';
  return null;
}

/// Se usa desde los dos formularios (empresa y empleado) justo después de
/// un registro exitoso. Como ya no se entra directo a la app — hay que
/// confirmar el correo primero — esto le explica a la persona qué sigue y
/// luego la manda a la pantalla de inicio de sesión.
Future<void> _mostrarDialogoVerificacion(BuildContext context, String mensaje) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.mark_email_read_outlined, color: Color(0xFFF68B1E), size: 36),
      title: const Text('Confirma tu correo'),
      content: Text(mensaje, textAlign: TextAlign.center),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  Navigator.of(context).pushReplacementNamed('/login');
}

class _EmpresaForm extends StatefulWidget {
  const _EmpresaForm();

  @override
  State<_EmpresaForm> createState() => _EmpresaFormState();
}

class _EmpresaFormState extends State<_EmpresaForm> {
  final _formKey = GlobalKey<FormState>();
  final _empresaController = TextEditingController();
  final _nombreController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _empresaController.dispose();
    _nombreController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final mensaje = await AuthService.register(
        empresa: _empresaController.text.trim(),
        nombre: _nombreController.text.trim(),
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      // Ya no se entra directo a la app: la cuenta queda pendiente de
      // confirmar el correo, así que se avisa y se manda de vuelta a la
      // pantalla de inicio de sesión (que solo va a dejar entrar una vez
      // que la persona confirme desde su correo).
      await _mostrarDialogoVerificacion(context, mensaje);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _formKey,
            child: _card(Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Crea la cuenta de tu empresa',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: BrandColors.textStrong),
                ),
                const SizedBox(height: 6),
                Text(
                  'Serás el administrador de esta cuenta',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _empresaController,
                  decoration: _fieldDecoration('Nombre de la empresa', Icons.apartment_outlined),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Nombre de empresa inválido' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nombreController,
                  decoration: _fieldDecoration('Tu nombre completo', Icons.person_outline),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Nombre inválido' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: _fieldDecoration('Correo', Icons.mail_outline),
                  validator: _validarEmail,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: _fieldDecoration('Contraseña', Icons.lock_outline),
                  validator: (v) => (v == null || v.length < 8) ? 'Mínimo 8 caracteres' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _confirmController,
                  obscureText: true,
                  decoration: _fieldDecoration('Confirmar contraseña', Icons.lock_outline),
                  validator: (v) => (v != _passwordController.text) ? 'Las contraseñas no coinciden' : null,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12.5), textAlign: TextAlign.center),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _isLoading ? null : _handleRegister,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFDC500),
                    foregroundColor: const Color(0xFF2C3539),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: _isLoading
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2C3539)))
                      : const Text('Crear cuenta', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            )),
          ),
        ),
      ),
    );
  }
}

class _EmpleadoForm extends StatefulWidget {
  const _EmpleadoForm();

  @override
  State<_EmpleadoForm> createState() => _EmpleadoFormState();
}

class _EmpleadoFormState extends State<_EmpleadoForm> {
  final _formKey = GlobalKey<FormState>();
  final _codigoController = TextEditingController();
  final _nombreController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _codigoController.dispose();
    _nombreController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final mensaje = await AuthService.registrarEmpleado(
        codigo: _codigoController.text.trim(),
        nombre: _nombreController.text.trim(),
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      await _mostrarDialogoVerificacion(context, mensaje);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _formKey,
            child: _card(Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Únete a tu empresa en TicketIQ',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: BrandColors.textStrong),
                ),
                const SizedBox(height: 6),
                Text(
                  'Pide el código de la empresa a tu administrador',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _codigoController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: _fieldDecoration('Código de empresa', Icons.qr_code),
                  validator: (v) => (v == null || v.trim().length < 4) ? 'Código inválido' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nombreController,
                  decoration: _fieldDecoration('Tu nombre completo', Icons.person_outline),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Nombre inválido' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: _fieldDecoration('Correo', Icons.mail_outline),
                  validator: _validarEmail,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: _fieldDecoration('Contraseña', Icons.lock_outline),
                  validator: (v) => (v == null || v.length < 8) ? 'Mínimo 8 caracteres' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _confirmController,
                  obscureText: true,
                  decoration: _fieldDecoration('Confirmar contraseña', Icons.lock_outline),
                  validator: (v) => (v != _passwordController.text) ? 'Las contraseñas no coinciden' : null,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12.5), textAlign: TextAlign.center),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _isLoading ? null : _handleRegister,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFDC500),
                    foregroundColor: const Color(0xFF2C3539),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  child: _isLoading
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2C3539)))
                      : const Text('Crear cuenta', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            )),
          ),
        ),
      ),
    );
  }
}

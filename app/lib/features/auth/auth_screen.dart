import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _isLogin = true;
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  bool _obscure = true;
  bool _obscureNewPassword = true;
  bool _isForgotPassword = false;
  bool _otpSent = false;
  bool _forgotSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    super.dispose();
  }

  String? _emailError(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Informe seu e-mail.';
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
        ? null
        : 'E-mail inválido.';
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final controller = ref.read(authControllerProvider.notifier);
    final FocusScopeNode focus = FocusScope.of(context);
    focus.unfocus();

    final ok = _isLogin
        ? await controller.login(
            _emailController.text.trim(),
            _passwordController.text,
          )
        : await controller.register(
            _nameController.text.trim(),
            _emailController.text.trim(),
            _passwordController.text,
          );

    if (!ok && mounted) {
      final error = ref.read(authControllerProvider).error ?? 'Falha na operação.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), backgroundColor: Colors.red.shade700),
      );
    }
  }

  Future<void> _submitForgotPassword({bool resend = false}) async {
    if (resend) {
      if (_emailError(_emailController.text) != null) return;
    } else if (!_formKey.currentState!.validate()) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _forgotSubmitting = true);

    final controller = ref.read(authControllerProvider.notifier);
    final error = _otpSent && !resend
        ? await controller.resetPassword(
            _emailController.text.trim(),
            _otpController.text.trim(),
            _newPasswordController.text,
          )
        : await controller.forgotPassword(_emailController.text.trim());

    if (!mounted) return;
    setState(() => _forgotSubmitting = false);

    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), backgroundColor: Colors.red.shade700),
      );
      return;
    }

    if (!_otpSent || resend) {
      setState(() => _otpSent = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Se o e-mail estiver cadastrado, enviaremos um código.'),
        ),
      );
      return;
    }

    setState(() {
      _isForgotPassword = false;
      _otpSent = false;
      _otpController.clear();
      _newPasswordController.clear();
      _passwordController.clear();
      _formKey.currentState?.reset();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Senha redefinida com sucesso. Faça login.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loading = ref.watch(authControllerProvider).status == AuthStatus.unknown ||
        _forgotSubmitting;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.kitchen_outlined, size: 72, color: theme.colorScheme.primary),
                    const SizedBox(height: 12),
                    Text(
                      'DespensaViva',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Controle de dispensa inteligente',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 28),
                    if (_isForgotPassword) ...[
                      Text(
                        _otpSent ? 'Digite o código e a nova senha' : 'Redefinir senha',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 18),
                      _field(
                        controller: _emailController,
                        label: 'E-mail',
                        icon: Icons.email_outlined,
                        keyboard: TextInputType.emailAddress,
                        validator: _emailError,
                        readOnly: _otpSent,
                      ),
                      if (_otpSent) ...[
                        const SizedBox(height: 14),
                        _field(
                          controller: _otpController,
                          label: 'Código de 6 dígitos',
                          icon: Icons.password,
                          keyboard: TextInputType.number,
                          validator: (value) => RegExp(r'^\d{6}$').hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Informe o código de 6 dígitos.',
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _newPasswordController,
                          obscureText: _obscureNewPassword,
                          decoration: InputDecoration(
                            labelText: 'Nova senha',
                            prefixIcon: const Icon(Icons.lock_outline),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            suffixIcon: IconButton(
                              icon: Icon(_obscureNewPassword
                                  ? Icons.visibility_off
                                  : Icons.visibility),
                              onPressed: () => setState(
                                () => _obscureNewPassword = !_obscureNewPassword,
                              ),
                            ),
                          ),
                          validator: (value) => (value ?? '').length < 6
                              ? 'A senha deve ter no mínimo 6 caracteres.'
                              : null,
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed:
                            loading ? null : () => _submitForgotPassword(),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: loading
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5),
                              )
                            : Text(_otpSent ? 'Redefinir senha' : 'Enviar código'),
                      ),
                      if (_otpSent)
                        TextButton(
                          onPressed: loading
                              ? null
                              : () => _submitForgotPassword(resend: true),
                          child: const Text('Enviar outro código'),
                        ),
                      TextButton(
                        onPressed: loading
                            ? null
                            : () => setState(() {
                                  _isForgotPassword = false;
                                  _otpSent = false;
                                  _formKey.currentState?.reset();
                                }),
                        child: const Text('Voltar para entrar'),
                      ),
                    ] else ...[
                      if (!_isLogin) ...[
                        _field(
                          controller: _nameController,
                          label: 'Nome',
                          icon: Icons.person_outline,
                          validator: (v) =>
                              v == null || v.trim().isEmpty ? 'Informe seu nome.' : null,
                        ),
                        const SizedBox(height: 14),
                      ],
                      _field(
                        controller: _emailController,
                        label: 'E-mail',
                        icon: Icons.email_outlined,
                        keyboard: TextInputType.emailAddress,
                        validator: _emailError,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscure,
                        decoration: InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                        validator: (v) => (v ?? '').length < 6
                            ? 'A senha deve ter no mínimo 6 caracteres.'
                            : null,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      if (_isLogin)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: loading
                                ? null
                                : () => setState(() {
                                      _isForgotPassword = true;
                                      _otpSent = false;
                                      _formKey.currentState?.reset();
                                    }),
                            child: const Text('Esqueceu a senha?'),
                          ),
                        ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: loading ? null : _submit,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: loading
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5),
                              )
                            : Text(
                                _isLogin ? 'Entrar' : 'Criar conta',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: loading
                            ? null
                            : () => setState(() {
                                  _isLogin = !_isLogin;
                                  _formKey.currentState?.reset();
                                }),
                        child: Text(
                          _isLogin
                              ? 'Não tem conta? Cadastre-se'
                              : 'Já tem conta? Faça login',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboard,
    String? Function(String?)? validator,
    bool readOnly = false,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
      keyboardType: keyboard,
      validator: validator,
      readOnly: readOnly,
      inputFormatters: inputFormatters,
    );
  }
}

// Tela de carregamento/verificação de sessão
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(authControllerProvider.notifier).loadSession());
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}
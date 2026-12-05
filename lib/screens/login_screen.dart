import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import '../services/theme_service.dart';
import '../widgets/common.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _subdomainController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _rememberCredentials = true;
  Map<String, String> _knownCompanies = {};

  @override
  void initState() {
    super.initState();
    _loadSavedCredentials();
    ApiService.knownCompanies().then((m) {
      if (mounted) setState(() => _knownCompanies = {...m, ..._knownCompanies});
    });
    _subdomainController.addListener(_onSubdomainChanged);
  }

  Timer? _lookupTimer;
  String _lastLookup = '';

  /// Al dejar de escribir el dominio, busca el nombre real de la empresa.
  void _onSubdomainChanged() {
    final sub = _subdomainController.text.trim().toLowerCase();
    if (sub == _lastLookup) return;
    _lastLookup = sub;
    _lookupTimer?.cancel();
    if (sub.length < 2) return;
    _lookupTimer = Timer(const Duration(milliseconds: 600), () async {
      final name = await ApiService.lookupCompanyName(sub);
      if (!mounted || name.isEmpty) return;
      setState(() => _knownCompanies = {..._knownCompanies, sub: name});
    });
  }

  @override
  void dispose() {
    _lookupTimer?.cancel();
    _subdomainController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  static const _secure = FlutterSecureStorage();

  Future<void> _loadSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final savedSubdomain = prefs.getString('subdomain');
    final savedEmail = prefs.getString('saved_email');
    if (savedSubdomain != null && savedSubdomain.isNotEmpty) {
      _subdomainController.text = savedSubdomain;
    }
    if (savedEmail != null && savedEmail.isNotEmpty) {
      _emailController.text = savedEmail;
    }
    try {
      final savedPass = await _secure.read(key: 'saved_password');
      if (savedPass != null && savedPass.isNotEmpty && mounted) {
        _passwordController.text = savedPass;
      }
    } catch (_) {}
  }

  Future<void> _handleLogin() async {
    if (_subdomainController.text.trim().isEmpty ||
        _emailController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      _showMessage('Completa todos los campos');
      return;
    }

    setState(() => _isLoading = true);

    final result = await ApiService.login(
      subdomain: _subdomainController.text.trim(),
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result['success'] == true) {
      final prefs = await SharedPreferences.getInstance();
      if (_rememberCredentials) {
        await prefs.setString('saved_email', _emailController.text.trim());
        try {
          await _secure.write(
              key: 'saved_password', value: _passwordController.text);
        } catch (_) {}
      } else {
        await prefs.remove('saved_email');
        try {
          await _secure.delete(key: 'saved_password');
        } catch (_) {}
      }

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(sessionData: result)),
      );
    } else {
      _showMessage(result['message'] ?? 'Credenciales incorrectas');
    }
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = ThemeService.primaryColor;
    final onBand = isDark ? scheme.onSurface : Colors.white;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final background = BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [scheme.surfaceContainerLow, scheme.surface]
            : [primary, Color.lerp(primary, Colors.black, 0.38)!],
      ),
    );

    // Las cuerdas bajan una sola vez al abrir la pantalla.
    Widget cords(double height) => TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
      builder: (_, t, _) => QuipuCords(
        color: onBand.withValues(alpha: 0.42),
        height: height,
        progress: t,
      ),
    );

    final brand = _Brand(
      onBand: onBand,
      primary: primary,
      isDark: isDark,
      subdomain: _subdomainController,
      knownCompanies: _knownCompanies,
    );
    final form = _buildForm(context, scheme);
    final footer = Text(
      'Facturación electrónica conectada a SUNAT',
      textAlign: TextAlign.center,
      style: TextStyle(color: onBand.withValues(alpha: 0.7), fontSize: 12.5),
    );
    final themeButton = IconButton(
      onPressed: () => ThemeService.showThemeSettingsModal(context),
      icon: Icon(
        Icons.palette_outlined,
        size: 20,
        color: onBand.withValues(alpha: 0.85),
      ),
      tooltip: 'Cambiar apariencia',
      visualDensity: VisualDensity.compact,
    );
    // Pie: texto a la izquierda y el botón de tema pequeño en la esquina.
    Widget bottomBar() => Row(
      children: [
        Expanded(child: footer),
        themeButton,
      ],
    );

    return Scaffold(
      body: Container(
        decoration: background,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, c) {
              // Pantalla ancha (tableta horizontal o PC): marca a la izquierda.
              if (c.maxWidth >= 860) {
                return Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(48, 0, 48, 40),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            cords(c.maxHeight * 0.38),
                            const Spacer(),
                            brand,
                            const Spacer(),
                            bottomBar(),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 480,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 24, 40, 24),
                          child: form,
                        ),
                      ),
                    ),
                  ],
                );
              }

              // Celular: todo encuadrado en una sola vista. Las cuerdas se
              // achican según el alto disponible; solo se desplaza si el
              // teclado no deja espacio.
              final compact = c.maxHeight < 820;
              final cordsHeight = (c.maxHeight - 660)
                  .clamp(0.0, 90.0)
                  .toDouble();
              return CustomScrollView(
                physics: const ClampingScrollPhysics(),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Este bloque siempre existe (con alto 0 si no
                            // hay espacio). Si aparece o desaparece al abrir
                            // el teclado, Flutter recrea el formulario y el
                            // teclado se cierra.
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                12,
                                cordsHeight >= 30 ? 12 : 0,
                                12,
                                0,
                              ),
                              // Alto fijo calculado del alto de pantalla: un
                              // LayoutBuilder aquí rompe SliverFillRemaining
                              // (no admite medidas intrínsecas).
                              child: cords(cordsHeight),
                            ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                24,
                                compact ? 8 : 16,
                                24,
                                compact ? 12 : 20,
                              ),
                              child: _Brand(
                                onBand: onBand,
                                primary: primary,
                                isDark: isDark,
                                compact: compact,
                                subdomain: _subdomainController,
                                knownCompanies: _knownCompanies,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: form,
                            ),
                            const Spacer(),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 8, 8, 4),
                              child: bottomBar(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, ColorScheme scheme) {
    final compactForm = MediaQuery.of(context).size.height < 820;
    return Material(
      color: scheme.surfaceContainerLowest,
      elevation: 16,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          compactForm ? 16 : 22,
          20,
          compactForm ? 14 : 20,
        ),
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ingresa a tu empresa',
                style: compactForm
                    ? Theme.of(context).textTheme.titleMedium
                    : Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              // Muestra en vivo a qué dirección se va a conectar.
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _subdomainController,
                builder: (_, v, _) {
                  final sub = v.text.trim().toLowerCase();
                  return Text(
                    sub.isEmpty
                        ? 'Usa el nombre de tu empresa en ${ApiService.baseDomain}'
                        : 'Te conectarás a $sub.${ApiService.baseDomain}',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  );
                },
              ),
              SizedBox(height: compactForm ? 12 : 18),
              TextField(
                controller: _subdomainController,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Empresa',
                  hintText: 'miempresa',
                  suffixText: '.${ApiService.baseDomain}',
                  prefixIcon: Icon(Icons.storefront_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Correo',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => _handleLogin(),
                decoration: InputDecoration(
                  labelText: 'Contraseña',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _obscurePassword
                        ? 'Mostrar contraseña'
                        : 'Ocultar contraseña',
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              CheckboxListTile(
                value: _rememberCredentials,
                onChanged: (v) =>
                    setState(() => _rememberCredentials = v ?? true),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                title: const Text('Recordar empresa, correo y contraseña'),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _isLoading ? null : _handleLogin,
                style: FilledButton.styleFrom(
                  minimumSize: Size(0, compactForm ? 48 : 54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: _isLoading
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    : const Icon(Icons.login_rounded),
                label: Text(_isLoading ? 'Ingresando…' : 'Ingresar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  final Color onBand;
  final Color primary;
  final bool isDark;
  final bool compact;
  final ValueListenable<TextEditingValue> subdomain;
  final Map<String, String> knownCompanies;
  const _Brand({
    required this.onBand,
    required this.primary,
    required this.isDark,
    required this.subdomain,
    required this.knownCompanies,
    this.compact = false,
  });

  /// Nombre a mostrar: el nombre comercial si ya se ingresó antes desde
  /// este equipo; si no, el subdominio con formato ("mi-tienda" -> "Mi Tienda").
  String _companyName(String sub) {
    final key = sub.trim().toLowerCase();
    if (key.isEmpty) return '';
    final known = knownCompanies[key];
    if (known != null && known.trim().isNotEmpty) return known.trim();
    return key
        .split(RegExp(r'[-_.\s]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: compact ? 40 : 60,
              height: compact ? 40 : 60,
              decoration: BoxDecoration(
                color: isDark ? primary : Colors.white,
                borderRadius: BorderRadius.circular(compact ? 14 : 17),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(
                Icons.point_of_sale_rounded,
                size: compact ? 22 : 32,
                color: isDark ? Colors.white : primary,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Quipu Pro',
              style: TextStyle(
                color: onBand.withValues(alpha: 0.9),
                fontSize: compact ? 20 : 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
        SizedBox(height: compact ? 10 : 24),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: subdomain,
          builder: (_, v, _) {
            final name = _companyName(v.text);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Bienvenido' : 'Bienvenido,',
                  style: TextStyle(
                    color: onBand,
                    fontSize: compact ? 26 : 36,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
                if (name.isNotEmpty)
                  Text(
                    name,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: onBand.withValues(alpha: 0.92),
                      fontSize: compact ? 20 : 28,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                    ),
                  ),
                SizedBox(height: compact ? 3 : 6),
                Text(
                  name.isEmpty
                      ? 'Ingresa el nombre de tu empresa para comenzar.'
                      : 'Ingresa tu correo y contraseña para continuar.',
                  style: TextStyle(
                    color: onBand.withValues(alpha: 0.78),
                    fontSize: compact ? 13 : 15,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

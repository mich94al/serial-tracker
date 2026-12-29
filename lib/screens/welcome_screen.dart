import 'package:material_ui/material_ui.dart';
import '../services/auth_service.dart';
import '../services/pwa_install_service.dart';
import 'install_shortcut_screen.dart';

/// Ekran startowy wymagający zalogowania się przez Google albo wyraźnego
/// zaznaczenia trybu offline przed przejściem do aplikacji.
class WelcomeScreen extends StatefulWidget {
  final AuthService auth;
  final VoidCallback onContinueOffline;
  final VoidCallback? onSignedIn;
  final PwaInstallService pwaService;

  const WelcomeScreen({
    super.key,
    required this.auth,
    required this.onContinueOffline,
    this.onSignedIn,
    this.pwaService = const PwaInstallService(),
  });

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _signingIn = false;
  bool _offlineChecked = false;

  Future<void> _handleGoogleSignIn() async {
    setState(() => _signingIn = true);
    try {
      final user = await widget.auth.signInWithGoogle();
      if (!mounted) return;
      if (user != null) {
        widget.onSignedIn?.call();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nie udało się zalogować: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _signingIn = false);
      }
    }
  }

  void _openInstallShortcutPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InstallShortcutScreen(pwaService: widget.pwaService),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        Icons.live_tv_rounded,
                        size: 40,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Serial Tracker',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Śledź obejrzane odcinki, oceny i nadchodzące premiery. Zaloguj się, aby synchronizować listę między Androidem a iOS.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    onPressed: _signingIn ? null : _handleGoogleSignIn,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _signingIn
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login),
                    label: Text(
                      _signingIn
                          ? 'Logowanie...'
                          : 'Zaloguj się przez Google',
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'lub',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CheckboxListTile(
                            value: _offlineChecked,
                            onChanged: (value) {
                              setState(() => _offlineChecked = value ?? false);
                            },
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'Korzystam w trybie offline',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: const Text(
                              'Dane będą zapisywane tylko lokalnie na tym urządzeniu, bez synchronizacji w chmurze.',
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: OutlinedButton.icon(
                              onPressed: _offlineChecked
                                  ? widget.onContinueOffline
                                  : null,
                              icon: const Icon(Icons.cloud_off_outlined),
                              label: const Text('Kontynuuj w trybie offline'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.tonalIcon(
                    onPressed: _openInstallShortcutPage,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.add_to_home_screen),
                    label: const Text(
                      'Dodaj skrót na ekran główny (iOS / Android)',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

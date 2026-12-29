import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pwa_install_service.dart';

/// Dedykowany ekran umożliwiający dodanie skrótu aplikacji (PWA)
/// na ekran główny dla iOS (Safari) oraz Androida (1-klik + APK).
class InstallShortcutScreen extends StatefulWidget {
  final PwaInstallService pwaService;

  const InstallShortcutScreen({
    super.key,
    this.pwaService = const PwaInstallService(),
  });

  @override
  State<InstallShortcutScreen> createState() => _InstallShortcutScreenState();
}

enum _InstallTab { ios, android }

class _InstallShortcutScreenState extends State<InstallShortcutScreen> {
  static final Uri _androidApkReleasesUri = Uri.parse(
    'https://github.com/mich94al/serial-tracker/releases/latest',
  );

  late _InstallTab _selectedTab;
  bool _installing = false;
  bool _showAndroidManualSteps = false;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.pwaService.platform == PwaPlatform.android
        ? _InstallTab.android
        : _InstallTab.ios;
  }

  Future<void> _copyLink() async {
    final url = widget.pwaService.currentUrl;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Skopiowano adres: $url')),
    );
  }

  Future<void> _handleAndroidInstallClick() async {
    setState(() => _installing = true);
    try {
      final outcome = await widget.pwaService.promptInstall();
      if (!mounted) return;
      switch (outcome) {
        case PwaInstallOutcome.accepted:
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Skrót Serial Tracker został dodany na ekran główny!',
              ),
            ),
          );
          break;
        case PwaInstallOutcome.dismissed:
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Anulowano dodawanie skrótu. Możesz spróbować ponownie w dowolnym momencie.',
              ),
            ),
          );
          break;
        case PwaInstallOutcome.unavailable:
          setState(() => _showAndroidManualSteps = true);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Użyj menu przeglądarki (⋮) → „Dodaj do ekranu głównego” lub pobierz APK poniżej.',
              ),
            ),
          );
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _installing = false);
      }
    }
  }

  Future<void> _handleIosInstallClick() async {
    final isIosOtherBrowser =
        kIsWeb &&
        widget.pwaService.platform == PwaPlatform.ios &&
        !widget.pwaService.isIosSafari;

    if (isIosOtherBrowser) {
      await _copyLink();
    }

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dodaj skrót w Safari (iOS)',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Apple pozwala dodawać skróty na ekran początkowy wyłącznie przez menu Udostępnij w Safari:',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                const _StepRow(
                  number: '1',
                  icon: Icons.ios_share,
                  title: 'Dotknij ikony Udostępnij',
                  subtitle: 'Na dolnym pasku przeglądarki Safari (kwadrat ze strzałką w górę).',
                ),
                const SizedBox(height: 12),
                const _StepRow(
                  number: '2',
                  icon: Icons.add_box_outlined,
                  title: 'Wybierz „Dodaj do ekranu początkowego”',
                  subtitle: 'Przewiń menu w dół, jeśli opcja nie jest od razu widoczna.',
                ),
                const SizedBox(height: 12),
                const _StepRow(
                  number: '3',
                  icon: Icons.check_circle_outline,
                  title: 'Potwierdź przyciskiem „Dodaj”',
                  subtitle: 'Ikona Serial Tracker pojawi się na pulpicie iPhone’a.',
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('Rozumiem'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openAndroidApkDownload() async {
    final launched = await launchUrl(
      _androidApkReleasesUri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nie udało się otworzyć strony pobierania APK.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isStandalone = widget.pwaService.isStandalone;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dodaj skrót na telefon'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (isStandalone) ...[
                  Card(
                    color: colors.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_outlined,
                            color: colors.onPrimaryContainer,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Aplikacja jest już uruchomiona jako skrót na ekranie głównym.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  'Wybierz swój system',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<_InstallTab>(
                  segments: const [
                    ButtonSegment<_InstallTab>(
                      value: _InstallTab.ios,
                      icon: Icon(Icons.phone_iphone),
                      label: Text('iOS (iPhone)'),
                    ),
                    ButtonSegment<_InstallTab>(
                      value: _InstallTab.android,
                      icon: Icon(Icons.android),
                      label: Text('Android'),
                    ),
                  ],
                  selected: {_selectedTab},
                  onSelectionChanged: (selection) {
                    setState(() => _selectedTab = selection.first);
                  },
                ),
                const SizedBox(height: 20),
                if (_selectedTab == _InstallTab.ios)
                  _buildIosSection(context)
                else
                  _buildAndroidSection(context),
                const SizedBox(height: 16),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.link),
                    title: const Text('Adres aplikacji Web / PWA'),
                    subtitle: Text(widget.pwaService.currentUrl),
                    trailing: IconButton(
                      tooltip: 'Kopiuj link',
                      icon: const Icon(Icons.copy),
                      onPressed: _copyLink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIosSection(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isIosNonSafari =
        kIsWeb &&
        widget.pwaService.platform == PwaPlatform.ios &&
        !widget.pwaService.isIosSafari;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isIosNonSafari) ...[
          Card(
            color: colors.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: colors.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Otwórz ten link w przeglądarce Safari',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.onTertiaryContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Na iOS skróty PWA na ekran główny dodaje się z Safari. Skopiuj link i wklej go w Safari.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: _copyLink,
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Kopiuj link do Safari'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Skrót na ekran główny iPhone / iPad',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Działa na pełnym ekranie jak zwykła aplikacja — za darmo, bez App Store i bez odnawiania co 7 dni.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _handleIosInstallClick,
                  icon: const Icon(Icons.add_to_home_screen),
                  label: const Text('Dodaj skrót na iOS'),
                ),
                const SizedBox(height: 18),
                const _StepRow(
                  number: '1',
                  icon: Icons.ios_share,
                  title: 'Dotknij „Udostępnij” w Safari',
                  subtitle: 'Ikona na dolnym pasku ekranu.',
                ),
                const SizedBox(height: 10),
                const _StepRow(
                  number: '2',
                  icon: Icons.add_box_outlined,
                  title: 'Wybierz „Dodaj do ekranu początkowego”',
                  subtitle: 'Znajdziesz ją na liście akcji poniżej.',
                ),
                const SizedBox(height: 10),
                const _StepRow(
                  number: '3',
                  icon: Icons.check_circle_outline,
                  title: 'Kliknij „Dodaj”',
                  subtitle: 'Skrót pojawi się wśród Twoich aplikacji.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAndroidSection(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canPrompt = widget.pwaService.canPromptInstall;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Skrót PWA na ekran główny',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  canPrompt
                      ? 'Twoja przeglądarka obsługuje instalację jednym kliknięciem.'
                      : 'Kliknij poniżej, aby uruchomić instalator przeglądarki lub zobaczyć instrukcję.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _installing ? null : _handleAndroidInstallClick,
                  icon: _installing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_to_home_screen),
                  label: const Text('Dodaj skrót na Androida'),
                ),
                if (_showAndroidManualSteps || !canPrompt) ...[
                  const SizedBox(height: 18),
                  const _StepRow(
                    number: '1',
                    icon: Icons.more_vert,
                    title: 'Otwórz menu przeglądarki (⋮)',
                    subtitle: 'W prawym górnym rogu Chrome / Edge / Brave.',
                  ),
                  const SizedBox(height: 10),
                  const _StepRow(
                    number: '2',
                    icon: Icons.install_mobile,
                    title: 'Wybierz „Zainstaluj aplikację”',
                    subtitle: 'Lub „Dodaj do ekranu głównego” i potwierdź.',
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Natywna aplikacja Android (.apk)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Dodatkowo zawiera widget ekranu głównego (+1 odcinek) oraz lokalne powiadomienia o premierach.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _openAndroidApkDownload,
                  icon: const Icon(Icons.download),
                  label: const Text('Pobierz najnowszy plik APK'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  final String number;
  final IconData icon;
  final String title;
  final String subtitle;

  const _StepRow({
    required this.number,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 14,
          backgroundColor: colors.primaryContainer,
          child: Text(
            number,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onPrimaryContainer,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Icon(icon, size: 20, color: colors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

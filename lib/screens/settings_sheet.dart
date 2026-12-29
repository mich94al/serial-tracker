import 'package:material_ui/material_ui.dart';
import '../services/theme_settings.dart';
import '../services/tmdb_service.dart';
import 'install_shortcut_screen.dart';

/// Dolny panel ustawień wyglądu i pamięci podręcznej offline.
Future<void> showAppSettingsSheet(
  BuildContext context, {
  required ThemeSettings themeSettings,
  required TmdbService tmdb,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return AnimatedBuilder(
        animation: themeSettings,
        builder: (context, _) {
          final theme = Theme.of(context);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ustawienia wyglądu',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Motyw aplikacji',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AppThemeChoice.values.map((choice) {
                      final selected = themeSettings.themeChoice == choice;
                      return ChoiceChip(
                        label: Text(choice.labelPl),
                        selected: selected,
                        onSelected: (_) =>
                            themeSettings.setThemeChoice(choice),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Dynamiczne kolory z plakatu'),
                    subtitle: const Text(
                      'Dopasowuje akcenty ekranu szczegółów do kolorów plakatu serialu lub filmu.',
                    ),
                    value: themeSettings.dynamicPosterColors,
                    onChanged: (value) =>
                        themeSettings.setDynamicPosterColors(value),
                  ),
                  const Divider(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.add_to_home_screen),
                    title: const Text('Dodaj skrót na ekran główny'),
                    subtitle: const Text(
                      'Instalacja PWA jednym kliknięciem na Androidzie i instrukcja dla iOS.',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const InstallShortcutScreen(),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('Wyczyść pamięć podręczną TMDB'),
                    subtitle: const Text(
                      'Usuwa lokalny cache offline (Twoja lista pozostaje bez zmian).',
                    ),
                    onTap: () async {
                      final removed = await tmdb.cache.clearAll();
                      if (!sheetContext.mounted) return;
                      Navigator.of(sheetContext).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Wyczyszczono pamięć podręczną ($removed wpisów).',
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

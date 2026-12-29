import 'package:material_ui/material_ui.dart';
import '../models/series.dart';
import '../services/notification_service.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import 'series_detail_screen.dart';

class CalendarScreen extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final NotificationService notifications;
  final VoidCallback onGoToSearch;

  const CalendarScreen({
    super.key,
    required this.tmdb,
    required this.storage,
    required this.notifications,
    required this.onGoToSearch,
  });

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await widget.storage.refreshAllMetadataFromTmdb(widget.tmdb);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nie udało się odświeżyć dat premier: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
      }
    }
  }

  Future<void> _toggleGlobalNotifications(bool enabled) async {
    final result = await widget.notifications.setGlobalEnabled(
      enabled,
      widget.storage.allSeries,
    );
    if (!mounted) return;
    if (enabled && !result) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Brak zgody na powiadomienia. Włącz uprawnienia w ustawieniach systemu.',
          ),
        ),
      );
    }
  }

  void _openSeriesDetail(WatchedSeries item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SeriesDetailScreen(
          seriesId: item.seriesId,
          initialTitle: item.title,
          tmdb: widget.tmdb,
          storage: widget.storage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([widget.storage, widget.notifications]),
      builder: (context, _) {
        if (!widget.storage.isLoaded) {
          return const Center(child: CircularProgressIndicator());
        }

        final now = DateTime.now();
        final allSeries = widget.storage.allSeries;

        final upcoming = <({WatchedSeries series, NextEpisodeInfo ep, DateTime airDate})>[];
        final upcomingIds = <int>{};

        for (final item in allSeries) {
          if (item.effectiveStatus == SeriesStatus.dropped) continue;
          final ep = item.nextEpisodeToAir;
          final airDate = ep?.parsedAirDate;
          if (ep == null || airDate == null) continue;
          if (!NotificationService.isUpcoming(airDate, now: now)) continue;
          upcoming.add((series: item, ep: ep, airDate: airDate));
          upcomingIds.add(item.seriesId);
        }

        upcoming.sort((a, b) {
          final byDate = NotificationService.daysUntil(a.airDate, now: now)
              .compareTo(NotificationService.daysUntil(b.airDate, now: now));
          if (byDate != 0) return byDate;
          return a.series.title.compareTo(b.series.title);
        });

        final tbaSeries = allSeries
            .where(
              (item) =>
                  item.effectiveStatus == SeriesStatus.waitingForNewSeason &&
                  !upcomingIds.contains(item.seriesId),
            )
            .toList();

        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              _buildNotificationsCard(context),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Nadchodzące premiery',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Odśwież z TMDB',
                    onPressed: _refreshing ? null : _refresh,
                    icon: _refreshing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (upcoming.isEmpty)
                _buildEmptyState(context)
              else
                ...upcoming.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _buildUpcomingCard(
                      context,
                      entry.series,
                      entry.ep,
                      entry.airDate,
                      now,
                    ),
                  ),
                ),
              if (tbaSeries.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'Oczekują na datę premiery',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 8),
                ...tbaSeries.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _buildTbaCard(context, item),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildNotificationsCard(BuildContext context) {
    final notifications = widget.notifications;
    final subtitle = !notifications.isPlatformSupported
        ? 'Powiadomienia systemowe nie są obsługiwane na tej platformie — ustawienie zostanie zapisane lokalnie.'
        : !notifications.isInitialized
            ? 'Przypomnienie o 9:00 w dniu premiery (niedostępne w tym środowisku).'
            : 'Przypomnienie o 9:00 w dniu premiery nowego odcinka lub sezonu.';

    return Card(
      child: SwitchListTile(
        secondary: Icon(
          notifications.globalEnabled
              ? Icons.notifications_active
              : Icons.notifications_outlined,
        ),
        title: const Text('Powiadomienia o premierach'),
        subtitle: Text(subtitle),
        value: notifications.globalEnabled,
        onChanged: _toggleGlobalNotifications,
      ),
    );
  }

  Widget _buildUpcomingCard(
    BuildContext context,
    WatchedSeries item,
    NextEpisodeInfo ep,
    DateTime airDate,
    DateTime now,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final days = NotificationService.daysUntil(airDate, now: now);
    final countdown = NotificationService.formatCountdown(airDate, now: now);
    final isUrgent = days <= 1;
    final isNewSeason = ep.episodeNumber == 1;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openSeriesDetail(item),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildPoster(item),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildBadge(
                          countdown,
                          backgroundColor: isUrgent
                              ? colorScheme.primaryContainer
                              : colorScheme.surfaceContainerHighest,
                          foregroundColor: isUrgent
                              ? colorScheme.onPrimaryContainer
                              : colorScheme.onSurfaceVariant,
                        ),
                        _buildBadge(
                          ep.code,
                          backgroundColor: colorScheme.secondaryContainer,
                          foregroundColor: colorScheme.onSecondaryContainer,
                        ),
                        if (isNewSeason)
                          _buildBadge(
                            'Nowy sezon',
                            backgroundColor: colorScheme.tertiaryContainer,
                            foregroundColor: colorScheme.onTertiaryContainer,
                          ),
                      ],
                    ),
                    if (ep.name.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        ep.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.event,
                          size: 14,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          NotificationService.formatDate(airDate),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: item.notificationsEnabled
                    ? 'Wyłącz powiadomienia dla tego serialu'
                    : 'Włącz powiadomienia dla tego serialu',
                onPressed: () {
                  widget.storage.setSeriesNotificationsEnabled(
                    item.seriesId,
                    !item.notificationsEnabled,
                  );
                },
                icon: Icon(
                  item.notificationsEnabled
                      ? Icons.notifications_active
                      : Icons.notifications_off_outlined,
                  color: item.notificationsEnabled
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTbaCard(BuildContext context, WatchedSeries item) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: _buildPoster(item),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: const Text('Data premiery nieznana'),
        trailing: IconButton(
          tooltip: item.notificationsEnabled
              ? 'Wyłącz powiadomienia dla tego serialu'
              : 'Włącz powiadomienia dla tego serialu',
          onPressed: () {
            widget.storage.setSeriesNotificationsEnabled(
              item.seriesId,
              !item.notificationsEnabled,
            );
          },
          icon: Icon(
            item.notificationsEnabled
                ? Icons.notifications_active
                : Icons.notifications_off_outlined,
            color: item.notificationsEnabled
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
        onTap: () => _openSeriesDetail(item),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.event_available_outlined,
              size: 56,
              color: Colors.white54,
            ),
            const SizedBox(height: 12),
            Text(
              'Brak nadchodzących premier',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Dodaj seriale do swojej listy lub odśwież dane z TMDB, aby sprawdzić daty nowych odcinków.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: _refreshing ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Odśwież z TMDB'),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onGoToSearch,
                  icon: const Icon(Icons.explore_outlined),
                  label: const Text('Odkrywaj seriale'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBadge(
    String text, {
    required Color backgroundColor,
    required Color foregroundColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: foregroundColor,
        ),
      ),
    );
  }

  Widget _buildPoster(WatchedSeries item) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: item.posterUrl != null
          ? Image.network(
              item.posterUrl!,
              width: 48,
              height: 72,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _placeholder(),
            )
          : _placeholder(),
    );
  }

  Widget _placeholder() {
    return Container(
      width: 48,
      height: 72,
      color: Colors.blueGrey.shade800,
      child: const Icon(Icons.tv, color: Colors.white54),
    );
  }
}

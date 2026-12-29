import 'package:material_ui/material_ui.dart';
import '../models/series.dart';
import '../services/episode_comments_service.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import 'series_detail_screen.dart';

class StatsScreen extends StatelessWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final EpisodeCommentsService? commentsService;
  final VoidCallback onGoToSearch;

  const StatsScreen({
    super.key,
    required this.tmdb,
    required this.storage,
    this.commentsService,
    required this.onGoToSearch,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: storage,
      builder: (context, _) {
        if (!storage.isLoaded) {
          return const Center(child: CircularProgressIndicator());
        }

        final allSeries = storage.allSeries;
        final totalMinutes = storage.totalWatchedMinutes;
        final totalEpisodes = storage.totalWatchedEpisodes;
        final completedCount = storage.completedSeriesCount;
        final avgRating = storage.averageUserRating;
        final ranking = storage.seriesByWatchTimeDesc;

        if (allSeries.isEmpty || totalEpisodes == 0) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.bar_chart_rounded,
                    size: 64,
                    color: Colors.white54,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Brak statystyk oglądania',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Oznacz pierwsze obejrzane odcinki, aby zobaczyć łączny czas oglądania i ranking seriali.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: onGoToSearch,
                    icon: const Icon(Icons.search),
                    label: const Text('Odkrywaj seriale'),
                  ),
                ],
              ),
            ),
          );
        }

        final theme = Theme.of(context);
        final maxSeriesMinutes =
            ranking.isNotEmpty ? ranking.first.totalWatchedMinutes : 1;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Łączny czas oglądania',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      formatWatchDuration(totalMinutes, includeDays: true),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Łącznie ${formatWatchDuration(totalMinutes)} ($totalMinutes min)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    icon: Icons.check_circle_outline,
                    label: 'Obejrzane odcinki',
                    value: '$totalEpisodes',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    icon: Icons.emoji_events_outlined,
                    label: 'Ukończone seriale',
                    value: '$completedCount',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    icon: Icons.bookmarks_outlined,
                    label: 'Seriale na liście',
                    value: '${allSeries.length}',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    icon: Icons.star_outline_rounded,
                    label: 'Średnia Twoja ocena',
                    value: avgRating != null
                        ? '${avgRating.toStringAsFixed(1)} / 10'
                        : '—',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              'Najdłużej oglądane seriale',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            ...ranking.asMap().entries.map((entry) {
              final rank = entry.key + 1;
              final item = entry.value;
              final minutes = item.totalWatchedMinutes;
              final ratio = maxSeriesMinutes > 0
                  ? (minutes / maxSeriesMinutes).clamp(0.0, 1.0)
                  : 0.0;

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SeriesDetailScreen(
                            seriesId: item.seriesId,
                            initialTitle: item.title,
                            tmdb: tmdb,
                            storage: storage,
                            commentsService: commentsService,
                          ),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 13,
                                backgroundColor:
                                    theme.colorScheme.secondaryContainer,
                                child: Text(
                                  '$rank',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                formatWatchDuration(minutes),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: ratio,
                            minHeight: 5,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(
                                '${item.watchedKeys.length} odc. • śr. ${item.averageEpisodeRuntime ?? WatchedSeries.defaultFallbackRuntimeMinutes} min/odc.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const Spacer(),
                              if (item.userRating != null)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.star,
                                      size: 13,
                                      color: Colors.amber,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '${item.userRating}/10',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: theme.colorScheme.primary),
            const SizedBox(height: 8),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

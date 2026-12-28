import 'package:material_ui/material_ui.dart';
import '../models/series.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import 'series_detail_screen.dart';

class MyListScreen extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final VoidCallback onGoToSearch;

  const MyListScreen({
    super.key,
    required this.tmdb,
    required this.storage,
    required this.onGoToSearch,
  });

  @override
  State<MyListScreen> createState() => _MyListScreenState();
}

class _MyListScreenState extends State<MyListScreen> {
  final Set<int> _busyIds = {};

  Future<void> _incrementEpisode(WatchedSeries item) async {
    if (_busyIds.contains(item.seriesId)) return;
    setState(() => _busyIds.add(item.seriesId));
    try {
      final code = await widget.storage.markNextEpisodeWatched(
        item.seriesId,
        widget.tmdb,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            code != null
                ? 'Oznaczono ${item.title} • $code'
                : 'Wszystkie odcinki ${item.title} są już obejrzane!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nie udało się oznaczyć odcinka: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(item.seriesId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final items = widget.storage.allSeries;
        if (!widget.storage.isLoaded) {
          return const Center(child: CircularProgressIndicator());
        }
        if (items.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.live_tv, size: 64, color: Colors.white54),
                  const SizedBox(height: 16),
                  Text(
                    'Twoja lista jest pusta',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Wyszukaj serial i oznacz obejrzane odcinki, aby śledzić postęp.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: widget.onGoToSearch,
                    icon: const Icon(Icons.search),
                    label: const Text('Szukaj seriali'),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final item = items[index];
            final pct = (item.progress * 100).round();
            final isBusy = _busyIds.contains(item.seriesId);
            final nextLabel = item.nextUnwatchedLabel;

            return Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: item.posterUrl != null
                      ? Image.network(
                          item.posterUrl!,
                          width: 44,
                          height: 66,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _placeholder(),
                        )
                      : _placeholder(),
                ),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: item.progress),
                    const SizedBox(height: 4),
                    Text(
                      'Obejrzane: ${item.watchedKeys.length} / ${item.totalEpisodes} ($pct%)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                trailing: item.isCompleted
                    ? const Tooltip(
                        message: 'Ukończono',
                        child: Icon(
                          Icons.check_circle,
                          color: Colors.greenAccent,
                        ),
                      )
                    : FilledButton.tonal(
                        onPressed: isBusy ? null : () => _incrementEpisode(item),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: const Size(52, 36),
                        ),
                        child: isBusy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                                nextLabel != null ? '+1\n$nextLabel' : '+1',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 11,
                                  height: 1.15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                onTap: () {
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
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _placeholder() {
    return Container(
      width: 44,
      height: 66,
      color: Colors.blueGrey.shade800,
      child: const Icon(Icons.tv, color: Colors.white54),
    );
  }
}

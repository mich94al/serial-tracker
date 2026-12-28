import 'package:flutter/material.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import 'series_detail_screen.dart';

class MyListScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: storage,
      builder: (context, _) {
        final items = storage.allSeries;
        if (!storage.isLoaded) {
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
                    onPressed: onGoToSearch,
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
            return Card(
              child: ListTile(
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
                title: Text(item.title),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: item.progress),
                    const SizedBox(height: 4),
                    Text(
                      'Obejrzane: ${item.watchedKeys.length} / ${item.totalEpisodes} ($pct%)',
                    ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SeriesDetailScreen(
                        seriesId: item.seriesId,
                        initialTitle: item.title,
                        tmdb: tmdb,
                        storage: storage,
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

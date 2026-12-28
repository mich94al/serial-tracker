import 'package:material_ui/material_ui.dart';
import '../models/series.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';

class SeriesDetailScreen extends StatefulWidget {
  final int seriesId;
  final String initialTitle;
  final TmdbService tmdb;
  final WatchStorage storage;

  const SeriesDetailScreen({
    super.key,
    required this.seriesId,
    required this.initialTitle,
    required this.tmdb,
    required this.storage,
  });

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends State<SeriesDetailScreen> {
  TvSeries? _series;
  bool _loading = true;
  String? _error;
  int? _selectedSeason;
  List<Episode> _episodes = const [];
  bool _loadingEpisodes = false;

  @override
  void initState() {
    super.initState();
    _loadSeries();
  }

  Future<void> _loadSeries() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final details = await widget.tmdb.getSeriesDetails(widget.seriesId);
      if (!mounted) return;
      setState(() {
        _series = details;
        _loading = false;
        if (details.seasons.isNotEmpty) {
          _selectedSeason = details.seasons.first.seasonNumber;
        }
      });
      if (_selectedSeason != null) {
        await _loadEpisodes(_selectedSeason!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadEpisodes(int seasonNumber) async {
    setState(() {
      _selectedSeason = seasonNumber;
      _loadingEpisodes = true;
    });
    try {
      final eps = await widget.tmdb.getSeasonEpisodes(widget.seriesId, seasonNumber);
      if (!mounted) return;
      setState(() {
        _episodes = eps;
        _loadingEpisodes = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loadingEpisodes = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final series = _series;
        final watched = widget.storage.getSeries(widget.seriesId);
        final watchedKeys = watched?.watchedKeys ?? const <String>{};

        final allSeasonWatched = _episodes.isNotEmpty &&
            _episodes.every((ep) => watchedKeys.contains(ep.key));

        return Scaffold(
          appBar: AppBar(
            title: Text(series?.title ?? widget.initialTitle),
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null && series == null
                  ? Center(child: Text(_error!))
                  : series == null
                      ? const Center(child: Text('Brak danych o serialu.'))
                      : ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: series.posterUrl != null
                                      ? Image.network(
                                          series.posterUrl!,
                                          width: 100,
                                          height: 150,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              _placeholderPoster(),
                                        )
                                      : _placeholderPoster(),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        series.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(fontWeight: FontWeight.bold),
                                      ),
                                      const SizedBox(height: 6),
                                      if (series.voteAverage > 0)
                                        Text(
                                          'Ocena TMDB: ${series.voteAverage.toStringAsFixed(1)} / 10',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium,
                                        ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Postęp: ${watchedKeys.length} / ${series.totalEpisodes > 0 ? series.totalEpisodes : _episodes.length} odcinków',
                                      ),
                                      const SizedBox(height: 6),
                                      LinearProgressIndicator(
                                        value: series.totalEpisodes > 0
                                            ? (watchedKeys.length /
                                                    series.totalEpisodes)
                                                .clamp(0, 1)
                                            : 0,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (series.overview.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Text(series.overview),
                            ],
                            const SizedBox(height: 20),
                            if (series.seasons.isNotEmpty)
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: series.seasons.map((season) {
                                  final selected =
                                      season.seasonNumber == _selectedSeason;
                                  return ChoiceChip(
                                    label: Text(season.name),
                                    selected: selected,
                                    onSelected: (_) =>
                                        _loadEpisodes(season.seasonNumber),
                                  );
                                }).toList(),
                              ),
                            const SizedBox(height: 12),
                            if (_episodes.isNotEmpty)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Odcinki (${_episodes.length})',
                                    style: Theme.of(context).textTheme.titleMedium,
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        widget.storage.markSeasonWatched(
                                      series,
                                      _episodes,
                                      watched: !allSeasonWatched,
                                    ),
                                    icon: Icon(
                                      allSeasonWatched
                                          ? Icons.remove_done
                                          : Icons.done_all,
                                    ),
                                    label: Text(
                                      allSeasonWatched
                                          ? 'Odznacz sezon'
                                          : 'Oznacz cały sezon',
                                    ),
                                  ),
                                ],
                              ),
                            if (_loadingEpisodes)
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(child: CircularProgressIndicator()),
                              )
                            else
                              ..._episodes.map((ep) {
                                final isWatched = watchedKeys.contains(ep.key);
                                return CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  value: isWatched,
                                  onChanged: (_) =>
                                      widget.storage.toggleEpisode(series, ep),
                                  title: Text(
                                    'S${ep.seasonNumber.toString().padLeft(2, '0')}E${ep.episodeNumber.toString().padLeft(2, '0')} • ${ep.name}',
                                  ),
                                  subtitle: ep.overview.isNotEmpty
                                      ? Text(
                                          ep.overview,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        )
                                      : null,
                                );
                              }),
                          ],
                        ),
        );
      },
    );
  }

  Widget _placeholderPoster() {
    return Container(
      width: 100,
      height: 150,
      color: Colors.blueGrey.shade800,
      child: const Icon(Icons.tv, size: 40, color: Colors.white54),
    );
  }
}

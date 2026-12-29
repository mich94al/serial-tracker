import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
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
  static const String _autoStatusMenuValue = '__auto__';

  TvSeries? _series;
  WatchProvidersPl? _providers;
  List<CastMember> _cast = const [];
  List<SeriesVideo> _videos = const [];
  List<TvSeries> _recommendations = const [];

  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  int? _selectedSeason;
  List<Episode> _episodes = const [];
  bool _loadingEpisodes = false;

  @override
  void initState() {
    super.initState();
    _loadSeries();
  }

  Future<T> _tryLoad<T>(Future<T> Function() loader, T fallback) async {
    try {
      return await loader();
    } catch (e) {
      debugPrint('Błąd ładowania opcjonalnych danych serialu ${widget.seriesId}: $e');
      return fallback;
    }
  }

  Future<void> _loadSeries({bool isRefresh = false}) async {
    setState(() {
      if (isRefresh && _series != null) {
        _refreshing = true;
      } else {
        _loading = true;
      }
      _error = null;
    });

    final detailsFuture = widget.tmdb.getSeriesDetails(widget.seriesId);
    final providersFuture = _tryLoad<WatchProvidersPl?>(
      () => widget.tmdb.getWatchProvidersPl(widget.seriesId),
      null,
    );
    final creditsFuture = _tryLoad<List<CastMember>>(
      () => widget.tmdb.getSeriesCredits(widget.seriesId),
      const [],
    );
    final videosFuture = _tryLoad<List<SeriesVideo>>(
      () => widget.tmdb.getSeriesVideos(widget.seriesId),
      const [],
    );
    final recommendationsFuture = _tryLoad<List<TvSeries>>(
      () => widget.tmdb.getSeriesRecommendations(widget.seriesId),
      const [],
    );

    try {
      final details = await detailsFuture;
      final providers = await providersFuture;
      final credits = await creditsFuture;
      final videos = await videosFuture;
      final recommendations = await recommendationsFuture;

      if (widget.storage.getSeries(widget.seriesId) != null) {
        await widget.storage.updateSeriesMetadata(
          widget.seriesId,
          details: details,
          watchProvidersPl: providers,
        );
      }

      if (!mounted) return;

      final previousSeason = _selectedSeason;
      int? nextSeason;
      if (details.seasons.isNotEmpty) {
        final hasPrevious = previousSeason != null &&
            details.seasons.any((s) => s.seasonNumber == previousSeason);
        nextSeason = hasPrevious
            ? previousSeason
            : details.seasons.first.seasonNumber;
      }

      setState(() {
        _series = details;
        _providers = providers;
        _cast = credits;
        _videos = videos;
        _recommendations = recommendations;
        _selectedSeason = nextSeason;
        _loading = false;
        _refreshing = false;
      });

      if (nextSeason != null) {
        await _loadEpisodes(nextSeason);
      }
    } catch (e) {
      if (!mounted) return;
      if (isRefresh && _series != null) {
        setState(() => _refreshing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Nie udało się odświeżyć danych: $e')),
        );
      } else {
        setState(() {
          _error = e.toString();
          _loading = false;
          _refreshing = false;
        });
      }
    }
  }

  Future<void> _loadEpisodes(int seasonNumber) async {
    setState(() {
      _selectedSeason = seasonNumber;
      _loadingEpisodes = true;
    });
    try {
      final eps = await widget.tmdb.getSeasonEpisodes(
        widget.seriesId,
        seasonNumber,
      );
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

  SeriesVideo? get _bestTrailer {
    for (final video in _videos) {
      if (video.youtubeUri != null) {
        return video;
      }
    }
    return null;
  }

  Future<void> _openExternalUrl(
    Uri uri, {
    required String errorMessage,
  }) async {
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage)),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorMessage)),
      );
    }
  }

  String _formatTmdbStatus(String status) {
    return switch (status) {
      'Returning Series' => 'Emitowany',
      'Ended' => 'Zakończony',
      'In Production' => 'W produkcji',
      'Canceled' => 'Anulowany',
      'Planned' => 'Planowany',
      'Pilot' => 'Pilot',
      _ => status,
    };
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
            actions: [
              IconButton(
                tooltip: 'Odśwież dane',
                onPressed: (_loading || _refreshing)
                    ? null
                    : () => _loadSeries(isRefresh: true),
                icon: _refreshing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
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
                            _buildHeader(context, series, watchedKeys.length),
                            const SizedBox(height: 16),
                            _buildActionsSection(context, series, watched),
                            if (series.nextEpisodeToAir != null) ...[
                              const SizedBox(height: 12),
                              _buildNextEpisodeBanner(
                                context,
                                series.nextEpisodeToAir!,
                              ),
                            ],
                            if (series.overview.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Text(series.overview),
                            ],
                            const SizedBox(height: 24),
                            _buildProvidersSection(context),
                            if (_cast.isNotEmpty) ...[
                              const SizedBox(height: 24),
                              _buildCastSection(context),
                            ],
                            const SizedBox(height: 24),
                            _buildEpisodesSection(
                              context,
                              series,
                              watchedKeys,
                              allSeasonWatched,
                            ),
                            if (_recommendations.isNotEmpty) ...[
                              const SizedBox(height: 24),
                              _buildRecommendationsSection(context),
                            ],
                            const SizedBox(height: 16),
                          ],
                        ),
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    TvSeries series,
    int watchedCount,
  ) {
    final theme = Theme.of(context);
    final total = series.totalEpisodes > 0
        ? series.totalEpisodes
        : _episodes.length;

    return Row(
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
                  errorBuilder: (_, _, _) => _placeholderPoster(),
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
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (series.voteAverage > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.star, size: 16, color: Colors.amber),
                        const SizedBox(width: 4),
                        Text(
                          'Ocena TMDB: ${series.voteAverage.toStringAsFixed(1)} / 10',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  if (series.status != null && series.status!.trim().isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _formatTmdbStatus(series.status!.trim()),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              if (series.genres.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: series.genres
                      .map(
                        (genre) => Chip(
                          label: Text(genre.name),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          labelStyle: theme.textTheme.labelSmall,
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                'Postęp: $watchedCount / $total odcinków',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: series.totalEpisodes > 0
                    ? (watchedCount / series.totalEpisodes).clamp(0.0, 1.0)
                    : 0,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionsSection(
    BuildContext context,
    TvSeries series,
    WatchedSeries? watched,
  ) {
    final trailer = _bestTrailer;
    final trailerUri = trailer?.youtubeUri;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (watched == null)
          FilledButton.icon(
            onPressed: () => widget.storage.addToList(
              series,
              watchProvidersPl: _providers,
            ),
            icon: const Icon(Icons.playlist_add),
            label: const Text('Dodaj do Mojej listy'),
          )
        else ...[
          _buildStatusSelector(context, watched),
          IconButton(
            tooltip: watched.notificationsEnabled
                ? 'Wyłącz powiadomienia'
                : 'Włącz powiadomienia',
            onPressed: () => widget.storage.setSeriesNotificationsEnabled(
              widget.seriesId,
              !watched.notificationsEnabled,
            ),
            icon: Icon(
              watched.notificationsEnabled
                  ? Icons.notifications_active
                  : Icons.notifications_off,
            ),
          ),
          IconButton(
            tooltip: 'Usuń z Mojej listy',
            onPressed: () async {
              await widget.storage.removeFromList(widget.seriesId);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Usunięto „${series.title}” z Mojej listy.'),
                ),
              );
            },
            icon: const Icon(Icons.delete_outline),
          ),
        ],
        if (trailerUri != null)
          OutlinedButton.icon(
            onPressed: () => _openExternalUrl(
              trailerUri,
              errorMessage: 'Nie udało się otworzyć zwiastuna.',
            ),
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('Zobacz zwiastun'),
          ),
      ],
    );
  }

  Widget _buildStatusSelector(BuildContext context, WatchedSeries watched) {
    final currentManual = watched.manualStatus;
    return PopupMenuButton<String>(
      tooltip: 'Zmień status serialu',
      onSelected: (value) {
        if (value == _autoStatusMenuValue) {
          widget.storage.setSeriesStatus(widget.seriesId, null);
        } else {
          final parsed = SeriesStatus.fromStorageKey(value);
          if (parsed != null) {
            widget.storage.setSeriesStatus(widget.seriesId, parsed);
          }
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          value: _autoStatusMenuValue,
          child: Row(
            children: [
              Icon(
                currentManual == null ? Icons.check : Icons.auto_awesome,
                size: 18,
              ),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  'Automatyczny',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        ...SeriesStatus.values.map(
          (status) => PopupMenuItem<String>(
            value: status.storageKey,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: currentManual == status
                      ? const Icon(Icons.check, size: 18)
                      : null,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    status.labelPl,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      child: Chip(
        avatar: const Icon(Icons.flag_outlined, size: 18),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(watched.effectiveStatus.labelPl),
            const SizedBox(width: 2),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildNextEpisodeBanner(
    BuildContext context,
    NextEpisodeInfo nextEpisode,
  ) {
    final theme = Theme.of(context);
    final parts = <String>[
      nextEpisode.code,
      if (nextEpisode.name.trim().isNotEmpty) nextEpisode.name.trim(),
      if (nextEpisode.airDate != null && nextEpisode.airDate!.trim().isNotEmpty)
        nextEpisode.airDate!.trim(),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.upcoming_outlined,
            size: 20,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              parts.join(' • '),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProvidersSection(BuildContext context) {
    final theme = Theme.of(context);
    final providers = _providers;
    final link = providers?.link?.trim();
    final hasLink = link != null && link.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Gdzie obejrzeć w Polsce',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        if (providers == null || !providers.hasAny)
          Text(
            'Brak informacji o dostępności w Polsce.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else ...[
          if (providers.flatrate.isNotEmpty)
            _buildProviderGroup(context, 'Abonament', providers.flatrate),
          if (providers.rent.isNotEmpty)
            _buildProviderGroup(context, 'Wypożyczenie', providers.rent),
          if (providers.buy.isNotEmpty)
            _buildProviderGroup(context, 'Kupno', providers.buy),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Dane: JustWatch',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (hasLink)
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _openExternalUrl(
                  Uri.parse(link),
                  errorMessage: 'Nie udało się otworzyć strony JustWatch.',
                ),
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('Zobacz na JustWatch'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildProviderGroup(
    BuildContext context,
    String title,
    List<WatchProviderInfo> items,
  ) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items.map((provider) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: provider.logoUrl != null
                          ? Image.network(
                              provider.logoUrl!,
                              width: 24,
                              height: 24,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  _placeholderProviderLogo(),
                            )
                          : _placeholderProviderLogo(),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      provider.providerName,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildCastSection(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Główna obsada',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 170,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _cast.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final member = _cast[index];
              return SizedBox(
                width: 104,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: member.profileUrl != null
                          ? Image.network(
                              member.profileUrl!,
                              width: 84,
                              height: 104,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  _placeholderCastPhoto(),
                            )
                          : _placeholderCastPhoto(),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      member.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (member.character.isNotEmpty)
                      Text(
                        member.character,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildEpisodesSection(
    BuildContext context,
    TvSeries series,
    Set<String> watchedKeys,
    bool allSeasonWatched,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (series.seasons.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: series.seasons.map((season) {
              final selected = season.seasonNumber == _selectedSeason;
              return ChoiceChip(
                label: Text(season.name),
                selected: selected,
                onSelected: (_) => _loadEpisodes(season.seasonNumber),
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
                style: theme.textTheme.titleMedium,
              ),
              TextButton.icon(
                onPressed: () => widget.storage.markSeasonWatched(
                  series,
                  _episodes,
                  watched: !allSeasonWatched,
                ),
                icon: Icon(
                  allSeasonWatched ? Icons.remove_done : Icons.done_all,
                ),
                label: Text(
                  allSeasonWatched ? 'Odznacz sezon' : 'Oznacz cały sezon',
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
            final hasAirDate =
                ep.airDate != null && ep.airDate!.trim().isNotEmpty;
            final hasOverview = ep.overview.isNotEmpty;

            Widget? subtitle;
            if (hasAirDate || hasOverview) {
              subtitle = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasAirDate)
                    Text(
                      ep.airDate!.trim(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (hasOverview)
                    Text(
                      ep.overview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              );
            }

            return CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: isWatched,
              onChanged: (_) => widget.storage.toggleEpisode(series, ep),
              title: Text(
                '${Episode.formatCode(ep.seasonNumber, ep.episodeNumber)} • ${ep.name}',
              ),
              subtitle: subtitle,
            );
          }),
      ],
    );
  }

  Widget _buildRecommendationsSection(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Podobne seriale',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 225,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _recommendations.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final rec = _recommendations[index];
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SeriesDetailScreen(
                        seriesId: rec.id,
                        initialTitle: rec.title,
                        tmdb: widget.tmdb,
                        storage: widget.storage,
                      ),
                    ),
                  );
                },
                child: SizedBox(
                  width: 112,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: rec.posterUrl != null
                            ? Image.network(
                                rec.posterUrl!,
                                width: 112,
                                height: 162,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    _placeholderRecPoster(),
                              )
                            : _placeholderRecPoster(),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        rec.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (rec.voteAverage > 0)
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
                              rec.voteAverage.toStringAsFixed(1),
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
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

  Widget _placeholderProviderLogo() {
    return Container(
      width: 24,
      height: 24,
      color: Colors.blueGrey.shade700,
      child: const Icon(Icons.live_tv, size: 16, color: Colors.white70),
    );
  }

  Widget _placeholderCastPhoto() {
    return Container(
      width: 84,
      height: 104,
      color: Colors.blueGrey.shade800,
      child: const Icon(Icons.person, size: 40, color: Colors.white54),
    );
  }

  Widget _placeholderRecPoster() {
    return Container(
      width: 112,
      height: 162,
      color: Colors.blueGrey.shade800,
      child: const Icon(Icons.tv, size: 36, color: Colors.white54),
    );
  }
}

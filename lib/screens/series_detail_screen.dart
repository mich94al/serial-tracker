import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/series.dart';
import '../services/episode_comments_service.dart';
import '../services/theme_settings.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import '../widgets/poster_image.dart';

class SeriesDetailScreen extends StatefulWidget {
  final int seriesId;
  final String initialTitle;
  final TmdbService tmdb;
  final WatchStorage storage;
  final EpisodeCommentsService? commentsService;
  final ThemeSettings? themeSettings;

  const SeriesDetailScreen({
    super.key,
    required this.seriesId,
    required this.initialTitle,
    required this.tmdb,
    required this.storage,
    this.commentsService,
    this.themeSettings,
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
  List<SeriesReview> _reviews = const [];
  final Set<String> _expandedReviewIds = {};
  ColorScheme? _dynamicScheme;

  EpisodeCommentsService? _ownedCommentsService;
  EpisodeCommentsService get _commentsService =>
      widget.commentsService ??
      (_ownedCommentsService ??= EpisodeCommentsService());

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

  @override
  void dispose() {
    _ownedCommentsService?.dispose();
    super.dispose();
  }

  Future<void> _extractDynamicColors(String? posterUrl) async {
    final enabled = widget.themeSettings?.dynamicPosterColors ?? true;
    if (!enabled || posterUrl == null || posterUrl.isEmpty || !mounted) return;
    final brightness = Theme.of(context).brightness;
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: CachedNetworkImageProvider(posterUrl),
        brightness: brightness,
      );
      if (!mounted) return;
      setState(() => _dynamicScheme = scheme);
    } catch (_) {
      // Fallback do domyślnego motywu, np. w testach lub offline.
    }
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
    final reviewsFuture = _tryLoad<List<SeriesReview>>(
      () => widget.tmdb.getSeriesReviews(widget.seriesId),
      const [],
    );

    try {
      final details = await detailsFuture;
      final providers = await providersFuture;
      final credits = await creditsFuture;
      final videos = await videosFuture;
      final recommendations = await recommendationsFuture;
      final reviews = await reviewsFuture;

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
        if (hasPrevious) {
          nextSeason = previousSeason;
        } else {
          final watched = widget.storage.getSeries(widget.seriesId);
          nextSeason = _resolveInitialSeason(details, watched);
        }
      }

      setState(() {
        _series = details;
        _providers = providers;
        _cast = credits;
        _videos = videos;
        _recommendations = recommendations;
        _reviews = reviews;
        _selectedSeason = nextSeason;
        _loading = false;
        _refreshing = false;
      });
      _extractDynamicColors(details.posterUrl);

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

  /// Wybiera domyślny sezon przy wejściu w serial:
  /// jeśli użytkownik obejrzał już choć 1 odcinek, wskazuje sezon
  /// z następnym nieobejrzanym odcinkiem (a gdy wszystkie są obejrzane — ostatni sezon).
  int _resolveInitialSeason(TvSeries details, WatchedSeries? watched) {
    final seasons = details.seasons;
    if (watched == null || watched.watchedKeys.isEmpty) {
      return seasons.first.seasonNumber;
    }

    final next = watched.nextUnwatched;
    if (next != null && seasons.any((s) => s.seasonNumber == next.season)) {
      return next.season;
    }

    for (final s in seasons) {
      final count = s.episodeCount;
      if (count <= 0) continue;
      for (var ep = 1; ep <= count; ep++) {
        if (!watched.watchedKeys.contains('${s.seasonNumber}_$ep')) {
          return s.seasonNumber;
        }
      }
    }

    return seasons.last.seasonNumber;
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
      if (widget.storage.getSeries(widget.seriesId) != null) {
        await widget.storage.cacheEpisodeRuntimes(widget.seriesId, eps);
      }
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
    final baseTheme = Theme.of(context);
    final effectiveTheme = (_dynamicScheme != null &&
            (widget.themeSettings?.dynamicPosterColors ?? true))
        ? (widget.themeSettings?.applyDynamicScheme(baseTheme, _dynamicScheme!) ??
            ThemeData(useMaterial3: true, colorScheme: _dynamicScheme!))
        : baseTheme;

    return Theme(
      data: effectiveTheme,
      child: AnimatedBuilder(
        animation: widget.storage,
        builder: (context, _) {
          final series = _series;
          final watched = widget.storage.getSeries(widget.seriesId);
          final watchedKeys = watched?.watchedKeys ?? const <String>{};

          final airedEpisodes =
              _episodes.where((ep) => !ep.isUnaired()).toList();
          final allSeasonWatched = airedEpisodes.isNotEmpty &&
              airedEpisodes.every((ep) => watchedKeys.contains(ep.key));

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
                              _buildHeader(context, series, watched),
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
                                watched,
                                watchedKeys,
                                allSeasonWatched,
                              ),
                              if (_reviews.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                _buildReviewsSection(context),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                _buildRecommendationsSection(context),
                              ],
                              const SizedBox(height: 16),
                            ],
                          ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    TvSeries series,
    WatchedSeries? watched,
  ) {
    final theme = Theme.of(context);
    final watchedCount = watched?.watchedKeys.length ?? 0;
    final total = series.totalEpisodes > 0
        ? series.totalEpisodes
        : _episodes.length;
    final userRating = watched?.userRating;
    final watchedMinutes = watched?.totalWatchedMinutes ?? 0;
    final hasAccent = _dynamicScheme != null &&
        (widget.themeSettings?.dynamicPosterColors ?? true);

    return Container(
      padding: hasAccent ? const EdgeInsets.all(12) : EdgeInsets.zero,
      decoration: hasAccent
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
                  theme.colorScheme.surface.withValues(alpha: 0.0),
                ],
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppCachedImage(
            imageUrl: series.posterUrl,
            width: 100,
            height: 150,
            borderRadius: BorderRadius.circular(12),
            fallbackIcon: Icons.tv,
            fallbackIconSize: 40,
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
                  ActionChip(
                    avatar: Icon(
                      userRating != null ? Icons.star : Icons.star_border,
                      size: 16,
                      color: userRating != null
                          ? Colors.amber
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    label: Text(
                      userRating != null
                          ? 'Twoja ocena: $userRating / 10'
                          : 'Oceń serial',
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onPressed: () => _showSeriesRatingSheet(series, userRating),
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
              if (watchedMinutes > 0) ...[
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.schedule,
                      size: 13,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Czas oglądania: ${formatWatchDuration(watchedMinutes)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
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
      ),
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

  Future<void> _showSeriesRatingSheet(
    TvSeries series,
    int? currentRating,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Twoja ocena: ${series.title}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(10, (index) {
                    final rating = index + 1;
                    final selected = currentRating == rating;
                    return ChoiceChip(
                      label: Text('$rating'),
                      avatar: Icon(
                        selected ? Icons.star : Icons.star_border,
                        size: 16,
                        color: selected ? Colors.amber : null,
                      ),
                      selected: selected,
                      onSelected: (_) async {
                        await widget.storage.setSeriesRating(
                          series,
                          rating,
                          watchProvidersPl: _providers,
                        );
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                    );
                  }),
                ),
                if (currentRating != null) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () async {
                        await widget.storage.setSeriesRating(
                          series,
                          null,
                          watchProvidersPl: _providers,
                        );
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Usuń ocenę'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleMarkUpToEpisode(
    TvSeries series,
    Episode ep,
    Set<String> watchedKeys,
  ) async {
    final targetKeys = widget.storage.computeKeysUpToEpisode(
      series,
      ep.seasonNumber,
      ep.episodeNumber,
    );
    final newCount = targetKeys.difference(watchedKeys).length;
    final epCode = Episode.formatCode(ep.seasonNumber, ep.episodeNumber);

    if (newCount == 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Wszystkie odcinki do $epCode są już oznaczone.'),
        ),
      );
      return;
    }

    var confirmed = true;
    if (newCount > 1 || ep.seasonNumber > 1) {
      final result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Oznacz do tego odcinka'),
          content: Text(
            'Oznaczyć $newCount odc. (od S01E01 do $epCode włącznie) jako obejrzane?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Anuluj'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Oznacz'),
            ),
          ],
        ),
      );
      confirmed = result == true;
    }

    if (!confirmed) return;

    final marked = await widget.storage.markUpToEpisode(
      series,
      ep.seasonNumber,
      ep.episodeNumber,
      currentSeasonEpisodes: _episodes,
      watchProvidersPl: _providers,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Oznaczono $marked odc. (do $epCode).'),
      ),
    );
  }

  Future<void> _showEpisodeDetailSheet(TvSeries series, Episode ep) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _EpisodeDetailSheet(
        series: series,
        episode: ep,
        storage: widget.storage,
        commentsService: _commentsService,
        onMarkUpToHere: () {
          Navigator.of(sheetContext).pop();
          final currentWatched =
              widget.storage.getSeries(widget.seriesId)?.watchedKeys ??
                  const <String>{};
          _handleMarkUpToEpisode(series, ep, currentWatched);
        },
      ),
    );
  }

  Widget _buildEpisodesSection(
    BuildContext context,
    TvSeries series,
    WatchedSeries? watched,
    Set<String> watchedKeys,
    bool allSeasonWatched,
  ) {
    final theme = Theme.of(context);
    final episodeRatings = watched?.episodeRatings ?? const <String, int>{};
    final hasAiredEpisodes = _episodes.any((ep) => !ep.isUnaired());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (series.seasons.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: series.seasons.map((season) {
              final selected = season.seasonNumber == _selectedSeason;
              final seasonWatchedCount = watchedKeys
                  .where((k) => k.startsWith('${season.seasonNumber}_'))
                  .length;
              final totalInSeason = season.episodeCount;
              final isSeasonCompleted =
                  totalInSeason > 0 && seasonWatchedCount >= totalInSeason;
              final isSeasonInProgress =
                  !isSeasonCompleted && seasonWatchedCount > 0;

              Color? accentColor;
              IconData? statusIcon;
              if (isSeasonCompleted) {
                accentColor = Colors.greenAccent.shade400;
                statusIcon = Icons.check_circle;
              } else if (isSeasonInProgress) {
                accentColor = Colors.amber;
                statusIcon = Icons.timelapse;
              }

              return ChoiceChip(
                showCheckmark: false,
                avatar: statusIcon != null
                    ? Icon(statusIcon, size: 16, color: accentColor)
                    : null,
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(season.name),
                    if (totalInSeason > 0 && seasonWatchedCount > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '$seasonWatchedCount/$totalInSeason',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: accentColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
                selected: selected,
                backgroundColor: accentColor?.withValues(alpha: 0.12),
                selectedColor: accentColor?.withValues(alpha: 0.28),
                side: accentColor != null
                    ? BorderSide(
                        color: accentColor.withValues(
                          alpha: selected ? 0.95 : 0.55,
                        ),
                        width: selected ? 1.5 : 1,
                      )
                    : null,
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
                onPressed: hasAiredEpisodes
                    ? () => widget.storage.markSeasonWatched(
                          series,
                          _episodes,
                          watched: !allSeasonWatched,
                        )
                    : null,
                icon: Icon(
                  !hasAiredEpisodes
                      ? Icons.schedule
                      : allSeasonWatched
                          ? Icons.remove_done
                          : Icons.done_all,
                ),
                label: Text(
                  !hasAiredEpisodes
                      ? 'Brak wyemitowanych'
                      : allSeasonWatched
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
            final isUnaired = ep.isUnaired();
            final canMark = !isUnaired || isWatched;
            final epRating = episodeRatings[ep.key];
            final hasAirDate =
                ep.airDate != null && ep.airDate!.trim().isNotEmpty;
            final hasRuntime = ep.runtime != null && ep.runtime! > 0;
            final hasOverview = ep.overview.isNotEmpty;

            final metaParts = <String>[
              if (hasAirDate) ep.airDate!.trim(),
              if (hasRuntime) '${ep.runtime} min',
            ];

            Widget? subtitle;
            if (metaParts.isNotEmpty ||
                epRating != null ||
                hasOverview ||
                isUnaired) {
              subtitle = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (metaParts.isNotEmpty || epRating != null || isUnaired)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (isUnaired)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Nie wyemitowano',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (metaParts.isNotEmpty)
                          Text(
                            metaParts.join(' • '),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        if (epRating != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star,
                                size: 12,
                                color: Colors.amber,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '$epRating/10',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: Colors.amber,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                      ],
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

            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Checkbox(
                value: isWatched,
                onChanged: canMark
                    ? (_) => widget.storage.toggleEpisode(series, ep)
                    : null,
              ),
              title: Text(
                '${Episode.formatCode(ep.seasonNumber, ep.episodeNumber)} • ${ep.name}',
                style: isUnaired
                    ? TextStyle(color: theme.colorScheme.onSurfaceVariant)
                    : null,
              ),
              subtitle: subtitle,
              onTap: () => _showEpisodeDetailSheet(series, ep),
              onLongPress: isUnaired
                  ? null
                  : () => _handleMarkUpToEpisode(series, ep, watchedKeys),
              trailing: PopupMenuButton<String>(
                tooltip: 'Akcje odcinka',
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  switch (value) {
                    case 'mark_up_to':
                      if (!isUnaired) {
                        _handleMarkUpToEpisode(series, ep, watchedKeys);
                      }
                    case 'details':
                      _showEpisodeDetailSheet(series, ep);
                  }
                },
                itemBuilder: (context) => [
                  if (!isUnaired)
                    const PopupMenuItem<String>(
                      value: 'mark_up_to',
                      child: Row(
                        children: [
                          Icon(Icons.done_all, size: 18),
                          SizedBox(width: 8),
                          Text('Oznacz do tego odcinka'),
                        ],
                      ),
                    ),
                  const PopupMenuItem<String>(
                    value: 'details',
                    child: Row(
                      children: [
                        Icon(Icons.rate_review_outlined, size: 18),
                        SizedBox(width: 8),
                        Text('Oceń i skomentuj'),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildReviewsSection(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Recenzje widzów (${_reviews.length})',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        ..._reviews.map((review) {
          final isExpanded = _expandedReviewIds.contains(review.id);
          final isLong = review.content.length > 180;
          final dateLabel = review.formattedDate;

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            review.author,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (review.rating != null) ...[
                          const Icon(Icons.star, size: 14, color: Colors.amber),
                          const SizedBox(width: 3),
                          Text(
                            '${review.rating!.toStringAsFixed(1)}/10',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (dateLabel != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        dateLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      review.content,
                      maxLines: isExpanded ? null : 3,
                      overflow: isExpanded
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (isLong)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () {
                            setState(() {
                              if (isExpanded) {
                                _expandedReviewIds.remove(review.id);
                              } else {
                                _expandedReviewIds.add(review.id);
                              }
                            });
                          },
                          child: Text(isExpanded ? 'Zwiń' : 'Pokaż więcej'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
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

class _EpisodeDetailSheet extends StatefulWidget {
  final TvSeries series;
  final Episode episode;
  final WatchStorage storage;
  final EpisodeCommentsService commentsService;
  final VoidCallback onMarkUpToHere;

  const _EpisodeDetailSheet({
    required this.series,
    required this.episode,
    required this.storage,
    required this.commentsService,
    required this.onMarkUpToHere,
  });

  @override
  State<_EpisodeDetailSheet> createState() => _EpisodeDetailSheetState();
}

class _EpisodeDetailSheetState extends State<_EpisodeDetailSheet> {
  final TextEditingController _commentController = TextEditingController();
  final Set<String> _revealedSpoilerIds = {};
  bool _isSpoiler = false;
  bool _submitting = false;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.commentsService.addComment(
        seriesId: widget.series.id,
        seasonNumber: widget.episode.seasonNumber,
        episodeNumber: widget.episode.episodeNumber,
        text: text,
        isSpoiler: _isSpoiler,
      );
      if (!mounted) return;
      _commentController.clear();
      setState(() {
        _isSpoiler = false;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nie udało się dodać komentarza: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _deleteComment(EpisodeComment comment) async {
    try {
      await widget.commentsService.deleteComment(comment);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nie udało się usunąć komentarza: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ep = widget.episode;
    final code = Episode.formatCode(ep.seasonNumber, ep.episodeNumber);
    final viewInsets = MediaQuery.of(context).viewInsets;

    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final watched = widget.storage.getSeries(widget.series.id);
        final isWatched = watched?.watchedKeys.contains(ep.key) ?? false;
        final currentRating = watched?.episodeRatings[ep.key];
        final canPost = widget.commentsService.canPost;
        final currentUid = widget.commentsService.currentUserId;

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + viewInsets.bottom),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.82,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$code • ${ep.name}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (ep.airDate != null && ep.airDate!.trim().isNotEmpty)
                          Text(
                            ep.airDate!.trim(),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        if (ep.runtime != null && ep.runtime! > 0)
                          Text(
                            '${ep.runtime} min',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    if (ep.overview.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(ep.overview),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: (!ep.isUnaired() || isWatched)
                              ? () => widget.storage
                                  .toggleEpisode(widget.series, ep)
                              : null,
                          icon: Icon(
                            ep.isUnaired() && !isWatched
                                ? Icons.schedule
                                : isWatched
                                    ? Icons.check_box
                                    : Icons.check_box_outline_blank,
                            size: 18,
                          ),
                          label: Text(
                            ep.isUnaired() && !isWatched
                                ? 'Jeszcze nie wyemitowano'
                                : isWatched
                                    ? 'Obejrzany'
                                    : 'Oznacz jako obejrzany',
                          ),
                        ),
                        if (!ep.isUnaired())
                          OutlinedButton.icon(
                            onPressed: widget.onMarkUpToHere,
                            icon: const Icon(Icons.done_all, size: 18),
                            label: const Text('Oznacz do tego odcinka'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          currentRating != null
                              ? 'Twoja ocena odcinka: $currentRating / 10'
                              : 'Oceń odcinek (1–10)',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (currentRating != null)
                          TextButton(
                            onPressed: () => widget.storage.setEpisodeRating(
                              widget.series,
                              ep,
                              null,
                            ),
                            child: const Text('Usuń'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(10, (idx) {
                        final rating = idx + 1;
                        final selected = currentRating == rating;
                        return ChoiceChip(
                          label: Text('$rating'),
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => widget.storage.setEpisodeRating(
                            widget.series,
                            ep,
                            selected ? null : rating,
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 8),
                    Text(
                      'Komentarze do odcinka',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!canPost)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Zaloguj się przez Google, aby czytać i dodawać komentarze do odcinków.',
                          style: TextStyle(fontSize: 13),
                        ),
                      )
                    else ...[
                      TextField(
                        controller: _commentController,
                        maxLines: 3,
                        minLines: 1,
                        maxLength: EpisodeCommentsService.maxCommentLength,
                        decoration: InputDecoration(
                          hintText: 'Dodaj komentarz do $code...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          FilterChip(
                            label: const Text('Spoiler'),
                            avatar: Icon(
                              _isSpoiler
                                  ? Icons.visibility_off
                                  : Icons.visibility_off_outlined,
                              size: 16,
                            ),
                            selected: _isSpoiler,
                            visualDensity: VisualDensity.compact,
                            onSelected: (v) => setState(() => _isSpoiler = v),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: _submitting ? null : _submitComment,
                            icon: _submitting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.send, size: 16),
                            label: const Text('Wyślij'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      StreamBuilder<List<EpisodeComment>>(
                        stream: widget.commentsService.watchComments(
                          seriesId: widget.series.id,
                          seasonNumber: ep.seasonNumber,
                          episodeNumber: ep.episodeNumber,
                        ),
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                                  ConnectionState.waiting &&
                              !snapshot.hasData) {
                            return const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }
                          if (snapshot.hasError) {
                            return Text(
                              'Nie udało się wczytać komentarzy: ${snapshot.error}',
                              style: theme.textTheme.bodySmall,
                            );
                          }
                          final comments = snapshot.data ?? const [];
                          if (comments.isEmpty) {
                            return Text(
                              'Brak komentarzy do tego odcinka. Bądź pierwszy!',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            );
                          }
                          return Column(
                            children: comments.map((comment) {
                              final isOwn = currentUid != null &&
                                  comment.authorUid == currentUid;
                              final isHiddenSpoiler = comment.isSpoiler &&
                                  !_revealedSpoilerIds.contains(comment.id);

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Card(
                                  margin: EdgeInsets.zero,
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                comment.authorName,
                                                style: theme
                                                    .textTheme.labelLarge
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (comment.isSpoiler)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                  right: 6,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.amber
                                                      .withValues(alpha: 0.2),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: const Text(
                                                  'SPOILER',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.amber,
                                                  ),
                                                ),
                                              ),
                                            Text(
                                              comment.formattedDate,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                color: theme.colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                            if (isOwn)
                                              IconButton(
                                                tooltip: 'Usuń komentarz',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                iconSize: 18,
                                                onPressed: () =>
                                                    _deleteComment(comment),
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        if (isHiddenSpoiler)
                                          OutlinedButton.icon(
                                            onPressed: () {
                                              setState(() {
                                                _revealedSpoilerIds
                                                    .add(comment.id);
                                              });
                                            },
                                            icon: const Icon(
                                              Icons.visibility,
                                              size: 16,
                                            ),
                                            label: const Text('Pokaż spoiler'),
                                          )
                                        else
                                          Text(comment.text),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

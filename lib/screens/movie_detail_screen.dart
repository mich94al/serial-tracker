import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/series.dart';
import '../services/theme_settings.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import '../widgets/poster_image.dart';

class MovieDetailScreen extends StatefulWidget {
  final int movieId;
  final String initialTitle;
  final TmdbService tmdb;
  final WatchStorage storage;
  final ThemeSettings? themeSettings;

  const MovieDetailScreen({
    super.key,
    required this.movieId,
    required this.initialTitle,
    required this.tmdb,
    required this.storage,
    this.themeSettings,
  });

  @override
  State<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends State<MovieDetailScreen> {
  Movie? _movie;
  WatchProvidersPl? _providers;
  List<CastMember> _cast = const [];
  List<SeriesVideo> _videos = const [];
  List<Movie> _recommendations = const [];
  List<SeriesReview> _reviews = const [];
  final Set<String> _expandedReviewIds = {};

  ColorScheme? _dynamicScheme;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMovie();
  }

  Future<T> _tryLoad<T>(Future<T> Function() loader, T fallback) async {
    try {
      return await loader();
    } catch (e) {
      debugPrint('Błąd ładowania opcjonalnych danych filmu ${widget.movieId}: $e');
      return fallback;
    }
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
      // Fallback do domyślnego motywu, np. w testach lub offline bez obrazka.
    }
  }

  Future<void> _loadMovie({bool isRefresh = false}) async {
    setState(() {
      if (isRefresh && _movie != null) {
        _refreshing = true;
      } else {
        _loading = true;
      }
      _error = null;
    });

    final detailsFuture = widget.tmdb.getMovieDetails(widget.movieId);
    final providersFuture = _tryLoad<WatchProvidersPl?>(
      () => widget.tmdb.getMovieWatchProvidersPl(widget.movieId),
      null,
    );
    final creditsFuture = _tryLoad<List<CastMember>>(
      () => widget.tmdb.getMovieCredits(widget.movieId),
      const [],
    );
    final videosFuture = _tryLoad<List<SeriesVideo>>(
      () => widget.tmdb.getMovieVideos(widget.movieId),
      const [],
    );
    final recommendationsFuture = _tryLoad<List<Movie>>(
      () => widget.tmdb.getMovieRecommendations(widget.movieId),
      const [],
    );
    final reviewsFuture = _tryLoad<List<SeriesReview>>(
      () => widget.tmdb.getMovieReviews(widget.movieId),
      const [],
    );

    try {
      final details = await detailsFuture;
      final providers = await providersFuture;
      final credits = await creditsFuture;
      final videos = await videosFuture;
      final recommendations = await recommendationsFuture;
      final reviews = await reviewsFuture;

      if (widget.storage.getMovie(widget.movieId) != null) {
        await widget.storage.updateMovieMetadata(
          widget.movieId,
          details: details,
          watchProvidersPl: providers,
        );
      }

      if (!mounted) return;
      setState(() {
        _movie = details;
        _providers = providers;
        _cast = credits;
        _videos = videos;
        _recommendations = recommendations;
        _reviews = reviews;
        _loading = false;
        _refreshing = false;
      });
      _extractDynamicColors(details.posterUrl);
    } catch (e) {
      if (!mounted) return;
      if (isRefresh && _movie != null) {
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

  SeriesVideo? get _bestTrailer {
    for (final v in _videos) {
      if (v.youtubeUri != null) return v;
    }
    return null;
  }

  Future<void> _openExternalUrl(Uri uri, {required String errorMessage}) async {
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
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

  Future<void> _showMovieRatingSheet(Movie movie, int? currentRating) async {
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
                  'Twoja ocena: ${movie.title}',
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
                        await widget.storage.setMovieRating(
                          movie,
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
                        await widget.storage.setMovieRating(
                          movie,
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
          final movie = _movie;
          final saved = widget.storage.getMovie(widget.movieId);
          final theme = Theme.of(context);

          return Scaffold(
            appBar: AppBar(
              title: Text(movie?.title ?? widget.initialTitle),
              actions: [
                IconButton(
                  tooltip: 'Odśwież dane',
                  onPressed: (_loading || _refreshing)
                      ? null
                      : () => _loadMovie(isRefresh: true),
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
                : _error != null && movie == null
                    ? Center(child: Text(_error!))
                    : movie == null
                        ? const Center(child: Text('Brak danych o filmie.'))
                        : ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              _buildHeader(context, theme, movie, saved),
                              const SizedBox(height: 16),
                              _buildActions(context, movie, saved),
                              if (movie.overview.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Text(movie.overview),
                              ],
                              const SizedBox(height: 24),
                              _buildProvidersSection(context),
                              if (_cast.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                _buildCastSection(context),
                              ],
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
    ThemeData theme,
    Movie movie,
    WatchedMovie? saved,
  ) {
    final userRating = saved?.userRating;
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
            imageUrl: movie.posterUrl,
            width: 100,
            height: 150,
            borderRadius: BorderRadius.circular(12),
            fallbackIcon: Icons.movie_outlined,
            fallbackIconSize: 40,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  movie.title,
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
                    if (movie.releaseYear != null)
                      Text(
                        movie.releaseYear!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (movie.runtime != null && movie.runtime! > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            formatWatchDuration(movie.runtime!),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (movie.voteAverage > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star, size: 16, color: Colors.amber),
                          const SizedBox(width: 4),
                          Text(
                            'Ocena TMDB: ${movie.voteAverage.toStringAsFixed(1)} / 10',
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
                            : 'Oceń film',
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onPressed: () => _showMovieRatingSheet(movie, userRating),
                    ),
                  ],
                ),
                if (movie.genres.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: movie.genres
                        .map(
                          (g) => Chip(
                            label: Text(g.name),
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
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(
    BuildContext context,
    Movie movie,
    WatchedMovie? saved,
  ) {
    final trailerUri = _bestTrailer?.youtubeUri;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (saved == null) ...[
          FilledButton.icon(
            onPressed: () => widget.storage.addMovieToList(
              movie,
              status: MovieStatus.planToWatch,
              watchProvidersPl: _providers,
            ),
            icon: const Icon(Icons.playlist_add),
            label: const Text('Do obejrzenia'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => widget.storage.addMovieToList(
              movie,
              status: MovieStatus.watched,
              watchProvidersPl: _providers,
            ),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Obejrzany'),
          ),
        ] else ...[
          FilledButton.tonalIcon(
            onPressed: () => widget.storage.setMovieStatus(
              movie.id,
              saved.isWatched ? MovieStatus.planToWatch : MovieStatus.watched,
            ),
            icon: Icon(
              saved.isWatched ? Icons.check_circle : Icons.bookmark_outline,
            ),
            label: Text(saved.status.labelPl),
          ),
          IconButton(
            tooltip: 'Usuń z Mojej listy',
            onPressed: () async {
              await widget.storage.removeMovieFromList(movie.id);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Usunięto „${movie.title}” z Mojej listy.'),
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

  Widget _buildProvidersSection(BuildContext context) {
    final theme = Theme.of(context);
    final providers = _providers;
    final hasAny = providers != null && providers.hasAny;
    final linkUri = providers?.link != null && providers!.link!.isNotEmpty
        ? Uri.tryParse(providers.link!)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Gdzie obejrzeć w Polsce',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (linkUri != null)
              TextButton.icon(
                onPressed: () => _openExternalUrl(
                  linkUri,
                  errorMessage: 'Nie udało się otworzyć strony JustWatch/TMDB.',
                ),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Więcej'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (!hasAny)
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppCachedImage(
                      imageUrl: provider.logoUrl,
                      width: 24,
                      height: 24,
                      borderRadius: BorderRadius.circular(6),
                      fallbackIcon: Icons.live_tv,
                      fallbackIconSize: 16,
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
                  children: [
                    AppCachedImage(
                      imageUrl: member.profileUrl,
                      width: 84,
                      height: 104,
                      borderRadius: BorderRadius.circular(12),
                      fallbackIcon: Icons.person,
                      fallbackIconSize: 40,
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
          'Podobne filmy',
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
                      builder: (_) => MovieDetailScreen(
                        movieId: rec.id,
                        initialTitle: rec.title,
                        tmdb: widget.tmdb,
                        storage: widget.storage,
                        themeSettings: widget.themeSettings,
                      ),
                    ),
                  );
                },
                child: SizedBox(
                  width: 112,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppCachedImage(
                        imageUrl: rec.posterUrl,
                        width: 112,
                        height: 162,
                        borderRadius: BorderRadius.circular(12),
                        fallbackIcon: Icons.movie_outlined,
                        fallbackIconSize: 36,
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
}

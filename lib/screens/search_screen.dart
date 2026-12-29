import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/series.dart';
import '../services/episode_comments_service.dart';
import '../services/theme_settings.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import '../widgets/poster_image.dart';
import 'movie_detail_screen.dart';
import 'series_detail_screen.dart';

enum _DiscoverSection {
  trending,
  popular,
  topRated;

  String get chipLabel => switch (this) {
        _DiscoverSection.trending => 'Na czasie',
        _DiscoverSection.popular => 'Popularne',
        _DiscoverSection.topRated => 'Najwyżej oceniane',
      };

  String get heading => switch (this) {
        _DiscoverSection.trending => 'Na czasie w tym tygodniu',
        _DiscoverSection.popular => 'Popularne',
        _DiscoverSection.topRated => 'Najwyżej oceniane',
      };

  IconData get icon => switch (this) {
        _DiscoverSection.trending => Icons.local_fire_department_outlined,
        _DiscoverSection.popular => Icons.trending_up,
        _DiscoverSection.topRated => Icons.star_outline_rounded,
      };
}

class SearchScreen extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final EpisodeCommentsService? commentsService;
  final ThemeSettings? themeSettings;
  final Duration debounceDuration;
  final ValueNotifier<MediaType>? mediaTypeNotifier;

  const SearchScreen({
    super.key,
    required this.tmdb,
    required this.storage,
    this.commentsService,
    this.themeSettings,
    this.debounceDuration = const Duration(milliseconds: 1000),
    this.mediaTypeNotifier,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const String _filtersExpandedPrefKey = 'search_filters_expanded_v1';

  final TextEditingController _controller = TextEditingController();
  Timer? _debounceTimer;

  MediaType _mediaType = MediaType.tv;
  _DiscoverSection _section = _DiscoverSection.trending;
  String _activeQuery = '';
  int? _selectedProviderId;
  int? _selectedGenreId;
  bool _filtersExpanded = true;

  List<TvGenre> _genres = const [];
  List<TvSeries> _seriesResults = const [];
  List<Movie> _movieResults = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  bool get _hasActiveFilters =>
      _selectedProviderId != null || _selectedGenreId != null;

  int get _activeFilterCount =>
      (_selectedProviderId != null ? 1 : 0) +
      (_selectedGenreId != null ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _loadFilterPrefs();
    if (widget.mediaTypeNotifier != null) {
      _mediaType = widget.mediaTypeNotifier!.value;
      widget.mediaTypeNotifier!.addListener(_onExternalMediaTypeChanged);
    }
    _controller.addListener(_onControllerChanged);
    _loadGenres();
    _loadResults();
  }

  Future<void> _loadFilterPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final expanded = prefs.getBool(_filtersExpandedPrefKey);
      if (!mounted || expanded == null) return;
      setState(() => _filtersExpanded = expanded);
    } catch (_) {}
  }

  Future<void> _toggleFiltersExpanded() async {
    final next = !_filtersExpanded;
    setState(() => _filtersExpanded = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_filtersExpandedPrefKey, next);
    } catch (_) {}
  }

  void _onExternalMediaTypeChanged() {
    final target = widget.mediaTypeNotifier?.value;
    if (target == null || target == _mediaType || !mounted) return;
    setState(() {
      _mediaType = target;
      _selectedGenreId = null;
    });
    _loadGenres();
    _loadResults();
  }

  @override
  void dispose() {
    widget.mediaTypeNotifier?.removeListener(_onExternalMediaTypeChanged);
    _debounceTimer?.cancel();
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onSearchTextChanged(String rawValue) {
    _debounceTimer?.cancel();
    final trimmed = rawValue.trim();

    if (trimmed.isEmpty) {
      if (_activeQuery.isNotEmpty) {
        _activeQuery = '';
        _loadResults();
      }
      return;
    }

    _debounceTimer = Timer(widget.debounceDuration, () {
      if (!mounted) return;
      final currentTrimmed = _controller.text.trim();
      if (currentTrimmed.isEmpty) {
        if (_activeQuery.isNotEmpty) {
          _activeQuery = '';
          _loadResults();
        }
        return;
      }
      if (currentTrimmed != _activeQuery) {
        _activeQuery = currentTrimmed;
        _loadResults();
      }
    });
  }

  void _selectMediaType(MediaType type) {
    if (_mediaType == type) return;
    _debounceTimer?.cancel();
    setState(() {
      _mediaType = type;
      _selectedGenreId = null;
    });
    _loadGenres();
    _loadResults();
  }

  Future<void> _loadGenres() async {
    final targetType = _mediaType;
    try {
      final genres = targetType == MediaType.tv
          ? await widget.tmdb.getGenres()
          : await widget.tmdb.getMovieGenres();
      if (!mounted || targetType != _mediaType) return;
      setState(() {
        _genres = genres;
      });
    } catch (_) {
      // Błąd pobierania gatunków nie powinien blokować wyszukiwania i odkrywania.
    }
  }

  Future<void> _loadResults() async {
    final requestId = ++_requestId;
    final targetType = _mediaType;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (targetType == MediaType.tv) {
        final List<TvSeries> fetched;
        if (_activeQuery.isNotEmpty) {
          fetched = await widget.tmdb.searchSeries(_activeQuery);
        } else if (_hasActiveFilters) {
          final sortBy = _section == _DiscoverSection.topRated
              ? 'vote_average.desc'
              : 'popularity.desc';
          fetched = await widget.tmdb.discoverSeries(
            watchProviderId: _selectedProviderId,
            genreId: _selectedGenreId,
            sortBy: sortBy,
          );
        } else {
          fetched = switch (_section) {
            _DiscoverSection.trending => await widget.tmdb.getTrendingSeries(),
            _DiscoverSection.popular => await widget.tmdb.getPopularSeries(),
            _DiscoverSection.topRated => await widget.tmdb.getTopRatedSeries(),
          };
        }

        if (!mounted || requestId != _requestId) return;
        setState(() {
          _seriesResults = fetched;
          _loading = false;
        });
      } else {
        final List<Movie> fetched;
        if (_activeQuery.isNotEmpty) {
          fetched = await widget.tmdb.searchMovies(_activeQuery);
        } else if (_hasActiveFilters) {
          final sortBy = _section == _DiscoverSection.topRated
              ? 'vote_average.desc'
              : 'popularity.desc';
          fetched = await widget.tmdb.discoverMovies(
            watchProviderId: _selectedProviderId,
            genreId: _selectedGenreId,
            sortBy: sortBy,
          );
        } else {
          fetched = switch (_section) {
            _DiscoverSection.trending => await widget.tmdb.getTrendingMovies(),
            _DiscoverSection.popular => await widget.tmdb.getPopularMovies(),
            _DiscoverSection.topRated => await widget.tmdb.getTopRatedMovies(),
          };
        }

        if (!mounted || requestId != _requestId) return;
        setState(() {
          _movieResults = fetched;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _submitSearch(String rawQuery) {
    _debounceTimer?.cancel();
    _activeQuery = rawQuery.trim();
    _loadResults();
  }

  void _clearSearch() {
    _debounceTimer?.cancel();
    _controller.clear();
    _activeQuery = '';
    _loadResults();
  }

  void _selectSection(_DiscoverSection section) {
    if (_section == section) return;
    setState(() {
      _section = section;
    });
    _loadResults();
  }

  void _toggleProvider(int providerId) {
    _debounceTimer?.cancel();
    final nextProviderId =
        _selectedProviderId == providerId ? null : providerId;
    if (_controller.text.isNotEmpty || _activeQuery.isNotEmpty) {
      _controller.clear();
      _activeQuery = '';
    }
    setState(() {
      _selectedProviderId = nextProviderId;
    });
    _loadResults();
  }

  void _toggleGenre(int genreId) {
    _debounceTimer?.cancel();
    final nextGenreId = _selectedGenreId == genreId ? null : genreId;
    if (_controller.text.isNotEmpty || _activeQuery.isNotEmpty) {
      _controller.clear();
      _activeQuery = '';
    }
    setState(() {
      _selectedGenreId = nextGenreId;
    });
    _loadResults();
  }

  void _clearFilters() {
    setState(() {
      _selectedProviderId = null;
      _selectedGenreId = null;
    });
    _loadResults();
  }

  String _sectionHeading() {
    if (_activeQuery.isNotEmpty) {
      return 'Wyniki wyszukiwania: „$_activeQuery”';
    }
    if (_hasActiveFilters) {
      return 'Wyniki filtrowania';
    }
    return _section.heading;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isSearching = _activeQuery.isNotEmpty;
    final isMovies = _mediaType == MediaType.movie;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.tmdb.hasApiKey)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.amber.shade700),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, size: 16, color: Colors.amber),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tryb demo: brak TMDB_API_KEY. Dodaj klucz jako GitHub Secret, aby przeszukiwać całą bazę TMDB po polsku.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<MediaType>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment<MediaType>(
                  value: MediaType.tv,
                  icon: Icon(Icons.tv, size: 16),
                  label: Text('Seriale'),
                ),
                ButtonSegment<MediaType>(
                  value: MediaType.movie,
                  icon: Icon(Icons.movie_outlined, size: 16),
                  label: Text('Filmy'),
                ),
              ],
              selected: {_mediaType},
              onSelectionChanged: (set) {
                if (set.isNotEmpty) _selectMediaType(set.first);
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchTextChanged,
            onSubmitted: _submitSearch,
            decoration: InputDecoration(
              isDense: true,
              hintText: isMovies
                  ? 'Szukaj filmu (np. Diuna, Oppenheimer)...'
                  : 'Szukaj serialu (np. Breaking Bad)...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _controller.text.isNotEmpty || _activeQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Wyczyść wyszukiwanie',
                      icon: const Icon(Icons.clear),
                      onPressed: _clearSearch,
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(
            children: [
              FilterChip(
                label: Text(
                  _activeFilterCount > 0
                      ? 'Filtry ($_activeFilterCount)'
                      : 'Filtry',
                ),
                avatar: Icon(
                  _filtersExpanded ? Icons.expand_less : Icons.tune,
                  size: 16,
                ),
                selected: _filtersExpanded || _activeFilterCount > 0,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => _toggleFiltersExpanded(),
              ),
              const Spacer(),
              if (!_filtersExpanded && !isSearching)
                Text(
                  _section.chipLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        if (_filtersExpanded) ...[
          if (!isSearching)
            SizedBox(
              height: 40,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: _DiscoverSection.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final section = _DiscoverSection.values[index];
                  final selected = _section == section;
                  return ChoiceChip(
                    avatar: Icon(section.icon, size: 16),
                    label: Text(section.chipLabel),
                    selected: selected,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _selectSection(section),
                  );
                },
              ),
            ),
          const SizedBox(height: 6),
          _buildProviderBar(),
          if (_genres.isNotEmpty) ...[
            const SizedBox(height: 6),
            _buildGenreBar(),
          ],
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _sectionHeading(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_hasActiveFilters && !isSearching)
                TextButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off, size: 16),
                  label: const Text('Wyczyść filtry'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _buildResultsList(theme, isMovies),
        ),
      ],
    );
  }

  Widget _buildProviderBar() {
    const providers = TmdbService.popularPolishProviders;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: providers.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final provider = providers[index];
          final selected = _selectedProviderId == provider.providerId;
          return FilterChip(
            avatar: provider.logoUrl != null
                ? AppCachedImage(
                    imageUrl: provider.logoUrl,
                    width: 18,
                    height: 18,
                    borderRadius: BorderRadius.circular(4),
                    fallbackIcon: Icons.live_tv,
                    fallbackIconSize: 14,
                  )
                : const Icon(Icons.live_tv, size: 16),
            label: Text(provider.providerName),
            selected: selected,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => _toggleProvider(provider.providerId),
          );
        },
      ),
    );
  }

  Widget _buildGenreBar() {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: _genres.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final genre = _genres[index];
          final selected = _selectedGenreId == genre.id;
          return FilterChip(
            label: Text(genre.name),
            selected: selected,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => _toggleGenre(genre.id),
          );
        },
      ),
    );
  }

  Widget _buildResultsList(ThemeData theme, bool isMovies) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _loadResults,
                icon: const Icon(Icons.refresh),
                label: const Text('Spróbuj ponownie'),
              ),
            ],
          ),
        ),
      );
    }

    if (isMovies) {
      if (_movieResults.isEmpty) {
        return const Center(child: Text('Nie znaleziono filmów.'));
      }
      return AnimatedBuilder(
        animation: widget.storage,
        builder: (context, _) {
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: _movieResults.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final movie = _movieResults[index];
              final inList = widget.storage.getMovie(movie.id) != null;
              return _buildMediaCard(
                theme: theme,
                title: movie.title,
                overview: movie.overview,
                posterUrl: movie.posterUrl,
                voteAverage: movie.voteAverage,
                year: movie.releaseYear,
                inList: inList,
                fallbackIcon: Icons.movie_outlined,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MovieDetailScreen(
                        movieId: movie.id,
                        initialTitle: movie.title,
                        tmdb: widget.tmdb,
                        storage: widget.storage,
                        themeSettings: widget.themeSettings,
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      );
    }

    if (_seriesResults.isEmpty) {
      return const Center(child: Text('Nie znaleziono seriali.'));
    }
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          itemCount: _seriesResults.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final series = _seriesResults[index];
            final inList = widget.storage.getSeries(series.id) != null;
            final year =
                series.firstAirDate != null && series.firstAirDate!.length >= 4
                    ? series.firstAirDate!.substring(0, 4)
                    : null;
            return _buildMediaCard(
              theme: theme,
              title: series.title,
              overview: series.overview,
              posterUrl: series.posterUrl,
              voteAverage: series.voteAverage,
              year: year,
              inList: inList,
              fallbackIcon: Icons.tv,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SeriesDetailScreen(
                      seriesId: series.id,
                      initialTitle: series.title,
                      tmdb: widget.tmdb,
                      storage: widget.storage,
                      commentsService: widget.commentsService,
                      themeSettings: widget.themeSettings,
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildMediaCard({
    required ThemeData theme,
    required String title,
    required String overview,
    required String? posterUrl,
    required double voteAverage,
    required String? year,
    required bool inList,
    required IconData fallbackIcon,
    required VoidCallback onTap,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppCachedImage(
                imageUrl: posterUrl,
                width: 52,
                height: 78,
                borderRadius: BorderRadius.circular(8),
                fallbackIcon: fallbackIcon,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (voteAverage > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amber.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  size: 14,
                                  color: Colors.amber,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  voteAverage.toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.amber,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (year != null)
                          Text(
                            year,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        if (inList)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle,
                                  size: 12,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'Na liście',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      overview.isNotEmpty ? overview : 'Brak opisu.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 4, top: 24),
                child: Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

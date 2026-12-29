import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../models/series.dart';
import '../services/episode_comments_service.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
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
  final Duration debounceDuration;

  const SearchScreen({
    super.key,
    required this.tmdb,
    required this.storage,
    this.commentsService,
    this.debounceDuration = const Duration(milliseconds: 1000),
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounceTimer;

  _DiscoverSection _section = _DiscoverSection.trending;
  String _activeQuery = '';
  int? _selectedProviderId;
  int? _selectedGenreId;

  List<TvGenre> _genres = const [];
  List<TvSeries> _results = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  bool get _hasActiveFilters =>
      _selectedProviderId != null || _selectedGenreId != null;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    _loadGenres();
    _loadResults();
  }

  @override
  void dispose() {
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

  Future<void> _loadGenres() async {
    try {
      final genres = await widget.tmdb.getGenres();
      if (!mounted) return;
      setState(() {
        _genres = genres;
      });
    } catch (_) {
      // Błąd pobierania gatunków nie powinien blokować wyszukiwania i odkrywania.
    }
  }

  Future<void> _loadResults() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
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
        _results = fetched;
        _loading = false;
      });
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
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchTextChanged,
            onSubmitted: _submitSearch,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Szukaj serialu (np. Breaking Bad)...',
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
              if (_hasActiveFilters)
                TextButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off, size: 16),
                  label: const Text('Wyczyść filtry'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: AnimatedBuilder(
            animation: widget.storage,
            builder: (context, _) => _buildBody(theme),
          ),
        ),
      ],
    );
  }

  Widget _buildProviderBar() {
    const providers = TmdbService.popularPolishProviders;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: providers.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final provider = providers[index];
          final selected = _selectedProviderId == provider.providerId;
          return FilterChip(
            avatar: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: provider.logoUrl != null
                  ? Image.network(
                      provider.logoUrl!,
                      width: 18,
                      height: 18,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.play_circle_outline, size: 16),
                    )
                  : const Icon(Icons.play_circle_outline, size: 16),
            ),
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
      height: 36,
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

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return RefreshIndicator(
        onRefresh: _loadResults,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 48),
            const Icon(Icons.error_outline, size: 42, color: Colors.redAccent),
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Center(
              child: FilledButton.tonalIcon(
                onPressed: _loadResults,
                icon: const Icon(Icons.refresh),
                label: const Text('Spróbuj ponownie'),
              ),
            ),
          ],
        ),
      );
    }

    if (_results.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadResults,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 48),
            const Icon(Icons.live_tv, size: 44, color: Colors.white54),
            const SizedBox(height: 12),
            const Text(
              'Nie znaleziono seriali.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadResults,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        itemCount: _results.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final series = _results[index];
          final inList = widget.storage.getSeries(series.id) != null;
          return _buildSeriesCard(theme, series, inList);
        },
      ),
    );
  }

  Widget _buildSeriesCard(ThemeData theme, TvSeries series, bool inList) {
    final year =
        series.firstAirDate != null && series.firstAirDate!.length >= 4
            ? series.firstAirDate!.substring(0, 4)
            : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SeriesDetailScreen(
                seriesId: series.id,
                initialTitle: series.title,
                tmdb: widget.tmdb,
                storage: widget.storage,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: series.posterUrl != null
                    ? Image.network(
                        series.posterUrl!,
                        width: 52,
                        height: 78,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _placeholder(),
                      )
                    : _placeholder(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      series.title,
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
                        if (series.voteAverage > 0)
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
                                  series.voteAverage.toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 11.5,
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
                      series.overview.isNotEmpty
                          ? series.overview
                          : 'Brak opisu.',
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

  Widget _placeholder() {
    return Container(
      width: 52,
      height: 78,
      color: Colors.blueGrey.shade800,
      child: const Icon(Icons.tv, color: Colors.white54),
    );
  }
}

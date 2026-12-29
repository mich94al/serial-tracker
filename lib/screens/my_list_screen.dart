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

class MyListScreen extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final EpisodeCommentsService? commentsService;
  final ThemeSettings? themeSettings;
  final VoidCallback onGoToSearch;
  final void Function(MediaType mediaType)? onGoToSearchWithType;

  const MyListScreen({
    super.key,
    required this.tmdb,
    required this.storage,
    this.commentsService,
    this.themeSettings,
    required this.onGoToSearch,
    this.onGoToSearchWithType,
  });

  @override
  State<MyListScreen> createState() => _MyListScreenState();
}

class _MyListScreenState extends State<MyListScreen> {
  static const String _filtersExpandedPrefKey = 'my_list_filters_expanded_v1';
  static const String _sortOptionPrefKey = 'my_list_sort_option_v1';
  static const String _activeTabPrefKey = 'my_list_active_tab_v1';
  static const String _gridViewPrefKey = 'my_list_grid_view_v1';

  static const List<SeriesStatus> _statusOrder = [
    SeriesStatus.watching,
    SeriesStatus.waitingForNewSeason,
    SeriesStatus.planToWatch,
    SeriesStatus.completed,
    SeriesStatus.dropped,
  ];

  static const String _otherGroupLabel = 'Inne / brak danych';

  final TextEditingController _searchController = TextEditingController();
  final Set<int> _busyIds = {};
  final Set<SeriesStatus> _collapsedSections = {};
  final Set<MovieStatus> _collapsedMovieSections = {};

  String _searchQuery = '';
  MediaType _activeTab = MediaType.tv;
  SeriesStatus? _selectedStatus;
  MovieStatus? _selectedMovieStatus;
  int? _selectedProviderId;
  MyListSortOption _sortOption = MyListSortOption.alphabetical;
  bool _filtersExpanded = true;
  bool _groupByPlatform = false;
  bool _isGridView = false;
  bool _isRefreshingAll = false;

  @override
  void initState() {
    super.initState();
    _loadFilterPrefs();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFilterPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final expanded = prefs.getBool(_filtersExpandedPrefKey);
      final sortKey = prefs.getString(_sortOptionPrefKey);
      final tabKey = prefs.getString(_activeTabPrefKey);
      final grid = prefs.getBool(_gridViewPrefKey);
      if (!mounted) return;
      setState(() {
        if (expanded != null) _filtersExpanded = expanded;
        if (sortKey != null) {
          _sortOption = MyListSortOption.fromStorageKey(sortKey);
        }
        if (tabKey == 'movie') {
          _activeTab = MediaType.movie;
        } else if (tabKey == 'tv') {
          _activeTab = MediaType.tv;
        }
        if (grid != null) _isGridView = grid;
      });
    } catch (_) {}
  }

  Future<void> _setActiveTab(MediaType tab) async {
    if (_activeTab == tab) return;
    setState(() {
      _activeTab = tab;
      _selectedProviderId = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _activeTabPrefKey,
        tab == MediaType.movie ? 'movie' : 'tv',
      );
    } catch (_) {}
  }

  Future<void> _toggleGridView() async {
    final next = !_isGridView;
    setState(() => _isGridView = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_gridViewPrefKey, next);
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

  Future<void> _setSortOption(MyListSortOption option) async {
    if (_sortOption == option) return;
    setState(() => _sortOption = option);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sortOptionPrefKey, option.storageKey);
    } catch (_) {}
  }

  void _goToSearchForTab(MediaType type) {
    final handler = widget.onGoToSearchWithType;
    if (handler != null) {
      handler(type);
    } else {
      widget.onGoToSearch();
    }
  }

  Future<void> _toggleMovieWatched(WatchedMovie movie) async {
    final prevStatus = movie.status;
    final nextStatus = movie.isWatched
        ? MovieStatus.planToWatch
        : MovieStatus.watched;
    await widget.storage.setMovieStatus(movie.movieId, nextStatus);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        content: Text(
          nextStatus == MovieStatus.watched
              ? 'Oznaczono „${movie.title}” jako obejrzany'
              : 'Przeniesiono „${movie.title}” do: Do obejrzenia',
        ),
        action: SnackBarAction(
          label: 'Cofnij',
          onPressed: () {
            widget.storage.setMovieStatus(movie.movieId, prevStatus);
          },
        ),
      ),
    );
  }

  int get _activeFilterCount {
    var count = 0;
    if (_activeTab == MediaType.tv) {
      if (_selectedStatus != null) count++;
      if (_groupByPlatform) count++;
    } else {
      if (_selectedMovieStatus != null) count++;
    }
    if (_selectedProviderId != null) count++;
    if (_sortOption != MyListSortOption.alphabetical) count++;
    return count;
  }

  Future<void> _incrementEpisode(WatchedSeries item) async {
    if (_busyIds.contains(item.seriesId)) return;
    setState(() => _busyIds.add(item.seriesId));
    try {
      final result = await widget.storage.markNextEpisodeWatchedWithKey(
        item.seriesId,
        widget.tmdb,
      );
      if (!mounted) return;
      if (result != null) {
        final messenger = ScaffoldMessenger.of(context);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            content: Text('Oznaczono ${item.title} • ${result.code}'),
            action: SnackBarAction(
              label: 'Cofnij',
              onPressed: () {
                widget.storage.unmarkEpisode(item.seriesId, result.key);
              },
            ),
          ),
        );
      } else {
        if (item.isNextUnwatchedUnaired() || !item.isCompleted) {
          final label = item.nextUnwatchedLabel;
          _showSnackBar(
            label != null
                ? 'Odcinek $label (${item.title}) jeszcze nie wyszedł!'
                : 'Następny odcinek ${item.title} jeszcze nie wyszedł!',
          );
        } else {
          _showSnackBar('Wszystkie odcinki ${item.title} są już obejrzane!');
        }
      }
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Nie udało się oznaczyć odcinka: $e');
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(item.seriesId));
      }
    }
  }

  Future<void> _refreshMetadata() async {
    if (_isRefreshingAll) return;
    setState(() => _isRefreshingAll = true);
    try {
      await widget.storage.refreshAllMetadataFromTmdb(widget.tmdb);
      if (!mounted) return;
      _showSnackBar('Odświeżono metadane z TMDB');
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Nie udało się odświeżyć metadanych: $e');
    } finally {
      if (mounted) {
        setState(() => _isRefreshingAll = false);
      }
    }
  }

  Future<void> _refreshSingleSeries(WatchedSeries item) async {
    if (_busyIds.contains(item.seriesId)) return;
    setState(() => _busyIds.add(item.seriesId));
    try {
      await widget.storage.refreshSeriesFromTmdb(item.seriesId, widget.tmdb);
      if (!mounted) return;
      _showSnackBar('Odświeżono „${item.title}” z TMDB');
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Nie udało się odświeżyć „${item.title}”: $e');
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(item.seriesId));
      }
    }
  }

  Future<void> _handleCardAction(
    WatchedSeries item,
    _CardMenuAction action,
  ) async {
    switch (action) {
      case _SetStatusAction(:final status):
        await widget.storage.setSeriesStatus(item.seriesId, status);
        if (!mounted) return;
        _showSnackBar(
          'Zmieniono status „${item.title}” na: ${status.labelPl}',
        );
      case _ResetAutoStatusAction():
        await widget.storage.setSeriesStatus(item.seriesId, null);
        if (!mounted) return;
        _showSnackBar(
          'Przywrócono automatyczny status dla „${item.title}”',
        );
      case _RefreshSeriesAction():
        await _refreshSingleSeries(item);
      case _RemoveSeriesAction():
        await widget.storage.removeFromList(item.seriesId);
        if (!mounted) return;
        _showSnackBar('Usunięto „${item.title}” z listy');
    }
  }

  void _showSnackBar(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(message),
      ),
    );
  }

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedStatus = null;
      _selectedMovieStatus = null;
      _selectedProviderId = null;
      _groupByPlatform = false;
    });
    _setSortOption(MyListSortOption.alphabetical);
  }

  List<WatchProviderInfo> _collectAvailableProviders(
    List<WatchedSeries> seriesItems,
    List<WatchedMovie> movieItems,
  ) {
    final byId = <int, WatchProviderInfo>{};
    void collect(WatchProvidersPl? wp) {
      final providers = wp?.allUniqueProviders ?? const [];
      for (final provider in providers) {
        final existing = byId[provider.providerId];
        if (existing == null ||
            provider.displayPriority < existing.displayPriority) {
          byId[provider.providerId] = provider;
        }
      }
    }

    for (final item in seriesItems) {
      collect(item.watchProvidersPl);
    }
    for (final movie in movieItems) {
      collect(movie.watchProvidersPl);
    }

    return byId.values.toList()
      ..sort((a, b) {
        final byPriority = a.displayPriority.compareTo(b.displayPriority);
        if (byPriority != 0) return byPriority;
        return a.providerName
            .toLowerCase()
            .compareTo(b.providerName.toLowerCase());
      });
  }

  void _sortSeries(List<WatchedSeries> list) {
    list.sort((a, b) {
      switch (_sortOption) {
        case MyListSortOption.recent:
          final da = a.parsedUpdatedAt;
          final db = b.parsedUpdatedAt;
          if (da != null && db != null) {
            final cmp = db.compareTo(da);
            if (cmp != 0) return cmp;
          } else if (db != null) {
            return 1;
          } else if (da != null) {
            return -1;
          }
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MyListSortOption.ratingDesc:
          final ra = a.userRating ?? -1;
          final rb = b.userRating ?? -1;
          final cmp = rb.compareTo(ra);
          if (cmp != 0) return cmp;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MyListSortOption.nextAirDate:
          final da = a.nextEpisodeToAir?.parsedAirDate;
          final db = b.nextEpisodeToAir?.parsedAirDate;
          if (da != null && db != null) {
            final cmp = da.compareTo(db);
            if (cmp != 0) return cmp;
          } else if (da != null) {
            return -1;
          } else if (db != null) {
            return 1;
          }
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MyListSortOption.completionDesc:
          final cmp = b.progress.compareTo(a.progress);
          if (cmp != 0) return cmp;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MyListSortOption.alphabetical:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      }
    });
  }

  void _sortMovies(List<WatchedMovie> list) {
    list.sort((a, b) {
      switch (_sortOption) {
        case MyListSortOption.recent:
          final da = a.parsedUpdatedAt;
          final db = b.parsedUpdatedAt;
          if (da != null && db != null) {
            final cmp = db.compareTo(da);
            if (cmp != 0) return cmp;
          } else if (db != null) {
            return 1;
          } else if (da != null) {
            return -1;
          }
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MyListSortOption.ratingDesc:
          final ra = a.userRating ?? -1;
          final rb = b.userRating ?? -1;
          final cmp = rb.compareTo(ra);
          if (cmp != 0) return cmp;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MyListSortOption.nextAirDate:
        case MyListSortOption.completionDesc:
          final cmp = (b.isWatched ? 1 : 0).compareTo(a.isWatched ? 1 : 0);
          if (cmp != 0) return cmp;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case MyListSortOption.alphabetical:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      }
    });
  }

  Map<SeriesStatus, int> _countByStatus(List<WatchedSeries> items) {
    final counts = {
      for (final status in _statusOrder) status: 0,
    };
    for (final item in items) {
      final status = item.effectiveStatus;
      counts[status] = (counts[status] ?? 0) + 1;
    }
    return counts;
  }

  WatchProviderInfo? _primaryProviderForGrouping(
    WatchedSeries item, {
    required int? effectiveProviderId,
    required Map<int, WatchProviderInfo> providerMap,
  }) {
    if (effectiveProviderId != null) {
      return providerMap[effectiveProviderId];
    }
    final providers = item.watchProvidersPl?.allUniqueProviders ?? const [];
    if (providers.isEmpty) return null;
    return providerMap[providers.first.providerId] ?? providers.first;
  }

  List<_GroupedListEntry> _buildGroupedEntries(
    List<WatchedSeries> filtered, {
    required int? effectiveProviderId,
    required Map<int, WatchProviderInfo> providerMap,
  }) {
    final grouped = <int?, List<WatchedSeries>>{};
    for (final item in filtered) {
      final primary = _primaryProviderForGrouping(
        item,
        effectiveProviderId: effectiveProviderId,
        providerMap: providerMap,
      );
      grouped.putIfAbsent(primary?.providerId, () => []).add(item);
    }

    final keys = grouped.keys.toList()
      ..sort((a, b) {
        if (a == null && b == null) return 0;
        if (a == null) return 1;
        if (b == null) return -1;
        final pa = providerMap[a]!;
        final pb = providerMap[b]!;
        final byPriority = pa.displayPriority.compareTo(pb.displayPriority);
        if (byPriority != 0) return byPriority;
        return pa.providerName
            .toLowerCase()
            .compareTo(pb.providerName.toLowerCase());
      });

    final entries = <_GroupedListEntry>[];
    for (final key in keys) {
      final groupItems = List<WatchedSeries>.from(grouped[key]!);
      _sortSeries(groupItems);
      entries.add(
        _GroupedHeaderEntry(
          provider: key != null ? providerMap[key] : null,
          count: groupItems.length,
        ),
      );
      for (final item in groupItems) {
        entries.add(_GroupedSeriesEntry(item));
      }
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        if (!widget.storage.isLoaded) {
          return const Center(child: CircularProgressIndicator());
        }

        final items = widget.storage.allSeries;
        final movies = widget.storage.allMovies;
        final totalCount = items.length + movies.length;
        if (totalCount == 0) {
          return _buildEmptyListState(context);
        }

        final isSeriesTab = _activeTab == MediaType.tv;
        final tabRawCount = isSeriesTab ? items.length : movies.length;
        final statusCounts = _countByStatus(items);
        final movieStatusCounts = <MovieStatus, int>{
          MovieStatus.planToWatch:
              movies.where((m) => m.status == MovieStatus.planToWatch).length,
          MovieStatus.watched:
              movies.where((m) => m.status == MovieStatus.watched).length,
        };
        final availableProviders = isSeriesTab
            ? _collectAvailableProviders(items, const [])
            : _collectAvailableProviders(const [], movies);
        final providerMap = {
          for (final p in availableProviders) p.providerId: p,
        };

        int? effectiveProviderId = _selectedProviderId;
        if (effectiveProviderId != null &&
            !providerMap.containsKey(effectiveProviderId)) {
          final staleId = effectiveProviderId;
          effectiveProviderId = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _selectedProviderId == staleId) {
              setState(() => _selectedProviderId = null);
            }
          });
        }

        final queryLower = _searchQuery.trim().toLowerCase();

        final filteredSeries = !isSeriesTab
            ? <WatchedSeries>[]
            : items.where((item) {
                if (queryLower.isNotEmpty &&
                    !item.title.toLowerCase().contains(queryLower)) {
                  return false;
                }
                if (_selectedStatus != null &&
                    item.effectiveStatus != _selectedStatus) {
                  return false;
                }
                if (effectiveProviderId != null) {
                  final hasMatch =
                      item.watchProvidersPl?.hasProvider(effectiveProviderId) ??
                          false;
                  if (!hasMatch) return false;
                }
                return true;
              }).toList();

        final filteredMovies = isSeriesTab
            ? <WatchedMovie>[]
            : movies.where((movie) {
                if (queryLower.isNotEmpty &&
                    !movie.title.toLowerCase().contains(queryLower)) {
                  return false;
                }
                if (_selectedMovieStatus != null &&
                    movie.status != _selectedMovieStatus) {
                  return false;
                }
                if (effectiveProviderId != null) {
                  final hasMatch = movie.watchProvidersPl
                          ?.hasProvider(effectiveProviderId) ??
                      false;
                  if (!hasMatch) return false;
                }
                return true;
              }).toList();

        _sortSeries(filteredSeries);
        _sortMovies(filteredMovies);

        final hasAnyResults =
            isSeriesTab ? filteredSeries.isNotEmpty : filteredMovies.isNotEmpty;

        return Column(
          children: [
            _buildMediaTabSwitcher(
              context,
              seriesCount: items.length,
              moviesCount: movies.length,
            ),
            if (tabRawCount == 0)
              Expanded(
                child: _buildTabEmptyState(context, isSeriesTab: isSeriesTab),
              )
            else ...[
              _buildLocalSearchBar(context, isSeriesTab: isSeriesTab),
              _buildHeaderToolbar(context, totalCount: tabRawCount),
              if (_filtersExpanded) ...[
                _buildFilterControlsRow(
                  context,
                  isSeriesTab: isSeriesTab,
                ),
                if (isSeriesTab)
                  _buildStatusFilterBar(
                    context,
                    totalCount: items.length,
                    counts: statusCounts,
                  )
                else
                  _buildMovieStatusFilterBar(
                    context,
                    totalCount: movies.length,
                    counts: movieStatusCounts,
                  ),
                if (availableProviders.isNotEmpty)
                  _buildPlatformFilterBar(
                    context,
                    providers: availableProviders,
                    selectedProviderId: effectiveProviderId,
                  ),
              ],
              const SizedBox(height: 4),
              const Divider(height: 1),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refreshMetadata,
                  child: !hasAnyResults
                      ? _buildFilteredEmptyState(context)
                      : isSeriesTab && _groupByPlatform && !_isGridView
                          ? _buildGroupedList(
                              context,
                              filteredSeries,
                              effectiveProviderId: effectiveProviderId,
                              providerMap: providerMap,
                            )
                          : _buildFlatList(
                              context,
                              filteredSeries,
                              filteredMovies,
                            ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildMediaTabSwitcher(
    BuildContext context, {
    required int seriesCount,
    required int moviesCount,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<MediaType>(
          segments: [
            ButtonSegment<MediaType>(
              value: MediaType.tv,
              icon: const Icon(Icons.tv, size: 18),
              label: Text('Seriale ($seriesCount)'),
            ),
            ButtonSegment<MediaType>(
              value: MediaType.movie,
              icon: const Icon(Icons.movie_outlined, size: 18),
              label: Text('Filmy ($moviesCount)'),
            ),
          ],
          selected: {_activeTab},
          onSelectionChanged: (selection) => _setActiveTab(selection.first),
        ),
      ),
    );
  }

  Widget _buildLocalSearchBar(
    BuildContext context, {
    required bool isSeriesTab,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: TextField(
        controller: _searchController,
        onChanged: (value) => setState(() => _searchQuery = value),
        decoration: InputDecoration(
          isDense: true,
          hintText: isSeriesTab
              ? 'Szukaj wśród moich seriali...'
              : 'Szukaj wśród moich filmów...',
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  tooltip: 'Wyczyść wyszukiwanie',
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  Widget _buildTabEmptyState(
    BuildContext context, {
    required bool isSeriesTab,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSeriesTab ? Icons.live_tv : Icons.movie_outlined,
              size: 60,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              isSeriesTab ? 'Brak seriali na liście' : 'Brak filmów na liście',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              isSeriesTab
                  ? 'Wyszukaj serial w zakładce Odkrywaj i dodaj go do swojej listy.'
                  : 'Wyszukaj film w zakładce Odkrywaj, aby dodać go do obejrzenia lub ocenić.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _goToSearchForTab(
                isSeriesTab ? MediaType.tv : MediaType.movie,
              ),
              icon: const Icon(Icons.search),
              label: Text(isSeriesTab ? 'Szukaj seriali' : 'Szukaj filmów'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyListState(BuildContext context) {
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
              'Wyszukaj serial lub film i dodaj go do listy, aby śledzić postęp.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _goToSearchForTab(MediaType.tv),
              icon: const Icon(Icons.search),
              label: const Text('Szukaj seriali'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderToolbar(BuildContext context, {required int totalCount}) {
    final activeCount = _activeFilterCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 2),
      child: Row(
        children: [
          FilterChip(
            label: Text(
              activeCount > 0 ? 'Filtry ($activeCount)' : 'Filtry',
            ),
            avatar: Icon(
              _filtersExpanded ? Icons.expand_less : Icons.tune,
              size: 16,
            ),
            selected: _filtersExpanded || activeCount > 0,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => _toggleFiltersExpanded(),
          ),
          if (activeCount > 0 || _searchQuery.isNotEmpty) ...[
            const SizedBox(width: 6),
            TextButton(
              onPressed: _clearFilters,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('Wyczyść'),
            ),
          ],
          const Spacer(),
          Text(
            '$totalCount',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(width: 2),
          IconButton(
            tooltip: _isGridView ? 'Widok listy' : 'Widok siatki plakatów',
            onPressed: _toggleGridView,
            icon: Icon(
              _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
            ),
          ),
          IconButton(
            tooltip: 'Odśwież metadane z TMDB',
            onPressed: _isRefreshingAll ? null : _refreshMetadata,
            icon: _isRefreshingAll
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterControlsRow(
    BuildContext context, {
    required bool isSeriesTab,
  }) {
    return SizedBox(
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            PopupMenuButton<MyListSortOption>(
              tooltip: 'Sortuj listę',
              onSelected: _setSortOption,
              itemBuilder: (context) => MyListSortOption.values
                  .map(
                    (opt) => PopupMenuItem<MyListSortOption>(
                      value: opt,
                      child: Row(
                        children: [
                          Icon(
                            _sortOption == opt
                                ? Icons.check
                                : Icons.sort,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(opt.labelPl),
                        ],
                      ),
                    ),
                  )
                  .toList(),
              child: Chip(
                avatar: const Icon(Icons.sort, size: 16),
                label: Text('Sortuj: ${_sortOption.labelPl}'),
                visualDensity: VisualDensity.compact,
              ),
            ),
            if (isSeriesTab) ...[
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Grupuj wg platformy'),
                avatar: Icon(
                  _groupByPlatform ? Icons.layers : Icons.layers_outlined,
                  size: 16,
                ),
                selected: _groupByPlatform,
                visualDensity: VisualDensity.compact,
                onSelected: (value) {
                  setState(() => _groupByPlatform = value);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMovieStatusFilterBar(
    BuildContext context, {
    required int totalCount,
    required Map<MovieStatus, int> counts,
  }) {
    return SizedBox(
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            ChoiceChip(
              label: Text('Wszystkie ($totalCount)'),
              selected: _selectedMovieStatus == null,
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() => _selectedMovieStatus = null);
              },
            ),
            for (final status in const [
              MovieStatus.planToWatch,
              MovieStatus.watched,
            ]) ...[
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('${status.labelPl} (${counts[status] ?? 0})'),
                selected: _selectedMovieStatus == status,
                visualDensity: VisualDensity.compact,
                selectedColor: (status == MovieStatus.watched
                        ? Colors.greenAccent.shade400
                        : Colors.deepPurpleAccent.shade100)
                    .withValues(alpha: 0.24),
                onSelected: (_) {
                  setState(() {
                    _selectedMovieStatus =
                        _selectedMovieStatus == status ? null : status;
                  });
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusFilterBar(
    BuildContext context, {
    required int totalCount,
    required Map<SeriesStatus, int> counts,
  }) {
    return SizedBox(
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            ChoiceChip(
              label: Text('Wszystkie ($totalCount)'),
              selected: _selectedStatus == null,
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() => _selectedStatus = null);
              },
            ),
            for (final status in _statusOrder) ...[
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('${status.labelPl} (${counts[status] ?? 0})'),
                selected: _selectedStatus == status,
                visualDensity: VisualDensity.compact,
                selectedColor: _statusColor(status).withValues(alpha: 0.24),
                side: _selectedStatus == status
                    ? BorderSide(
                        color: _statusColor(status).withValues(alpha: 0.7),
                      )
                    : null,
                onSelected: (selected) {
                  setState(() {
                    _selectedStatus = selected ? status : null;
                  });
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlatformFilterBar(
    BuildContext context, {
    required List<WatchProviderInfo> providers,
    required int? selectedProviderId,
  }) {
    return SizedBox(
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            ChoiceChip(
              label: const Text('Wszystkie platformy'),
              selected: selectedProviderId == null,
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() => _selectedProviderId = null);
              },
            ),
            for (final provider in providers) ...[
              const SizedBox(width: 8),
              ChoiceChip(
                avatar: _ProviderLogo(provider: provider, size: 18),
                label: Text(provider.providerName),
                selected: selectedProviderId == provider.providerId,
                visualDensity: VisualDensity.compact,
                onSelected: (selected) {
                  setState(() {
                    _selectedProviderId =
                        selected ? provider.providerId : null;
                  });
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFilteredEmptyState(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.filter_list_off,
                        size: 52,
                        color: Colors.white54,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Brak seriali dla wybranych filtrów',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Zmień wybrany status lub platformę streamingową.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.tonalIcon(
                        onPressed: _clearFilters,
                        icon: const Icon(Icons.clear_all),
                        label: const Text('Wyczyść filtry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFlatList(
    BuildContext context,
    List<WatchedSeries> items,
    List<WatchedMovie> movies,
  ) {
    final byStatus = <SeriesStatus, List<WatchedSeries>>{};
    for (final item in items) {
      byStatus.putIfAbsent(item.effectiveStatus, () => []).add(item);
    }

    final entries = <Widget>[];
    var sectionIndex = 0;
    for (final status in _statusOrder) {
      final sectionItems = byStatus[status];
      if (sectionItems == null || sectionItems.isEmpty) continue;

      final isCollapsed = _collapsedSections.contains(status);
      final color = _statusColor(status);

      entries.add(
        Padding(
          padding: EdgeInsets.only(
            top: sectionIndex == 0 ? 4 : 16,
            bottom: 8,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              setState(() {
                if (isCollapsed) {
                  _collapsedSections.remove(status);
                } else {
                  _collapsedSections.add(status);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                children: [
                  Icon(_statusIcon(status), size: 18, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      status.sectionTitlePl,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${sectionItems.length}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    isCollapsed ? Icons.expand_more : Icons.expand_less,
                    size: 20,
                    color: Colors.white60,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      if (!isCollapsed) {
        if (_isGridView) {
          entries.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 165,
                  childAspectRatio: 0.56,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: sectionItems.length,
                itemBuilder: (context, idx) =>
                    _buildSeriesGridCard(context, sectionItems[idx]),
              ),
            ),
          );
        } else {
          for (final item in sectionItems) {
            entries.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildSeriesCard(context, item),
              ),
            );
          }
        }
      }
      sectionIndex++;
    }

    if (movies.isNotEmpty) {
      final moviesByStatus = <MovieStatus, List<WatchedMovie>>{};
      for (final movie in movies) {
        moviesByStatus.putIfAbsent(movie.status, () => []).add(movie);
      }

      for (final mStatus in const [MovieStatus.planToWatch, MovieStatus.watched]) {
        final sectionMovies = moviesByStatus[mStatus];
        if (sectionMovies == null || sectionMovies.isEmpty) continue;

        final isCollapsed = _collapsedMovieSections.contains(mStatus);
        final color = mStatus == MovieStatus.watched
            ? Colors.greenAccent.shade400
            : Colors.deepPurpleAccent.shade100;
        final heading = mStatus == MovieStatus.watched
            ? 'Obejrzane'
            : 'Do obejrzenia';

        entries.add(
          Padding(
            padding: EdgeInsets.only(
              top: sectionIndex == 0 ? 4 : 16,
              bottom: 8,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                setState(() {
                  if (isCollapsed) {
                    _collapsedMovieSections.remove(mStatus);
                  } else {
                    _collapsedMovieSections.add(mStatus);
                  }
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  children: [
                    Icon(
                      mStatus == MovieStatus.watched
                          ? Icons.movie_filter
                          : Icons.movie_outlined,
                      size: 18,
                      color: color,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        heading,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${sectionMovies.length}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: color,
                            ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      isCollapsed ? Icons.expand_more : Icons.expand_less,
                      size: 20,
                      color: Colors.white60,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        if (!isCollapsed) {
          if (_isGridView) {
            entries.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 165,
                    childAspectRatio: 0.56,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: sectionMovies.length,
                  itemBuilder: (context, idx) =>
                      _buildMovieGridCard(context, sectionMovies[idx]),
                ),
              ),
            );
          } else {
            for (final movie in sectionMovies) {
              entries.add(
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildMovieCard(context, movie),
                ),
              );
            }
          }
        }
        sectionIndex++;
      }
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: entries,
    );
  }

  Widget _buildSeriesGridCard(BuildContext context, WatchedSeries item) {
    final theme = Theme.of(context);
    final status = item.effectiveStatus;
    final statusColor = _statusColor(status);
    final isBusy = _busyIds.contains(item.seriesId);
    final nextLabel = item.nextUnwatchedLabel;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SeriesDetailScreen(
                seriesId: item.seriesId,
                initialTitle: item.title,
                tmdb: widget.tmdb,
                storage: widget.storage,
                commentsService: widget.commentsService,
                themeSettings: widget.themeSettings,
              ),
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppCachedImage(
                    imageUrl: item.posterUrl,
                    width: double.infinity,
                    height: double.infinity,
                    fallbackIcon: Icons.tv,
                  ),
                  if (item.userRating != null)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star,
                              size: 12,
                              color: Colors.amber,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${item.userRating}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.amber,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (!item.isCompleted && !item.isNextUnwatchedUnaired())
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Material(
                        color: theme.colorScheme.primaryContainer,
                        shape: const StadiumBorder(),
                        elevation: 2,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: isBusy ? null : () => _incrementEpisode(item),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: isBusy
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    '+1',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color:
                                          theme.colorScheme.onPrimaryContainer,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          nextLabel != null
                              ? '$nextLabel • ${item.watchedKeys.length}/${item.totalEpisodes}'
                              : '${item.watchedKeys.length}/${item.totalEpisodes}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMovieGridCard(BuildContext context, WatchedMovie movie) {
    final theme = Theme.of(context);
    final statusColor = movie.isWatched
        ? Colors.greenAccent.shade400
        : Colors.deepPurpleAccent.shade100;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MovieDetailScreen(
                movieId: movie.movieId,
                initialTitle: movie.title,
                tmdb: widget.tmdb,
                storage: widget.storage,
                themeSettings: widget.themeSettings,
              ),
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppCachedImage(
                    imageUrl: movie.posterUrl,
                    width: double.infinity,
                    height: double.infinity,
                    fallbackIcon: Icons.movie_outlined,
                  ),
                  if (movie.userRating != null)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star,
                              size: 12,
                              color: Colors.amber,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${movie.userRating}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.amber,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Material(
                      color: movie.isWatched
                          ? Colors.green.shade700
                          : theme.colorScheme.primaryContainer,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _toggleMovieWatched(movie),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            movie.isWatched
                                ? Icons.check_circle
                                : Icons.check,
                            size: 16,
                            color: movie.isWatched
                                ? Colors.white
                                : theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    movie.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          movie.runtime != null && movie.runtime! > 0
                              ? formatWatchDuration(movie.runtime!)
                              : movie.status.labelPl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMovieCard(BuildContext context, WatchedMovie movie) {
    final theme = Theme.of(context);
    final providers = movie.watchProvidersPl?.allUniqueProviders ?? const [];

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MovieDetailScreen(
                movieId: movie.movieId,
                initialTitle: movie.title,
                tmdb: widget.tmdb,
                storage: widget.storage,
                themeSettings: widget.themeSettings,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppCachedImage(
                imageUrl: movie.posterUrl,
                width: 52,
                height: 78,
                borderRadius: BorderRadius.circular(8),
                fallbackIcon: Icons.movie_outlined,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            movie.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Więcej opcji filmu',
                          padding: EdgeInsets.zero,
                          iconSize: 20,
                          onSelected: (value) async {
                            if (value == 'toggle') {
                              await _toggleMovieWatched(movie);
                            } else if (value == 'remove') {
                              await widget.storage
                                  .removeMovieFromList(movie.movieId);
                            }
                          },
                          itemBuilder: (context) => [
                            PopupMenuItem<String>(
                              value: 'toggle',
                              child: Text(
                                movie.isWatched
                                    ? 'Przenieś do: Do obejrzenia'
                                    : 'Oznacz jako obejrzany',
                              ),
                            ),
                            const PopupMenuItem<String>(
                              value: 'remove',
                              child: Text('Usuń z listy'),
                            ),
                          ],
                          icon: const Icon(Icons.more_vert),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (movie.isWatched
                                    ? Colors.greenAccent.shade400
                                    : Colors.deepPurpleAccent.shade100)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            movie.status.labelPl,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: movie.isWatched
                                  ? Colors.greenAccent.shade400
                                  : Colors.deepPurpleAccent.shade100,
                            ),
                          ),
                        ),
                        if (movie.runtime != null && movie.runtime! > 0)
                          Text(
                            formatWatchDuration(movie.runtime!),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        if (movie.userRating != null)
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
                                '${movie.userRating}/10',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.amber,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (providers.isNotEmpty)
                          Expanded(child: _buildProviderBadges(providers))
                        else
                          const Spacer(),
                        if (!movie.isWatched)
                          FilledButton.tonalIcon(
                            onPressed: () => _toggleMovieWatched(movie),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                            ),
                            icon: const Icon(Icons.check, size: 16),
                            label: const Text('Obejrzany'),
                          )
                        else
                          TextButton.icon(
                            onPressed: () => _toggleMovieWatched(movie),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: Colors.greenAccent.shade400,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                            icon: const Icon(Icons.check_circle, size: 16),
                            label: const Text('Obejrzany'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupedList(
    BuildContext context,
    List<WatchedSeries> filtered, {
    required int? effectiveProviderId,
    required Map<int, WatchProviderInfo> providerMap,
  }) {
    final entries = _buildGroupedEntries(
      filtered,
      effectiveProviderId: effectiveProviderId,
      providerMap: providerMap,
    );

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        switch (entry) {
          case _GroupedHeaderEntry(:final provider, :final count):
            return Padding(
              padding: EdgeInsets.only(top: index == 0 ? 4 : 16, bottom: 8),
              child: _buildGroupHeader(context, provider, count),
            );
          case _GroupedSeriesEntry(:final item):
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildSeriesCard(context, item),
            );
        }
      },
    );
  }

  Widget _buildGroupHeader(
    BuildContext context,
    WatchProviderInfo? provider,
    int count,
  ) {
    return Row(
      children: [
        if (provider != null)
          _ProviderLogo(provider: provider, size: 22)
        else
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: Colors.blueGrey.shade700,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Icon(
              Icons.tv_off_outlined,
              size: 14,
              color: Colors.white70,
            ),
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            provider?.providerName ?? _otherGroupLabel,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$count',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ],
    );
  }

  Widget _buildSeriesCard(BuildContext context, WatchedSeries item) {
    final pct = (item.progress * 100).round();
    final isBusy = _busyIds.contains(item.seriesId);
    final nextLabel = item.nextUnwatchedLabel;
    final status = item.effectiveStatus;
    final statusColor = _statusColor(status);
    final providers = item.watchProvidersPl?.allUniqueProviders ?? const [];
    final nextAir = item.nextEpisodeToAir;
    final nextAirDateLabel =
        nextAir != null ? formatNextEpisodeAirLabel(nextAir) : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SeriesDetailScreen(
                seriesId: item.seriesId,
                initialTitle: item.title,
                tmdb: widget.tmdb,
                storage: widget.storage,
                commentsService: widget.commentsService,
                themeSettings: widget.themeSettings,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppCachedImage(
                imageUrl: item.posterUrl,
                width: 52,
                height: 78,
                borderRadius: BorderRadius.circular(8),
                fallbackIcon: Icons.tv,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        SizedBox(
                          width: 32,
                          height: 28,
                          child: _buildOverflowMenu(item),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildStatusChip(status, statusColor),
                        if (item.userRating != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amber.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.amber.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star,
                                  size: 12,
                                  color: Colors.amber,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${item.userRating}/10',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.amber,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    if (nextAir != null && nextAirDateLabel != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.upcoming_outlined,
                            size: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'Nowy odcinek: ${nextAir.code} • $nextAirDateLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (providers.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      _buildProviderBadges(providers),
                    ],
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: item.progress,
                      minHeight: 5,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Obejrzane: ${item.watchedKeys.length} / ${item.totalEpisodes} ($pct%)',
                            style: Theme.of(context).textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildTrailingAction(
                          item: item,
                          isBusy: isBusy,
                          nextLabel: nextLabel,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusChip(SeriesStatus status, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_statusIcon(status), size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              status.labelPl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProviderBadges(List<WatchProviderInfo> providers) {
    final visible = providers.take(3).toList();
    final extraCount = providers.length - visible.length;

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final provider in visible)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ProviderLogo(provider: provider, size: 14),
                const SizedBox(width: 4),
                Text(
                  provider.providerName,
                  style: const TextStyle(fontSize: 10, color: Colors.white70),
                ),
              ],
            ),
          ),
        if (extraCount > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '+$extraCount',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTrailingAction({
    required WatchedSeries item,
    required bool isBusy,
    required String? nextLabel,
  }) {
    final effectiveStatus = item.effectiveStatus;
    if (effectiveStatus == SeriesStatus.dropped) {
      return const SizedBox.shrink();
    }
    if (item.isCompleted || effectiveStatus == SeriesStatus.completed) {
      return const Tooltip(
        message: 'Ukończono',
        child: Icon(
          Icons.check_circle,
          color: Colors.greenAccent,
          size: 24,
        ),
      );
    }
    if (item.isNextUnwatchedUnaired()) {
      return Tooltip(
        message: nextLabel != null
            ? 'Odcinek $nextLabel jeszcze nie wyszedł'
            : 'Następny odcinek jeszcze nie wyszedł',
        child: Icon(
          Icons.schedule,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          size: 22,
        ),
      );
    }
    return FilledButton.tonal(
      onPressed: isBusy ? null : () => _incrementEpisode(item),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        minimumSize: const Size(52, 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: isBusy
          ? const SizedBox(
              width: 14,
              height: 14,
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
    );
  }

  Widget _buildOverflowMenu(WatchedSeries item) {
    return PopupMenuButton<_CardMenuAction>(
      tooltip: 'Więcej opcji',
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.more_vert, size: 20),
      onSelected: (action) => _handleCardAction(item, action),
      itemBuilder: (context) => [
        for (final status in _statusOrder)
          PopupMenuItem<_CardMenuAction>(
            value: _SetStatusAction(status),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  item.effectiveStatus == status
                      ? Icons.check
                      : _statusIcon(status),
                  size: 18,
                  color: item.effectiveStatus == status
                      ? _statusColor(status)
                      : Colors.white70,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    status.labelPl,
                    style: TextStyle(
                      fontWeight: item.effectiveStatus == status
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
                if (item.effectiveStatus == status) ...[
                  const SizedBox(width: 8),
                  Text(
                    item.manualStatus == status ? '(ręczny)' : '(auto)',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white54,
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (item.manualStatus != null)
          const PopupMenuItem<_CardMenuAction>(
            value: _ResetAutoStatusAction(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome, size: 18, color: Colors.white70),
                SizedBox(width: 10),
                Text('Automatyczny'),
              ],
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<_CardMenuAction>(
          value: _RefreshSeriesAction(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.refresh, size: 18),
              SizedBox(width: 10),
              Text('Odśwież z TMDB'),
            ],
          ),
        ),
        const PopupMenuItem<_CardMenuAction>(
          value: _RemoveSeriesAction(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
              SizedBox(width: 10),
              Text(
                'Usuń z listy',
                style: TextStyle(color: Colors.redAccent),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static Color _statusColor(SeriesStatus status) => switch (status) {
        SeriesStatus.watching => const Color(0xFF4FC3F7),
        SeriesStatus.planToWatch => const Color(0xFFFFD54F),
        SeriesStatus.waitingForNewSeason => const Color(0xFFCE93D8),
        SeriesStatus.completed => const Color(0xFF69F0AE),
        SeriesStatus.dropped => const Color(0xFFFF8A80),
      };

  static IconData _statusIcon(SeriesStatus status) => switch (status) {
        SeriesStatus.watching => Icons.play_circle_outline,
        SeriesStatus.planToWatch => Icons.bookmark_border,
        SeriesStatus.waitingForNewSeason => Icons.schedule,
        SeriesStatus.completed => Icons.check_circle_outline,
        SeriesStatus.dropped => Icons.cancel_outlined,
      };
}

class _ProviderLogo extends StatelessWidget {
  final WatchProviderInfo provider;
  final double size;

  const _ProviderLogo({
    required this.provider,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    final url = provider.logoUrl;
    if (url == null) {
      return _fallback();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
      ),
    );
  }

  Widget _fallback() {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.blueGrey.shade700,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Icon(
        Icons.smart_display,
        size: size * 0.65,
        color: Colors.white70,
      ),
    );
  }
}

sealed class _CardMenuAction {
  const _CardMenuAction();
}

class _SetStatusAction extends _CardMenuAction {
  final SeriesStatus status;
  const _SetStatusAction(this.status);
}

class _ResetAutoStatusAction extends _CardMenuAction {
  const _ResetAutoStatusAction();
}

class _RefreshSeriesAction extends _CardMenuAction {
  const _RefreshSeriesAction();
}

class _RemoveSeriesAction extends _CardMenuAction {
  const _RemoveSeriesAction();
}

sealed class _GroupedListEntry {
  const _GroupedListEntry();
}

class _GroupedHeaderEntry extends _GroupedListEntry {
  final WatchProviderInfo? provider;
  final int count;

  const _GroupedHeaderEntry({
    required this.provider,
    required this.count,
  });
}

class _GroupedSeriesEntry extends _GroupedListEntry {
  final WatchedSeries item;

  const _GroupedSeriesEntry(this.item);
}

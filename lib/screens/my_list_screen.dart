import 'package:material_ui/material_ui.dart';
import '../models/series.dart';
import '../services/episode_comments_service.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import 'series_detail_screen.dart';

class MyListScreen extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final EpisodeCommentsService? commentsService;
  final VoidCallback onGoToSearch;

  const MyListScreen({
    super.key,
    required this.tmdb,
    required this.storage,
    this.commentsService,
    required this.onGoToSearch,
  });

  @override
  State<MyListScreen> createState() => _MyListScreenState();
}

class _MyListScreenState extends State<MyListScreen> {
  static const List<SeriesStatus> _statusOrder = [
    SeriesStatus.watching,
    SeriesStatus.waitingForNewSeason,
    SeriesStatus.planToWatch,
    SeriesStatus.completed,
    SeriesStatus.dropped,
  ];

  static const String _otherGroupLabel = 'Inne / brak danych';

  final Set<int> _busyIds = {};
  final Set<SeriesStatus> _collapsedSections = {};
  SeriesStatus? _selectedStatus;
  int? _selectedProviderId;
  bool _groupByPlatform = false;
  bool _isRefreshingAll = false;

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
        _showSnackBar('Wszystkie odcinki ${item.title} są już obejrzane!');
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
      _selectedStatus = null;
      _selectedProviderId = null;
    });
  }

  List<WatchProviderInfo> _collectAvailableProviders(
    List<WatchedSeries> items,
  ) {
    final byId = <int, WatchProviderInfo>{};
    for (final item in items) {
      final providers = item.watchProvidersPl?.allUniqueProviders ?? const [];
      for (final provider in providers) {
        final existing = byId[provider.providerId];
        if (existing == null ||
            provider.displayPriority < existing.displayPriority) {
          byId[provider.providerId] = provider;
        }
      }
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
      final groupItems = grouped[key]!;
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
        if (items.isEmpty) {
          return _buildEmptyListState(context);
        }

        final statusCounts = _countByStatus(items);
        final availableProviders = _collectAvailableProviders(items);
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

        final filtered = items.where((item) {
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

        return Column(
          children: [
            _buildHeaderToolbar(context, totalCount: items.length),
            _buildStatusFilterBar(
              context,
              totalCount: items.length,
              counts: statusCounts,
            ),
            if (availableProviders.isNotEmpty)
              _buildPlatformFilterBar(
                context,
                providers: availableProviders,
                selectedProviderId: effectiveProviderId,
              ),
            const SizedBox(height: 4),
            const Divider(height: 1),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refreshMetadata,
                child: filtered.isEmpty
                    ? _buildFilteredEmptyState(context)
                    : _groupByPlatform
                        ? _buildGroupedList(
                            context,
                            filtered,
                            effectiveProviderId: effectiveProviderId,
                            providerMap: providerMap,
                          )
                        : _buildFlatList(context, filtered),
              ),
            ),
          ],
        );
      },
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

  Widget _buildHeaderToolbar(BuildContext context, {required int totalCount}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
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
          const Spacer(),
          Text(
            '$totalCount',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Colors.white54,
                ),
          ),
          const SizedBox(width: 4),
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

  Widget _buildFlatList(BuildContext context, List<WatchedSeries> items) {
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
        for (final item in sectionItems) {
          entries.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildSeriesCard(context, item),
            ),
          );
        }
      }
      sectionIndex++;
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: entries,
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
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: item.posterUrl != null
                    ? Image.network(
                        item.posterUrl!,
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

  Widget _placeholder() {
    return Container(
      width: 52,
      height: 78,
      color: Colors.blueGrey.shade800,
      child: const Icon(Icons.tv, color: Colors.white54),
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

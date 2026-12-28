import 'package:material_ui/material_ui.dart';
import '../models/series.dart';
import '../services/tmdb_service.dart';
import '../services/watch_storage.dart';
import 'series_detail_screen.dart';

class SearchScreen extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;

  const SearchScreen({
    super.key,
    required this.tmdb,
    required this.storage,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  List<TvSeries> _results = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPopular();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadPopular() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final popular = await widget.tmdb.getPopularSeries();
      if (!mounted) return;
      setState(() {
        _results = popular;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) {
      await _loadPopular();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final found = await widget.tmdb.searchSeries(query);
      if (!mounted) return;
      setState(() {
        _results = found;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (!widget.tmdb.hasApiKey)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.shade700),
            ),
            child: const Text(
              'Tryb demo: brak TMDB_API_KEY. Dodaj klucz jako GitHub Secret, aby wyszukiwać całą bazę TMDB po polsku.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: _search,
            decoration: InputDecoration(
              hintText: 'Szukaj serialu (np. Breaking Bad)...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _controller.clear();
                  _loadPopular();
                },
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : _results.isEmpty
                      ? const Center(child: Text('Nie znaleziono seriali.'))
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final series = _results[index];
                            return Card(
                              child: ListTile(
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: series.posterUrl != null
                                      ? Image.network(
                                          series.posterUrl!,
                                          width: 44,
                                          height: 66,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              _placeholder(),
                                        )
                                      : _placeholder(),
                                ),
                                title: Text(series.title),
                                subtitle: Text(
                                  series.overview.isNotEmpty
                                      ? series.overview
                                      : 'Brak opisu.',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.chevron_right),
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
                              ),
                            );
                          },
                        ),
        ),
      ],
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

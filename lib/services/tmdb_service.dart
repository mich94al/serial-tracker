import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/series.dart';

class TmdbService {
  static const String _baseUrl = 'https://api.themoviedb.org/3';
  static const String _apiKey = String.fromEnvironment('TMDB_API_KEY');

  bool get hasApiKey => _apiKey.trim().isNotEmpty;

  Future<List<TvSeries>> searchSeries(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    if (!hasApiKey) {
      return _demoSeries
          .where((s) => s.title.toLowerCase().contains(trimmed.toLowerCase()))
          .toList();
    }

    final uri = Uri.parse(
      '$_baseUrl/search/tv?api_key=$_apiKey&language=pl-PL&query=${Uri.encodeQueryComponent(trimmed)}',
    );
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Błąd TMDB (${response.statusCode})');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .map((e) => TvSeries.fromTmdbJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<TvSeries>> getPopularSeries() async {
    if (!hasApiKey) return _demoSeries;

    final uri = Uri.parse('$_baseUrl/tv/popular?api_key=$_apiKey&language=pl-PL');
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Błąd TMDB (${response.statusCode})');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .map((e) => TvSeries.fromTmdbJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<TvSeries> getSeriesDetails(int seriesId) async {
    if (!hasApiKey) {
      return _demoSeries.firstWhere(
        (s) => s.id == seriesId,
        orElse: () => _demoSeries.first,
      );
    }

    final uri = Uri.parse('$_baseUrl/tv/$seriesId?api_key=$_apiKey&language=pl-PL');
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Błąd pobierania szczegółów (${response.statusCode})');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return TvSeries.fromTmdbJson(data);
  }

  Future<List<Episode>> getSeasonEpisodes(int seriesId, int seasonNumber) async {
    if (!hasApiKey) {
      return List.generate(
        8,
        (i) => Episode(
          seasonNumber: seasonNumber,
          episodeNumber: i + 1,
          name: 'Odcinek ${i + 1} (dane demonstracyjne)',
          overview:
              'Dodaj klucz TMDB_API_KEY w GitHub Secrets, aby pobierać prawdziwe opisy i tytuły po polsku.',
        ),
      );
    }

    final uri = Uri.parse(
      '$_baseUrl/tv/$seriesId/season/$seasonNumber?api_key=$_apiKey&language=pl-PL',
    );
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Błąd pobierania sezonu (${response.statusCode})');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final episodes = (data['episodes'] as List<dynamic>? ?? const []);
    return episodes
        .map((e) => Episode.fromTmdbJson(e as Map<String, dynamic>))
        .toList();
  }

  static final List<TvSeries> _demoSeries = [
    const TvSeries(
      id: 1396,
      title: 'Breaking Bad',
      overview:
          'Nauczyciel chemii z New Mexico dowiaduje się, że ma raka płuc i zaczyna produkować metamfetaminę, aby zabezpieczyć rodzinę.',
      firstAirDate: '2008-01-20',
      voteAverage: 8.9,
      totalEpisodes: 62,
      seasons: [
        SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 7),
        SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 13),
        SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 13),
        SeasonSummary(seasonNumber: 4, name: 'Sezon 4', episodeCount: 13),
        SeasonSummary(seasonNumber: 5, name: 'Sezon 5', episodeCount: 16),
      ],
    ),
    const TvSeries(
      id: 71912,
      title: 'Wiedźmin',
      overview:
          'Geralt z Rivii, zmutowany łowca potworów, szuka swojego miejsca w świecie, gdzie ludzie bywają gorsi od bestii.',
      firstAirDate: '2019-12-20',
      voteAverage: 8.0,
      totalEpisodes: 24,
      seasons: [
        SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 8),
        SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 8),
        SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 8),
      ],
    ),
    const TvSeries(
      id: 66732,
      title: 'Stranger Things',
      overview:
          'Zniknięcie chłopca w małym miasteczku Hawkins ujawnia tajne eksperymenty i nadprzyrodzone siły.',
      firstAirDate: '2016-07-15',
      voteAverage: 8.6,
      totalEpisodes: 34,
      seasons: [
        SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 8),
        SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 9),
        SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 8),
        SeasonSummary(seasonNumber: 4, name: 'Sezon 4', episodeCount: 9),
      ],
    ),
  ];
}

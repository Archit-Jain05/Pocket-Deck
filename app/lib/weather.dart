/// Weather for the dock clock, from Open-Meteo (free, no key). The one part of
/// the app that goes online: only a city search and coordinates are sent.
library;

import 'dart:convert';
import 'dart:io';

/// The body at [url], or null (offline, slow, refused). Tests pass their own.
typedef Fetch = Future<String?> Function(Uri url);

Future<String?> httpFetch(Uri url) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..userAgent = 'http-client'; // says nothing about the app or its user
  try {
    return await () async {
      final response = await (await client.getUrl(url)).close();
      return response.statusCode == HttpStatus.ok ? await response.transform(utf8.decoder).join() : null;
    }()
        .timeout(const Duration(seconds: 8));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// The city the user picked.
class Place {
  const Place(this.name, this.lat, this.lon);
  final String name;
  final double lat, lon;

  Map<String, Object?> toJson() => {'name': name, 'lat': lat, 'lon': lon};

  static Place? fromJson(Object? j) => switch (j) {
        {'name': final String name, 'lat': final num lat, 'lon': final num lon} => Place(name, lat.toDouble(), lon.toDouble()),
        _ => null,
      };
}

/// A search result: [region] tells same-named cities apart.
typedef Match = ({Place place, String region});

/// Cities called [name]; null if the service couldn't be asked.
Future<List<Match>?> searchPlaces(String name, Fetch fetch) async {
  try {
    final body = await fetch(Uri.https('geocoding-api.open-meteo.com', '/v1/search', {'name': name, 'count': '8'}));
    final j = jsonDecode(body!) as Map<String, Object?>;
    return [
      for (final r in (j['results'] as List? ?? const []).cast<Map<String, Object?>>())
        if (Place.fromJson({'name': r['name'], 'lat': r['latitude'], 'lon': r['longitude']}) case final place?)
          (place: place, region: [r['admin1'], r['country']].whereType<String>().join(', ')),
    ];
  } catch (_) {
    return null;
  }
}

/// Now, and the highs of today and tomorrow, in °C; today's low and the sky
/// now (a WMO weather code) when the forecast gave them.
class Weather {
  const Weather(this.temp, this.today, this.tomorrow, {this.low, this.code});
  final double temp, today, tomorrow;
  final double? low;
  final int? code;

  /// "Mostly cloudy", from the WMO code; null if there was none.
  String? get sky => switch (code) {
        null => null,
        0 => 'Clear',
        1 => 'Mostly clear',
        2 => 'Partly cloudy',
        3 => 'Cloudy',
        45 || 48 => 'Fog',
        >= 51 && <= 57 => 'Drizzle',
        >= 61 && <= 67 => 'Rain',
        >= 71 && <= 77 => 'Snow',
        >= 80 && <= 82 => 'Showers',
        85 || 86 => 'Snow showers',
        >= 95 => 'Thunderstorm',
        _ => null,
      };

  String get outlook {
    final change = tomorrow.round() - today.round();
    final word = change.abs() < 2 ? 'Much the same' : (change < 0 ? 'Cooler' : 'Warmer');
    return '$word tomorrow, with a high of ${tomorrow.round()}°';
  }
}

Future<Weather?> fetchWeather(Place place, Fetch fetch) async {
  try {
    final body = await fetch(Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '${place.lat}',
      'longitude': '${place.lon}',
      'current': 'temperature_2m,weather_code',
      'daily': 'temperature_2m_max,temperature_2m_min',
      'timezone': 'auto',
      'forecast_days': '2',
    }));
    return switch (jsonDecode(body!)) {
      {
        'current': {'temperature_2m': final num temp},
        'daily': {'temperature_2m_max': [final num today, final num tomorrow, ...]},
      } && final Map<String, Object?> j =>
        Weather(
          temp.toDouble(),
          today.toDouble(),
          tomorrow.toDouble(),
          low: switch (j['daily']) { {'temperature_2m_min': [final num low, ...]} => low.toDouble(), _ => null },
          code: switch (j['current']) { {'weather_code': final num code} => code.toInt(), _ => null },
        ),
      _ => null,
    };
  } catch (_) {
    return null;
  }
}

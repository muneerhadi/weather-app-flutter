import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

const String _kOpenWeatherApiKey = String.fromEnvironment('OPENWEATHER_API_KEY');
const String _kOpenMeteoApiKey = String.fromEnvironment('OPEN_METEO_API_KEY');

String _weatherCodeToText(int code) {
  const map = {
    0: 'Clear sky',
    1: 'Mainly clear',
    2: 'Partly cloudy',
    3: 'Overcast',
    45: 'Fog',
    48: 'Depositing rime fog',
    51: 'Light drizzle',
    53: 'Drizzle',
    55: 'Dense drizzle',
    61: 'Slight rain',
    63: 'Rain',
    65: 'Heavy rain',
    66: 'Freezing rain',
    67: 'Heavy freezing rain',
    71: 'Slight snow',
    73: 'Snow',
    75: 'Heavy snow',
    77: 'Snow grains',
    80: 'Rain showers',
    81: 'Rain showers',
    82: 'Violent rain showers',
    85: 'Snow showers',
    86: 'Heavy snow showers',
    95: 'Thunderstorm',
    96: 'Thunderstorm with hail',
    99: 'Severe thunderstorm with hail',
  };

  return map[code] ?? 'Unknown';
}

void main() {
  runApp(const FloodWeatherApp());
}

class FloodWeatherApp extends StatelessWidget {
  const FloodWeatherApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flood Weather',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF091022),
        // Matches the iOS-like weather typography in the reference design.
        fontFamily: 'SF Pro Display',
      ),
      home: const WeatherHomePage(),
    );
  }
}

class SearchResult {
  const SearchResult({
    required this.lat,
    required this.lon,
    required this.label,
  });

  final String lat;
  final String lon;
  final String label;
}

class WeatherHomePage extends StatefulWidget {
  const WeatherHomePage({super.key});

  @override
  State<WeatherHomePage> createState() => _WeatherHomePageState();
}

class _WeatherHomePageState extends State<WeatherHomePage> {
  bool _loading = false;
  String? _error;
  String _placeLabel = 'Shanghai';
  Map<String, dynamic>? _current;
  Map<String, dynamic>? _air;
  dynamic _uv;
  List<dynamic> _hourly = <dynamic>[];
  List<dynamic> _daily = <dynamic>[];
  List<dynamic> _sunEvents = <dynamic>[];
  final List<SearchResult> _savedLocations = <SearchResult>[];
  String? _lastTriedUrl;
  late SearchResult _lastCoords;
  final ScrollController _scrollController = ScrollController();
  final PageController _conditionsPageController = PageController();
  double _scrollOffset = 0;
  int _conditionsPageIndex = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _lastCoords = const SearchResult(lat: '31.2304', lon: '121.4737', label: 'Shanghai');
    _savedLocations.add(_lastCoords);
    _initializeWeatherOnLaunch();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final newOffset = _scrollController.offset;
    if ((newOffset - _scrollOffset).abs() < 1) return;
    setState(() {
      _scrollOffset = newOffset;
    });
  }

  Future<void> _initializeWeatherOnLaunch() async {
    final currentLocation = await _getCurrentLocationSearchResult();
    if (!mounted) return;
    await _fetchWeatherByCoords(currentLocation ?? _lastCoords);
  }

  Future<SearchResult?> _getCurrentLocationSearchResult() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      return SearchResult(
        lat: position.latitude.toString(),
        lon: position.longitude.toString(),
        label: 'Your Location',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _fetchWeatherByCoords(SearchResult result) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    if (_kOpenWeatherApiKey.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = 'OPENWEATHER_API_KEY is missing. Run with --dart-define=OPENWEATHER_API_KEY=YOUR_KEY';
      });
      return;
    }

    try {
      final lat = result.lat.trim();
      final lon = result.lon.trim();

      final weatherUri = Uri.https('api.openweathermap.org', '/data/2.5/weather', {
        'lat': lat,
        'lon': lon,
        'appid': _kOpenWeatherApiKey,
        'units': 'metric',
      });
      _lastTriedUrl = '${weatherUri.scheme}://${weatherUri.host}${weatherUri.path}';

      final weatherResp = await http.get(weatherUri).timeout(const Duration(seconds: 25));
      if (weatherResp.statusCode != 200) {
        final body = jsonDecode(weatherResp.body) as Map<String, dynamic>?;
        final msg = body?['message']?.toString() ?? 'HTTP ${weatherResp.statusCode}';
        throw Exception('OpenWeather request failed: $msg');
      }
      final weatherJson = jsonDecode(weatherResp.body) as Map<String, dynamic>;

      final hourlyUri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': lat,
        'longitude': lon,
        'hourly': 'temperature_2m,weather_code,precipitation_probability,rain,snowfall',
        'daily': 'sunrise,sunset',
        'timezone': 'auto',
        'forecast_days': '2',
      });
      final dailyUri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': lat,
        'longitude': lon,
        'daily': 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,rain_sum,snowfall_sum',
        'timezone': 'auto',
        'forecast_days': '7',
      });
      final uvUri = Uri.https('currentuvindex.com', '/api/v1/uvi', {
        'latitude': lat,
        'longitude': lon,
      });

      final airQuery = <String, String>{
        'latitude': lat,
        'longitude': lon,
        'current': 'european_aqi,us_aqi,pm10,pm2_5,carbon_monoxide,nitrogen_dioxide,sulphur_dioxide,ozone',
        'timezone': 'auto',
      };
      if (_kOpenMeteoApiKey.isNotEmpty && _kOpenMeteoApiKey != 'FREE_NO_KEY_REQUIRED') {
        airQuery['apikey'] = _kOpenMeteoApiKey;
      }
      final airUri = Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', airQuery);

      final responses = await Future.wait([
        http.get(hourlyUri).timeout(const Duration(seconds: 20)),
        http.get(dailyUri).timeout(const Duration(seconds: 20)),
        http.get(uvUri).timeout(const Duration(seconds: 15)),
        http.get(airUri).timeout(const Duration(seconds: 15)),
      ]);

      final hourlyResp = responses[0];
      final dailyResp = responses[1];
      final uvResp = responses[2];
      final airResp = responses[3];

      final timezoneOffsetSeconds = (weatherJson['timezone'] as num?)?.toInt() ?? 0;
      final nowAtLocation = DateTime.now().toUtc().add(Duration(seconds: timezoneOffsetSeconds));
      final currentHourAtLocation = DateTime(
        nowAtLocation.year,
        nowAtLocation.month,
        nowAtLocation.day,
        nowAtLocation.hour,
      );

      final hourly = <Map<String, dynamic>>[];
      final sunEvents = <Map<String, dynamic>>[];
      if (hourlyResp.statusCode == 200) {
        final j = jsonDecode(hourlyResp.body) as Map<String, dynamic>;
        final times = (j['hourly']?['time'] as List<dynamic>? ?? const []);
        final temps = (j['hourly']?['temperature_2m'] as List<dynamic>? ?? const []);
        final codes = (j['hourly']?['weather_code'] as List<dynamic>? ?? const []);
        final probs = (j['hourly']?['precipitation_probability'] as List<dynamic>? ?? const []);
        final rains = (j['hourly']?['rain'] as List<dynamic>? ?? const []);
        final snows = (j['hourly']?['snowfall'] as List<dynamic>? ?? const []);
        var startIndex = 0;
        for (var i = 0; i < times.length; i++) {
          final parsed = DateTime.tryParse('${times[i]}');
          if (parsed == null) continue;
          if (!parsed.isBefore(currentHourAtLocation)) {
            startIndex = i;
            break;
          }
        }

        final count = (times.length - startIndex) < 24 ? (times.length - startIndex) : 24;
        for (var i = 0; i < count; i++) {
          final sourceIndex = startIndex + i;
          final rainMm = ((sourceIndex < rains.length ? rains[sourceIndex] : 0) as num?)?.toDouble() ?? 0;
          final snowMm = ((sourceIndex < snows.length ? snows[sourceIndex] : 0) as num?)?.toDouble() ?? 0;
          final prob = ((sourceIndex < probs.length ? probs[sourceIndex] : 0) as num?)?.round() ?? 0;
          hourly.add({
            'time': sourceIndex < times.length ? '${times[sourceIndex]}' : '',
            'temp': ((sourceIndex < temps.length ? temps[sourceIndex] : 0) as num?)?.round() ?? 0,
            'weather_code': ((sourceIndex < codes.length ? codes[sourceIndex] : 0) as num?)?.toInt() ?? 0,
            'description': _weatherCodeToText(((sourceIndex < codes.length ? codes[sourceIndex] : 0) as num?)?.toInt() ?? 0),
            'rain_mm': rainMm,
            'snow_mm': snowMm,
            'rain_percent': prob,
            'snow_percent': prob,
          });
        }

        final sunriseList = (j['daily']?['sunrise'] as List<dynamic>? ?? const []);
        final sunsetList = (j['daily']?['sunset'] as List<dynamic>? ?? const []);
        for (var i = 0; i < sunriseList.length; i++) {
          final dt = DateTime.tryParse('${sunriseList[i]}');
          if (dt == null) continue;
          sunEvents.add({
            'label': 'Sunrise',
            'time': _formatHourMinuteAmPm(dt),
            'sort_key': _dateTimeSortKey(dt),
            'icon': Icons.wb_sunny,
          });
        }
        for (var i = 0; i < sunsetList.length; i++) {
          final dt = DateTime.tryParse('${sunsetList[i]}');
          if (dt == null) continue;
          sunEvents.add({
            'label': 'Sunset',
            'time': _formatHourMinuteAmPm(dt),
            'sort_key': _dateTimeSortKey(dt),
            'icon': Icons.nightlight_round,
          });
        }
      }

      final daily = <Map<String, dynamic>>[];
      if (dailyResp.statusCode == 200) {
        final j = jsonDecode(dailyResp.body) as Map<String, dynamic>;
        final times = (j['daily']?['time'] as List<dynamic>? ?? const []);
        final maxes = (j['daily']?['temperature_2m_max'] as List<dynamic>? ?? const []);
        final mins = (j['daily']?['temperature_2m_min'] as List<dynamic>? ?? const []);
        final codes = (j['daily']?['weather_code'] as List<dynamic>? ?? const []);
        final probs = (j['daily']?['precipitation_probability_max'] as List<dynamic>? ?? const []);
        final rains = (j['daily']?['rain_sum'] as List<dynamic>? ?? const []);
        final snows = (j['daily']?['snowfall_sum'] as List<dynamic>? ?? const []);
        final count = times.length < 7 ? times.length : 7;
        for (var i = 0; i < count; i++) {
          final rainMm = ((i < rains.length ? rains[i] : 0) as num?)?.toDouble() ?? 0;
          final snowMm = ((i < snows.length ? snows[i] : 0) as num?)?.toDouble() ?? 0;
          final prob = ((i < probs.length ? probs[i] : 0) as num?)?.round() ?? 0;
          daily.add({
            'date': i < times.length ? '${times[i]}' : '',
            'min': ((i < mins.length ? mins[i] : 0) as num?)?.round() ?? 0,
            'max': ((i < maxes.length ? maxes[i] : 0) as num?)?.round() ?? 0,
            'weather_code': ((i < codes.length ? codes[i] : 0) as num?)?.toInt() ?? 0,
            'description': _weatherCodeToText(((i < codes.length ? codes[i] : 0) as num?)?.toInt() ?? 0),
            'rain_mm': rainMm,
            'snow_mm': snowMm,
            'rain_percent': prob,
            'snow_percent': prob,
          });
        }
      }

      dynamic uv;
      if (uvResp.statusCode == 200) {
        final j = jsonDecode(uvResp.body) as Map<String, dynamic>;
        uv = j['now']?['uvi'];
      }

      Map<String, dynamic>? air;
      if (airResp.statusCode == 200) {
        final j = jsonDecode(airResp.body) as Map<String, dynamic>;
        final c = j['current'] as Map<String, dynamic>?;
        if (c != null) {
          air = {
            'aqi': c['us_aqi'] ?? c['european_aqi'],
            'components': {
              'pm10': c['pm10'],
              'pm2_5': c['pm2_5'],
              'carbon_monoxide': c['carbon_monoxide'],
              'nitrogen_dioxide': c['nitrogen_dioxide'],
              'sulphur_dioxide': c['sulphur_dioxide'],
              'ozone': c['ozone'],
            },
          };
        }
      }

      final timezone = timezoneOffsetSeconds;
      final sunrise = (weatherJson['sys']?['sunrise'] as num?)?.toInt();
      final sunset = (weatherJson['sys']?['sunset'] as num?)?.toInt();

      String? localTime(int? unix) {
        if (unix == null) return null;
        final dt = DateTime.fromMillisecondsSinceEpoch((unix + timezone) * 1000, isUtc: true);
        var hour = dt.hour % 12;
        if (hour == 0) hour = 12;
        final minute = dt.minute.toString().padLeft(2, '0');
        final period = dt.hour >= 12 ? 'PM' : 'AM';
        return '$hour:$minute $period';
      }

      final todayDaily = daily.isNotEmpty ? daily.first : null;
      final weather = <String, dynamic>{
        'temperature': ((weatherJson['main']?['temp'] as num?) ?? 0).round(),
        'feels_like': ((weatherJson['main']?['feels_like'] as num?) ?? 0).round(),
        'temp_min': todayDaily?['min'] ?? (((weatherJson['main']?['temp_min'] as num?) ?? 0).round()),
        'temp_max': todayDaily?['max'] ?? (((weatherJson['main']?['temp_max'] as num?) ?? 0).round()),
        'description': weatherJson['weather'] is List && (weatherJson['weather'] as List).isNotEmpty
            ? ((weatherJson['weather'] as List).first as Map<String, dynamic>)['description']
            : null,
        'humidity': weatherJson['main']?['humidity'],
        'wind_speed': ((((weatherJson['wind']?['speed'] as num?) ?? 0) * 3.6).round()),
        'wind_deg': ((weatherJson['wind']?['deg'] as num?)?.toDouble()),
        'rain_mm': ((weatherJson['rain']?['1h'] ?? weatherJson['rain']?['3h'] ?? 0) as num?)?.toDouble() ?? 0,
        'snow_mm': ((weatherJson['snow']?['1h'] ?? weatherJson['snow']?['3h'] ?? 0) as num?)?.toDouble() ?? 0,
        'rain_percent': todayDaily?['rain_percent'] ?? 0,
        'snow_percent': todayDaily?['snow_percent'] ?? 0,
        'visibility_km': (((weatherJson['visibility'] as num?) ?? 0) / 1000).toStringAsFixed(1),
        'timezone_offset': timezone,
        'sunrise': sunrise,
        'sunset': sunset,
        'sunrise_local': localTime(sunrise),
        'sunset_local': localTime(sunset),
        'city': weatherJson['name'] ?? result.label,
      };

      setState(() {
        _lastCoords = result;
        final resolvedLabel = (weather['city']?.toString().trim().isNotEmpty ?? false)
            ? weather['city'].toString()
            : result.label;
        _placeLabel = resolvedLabel;
        final saved = SearchResult(lat: result.lat, lon: result.lon, label: resolvedLabel);
        final exists = _savedLocations.any((l) => l.lat == saved.lat && l.lon == saved.lon);
        if (!exists) {
          _savedLocations.add(saved);
        }
        _current = weather;
        _hourly = hourly;
        _daily = daily;
        _sunEvents = sunEvents;
        _uv = uv;
        _air = air;
        _error = null;
      });
    } catch (e) {
      setState(() {
        _error = 'Weather service is currently unavailable: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  String _v(dynamic x, {String suffix = ''}) => x == null ? '-' : '$x$suffix';

  String _formatHourMinuteAmPm(DateTime dt) {
    var hour = dt.hour % 12;
    if (hour == 0) hour = 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  DateTime? _localDateTimeFromUnix(int? unix, int? timezoneOffsetSeconds) {
    if (unix == null || timezoneOffsetSeconds == null) return null;
    return DateTime.fromMillisecondsSinceEpoch((unix + timezoneOffsetSeconds) * 1000, isUtc: true);
  }

  int _dateTimeSortKey(DateTime dt) {
    return dt.year * 100000000 +
        dt.month * 1000000 +
        dt.day * 10000 +
        dt.hour * 100 +
        dt.minute;
  }

  int _dateKey(DateTime dt) {
    return dt.year * 10000 + dt.month * 100 + dt.day;
  }

  bool _isNightForHour({
    required DateTime hourTime,
    required List<dynamic> sunEvents,
    DateTime? fallbackSunrise,
    DateTime? fallbackSunset,
  }) {
    final dayKey = _dateKey(hourTime);
    int? sunriseKeyForDay;
    int? sunsetKeyForDay;

    for (final e in sunEvents) {
      if (e is! Map<String, dynamic>) continue;
      final label = '${e['label']}'.toLowerCase();
      final key = (e['sort_key'] as num?)?.toInt();
      if (key == null) continue;
      final eventDayKey = key ~/ 10000;
      if (eventDayKey != dayKey) continue;
      if (label == 'sunrise') sunriseKeyForDay = key;
      if (label == 'sunset') sunsetKeyForDay = key;
    }

    final hourKey = _dateTimeSortKey(hourTime);
    if (sunriseKeyForDay != null && sunsetKeyForDay != null) {
      return hourKey < sunriseKeyForDay || hourKey >= sunsetKeyForDay;
    }

    if (fallbackSunrise != null && fallbackSunset != null) {
      return hourTime.isBefore(fallbackSunrise) || !hourTime.isBefore(fallbackSunset);
    }

    return hourTime.hour >= 18 || hourTime.hour < 6;
  }

  ({String risk, String advice}) _uvInfo(dynamic uvRaw) {
    final uvVal = double.tryParse('$uvRaw');
    if (uvVal == null) return (risk: 'No data', advice: 'UV data is unavailable');
    if (uvVal <= 2) return (risk: 'Low', advice: 'Safe, minimal protection');
    if (uvVal <= 5) return (risk: 'Moderate', advice: 'Wear sunglasses, sunscreen');
    if (uvVal <= 7) return (risk: 'High', advice: 'Reduce time in sun');
    if (uvVal <= 10) return (risk: 'Very High', advice: 'Avoid sun exposure 10am-4pm');
    return (risk: 'Extreme', advice: 'Stay indoors if possible');
  }

  ({String risk, String advice}) _aqiInfo(dynamic aqiRaw) {
    final aqi = double.tryParse('$aqiRaw');
    if (aqi == null) return (risk: 'No data', advice: 'Air quality data unavailable');
    if (aqi <= 50) return (risk: 'Good', advice: 'Air quality is ideal for most individuals.');
    if (aqi <= 100) return (risk: 'Moderate', advice: 'Acceptable; sensitive people affected.');
    if (aqi <= 150) return (risk: 'Unhealthy SG', advice: 'Sensitive groups may feel effects.');
    if (aqi <= 200) return (risk: 'Unhealthy', advice: 'Everyone may begin to feel effects.');
    return (risk: 'Very Unhealthy', advice: 'Health alert for everyone.');
  }

  Future<void> _openSearchPage(List<Color> gradientColors) async {
    final result = await Navigator.of(context).push<SearchResult>(
      MaterialPageRoute(builder: (_) => FindLocationPage(gradientColors: gradientColors)),
    );
    if (result != null) {
      await _fetchWeatherByCoords(result);
    }
  }

  Future<void> _openSavedLocationsMenu(List<Color> gradientColors) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: gradientColors,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0x30FFFFFF)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: const [
                  Icon(Icons.menu_rounded, color: Colors.white, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'Saved Locations',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ..._savedLocations.map((loc) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: const Color(0x1CFFFFFF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x2AFFFFFF)),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.location_on_rounded, color: Color(0xFFDCE8FF)),
                    title: Text(loc.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _fetchWeatherByCoords(loc);
                    },
                  ),
                );
              }),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0x2E8DB6FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x3FFFFFFF)),
                ),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.add_location_alt_rounded, color: Colors.white),
                  title: const Text('Add other place', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await _openSearchPage(gradientColors);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _conditionsPageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    final uvInfo = _uvInfo(_uv);
    final uvValue = double.tryParse('$_uv');
    final aqiInfo = _aqiInfo(_air?['aqi']);
    final windDeg = (current?['wind_deg'] as num?)?.toDouble();
    final temp = _v(current?['temperature']);
    final hi = _v(current?['temp_max'], suffix: '°');
    final lo = _v(current?['temp_min'], suffix: '°');
    final weatherMode = '${current?['description'] ?? ''}';
    final timezoneOffsetSeconds = (current?['timezone_offset'] as num?)?.toInt();
    final sunriseDt = _localDateTimeFromUnix((current?['sunrise'] as num?)?.toInt(), timezoneOffsetSeconds);
    final sunsetDt = _localDateTimeFromUnix((current?['sunset'] as num?)?.toInt(), timezoneOffsetSeconds);
    final bgColors = _backgroundGradientForWeather(
      weatherMode,
      timezoneOffsetSeconds: timezoneOffsetSeconds,
      sunriseUnix: (current?['sunrise'] as num?)?.toInt(),
      sunsetUnix: (current?['sunset'] as num?)?.toInt(),
    );
    final compactHeaderVisible = _scrollOffset > 120;
    final conditionSlides = <String>[
      'Expect ${_v(current?['description'])}.',
      'Wind speed ${_v(current?['wind_speed'])} km/h.',
      'Humidity ${_v(current?['humidity'])}% and feels like ${_v(current?['feels_like'])}°.',
      'Visibility ${_v(current?['visibility_km'])} km.',
    ];
    final nextSixHourWetWeather = _hourly
        .take(6)
        .whereType<Map<String, dynamic>>()
        .where((h) {
          final rain = (h['rain_mm'] as num?)?.toDouble() ?? 0;
          final snow = (h['snow_mm'] as num?)?.toDouble() ?? 0;
          return rain > 0 || snow > 0;
        })
        .toList();
    final fallbackSunriseLocal = current?['sunrise_local']?.toString();
    final fallbackSunsetLocal = current?['sunset_local']?.toString();

    final hourlyWindow = _hourly.take(24).whereType<Map<String, dynamic>>().toList();
    final firstHourlyTime = hourlyWindow.isEmpty ? null : DateTime.tryParse('${hourlyWindow.first['time']}');
    final lastHourlyTime = hourlyWindow.isEmpty ? null : DateTime.tryParse('${hourlyWindow.last['time']}');
    final firstKey = firstHourlyTime == null ? null : _dateTimeSortKey(firstHourlyTime);
    final lastKey = lastHourlyTime == null ? null : _dateTimeSortKey(lastHourlyTime);

    final allSunEvents = _sunEvents.whereType<Map<String, dynamic>>().toList()
      ..sort((a, b) => ((a['sort_key'] as num?)?.toInt() ?? 0).compareTo((b['sort_key'] as num?)?.toInt() ?? 0));

    Map<String, dynamic>? pickEventByLabel(String label) {
      final candidates = allSunEvents.where((e) => '${e['label']}'.toLowerCase() == label.toLowerCase()).toList();
      if (candidates.isEmpty) return null;

      if (firstKey != null && lastKey != null) {
        for (final e in candidates) {
          final k = (e['sort_key'] as num?)?.toInt();
          if (k != null && k >= firstKey && k <= lastKey) return e;
        }
      }

      if (firstKey == null || lastKey == null) return candidates.first;
      final mid = (firstKey + lastKey) ~/ 2;
      candidates.sort((a, b) {
        final ak = (a['sort_key'] as num?)?.toInt() ?? 0;
        final bk = (b['sort_key'] as num?)?.toInt() ?? 0;
        return (ak - mid).abs().compareTo((bk - mid).abs());
      });
      return candidates.first;
    }

    final timelineEvents = <Map<String, dynamic>>[];
    final pickedSunrise = pickEventByLabel('Sunrise');
    final pickedSunset = pickEventByLabel('Sunset');
    if (pickedSunrise != null) timelineEvents.add(pickedSunrise);
    if (pickedSunset != null) timelineEvents.add(pickedSunset);
    timelineEvents
      ..sort((a, b) => ((a['sort_key'] as num?)?.toInt() ?? 0).compareTo((b['sort_key'] as num?)?.toInt() ?? 0));

    final sunriseLocal = (timelineEvents.cast<Map<String, dynamic>?>().firstWhere(
              (e) => '${e?['label']}'.toLowerCase() == 'sunrise',
              orElse: () => null,
            )?['time'])
            ?.toString() ??
        fallbackSunriseLocal;
    final sunsetLocal = (timelineEvents.cast<Map<String, dynamic>?>().firstWhere(
              (e) => '${e?['label']}'.toLowerCase() == 'sunset',
              orElse: () => null,
            )?['time'])
            ?.toString() ??
        fallbackSunsetLocal;

    final hourlyTimeline = <Map<String, dynamic>>[];
    var eventIndex = 0;
    for (final item in hourlyWindow) {
      final itemTime = DateTime.tryParse('${item['time']}');
      final itemKey = itemTime == null ? null : _dateTimeSortKey(itemTime);

      while (eventIndex < timelineEvents.length) {
        final event = timelineEvents[eventIndex];
        final eventKey = (event['sort_key'] as num?)?.toInt();
        if (itemKey == null || eventKey == null || eventKey > itemKey) break;
        hourlyTimeline.add({
          '_type': 'event',
          'label': event['label'] ?? 'Event',
          'time': event['time'] ?? '-',
          'icon': event['icon'] ?? Icons.schedule,
        });
        eventIndex++;
      }

      hourlyTimeline.add({
        '_type': 'hour',
        ...item,
      });
    }

    while (eventIndex < timelineEvents.length) {
      final event = timelineEvents[eventIndex];
      hourlyTimeline.add({
        '_type': 'event',
        'label': event['label'] ?? 'Event',
        'time': event['time'] ?? '-',
        'icon': event['icon'] ?? Icons.schedule,
      });
      eventIndex++;
    }

    return Scaffold(
      body: Stack(
        children: [
          Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: bgColors,
          ),
        ),
        child: SafeArea(
          child: current == null && _loading
              ? const Center(child: CircularProgressIndicator(color: Colors.white))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 390),
                    child: ListView(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 24, 16, 26),
                      children: [
                        SizedBox(
                          height: 40,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: 36,
                                  child: IconButton(
                                    onPressed: () => _openSavedLocationsMenu(bgColors),
                                    icon: const Icon(Icons.menu_rounded, color: Colors.white),
                                  ),
                                ),
                              ),
                              Text(
                                _placeLabel,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 23,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$temp°',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 84,
                            height: 0.95,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _v(current?['description']),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFE7EEF9),
                            fontSize: 33,
                            fontWeight: FontWeight.w500,
                            height: 0.95,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _chip('H:$hi'),
                            const SizedBox(width: 14),
                            _chip('L:$lo'),
                          ],
                        ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: const TextStyle(color: Color(0xFFFF8E8E))),
                    ],
                        const SizedBox(height: 26),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: _glassDecoration(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sectionTitle('CONDITIONS'),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 58,
                                child: PageView.builder(
                                  controller: _conditionsPageController,
                                  itemCount: conditionSlides.length,
                                  onPageChanged: (index) {
                                    if (_conditionsPageIndex != index) {
                                      setState(() {
                                        _conditionsPageIndex = index;
                                      });
                                    }
                                  },
                                  itemBuilder: (_, i) {
                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        conditionSlides[i],
                                        style: const TextStyle(
                                          color: Color(0xFFD3DEF2),
                                          height: 1.35,
                                          fontSize: 15,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: List.generate(conditionSlides.length, (i) {
                                  final active = i == _conditionsPageIndex;
                                  return AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    margin: const EdgeInsets.only(right: 6),
                                    width: active ? 16 : 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: active ? const Color(0xFFDCE9FF) : const Color(0x66DCE9FF),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  );
                                }),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: _glassDecoration(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sectionTitle('HOURLY FORECAST'),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 152,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: hourlyTimeline.length,
                                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                                  itemBuilder: (_, i) {
                                    final item = hourlyTimeline[i];
                                    if (item['_type'] == 'event') {
                                      return _hourEventTile(item);
                                    }
                                    final itemTime = DateTime.tryParse('${item['time']}');
                                    final showMoon = itemTime != null
                                        ? _isNightForHour(
                                            hourTime: itemTime,
                                            sunEvents: _sunEvents,
                                            fallbackSunrise: sunriseDt,
                                            fallbackSunset: sunsetDt,
                                          )
                                        : false;
                                    return _hourTile(item, i == 0, forceMoonForClear: showMoon);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (nextSixHourWetWeather.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          _sectionTitle('NEXT 6 HOURS PRECIPITATION'),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 104,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: nextSixHourWetWeather.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 10),
                              itemBuilder: (_, i) => _nextSixHourPrecipTile(nextSixHourWetWeather[i]),
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: _glassDecoration(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sectionTitle('7-DAY FORECAST'),
                              const SizedBox(height: 10),
                              ..._daily.take(7).map((d) => _dailyRow(d as Map<String, dynamic>)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        IntrinsicHeight(
                          child: Row(
                            children: [
                              Expanded(
                                child: _smallStatCard(
                                  title: 'UV INDEX',
                                  value: _v(_uv),
                                  subtitle: uvInfo.risk,
                                  footer: uvInfo.advice,
                                  extra: _uvScaleBar(uvValue),
                                  icon: Icons.wb_sunny_outlined,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _smallStatCard(
                                  title: 'AIR QUALITY',
                                  value: _v(_air?['aqi']),
                                  subtitle: aqiInfo.risk,
                                  footer: aqiInfo.advice,
                                  subtitleColor: const Color(0xFF6BE18A),
                                  icon: Icons.air,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        IntrinsicHeight(
                          child: Row(
                            children: [
                            Expanded(
                              child: _windCard(
                                speed: _v(current?['wind_speed']),
                                windDeg: windDeg,
                              ),
                            ),
                              const SizedBox(width: 12),
                              Expanded(
                              child: _smallStatCard(
                                title: 'SUNSET',
                                value: _v(current?['sunset_local']),
                                subtitle: '',
                                footer: 'Sunrise ${_v(current?['sunrise_local'])}',
                                icon: Icons.nightlight_round,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        IntrinsicHeight(
                          child: Row(
                            children: [
                              Expanded(
                                child: _smallStatCard(
                                  title: 'HUMIDITY',
                                  value: '${_v(current?['humidity'])}%',
                                  subtitle: '',
                                  footer: 'Dew point ${_v(current?['feels_like'])}°',
                                  icon: Icons.water_drop_outlined,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _smallStatCard(
                                  title: 'VISIBILITY',
                                  value: _v(current?['visibility_km']),
                                  subtitle: 'km',
                                  footer: '',
                                  icon: Icons.visibility_outlined,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: Text(
                            'Designed by Muneer Hadi',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
        ),
          ),
          Positioned(
            top: 0,
            left: 12,
            right: 12,
            child: SafeArea(
              bottom: false,
              child: IgnorePointer(
                ignoring: !compactHeaderVisible,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 220),
                  opacity: compactHeaderVisible ? 1 : 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: _glassDecoration(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _placeLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$temp° | ${_v(current?['description'])}',
                          style: const TextStyle(
                            color: Color(0xFFE7EEF9),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFFD2E1FF),
        fontWeight: FontWeight.w700,
        fontSize: 17,
        letterSpacing: 0.2,
      ),
    );
  }

  BoxDecoration _glassDecoration() {
    return BoxDecoration(
      color: const Color(0x1AFFFFFF),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0x2AFFFFFF)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x20000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(color: Color(0xFF9CAECE), letterSpacing: 0.9, fontSize: 12, fontWeight: FontWeight.w700),
    );
  }

  Widget _hourTile(Map<String, dynamic> h, bool now, {bool forceMoonForClear = false}) {
    final dt = DateTime.tryParse('${h['time']}');
    final hour = dt == null ? '--:--' : '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final rainPercent = (h['rain_percent'] ?? 0);
    final weatherCode = (h['weather_code'] as num?)?.toInt();
    final desc = '${h['description'] ?? ''}'.toLowerCase();
    final isClearLike = weatherCode == 0 ||
        weatherCode == 1 ||
        desc.contains('clear') ||
        desc.contains('sunny') ||
        desc.contains('fair');
    final icon = (forceMoonForClear && isClearLike)
        ? Icons.nightlight_round
        : _weatherIcon(h['description'], weatherCode: weatherCode);
    final iconColor = _weatherIconColor(h['description']);
    return Container(
      width: 76,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            now ? 'Now' : hour,
            style: TextStyle(
              color: now ? Colors.white : const Color(0xFFE2ECFF),
              fontSize: 13,
              fontWeight: now ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Icon(
            icon,
            size: 24,
            color: iconColor,
          ),
          const SizedBox(height: 10),
          Text(
            '${_v(h['temp'])}°',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 2,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: const Color(0x88DDE8FB),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_v(rainPercent)}%',
            style: TextStyle(
              color: (rainPercent is num && rainPercent > 0)
                  ? const Color(0xFF58D6FF)
                  : const Color(0xFF9DB0D4),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _hourEventTile(Map<String, dynamic> event) {
    final icon = event['icon'] as IconData? ?? Icons.schedule;
    final label = event['label']?.toString() ?? 'Event';
    final time = event['time']?.toString() ?? '--';
    final iconColor = label.toLowerCase().contains('sunrise')
        ? const Color(0xFFEBD98B)
        : const Color(0xFFC7D5F3);

    return Container(
      width: 84,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            time,
            style: const TextStyle(
              color: Color(0xFFE2ECFF),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Icon(icon, color: iconColor, size: 24),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 2,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: const Color(0x88DDE8FB),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            ' ',
            style: TextStyle(
              color: Color(0xFF9DB0D4),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _nextSixHourPrecipTile(Map<String, dynamic> h) {
    final dt = DateTime.tryParse('${h['time']}');
    final hour = dt == null ? '--:--' : '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final rainMm = (h['rain_mm'] as num?)?.toDouble() ?? 0;
    final snowMm = (h['snow_mm'] as num?)?.toDouble() ?? 0;
    final chance = ((h['rain_percent'] ?? h['snow_percent'] ?? 0) as num?)?.round() ?? 0;
    final isSnow = snowMm > rainMm;
    final typeLabel = isSnow ? 'Snow' : 'Rain';
    final typeIcon = isSnow ? Icons.ac_unit : Icons.grain;
    final typeColor = isSnow ? const Color(0xFFBDE8FF) : const Color(0xFF4ECFFF);

    return Container(
      width: 88,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            hour,
            style: const TextStyle(
              color: Color(0xFFAFC1E6),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Icon(typeIcon, size: 18, color: typeColor),
          const SizedBox(height: 4),
          Text(
            typeLabel,
            style: TextStyle(
              color: typeColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$chance%',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dailyRow(Map<String, dynamic> d) {
    final dt = DateTime.tryParse('${d['date']}');
    final day = dt == null ? '-' : ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][dt.weekday - 1];
    final min = double.tryParse('${d['min']}') ?? 0;
    final max = double.tryParse('${d['max']}') ?? 0;
    final spread = (max - min).abs().clamp(1, 40);
    final widthFactor = ((spread / 40).toDouble() * 0.92).clamp(0.12, 1.0);

    final rainPercent = d['rain_percent'] ?? 0;
    final desc = '${d['description'] ?? ''}'.toLowerCase();
    final weatherCode = (d['weather_code'] as num?)?.toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: [
          SizedBox(width: 52, child: Text(day, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600))),
          Icon(_weatherIcon(desc, weatherCode: weatherCode), color: _weatherIconColor(desc), size: 21),
          const SizedBox(width: 6),
          SizedBox(
            width: 44,
            child: Text(
              '$rainPercent%',
              style: const TextStyle(
                color: Color(0xFF5CD5FF),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(width: 38, child: Text('${_v(d['min'])}°', style: const TextStyle(color: Color(0xFFC9D6EF), fontSize: 15, fontWeight: FontWeight.w600))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                children: [
                  Container(
                    height: 6,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0x1A6FB4FF), Color(0x1AFFFFFF)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0x20FFFFFF)),
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: widthFactor,
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [Color(0xFF61B6FF), Color(0xFFEFB36A), Color(0xFFFF6D6D)],
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x665EB8FF),
                            blurRadius: 8,
                            spreadRadius: 0.2,
                          ),
                        ],
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 38,
            child: Text(
              '${_v(d['max'])}°',
              textAlign: TextAlign.right,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  IconData _weatherIcon(dynamic descriptionRaw, {int? weatherCode}) {
    final description = '${descriptionRaw ?? ''}'.toLowerCase();

    // Prefer direct Open-Meteo weather codes when available.
    if (weatherCode != null) {
      if (weatherCode == 0) return Icons.light_mode;
      if (weatherCode == 1) return Icons.wb_sunny;
      if (weatherCode == 2) return Icons.cloud_queue;
      if (weatherCode == 3) return Icons.cloud;
      if (weatherCode == 45 || weatherCode == 48) return Icons.blur_on;
      if (weatherCode == 51 || weatherCode == 53 || weatherCode == 55) return Icons.cloudy_snowing;
      if (weatherCode == 56 || weatherCode == 57) return Icons.water_drop;
      if (weatherCode == 61 || weatherCode == 63 || weatherCode == 65) return Icons.cloudy_snowing;
      if (weatherCode == 66 || weatherCode == 67) return Icons.water_drop;
      if (weatherCode == 71 || weatherCode == 73 || weatherCode == 75 || weatherCode == 77) return Icons.ac_unit;
      if (weatherCode == 80 || weatherCode == 81 || weatherCode == 82) return Icons.cloudy_snowing;
      if (weatherCode == 85 || weatherCode == 86) return Icons.ac_unit;
      if (weatherCode == 95 || weatherCode == 96 || weatherCode == 99) return Icons.thunderstorm;
    }
    // Special / rare conditions
    if (description.contains('tornado')) return Icons.cyclone;
    if (description.contains('volcanic ash')) return Icons.warning_amber_rounded;
    if (description.contains('sandstorm') || description.contains('dust storm')) {
      return Icons.air;
    }
    if (description.contains('heatwave')) return Icons.local_fire_department;
    if (description.contains('cold wave')) return Icons.severe_cold;

    // Storms and extreme rain/wind
    if (description.contains('hurricane') || description.contains('cyclone') || description.contains('typhoon')) {
      return Icons.cyclone;
    }
    if (description.contains('thunder') || description.contains('lightning') || description.contains('hailstorm')) {
      return Icons.electric_bolt;
    }
    if (description.contains('rainstorm') || description.contains('storm')) {
      return Icons.thunderstorm;
    }

    // Snow and ice
    if (description.contains('blizzard')) return Icons.ac_unit;
    if (description.contains('ice storm')) return Icons.severe_cold;
    if (description.contains('freezing rain') || description.contains('sleet')) {
      return Icons.water_drop;
    }
    if (description.contains('snow')) return Icons.ac_unit;

    // Rain and wet conditions
    if (description.contains('drizzle')) return Icons.cloudy_snowing;
    if (description.contains('showers') || description.contains('shower')) {
      return Icons.cloudy_snowing;
    }
    if (description.contains('rain')) return Icons.cloudy_snowing;

    // Visibility conditions
    if (description.contains('fog') ||
        description.contains('mist') ||
        description.contains('haze') ||
        description.contains('smog') ||
        description.contains('dusty')) {
      return Icons.blur_on;
    }

    // Wind conditions
    if (description.contains('windy') ||
        description.contains('breezy') ||
        description.contains('gust') ||
        description.contains('gale')) {
      return Icons.air;
    }

    // Cloud conditions
    if (description.contains('overcast')) return Icons.cloud_queue;
    if (description.contains('cloud')) return Icons.filter_drama;

    // Temperature-based labels
    if (description.contains('hot') || description.contains('warm')) {
      return Icons.thermostat;
    }
    if (description.contains('cool') || description.contains('cold') || description.contains('freezing')) {
      return Icons.severe_cold;
    }

    // Clear / sunny
    if (description.contains('partly cloudy') || description.contains('mostly sunny')) {
      return Icons.cloud_queue;
    }
    if (description.contains('fair weather')) return Icons.light_mode;
    if (description.contains('clear') || description.contains('sunny') || description.contains('sun')) {
      return Icons.light_mode;
    }

    return Icons.filter_drama;
  }

  Color _weatherIconColor(dynamic descriptionRaw) {
    final description = '${descriptionRaw ?? ''}'.toLowerCase();
    if (description.contains('tornado') ||
        description.contains('hurricane') ||
        description.contains('cyclone') ||
        description.contains('typhoon')) {
      return const Color(0xFFFF9D4D);
    }
    if (description.contains('thunder') || description.contains('lightning') || description.contains('storm')) {
      return const Color(0xFFFFD166);
    }
    if (description.contains('snow') ||
        description.contains('blizzard') ||
        description.contains('freezing') ||
        description.contains('ice')) {
      return const Color(0xFFBDE8FF);
    }
    if (description.contains('rain') ||
        description.contains('drizzle') ||
        description.contains('showers') ||
        description.contains('sleet')) {
      return const Color(0xFF4ECFFF);
    }
    if (description.contains('fog') ||
        description.contains('mist') ||
        description.contains('haze') ||
        description.contains('smog') ||
        description.contains('dusty')) {
      return const Color(0xFFBFCADF);
    }
    if (description.contains('windy') ||
        description.contains('breezy') ||
        description.contains('gust') ||
        description.contains('gale')) {
      return const Color(0xFFA6C8FF);
    }
    if (description.contains('hot') ||
        description.contains('heatwave') ||
        description.contains('warm')) {
      return const Color(0xFFFFB36B);
    }
    if (description.contains('cold') || description.contains('cool')) {
      return const Color(0xFF9FD1FF);
    }
    if (description.contains('clear') || description.contains('sun')) {
      return const Color(0xFFEBD98B);
    }
    return const Color(0xFFC6D6F4);
  }

  Widget _smallStatCard({
    required String title,
    required String value,
    required String subtitle,
    required String footer,
    Color subtitleColor = const Color(0xFFEAF2FF),
    Widget? extra,
    IconData? icon,
    Widget? iconWidget,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: const Color(0xFF9FB2D4)),
                const SizedBox(width: 5),
              ],
              Text(title, style: const TextStyle(color: Color(0xFF9FB2D4), fontSize: 11, fontWeight: FontWeight.w700)),
              if (iconWidget != null) ...[
                const Spacer(),
                iconWidget,
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w700, height: 0.95)),
          const SizedBox(height: 4),
          if (subtitle.isNotEmpty)
            Text(subtitle, style: TextStyle(color: subtitleColor, fontSize: 22, fontWeight: FontWeight.w600)),
          if (extra != null) ...[
            const SizedBox(height: 8),
            extra,
          ],
          if (footer.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              footer,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF9FB2D4), fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  Widget _uvScaleBar(double? uv) {
    final clamped = (uv ?? 0).clamp(0, 11).toDouble();
    final position = clamped / 11;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 8,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                Color(0xFF6BE18A), // low
                Color(0xFFF4D35E), // moderate
                Color(0xFFFF9F43), // high
                Color(0xFFFF5C5C), // very high
                Color(0xFFB16EFF), // extreme
              ],
            ),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Stack(
            children: [
              Align(
                alignment: Alignment(-1 + (position * 2), 0),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xAA0E1C36), width: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _windCard({
    required String speed,
    required double? windDeg,
  }) {
    // OpenWeather wind degrees are meteorological bearings:
    // 0=N, 90=E, 180=S, 270=W indicate where wind comes from.
    // We rotate arrow to show travel direction (towards), so +180.
    final angle = (((windDeg ?? 0) + 180) % 360) * (math.pi / 180);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.waves, size: 14, color: Color(0xFF9FB2D4)),
              SizedBox(width: 5),
              Text(
                'WIND',
                style: TextStyle(color: Color(0xFF9FB2D4), fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Center(
              child: SizedBox(
                width: 132,
                height: 132,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
          // Compass ticks ring
          ...List.generate(72, (i) {
            final isMajor = i % 9 == 0;
            return Transform.rotate(
              angle: (i * 360 / 72) * (math.pi / 180),
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  margin: const EdgeInsets.only(top: 7),
                  width: 1.2,
                  height: isMajor ? 8 : 5,
                  decoration: BoxDecoration(
                    color: isMajor ? const Color(0x59FFFFFF) : const Color(0x2EFFFFFF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            );
          }),
          // Cardinal labels
          const Positioned(top: 16, child: Text('N', style: TextStyle(color: Color(0xFFDCE8FC), fontSize: 13, fontWeight: FontWeight.w600))),
          const Positioned(bottom: 16, child: Text('S', style: TextStyle(color: Color(0xFFDCE8FC), fontSize: 13, fontWeight: FontWeight.w600))),
          const Positioned(left: 14, child: Text('W', style: TextStyle(color: Color(0xFFDCE8FC), fontSize: 13, fontWeight: FontWeight.w600))),
          const Positioned(right: 14, child: Text('E', style: TextStyle(color: Color(0xFFDCE8FC), fontSize: 13, fontWeight: FontWeight.w600))),
          // Center speed
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                speed,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  height: 0.95,
                ),
              ),
              const Text(
                'km/h',
                style: TextStyle(
                  color: Color(0xFFD5E4FB),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          // Dual direction markers (rotating together)
          Transform.rotate(
            angle: angle,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Top marker (dot + stem)
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Container(
                          width: 2.5,
                          height: 17,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Bottom arrow marker
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Transform.rotate(
                      angle: math.pi,
                      child: const Icon(
                        Icons.navigation_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _sunTravelProgress({
    required int? timezoneOffsetSeconds,
    required int? sunriseUnix,
    required int? sunsetUnix,
  }) {
    if (timezoneOffsetSeconds == null || sunriseUnix == null || sunsetUnix == null || sunsetUnix <= sunriseUnix) {
      return 0.5;
    }
    final nowLocalUnix = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + timezoneOffsetSeconds;
    final progress = (nowLocalUnix - sunriseUnix) / (sunsetUnix - sunriseUnix);
    return progress.clamp(0.0, 1.0);
  }

  Widget _sunCard({
    required String sunsetText,
    required String sunriseText,
    required int? timezoneOffsetSeconds,
    required int? sunriseUnix,
    required int? sunsetUnix,
  }) {
    final progress = _sunTravelProgress(
      timezoneOffsetSeconds: timezoneOffsetSeconds,
      sunriseUnix: sunriseUnix,
      sunsetUnix: sunsetUnix,
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.wb_twilight_outlined, size: 14, color: Color(0xFF9FB2D4)),
              SizedBox(width: 5),
              Text(
                'SUNSET',
                style: TextStyle(color: Color(0xFF9FB2D4), fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            sunsetText.replaceAll(' ', ''),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 52,
              fontWeight: FontWeight.w700,
              height: 0.95,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 64,
            width: double.infinity,
            child: CustomPaint(
              painter: _SunArcPainter(progress: progress),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Sunrise: $sunriseText',
            style: const TextStyle(
              color: Color(0xFFD6E3F8),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  String _conditionsText(Map<String, dynamic>? c) {
    if (c == null) return '-';
    return 'Expect ${_v(c['description'])}.\n'
        'Wind speed ${_v(c['wind_speed'])} km/h and humidity ${_v(c['humidity'])}%.';
  }

  List<Color> _backgroundGradientForWeather(
    String descriptionRaw, {
    int? timezoneOffsetSeconds,
    int? sunriseUnix,
    int? sunsetUnix,
  }) {
    final description = descriptionRaw.toLowerCase();
    final phase = _skyPhaseNow(
      timezoneOffsetSeconds: timezoneOffsetSeconds,
      sunriseUnix: sunriseUnix,
      sunsetUnix: sunsetUnix,
    );

    if (description.contains('thunder') ||
        description.contains('storm') ||
        description.contains('lightning') ||
        description.contains('hurricane') ||
        description.contains('cyclone') ||
        description.contains('typhoon')) {
      if (phase == _SkyPhase.night) {
        return const [Color(0xFF1F2339), Color(0xFF12172A), Color(0xFF080C18)];
      }
      return const [Color(0xFF3A486A), Color(0xFF26324F), Color(0xFF141D33)];
    }

    if (description.contains('snow') ||
        description.contains('blizzard') ||
        description.contains('ice') ||
        description.contains('freezing')) {
      if (phase == _SkyPhase.night) {
        return const [Color(0xFF526684), Color(0xFF374863), Color(0xFF242F45)];
      }
      if (phase == _SkyPhase.sunset) {
        return const [Color(0xFF8393AA), Color(0xFF61728A), Color(0xFF44546F)];
      }
      return const [Color(0xFF7F9EC2), Color(0xFF5B7CA1), Color(0xFF3B5472)];
    }

    if (description.contains('rain') ||
        description.contains('drizzle') ||
        description.contains('shower')) {
      if (phase == _SkyPhase.night) {
        return const [Color(0xFF2A3F5D), Color(0xFF1A2A43), Color(0xFF0D1729)];
      }
      if (phase == _SkyPhase.sunset) {
        return const [Color(0xFF4F6280), Color(0xFF344968), Color(0xFF1F314C)];
      }
      return const [Color(0xFF3E6998), Color(0xFF2A5078), Color(0xFF183656)];
    }

    if (description.contains('fog') ||
        description.contains('mist') ||
        description.contains('haze') ||
        description.contains('smog') ||
        description.contains('overcast') ||
        description.contains('cloud')) {
      if (phase == _SkyPhase.night) {
        return const [Color(0xFF4B5567), Color(0xFF353D4D), Color(0xFF232A37)];
      }
      if (phase == _SkyPhase.sunset) {
        return const [Color(0xFF747282), Color(0xFF575666), Color(0xFF3C3D4D)];
      }
      return const [Color(0xFF6E829B), Color(0xFF4E6075), Color(0xFF354256)];
    }

    if (description.contains('clear') ||
        description.contains('sunny') ||
        description.contains('sun') ||
        description.contains('fair')) {
      if (phase == _SkyPhase.night) {
        return const [Color(0xFF1B2C4A), Color(0xFF13203A), Color(0xFF0B162C)];
      }
      if (phase == _SkyPhase.sunset) {
        return const [Color(0xFFC6866E), Color(0xFF9E6680), Color(0xFF5A548D)];
      }
      return const [Color(0xFF4F8BCB), Color(0xFF3369AE), Color(0xFF1E4D8A)];
    }

    if (phase == _SkyPhase.night) {
      return const [Color(0xFF1A2845), Color(0xFF0B1635), Color(0xFF05102A)];
    }
    if (phase == _SkyPhase.sunset) {
      return const [Color(0xFF9A727D), Color(0xFF614D79), Color(0xFF2A3D63)];
    }
    return const [Color(0xFF3F71AF), Color(0xFF294F8E), Color(0xFF163864)];
  }

  _SkyPhase _skyPhaseNow({
    int? timezoneOffsetSeconds,
    int? sunriseUnix,
    int? sunsetUnix,
  }) {
    if (timezoneOffsetSeconds == null) return _SkyPhase.day;

    final nowLocal = DateTime.now().toUtc().add(Duration(seconds: timezoneOffsetSeconds));
    if (sunriseUnix == null || sunsetUnix == null) {
      final h = nowLocal.hour;
      if (h >= 18 || h < 6) return _SkyPhase.night;
      if ((h >= 6 && h < 8) || (h >= 16 && h < 18)) return _SkyPhase.sunset;
      return _SkyPhase.day;
    }

    final sunriseLocal = DateTime.fromMillisecondsSinceEpoch(
      (sunriseUnix + timezoneOffsetSeconds) * 1000,
      isUtc: true,
    );
    final sunsetLocal = DateTime.fromMillisecondsSinceEpoch(
      (sunsetUnix + timezoneOffsetSeconds) * 1000,
      isUtc: true,
    );

    final sunriseSoftStart = sunriseLocal.subtract(const Duration(minutes: 45));
    final sunriseSoftEnd = sunriseLocal.add(const Duration(minutes: 75));
    final sunsetSoftStart = sunsetLocal.subtract(const Duration(minutes: 75));
    final sunsetSoftEnd = sunsetLocal.add(const Duration(minutes: 45));

    if (nowLocal.isAfter(sunriseSoftStart) && nowLocal.isBefore(sunriseSoftEnd)) {
      return _SkyPhase.sunset;
    }
    if (nowLocal.isAfter(sunsetSoftStart) && nowLocal.isBefore(sunsetSoftEnd)) {
      return _SkyPhase.sunset;
    }
    if (nowLocal.isAfter(sunriseLocal) && nowLocal.isBefore(sunsetLocal)) {
      return _SkyPhase.day;
    }
    return _SkyPhase.night;
  }
}

enum _SkyPhase { day, sunset, night }

class _SunArcPainter extends CustomPainter {
  _SunArcPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final baseY = size.height * 0.68;
    final left = 0.0;
    final right = size.width;
    final peakX = size.width * 0.5;
    final peakY = size.height * 0.16;

    final path = Path()
      ..moveTo(left, baseY)
      ..quadraticBezierTo(peakX, peakY, right, baseY);

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0x669EB3D4);
    canvas.drawPath(path, trackPaint);

    final horizonPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x80D9E6FF);
    canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY), horizonPaint);

    final metrics = path.computeMetrics();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final tangent = metric.getTangentForOffset(metric.length * progress.clamp(0.0, 1.0));
    if (tangent == null) return;
    final sunCenter = tangent.position;

    final glow = Paint()
      ..color = const Color(0x80FFFFFF)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawCircle(sunCenter, 10, glow);

    final sun = Paint()..color = Colors.white;
    canvas.drawCircle(sunCenter, 5.2, sun);
  }

  @override
  bool shouldRepaint(covariant _SunArcPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

class FindLocationPage extends StatefulWidget {
  const FindLocationPage({
    super.key,
    required this.gradientColors,
  });

  final List<Color> gradientColors;

  @override
  State<FindLocationPage> createState() => _FindLocationPageState();
}

class _FindLocationPageState extends State<FindLocationPage> {
  final _cityController = TextEditingController();
  String? _error;
  bool _loading = false;
  bool _loadingSuggestions = false;
  List<SearchResult> _suggestions = <SearchResult>[];
  Timer? _debounce;
  int _suggestionRequestId = 0;

  Future<List<SearchResult>> _searchCities(String city, {int count = 8}) async {
    final uri = Uri.parse(
      'https://geocoding-api.open-meteo.com/v1/search?name=$city&count=$count&language=en&format=json',
    );
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return <SearchResult>[];
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final list = body['results'] as List<dynamic>?;
    if (list == null || list.isEmpty) return <SearchResult>[];
    return list.map((e) {
      final item = e as Map<String, dynamic>;
      final name = item['name']?.toString() ?? city;
      final admin = item['admin1']?.toString() ?? '';
      final country = item['country']?.toString() ?? '';
      final parts = <String>[name, if (admin.isNotEmpty) admin, if (country.isNotEmpty) country];
      final label = parts.join(', ');
      return SearchResult(
        lat: '${item['latitude']}',
        lon: '${item['longitude']}',
        label: label,
      );
    }).toList();
  }

  Future<SearchResult?> _resolveCity(String city) async {
    final results = await _searchCities(city, count: 1);
    return results.isNotEmpty ? results.first : null;
  }

  void _onQueryChanged() {
    final query = _cityController.text.trim();
    _debounce?.cancel();

    if (query.length < 2) {
      setState(() {
        _suggestions = <SearchResult>[];
        _loadingSuggestions = false;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 320), () async {
      final requestId = ++_suggestionRequestId;
      setState(() {
        _loadingSuggestions = true;
      });
      try {
        final results = await _searchCities(query, count: 8);
        if (!mounted || requestId != _suggestionRequestId) return;
        setState(() {
          _suggestions = results;
          _loadingSuggestions = false;
        });
      } catch (_) {
        if (!mounted || requestId != _suggestionRequestId) return;
        setState(() {
          _loadingSuggestions = false;
        });
      }
    });
  }

  Future<void> _locate() async {
    final city = _cityController.text.trim();

    setState(() {
      _error = null;
      _loading = true;
    });

    try {
      if (city.isEmpty) {
        setState(() {
          _error = 'Enter a city name.';
        });
        return;
      }

      final resolved = await _resolveCity(city);
      if (!mounted) return;
      if (resolved != null) {
        Navigator.of(context).pop(resolved);
        return;
      }

      setState(() {
        _error = 'City not found. Try another name.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _cityController.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cityController.removeListener(_onQueryChanged);
    _cityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: widget.gradientColors.last,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: widget.gradientColors,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              children: [
                Row(
                  children: [
                    _topIconButton(Icons.arrow_back_ios_new_rounded, () => Navigator.of(context).pop()),
                    const Spacer(),
                  ],
                ),
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    color: const Color(0x20FFFFFF),
                    border: Border.all(color: const Color(0x36FFFFFF)),
                  ),
                  child: _pillField(
                    controller: _cityController,
                    hint: 'Search city (e.g. Kabul)',
                    icon: Icons.search_rounded,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      color: const Color(0x17FFFFFF),
                      border: Border.all(color: const Color(0x2CFFFFFF)),
                    ),
                    child: _loadingSuggestions
                        ? const Center(
                            child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFE8F0FF)),
                          )
                        : _cityController.text.trim().length < 2
                            ? const SizedBox.shrink()
                            : _suggestions.isEmpty
                                ? const Center(
                                    child: Text(
                                      'No matching cities found',
                                      style: TextStyle(color: Color(0xFFB7C8E8), fontSize: 14),
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: _suggestions.length,
                                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                                    itemBuilder: (_, i) {
                                      final s = _suggestions[i];
                                      return _suggestionTile(s);
                                    },
                                  ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFFA5A5), fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pillField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
  }) {
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _locate(),
      style: const TextStyle(fontSize: 22, color: Color(0xFF1A2233), fontWeight: FontWeight.w500),
      decoration: InputDecoration(
        filled: true,
        fillColor: Colors.white,
        hintText: '',
        hintStyle: const TextStyle(color: Color(0xFF8A96AE), fontSize: 20),
        prefixIcon: Icon(icon, color: const Color(0xFF8A96AE)),
        contentPadding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(40),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(40),
          borderSide: const BorderSide(color: Color(0xFF4F8CFF), width: 2),
        ),
      ),
    );
  }

  Widget _topIconButton(IconData icon, VoidCallback onTap) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0x24FFFFFF),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0x2FFFFFFF)),
      ),
      child: IconButton(
        padding: EdgeInsets.zero,
        onPressed: _loading ? null : onTap,
        icon: Icon(icon, size: 18, color: Colors.white),
      ),
    );
  }

  Widget _suggestionTile(SearchResult suggestion) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _loading
            ? null
            : () {
                Navigator.of(context).pop(suggestion);
              },
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: const Color(0x1AFFFFFF),
            border: Border.all(color: const Color(0x2CFFFFFF)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0x2D8DB6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.location_on_rounded, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  suggestion.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(Icons.arrow_forward_ios_rounded, color: Color(0xFFAFC2E8), size: 14),
            ],
          ),
        ),
      ),
    );
  }
}

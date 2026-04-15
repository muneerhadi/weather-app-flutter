<?php

namespace App\Services;

use Illuminate\Http\Client\Factory as HttpFactory;

class WeatherService
{
    public function __construct(
        private readonly HttpFactory $http
    ) {
    }

    public function fetch(string $latRaw, string $lonRaw): array
    {
        $weather = null;
        $hourly = [];
        $daily = [];
        $air = null;
        $uv = null;
        $error = null;
        $forecastWarnings = [];

        $normalizeCoord = static function ($value): string {
            if ($value === null || $value === '') {
                return '';
            }

            return str_replace(',', '.', trim((string) $value));
        };

        $lat = $normalizeCoord($latRaw);
        $lon = $normalizeCoord($lonRaw);

        $validator = validator(
            ['lat' => $lat, 'lon' => $lon],
            [
                'lat' => ['required', 'numeric', 'between:-90,90'],
                'lon' => ['required', 'numeric', 'between:-180,180'],
            ]
        );

        if ($validator->fails()) {
            $error = 'Use numbers only for latitude (-90 to 90) and longitude (-180 to 180). You can use a dot or comma as the decimal separator.';

            return compact('weather', 'hourly', 'daily', 'air', 'uv', 'error', 'forecastWarnings');
        }

        $apiKey = config('services.openweather.key');
        $openMeteoKey = config('services.open_meteo.key');

        if (empty($apiKey)) {
            $error = 'WEATHER_API_KEY is missing. Add it to your .env file, then run: php artisan config:clear';

            return compact('weather', 'hourly', 'daily', 'air', 'uv', 'error', 'forecastWarnings');
        }

        $weatherCodeToText = static function ($code): string {
            $map = [
                0 => 'Clear sky',
                1 => 'Mainly clear',
                2 => 'Partly cloudy',
                3 => 'Overcast',
                45 => 'Fog',
                48 => 'Depositing rime fog',
                51 => 'Light drizzle',
                53 => 'Drizzle',
                55 => 'Dense drizzle',
                61 => 'Slight rain',
                63 => 'Rain',
                65 => 'Heavy rain',
                66 => 'Freezing rain',
                67 => 'Heavy freezing rain',
                71 => 'Slight snow',
                73 => 'Snow',
                75 => 'Heavy snow',
                77 => 'Snow grains',
                80 => 'Rain showers',
                81 => 'Rain showers',
                82 => 'Violent rain showers',
                85 => 'Snow showers',
                86 => 'Heavy snow showers',
                95 => 'Thunderstorm',
                96 => 'Thunderstorm with hail',
                99 => 'Severe thunderstorm with hail',
            ];

            return $map[(int) $code] ?? 'Unknown';
        };

        $lastConnectException = null;
        $openWeatherResponse = null;

        try {
            $openWeatherResponse = $this->http
                ->retry(2, 500)
                ->timeout(25)
                ->connectTimeout(20)
                ->acceptJson()
                ->get('https://api.openweathermap.org/data/2.5/weather', [
                    'lat' => $lat,
                    'lon' => $lon,
                    'appid' => $apiKey,
                    'units' => 'metric',
                ]);

            if (! $openWeatherResponse->successful()) {
                $status = $openWeatherResponse->status();
                if (in_array($status, [401, 403], true)) {
                    $body = $openWeatherResponse->json();
                    $msg = is_array($body) ? (data_get($body, 'message') ?: data_get($body, 'cod')) : null;
                    $error = $msg
                        ? 'OpenWeather: '.(string) $msg.' (HTTP '.$status.')'
                        : 'Unable to fetch weather details (HTTP '.$status.'). Check your API key and account limits.';

                    return compact('weather', 'hourly', 'daily', 'air', 'uv', 'error', 'forecastWarnings');
                }
            }
        } catch (\Throwable $e) {
            $lastConnectException = $e;
        }

        $data = ($openWeatherResponse !== null && $openWeatherResponse->successful())
            ? $openWeatherResponse->json()
            : null;

        if ($data === null) {
            $data = $this->currentWeatherFromOpenMeteoFallback($lat, $lon, $weatherCodeToText);
        }

        if ($data === null) {
            if ($openWeatherResponse !== null && ! $openWeatherResponse->successful()) {
                $body = $openWeatherResponse->json();
                $msg = is_array($body) ? (data_get($body, 'message') ?: data_get($body, 'cod')) : null;
                $error = $msg
                    ? 'OpenWeather: '.(string) $msg.' (HTTP '.$openWeatherResponse->status().')'
                    : 'Unable to fetch weather details (HTTP '.$openWeatherResponse->status().'). Check your API key and account limits.';
            } else {
                $error = 'Weather service is currently unavailable: '
                    .($lastConnectException?->getMessage() ?? 'OpenWeather and Open-Meteo fallback both failed.');
            }

            return compact('weather', 'hourly', 'daily', 'air', 'uv', 'error', 'forecastWarnings');
        }

        try {
            $dayMinTemp = (float) data_get($data, 'main.temp_min', 0);
            $dayMaxTemp = (float) data_get($data, 'main.temp_max', 0);

            // Half-hour + hourly forecasts
            try {
                $halfHourResponse = $this->http
                    ->retry(2, 350)
                    ->timeout(15)
                    ->acceptJson()
                    ->get('https://api.open-meteo.com/v1/forecast', [
                        'latitude' => $lat,
                        'longitude' => $lon,
                        'hourly' => 'temperature_2m,weather_code,precipitation_probability,rain,snowfall',
                        'timezone' => 'auto',
                        'forecast_days' => 2,
                    ]);

                if ($halfHourResponse->successful()) {
                    $times = data_get($halfHourResponse->json(), 'hourly.time', []);
                    $temps = data_get($halfHourResponse->json(), 'hourly.temperature_2m', []);
                    $codes = data_get($halfHourResponse->json(), 'hourly.weather_code', []);
                    $precipProb = data_get($halfHourResponse->json(), 'hourly.precipitation_probability', []);
                    $rainHour = data_get($halfHourResponse->json(), 'hourly.rain', []);
                    $snowHour = data_get($halfHourResponse->json(), 'hourly.snowfall', []);
                    $basePoints = collect($times)
                        ->map(function ($time, $idx) use ($temps, $codes, $weatherCodeToText, $precipProb, $rainHour, $snowHour) {
                            $probability = (int) round((float) data_get($precipProb, $idx, 0));
                            $rainMm = (float) data_get($rainHour, $idx, 0);
                            $snowMm = (float) data_get($snowHour, $idx, 0);
                            return [
                                'time' => (string) $time,
                                'temp' => (int) round((float) data_get($temps, $idx, 0)),
                                'description' => $weatherCodeToText(data_get($codes, $idx)),
                                'rain_mm' => $rainMm,
                                'snow_mm' => $snowMm,
                                'rain_percent' => $rainMm > 0 ? $probability : 0,
                                'snow_percent' => $snowMm > 0 ? $probability : 0,
                            ];
                        })
                        ->take(24)
                        ->values();

                    $halfHour = collect();
                    foreach ($basePoints as $index => $point) {
                        $halfHour->push($point);
                        $next = $basePoints->get($index + 1);
                        if ($next) {
                            $midTimestamp = strtotime($point['time']) + 1800;
                            $halfHour->push([
                                'time' => date('Y-m-d\TH:i', $midTimestamp),
                                'temp' => (int) round((((float) $point['temp']) + ((float) $next['temp'])) / 2),
                                'description' => $point['description'],
                                'rain_mm' => round((((float) $point['rain_mm']) + ((float) ($next['rain_mm'] ?? 0))) / 2, 2),
                                'snow_mm' => round((((float) $point['snow_mm']) + ((float) ($next['snow_mm'] ?? 0))) / 2, 2),
                                'rain_percent' => (int) round((((int) ($point['rain_percent'] ?? 0)) + ((int) ($next['rain_percent'] ?? 0))) / 2),
                                'snow_percent' => (int) round((((int) ($point['snow_percent'] ?? 0)) + ((int) ($next['snow_percent'] ?? 0))) / 2),
                            ]);
                        }
                    }
                    $hourly = $halfHour->take(48)->values()->all();
                } else {
                    $forecastWarnings[] = 'Half-hour forecast is temporarily unavailable from Open-Meteo.';
                }
            } catch (\Throwable $exception) {
                $forecastWarnings[] = 'Half-hour forecast request failed: '.$exception->getMessage();
            }

            // Daily forecast
            try {
                $dailyResponse = $this->http
                    ->timeout(15)
                    ->retry(2, 300)
                    ->acceptJson()
                    ->get('https://api.open-meteo.com/v1/forecast', [
                        'latitude' => $lat,
                        'longitude' => $lon,
                        'daily' => 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,rain_sum,snowfall_sum',
                        'timezone' => 'auto',
                        'forecast_days' => 7,
                    ]);

                if ($dailyResponse->successful()) {
                    $dailyTimes = data_get($dailyResponse->json(), 'daily.time', []);
                    $dailyMax = data_get($dailyResponse->json(), 'daily.temperature_2m_max', []);
                    $dailyMin = data_get($dailyResponse->json(), 'daily.temperature_2m_min', []);
                    $dailyCodes = data_get($dailyResponse->json(), 'daily.weather_code', []);
                    $dailyPrecipProb = data_get($dailyResponse->json(), 'daily.precipitation_probability_max', []);
                    $dailyRainSum = data_get($dailyResponse->json(), 'daily.rain_sum', []);
                    $dailySnowSum = data_get($dailyResponse->json(), 'daily.snowfall_sum', []);

                    $daily = collect($dailyTimes)
                        ->map(function ($date, $idx) use ($dailyMax, $dailyMin, $dailyCodes, $weatherCodeToText, $dailyPrecipProb, $dailyRainSum, $dailySnowSum) {
                            $dailyProb = (int) round((float) data_get($dailyPrecipProb, $idx, 0));
                            $dailyRainMm = (float) data_get($dailyRainSum, $idx, 0);
                            $dailySnowMm = (float) data_get($dailySnowSum, $idx, 0);
                            return [
                                'date' => (string) $date,
                                'min' => (int) round((float) data_get($dailyMin, $idx, 0)),
                                'max' => (int) round((float) data_get($dailyMax, $idx, 0)),
                                'description' => $weatherCodeToText(data_get($dailyCodes, $idx)),
                                'rain_mm' => $dailyRainMm,
                                'snow_mm' => $dailySnowMm,
                                'rain_percent' => $dailyRainMm > 0 ? $dailyProb : 0,
                                'snow_percent' => $dailySnowMm > 0 ? $dailyProb : 0,
                            ];
                        })
                        ->take(7)
                        ->values()
                        ->all();
                } else {
                    $forecastWarnings[] = '7-day forecast is temporarily unavailable from Open-Meteo.';
                }
            } catch (\Throwable $exception) {
                $forecastWarnings[] = '7-day forecast request failed: '.$exception->getMessage();
            }

            // Fallback hourly from OpenWeather
            if (empty($hourly)) {
                try {
                    $forecastResponse = $this->http
                        ->timeout(15)
                        ->acceptJson()
                        ->get('https://api.openweathermap.org/data/2.5/forecast', [
                            'lat' => $lat,
                            'lon' => $lon,
                            'appid' => $apiKey,
                            'units' => 'metric',
                        ]);

                    if ($forecastResponse->successful()) {
                        $hourly = collect($forecastResponse->json('list', []))
                            ->take(8)
                            ->map(function (array $item): array {
                                $rainMm = (float) data_get($item, 'rain.3h', 0);
                                $snowMm = (float) data_get($item, 'snow.3h', 0);
                                $precipProb = (int) round(((float) data_get($item, 'pop', 0)) * 100);
                                return [
                                    'time' => data_get($item, 'dt_txt'),
                                    'temp' => (int) round((float) data_get($item, 'main.temp', 0)),
                                    'description' => data_get($item, 'weather.0.description'),
                                    'rain_mm' => $rainMm,
                                    'snow_mm' => $snowMm,
                                    'rain_percent' => $rainMm > 0 ? $precipProb : 0,
                                    'snow_percent' => $snowMm > 0 ? $precipProb : 0,
                                ];
                            })
                            ->values()
                            ->all();
                    } else {
                        $forecastWarnings[] = 'Fallback hourly forecast from OpenWeather is unavailable right now.';
                    }
                } catch (\Throwable $exception) {
                    $forecastWarnings[] = 'Fallback hourly forecast request failed: '.$exception->getMessage();
                }
            }

            // Fallback daily from OpenWeather forecast
            if (empty($daily)) {
                try {
                    $forecastDailyResponse = $this->http
                        ->timeout(15)
                        ->acceptJson()
                        ->get('https://api.openweathermap.org/data/2.5/forecast', [
                            'lat' => $lat,
                            'lon' => $lon,
                            'appid' => $apiKey,
                            'units' => 'metric',
                        ]);

                    if ($forecastDailyResponse->successful()) {
                        $daily = collect($forecastDailyResponse->json('list', []))
                            ->groupBy(function (array $item) {
                                return substr((string) data_get($item, 'dt_txt', ''), 0, 10);
                            })
                            ->take(7)
                            ->map(function ($items, $date) {
                                $temps = collect($items)->pluck('main.temp')->filter(fn ($v) => is_numeric($v))->map(fn ($v) => (float) $v);
                                $rainMm = (float) collect($items)->sum(fn ($x) => (float) data_get($x, 'rain.3h', 0));
                                $snowMm = (float) collect($items)->sum(fn ($x) => (float) data_get($x, 'snow.3h', 0));
                                $popMax = (int) round(collect($items)->pluck('pop')->filter(fn ($v) => is_numeric($v))->max() * 100);

                                return [
                                    'date' => (string) $date,
                                    'min' => (int) round((float) ($temps->min() ?? 0)),
                                    'max' => (int) round((float) ($temps->max() ?? 0)),
                                    'description' => (string) (data_get($items, '0.weather.0.description') ?? 'Unknown'),
                                    'rain_mm' => round($rainMm, 2),
                                    'snow_mm' => round($snowMm, 2),
                                    'rain_percent' => $rainMm > 0 ? $popMax : 0,
                                    'snow_percent' => $snowMm > 0 ? $popMax : 0,
                                ];
                            })
                            ->values()
                            ->all();
                    } else {
                        $forecastWarnings[] = 'Fallback daily forecast from OpenWeather is unavailable right now.';
                    }
                } catch (\Throwable $exception) {
                    $forecastWarnings[] = 'Fallback daily forecast request failed: '.$exception->getMessage();
                }
            }

            $forecastTemps = collect($hourly)->pluck('temp')->filter(fn ($v) => is_numeric($v));
            if ($forecastTemps->isNotEmpty()) {
                $dayMinTemp = (float) $forecastTemps->min();
                $dayMaxTemp = (float) $forecastTemps->max();
            }

            try {
                $uvResponse = $this->http
                    ->retry(2, 300)
                    ->timeout(10)
                    ->acceptJson()
                    ->get('https://currentuvindex.com/api/v1/uvi', [
                        'latitude' => $lat,
                        'longitude' => $lon,
                    ]);

                if ($uvResponse->successful()) {
                    $uv = data_get($uvResponse->json(), 'now.uvi');
                }
            } catch (\Throwable $exception) {
                // keep core weather response even if UV provider fails
            }

            try {
                $baseQuery = [
                    'latitude' => $lat,
                    'longitude' => $lon,
                    'current' => 'european_aqi,us_aqi,pm10,pm2_5,carbon_monoxide,nitrogen_dioxide,sulphur_dioxide,ozone',
                    'timezone' => 'auto',
                ];
                if (! empty($openMeteoKey) && $openMeteoKey !== 'FREE_NO_KEY_REQUIRED') {
                    $baseQuery['apikey'] = $openMeteoKey;
                }

                $candidates = [
                    $baseQuery,
                    array_merge($baseQuery, ['domains' => 'cams_europe']),
                    array_merge($baseQuery, ['domains' => 'cams_global']),
                ];

                foreach ($candidates as $query) {
                    $aqiResponse = $this->http
                        ->retry(2, 300)
                        ->timeout(10)
                        ->acceptJson()
                        ->get('https://air-quality-api.open-meteo.com/v1/air-quality', $query);

                    if (! $aqiResponse->successful()) {
                        continue;
                    }

                    $aqiData = $aqiResponse->json();
                    $airCurrent = data_get($aqiData, 'current', []);
                    $aqiValue = data_get($airCurrent, 'us_aqi', data_get($airCurrent, 'european_aqi'));
                    if ($aqiValue === null) {
                        continue;
                    }

                    $air = [
                        'aqi' => $aqiValue,
                        'components' => [
                            'pm10' => data_get($airCurrent, 'pm10'),
                            'pm2_5' => data_get($airCurrent, 'pm2_5'),
                            'carbon_monoxide' => data_get($airCurrent, 'carbon_monoxide'),
                            'nitrogen_dioxide' => data_get($airCurrent, 'nitrogen_dioxide'),
                            'sulphur_dioxide' => data_get($airCurrent, 'sulphur_dioxide'),
                            'ozone' => data_get($airCurrent, 'ozone'),
                        ],
                    ];
                    break;
                }
            } catch (\Throwable $exception) {
                // keep core weather response even if AQI provider fails
            }

            $todayDaily = collect($daily)->first();
            $todayRainPercent = is_array($todayDaily)
                ? (int) data_get($todayDaily, 'rain_percent', 0)
                : ((((float) data_get($data, 'rain.1h', data_get($data, 'rain.3h', 0))) > 0) ? 100 : 0);
            $todaySnowPercent = is_array($todayDaily)
                ? (int) data_get($todayDaily, 'snow_percent', 0)
                : ((((float) data_get($data, 'snow.1h', data_get($data, 'snow.3h', 0))) > 0) ? 100 : 0);

            $weather = [
                'temperature' => (int) round((float) data_get($data, 'main.temp', 0)),
                'feels_like' => (int) round((float) data_get($data, 'main.feels_like', 0)),
                'temp_min' => (int) round($dayMinTemp),
                'temp_max' => (int) round($dayMaxTemp),
                'description' => data_get($data, 'weather.0.description'),
                'humidity' => data_get($data, 'main.humidity'),
                'wind_speed' => (int) round(((float) data_get($data, 'wind.speed', 0)) * 3.6),
                'rain_mm' => (float) data_get($data, 'rain.1h', data_get($data, 'rain.3h', 0)),
                'snow_mm' => (float) data_get($data, 'snow.1h', data_get($data, 'snow.3h', 0)),
                'rain_percent' => $todayRainPercent,
                'snow_percent' => $todaySnowPercent,
                'visibility_km' => round(((float) data_get($data, 'visibility', 0)) / 1000, 1),
                'timezone_offset' => (int) data_get($data, 'timezone', 0),
                'sunrise' => data_get($data, 'sys.sunrise'),
                'sunset' => data_get($data, 'sys.sunset'),
                'sunrise_local' => ! empty(data_get($data, 'sys.sunrise'))
                    ? gmdate('H:i', (int) data_get($data, 'sys.sunrise') + (int) data_get($data, 'timezone', 0))
                    : null,
                'sunset_local' => ! empty(data_get($data, 'sys.sunset'))
                    ? gmdate('H:i', (int) data_get($data, 'sys.sunset') + (int) data_get($data, 'timezone', 0))
                    : null,
                'city' => data_get($data, 'name', 'Unknown location'),
            ];
        } catch (\Throwable $exception) {
            $error = 'Weather service is currently unavailable: '.$exception->getMessage();
        }

        return compact('weather', 'hourly', 'daily', 'air', 'uv', 'error', 'forecastWarnings');
    }

    private function currentWeatherFromOpenMeteoFallback(string $lat, string $lon, callable $weatherCodeToText): ?array
    {
        try {
            $response = $this->http
                ->retry(2, 500)
                ->timeout(25)
                ->connectTimeout(20)
                ->acceptJson()
                ->get('https://api.open-meteo.com/v1/forecast', [
                    'latitude' => $lat,
                    'longitude' => $lon,
                    'current' => 'temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m,visibility',
                    'daily' => 'temperature_2m_max,temperature_2m_min,weather_code,sunrise,sunset,precipitation_probability_max,rain_sum,snowfall_sum',
                    'timezone' => 'auto',
                    'forecast_days' => 1,
                ]);

            if (! $response->successful()) {
                return null;
            }

            $j = $response->json();
            $current = data_get($j, 'current');
            if (! is_array($current)) {
                return null;
            }

            $utcOffset = (int) data_get($j, 'utc_offset_seconds', 0);
            $temp = (float) data_get($current, 'temperature_2m');
            $feels = (float) data_get($current, 'apparent_temperature');
            $code = (int) data_get($current, 'weather_code');
            $windKmh = (float) data_get($current, 'wind_speed_10m');
            $windMs = $windKmh / 3.6;
            $humidity = (int) round((float) data_get($current, 'relative_humidity_2m'));
            $visM = (float) data_get($current, 'visibility');

            $dailyMin = (float) data_get($j, 'daily.temperature_2m_min.0', $temp);
            $dailyMax = (float) data_get($j, 'daily.temperature_2m_max.0', $temp);
            $sunriseIso = data_get($j, 'daily.sunrise.0');
            $sunsetIso = data_get($j, 'daily.sunset.0');
            $sunriseUnix = is_string($sunriseIso) ? strtotime($sunriseIso) : null;
            $sunsetUnix = is_string($sunsetIso) ? strtotime($sunsetIso) : null;
            if ($sunriseUnix === false) {
                $sunriseUnix = null;
            }
            if ($sunsetUnix === false) {
                $sunsetUnix = null;
            }

            $dailyRain = (float) data_get($j, 'daily.rain_sum.0', 0);
            $dailySnow = (float) data_get($j, 'daily.snowfall_sum.0', 0);

            $desc = strtolower($weatherCodeToText($code));

            $rainPayload = [];
            if ($dailyRain > 0) {
                $rainPayload['1h'] = round($dailyRain / 24, 3);
            }
            $snowPayload = [];
            if ($dailySnow > 0) {
                $snowPayload['1h'] = round($dailySnow / 24, 3);
            }

            return [
                'main' => [
                    'temp' => $temp,
                    'feels_like' => $feels,
                    'temp_min' => $dailyMin,
                    'temp_max' => $dailyMax,
                    'humidity' => $humidity,
                ],
                'weather' => [['description' => $desc]],
                'wind' => ['speed' => $windMs],
                'rain' => $rainPayload,
                'snow' => $snowPayload,
                'visibility' => $visM > 0 ? $visM : 10000,
                'timezone' => $utcOffset,
                'sys' => [
                    'sunrise' => $sunriseUnix,
                    'sunset' => $sunsetUnix,
                ],
                'name' => 'Current location',
            ];
        } catch (\Throwable) {
            return null;
        }
    }
}


<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Weather Details</title>
    <style>
        :root {
            --bg: #0b1220;
            --panel: #111a2f;
            --panel-2: #17223c;
            --text: #e6edf7;
            --muted: #9fb0cf;
            --accent: #4f8cff;
            --good: #28c76f;
            --warning: #ffb020;
            --danger: #ea5455;
            --line: #253355;
        }
        * { box-sizing: border-box; }
        body {
            font-family: Segoe UI, Arial, sans-serif;
            margin: 0;
            background: radial-gradient(circle at 10% 20%, #1a2750 0%, var(--bg) 45%);
            color: var(--text);
            min-height: 100vh;
            padding: 2rem 1rem;
        }
        .card {
            max-width: 1050px;
            margin: 0 auto;
            background: radial-gradient(circle at top left, rgba(79,140,255,0.22), transparent 60%),
                linear-gradient(160deg, rgba(255,255,255,0.07), rgba(10,16,35,0.9));
            border: 1px solid var(--line);
            padding: 1.5rem 1.75rem;
            border-radius: 16px;
            backdrop-filter: blur(16px);
            box-shadow:
                0 18px 45px rgba(0,0,0,0.65),
                0 0 0 1px rgba(255,255,255,0.02);
        }
        h1 { margin-top: 0; margin-bottom: 0.25rem; letter-spacing: 0.03em; font-size: 26px; }
        p { color: var(--muted); margin-top: 0; }
        form { display: grid; grid-template-columns: 1fr 1fr auto; gap: 0.75rem; margin-bottom: 1rem; }
        input, button {
            padding: 0.7rem 0.8rem;
            border-radius: 10px;
            border: 1px solid var(--line);
            font-size: 14px;
        }
        input { background: #0f1830; color: var(--text); }
        button {
            background: linear-gradient(135deg, #3b82f6, #2563eb);
            color: #fff;
            border-color: #3b82f6;
            cursor: pointer;
            font-weight: 600;
        }
        button:hover { opacity: 0.95; }
        .error {
            background: rgba(234, 84, 85, 0.18);
            border: 1px solid rgba(234, 84, 85, 0.5);
            color: #ffd7d7;
            padding: 0.75rem;
            border-radius: 10px;
            margin-bottom: 1rem;
        }
        .hint {
            background: rgba(79, 140, 255, 0.15);
            border: 1px solid rgba(79, 140, 255, 0.45);
            color: #dce8ff;
            padding: 0.7rem;
            border-radius: 10px;
            margin-bottom: 0.9rem;
            font-size: 13px;
        }
        .warning {
            background: rgba(255, 176, 32, 0.14);
            border: 1px solid rgba(255, 176, 32, 0.5);
            color: #ffe3b3;
            padding: 0.7rem 0.75rem;
            border-radius: 10px;
            margin-bottom: 0.7rem;
            font-size: 13px;
        }
        .grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 0.9rem; margin-top: 0.75rem; }
        .item {
            position: relative;
            background: radial-gradient(circle at top right, rgba(79,140,255,0.25), transparent 55%),
                linear-gradient(145deg, rgba(15,25,50,0.96), rgba(12,18,38,0.98));
            border: 1px solid rgba(37,51,85,0.9);
            padding: 0.85rem 0.95rem;
            border-radius: 14px;
            box-shadow:
                0 10px 26px rgba(2,6,23,0.9),
                inset 0 0 0 1px rgba(255,255,255,0.02);
            overflow: hidden;
        }
        .item::after {
            content: '';
            position: absolute;
            inset: 0;
            background: linear-gradient(135deg, rgba(255,255,255,0.06), transparent 55%);
            opacity: 0;
            transition: opacity 0.2s ease-out;
            pointer-events: none;
        }
        .item:hover::after { opacity: 1; }
        .label {
            font-size: 12px;
            color: var(--muted);
            display: block;
            margin-bottom: 0.25rem;
            text-transform: uppercase;
            letter-spacing: 0.04em;
        }
        .value { font-weight: 700; font-size: 18px; color: #fefefe; }
        table {
            width: 100%;
            border-collapse: collapse;
            margin-top: 0.85rem;
            overflow: hidden;
            border-radius: 10px;
        }
        th, td {
            border: 1px solid rgba(37, 51, 85, 0.9);
            padding: 0.55rem 0.65rem;
            text-align: left;
            font-size: 13px;
        }
        th { background: linear-gradient(135deg, #151e39, #111729); color: #cfe0ff; font-weight: 600; }
        td { background: rgba(12, 19, 40, 0.9); }
        h3 { margin-top: 1.4rem; margin-bottom: 0.45rem; letter-spacing: 0.03em; text-transform: uppercase; font-size: 13px; color: var(--muted); }
        .status-ok { color: var(--good); font-size: 12px; }
        .chart-wrapper {
            margin-top: 0.9rem;
            border-radius: 14px;
            padding: 0.9rem 0.9rem 1rem;
            background: radial-gradient(circle at top left, rgba(79,140,255,0.18), transparent 55%),
                linear-gradient(145deg, rgba(10,18,40,0.96), rgba(7,12,30,0.98));
            border: 1px solid rgba(37,51,85,0.95);
            box-shadow:
                0 12px 32px rgba(2,6,23,0.9),
                inset 0 0 0 1px rgba(255,255,255,0.02);
        }
        .chart-legend {
            display: flex;
            justify-content: flex-end;
            gap: 0.75rem;
            font-size: 11px;
            color: var(--muted);
            margin-bottom: 0.35rem;
        }
        .chart-pill {
            display: inline-flex;
            align-items: center;
            gap: 0.35rem;
            padding: 0.2rem 0.55rem;
            border-radius: 999px;
            background: rgba(15,23,42,0.85);
            border: 1px solid rgba(37,51,85,0.9);
        }
        .chart-pill-dot {
            width: 8px;
            height: 8px;
            border-radius: 999px;
            background: #4f8cff;
            box-shadow: 0 0 0 2px rgba(79,140,255,0.35);
        }
        @media (max-width: 880px) {
            .grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
            form { grid-template-columns: 1fr; }
        }
    </style>
</head>
<body>
    <div class="card">
        <h1>Weather Details</h1>
        <p>Enter latitude and longitude to fetch current weather.</p>

        <form method="GET" action="{{ url('/weather') }}">
            <input type="text" name="lat" placeholder="Latitude (e.g. 30.0444)" value="{{ $lat }}">
            <input type="text" name="lon" placeholder="Longitude (e.g. 31.2357)" value="{{ $lon }}">
            <button type="submit">Get Weather</button>
        </form>

        @if ($error)
            <div class="error">{{ $error }}</div>
        @endif

        @if ($weather)
            @foreach(($forecastWarnings ?? []) as $warning)
                <div class="warning">{{ $warning }}</div>
            @endforeach
            @php
                $uvValue = is_numeric($uv ?? null) ? (float) $uv : null;
                $uvRisk = 'No data';
                $uvAdvice = 'UV data is unavailable for this location/time.';
                $aqiValue = data_get($air, 'aqi');
                $aqiRisk = 'No data';
                $aqiAdvice = 'Air quality data is unavailable for this location/time.';

                if ($uvValue !== null) {
                    if ($uvValue <= 2) {
                        $uvRisk = 'Low';
                        $uvAdvice = 'Safe, minimal protection';
                    } elseif ($uvValue <= 5) {
                        $uvRisk = 'Moderate';
                        $uvAdvice = 'Wear sunglasses, sunscreen';
                    } elseif ($uvValue <= 7) {
                        $uvRisk = 'High';
                        $uvAdvice = 'Reduce time in sun, wear protective clothing';
                    } elseif ($uvValue <= 10) {
                        $uvRisk = 'Very High';
                        $uvAdvice = 'Avoid sun exposure between 10am-4pm';
                    } else {
                        $uvRisk = 'Extreme';
                        $uvAdvice = 'Extra protection: stay indoors if possible';
                    }
                }

                if (is_numeric($aqiValue)) {
                    $aqiValue = (float) $aqiValue;
                    if ($aqiValue <= 50) {
                        $aqiRisk = 'Good';
                        $aqiAdvice = 'Air is clean; little or no risk';
                    } elseif ($aqiValue <= 100) {
                        $aqiRisk = 'Moderate';
                        $aqiAdvice = 'Acceptable; some pollutants may affect sensitive people';
                    } elseif ($aqiValue <= 150) {
                        $aqiRisk = 'Unhealthy for Sensitive Groups';
                        $aqiAdvice = 'People with lung/heart issues may experience effects';
                    } elseif ($aqiValue <= 200) {
                        $aqiRisk = 'Unhealthy';
                        $aqiAdvice = 'Everyone may begin to experience effects; sensitive groups more serious';
                    } elseif ($aqiValue <= 300) {
                        $aqiRisk = 'Very Unhealthy';
                        $aqiAdvice = 'Health alert: everyone may be affected';
                    } else {
                        $aqiRisk = 'Hazardous';
                        $aqiAdvice = 'Serious health effects; emergency conditions';
                    }
                }
            @endphp
            <div class="hint">
                Extra metrics (UV and AQI) are fetched from free endpoints. Visibility is shown in kilometers from current weather data.
            </div>
            <div class="grid">
                <div class="item">
                    <span class="label">City</span>
                    <span class="value">{{ $weather['city'] ?? '-' }}</span>
                </div>
                <div class="item">
                    <span class="label">Temperature</span>
                    <span class="value">{{ $weather['temperature'] ?? 0 }} °C</span>
                </div>
                <div class="item">
                    <span class="label">Feels Like</span>
                    <span class="value">{{ $weather['feels_like'] ?? 0 }} °C</span>
                </div>
                <div class="item">
                    <span class="label">Low / High</span>
                    <span class="value">{{ $weather['temp_min'] ?? 0 }} °C / {{ $weather['temp_max'] ?? 0 }} °C</span>
                </div>
                <div class="item">
                    <span class="label">Description</span>
                    <span class="value">{{ $weather['description'] ?? '-' }}</span>
                </div>
                <div class="item">
                    <span class="label">Humidity</span>
                    <span class="value">{{ $weather['humidity'] ?? 0 }}%</span>
                </div>
                <div class="item">
                    <span class="label">Wind Speed</span>
                    <span class="value">{{ $weather['wind_speed'] ?? 0 }} km/h</span>
                </div>
                <div class="item">
                    <span class="label">Rain / Snow</span>
                    <span class="value">{{ $weather['rain_mm'] ?? 0 }} mm / {{ $weather['snow_mm'] ?? 0 }} mm</span>
                </div>
                <div class="item">
                    <span class="label">Rain Chance Today</span>
                    <span class="value">{{ $weather['rain_percent'] ?? 0 }}%</span>
                </div>
                <div class="item">
                    <span class="label">Snow Chance Today</span>
                    <span class="value">{{ $weather['snow_percent'] ?? 0 }}%</span>
                </div>
                <div class="item">
                    <span class="label">Visibility</span>
                    <span class="value">{{ $weather['visibility_km'] ?? 0 }} km</span>
                </div>
                <div class="item">
                    <span class="label">UV Risk Level</span>
                    <span class="value">{{ $uvRisk }}</span>
                </div>
                <div class="item">
                    <span class="label">UV Advice</span>
                    <span class="value" style="font-size: 14px; font-weight: 600;">{{ $uvAdvice }}</span>
                </div>
                <div class="item">
                    <span class="label">Sunrise</span>
                    <span class="value">
                        @if (!empty($weather['sunrise_local']))
                            {{ $weather['sunrise_local'] }}
                        @else
                            -
                        @endif
                    </span>
                </div>
                <div class="item">
                    <span class="label">Sunset</span>
                    <span class="value">
                        @if (!empty($weather['sunset_local']))
                            {{ $weather['sunset_local'] }}
                        @else
                            -
                        @endif
                    </span>
                </div>
                <div class="item">
                    <span class="label">AQI Risk Level</span>
                    <span class="value">{{ $aqiRisk }}</span>
                </div>
                <div class="item">
                    <span class="label">AQI Health Implications</span>
                    <span class="value" style="font-size: 14px; font-weight: 600;">{{ $aqiAdvice }}</span>
                </div>
            </div>

            <h3>Half-Hour Forecast (next 24h)</h3>
            @php
                $tempPoints = collect($hourly ?? [])->pluck('temp')->filter(fn ($t) => is_numeric($t))->values();
                $minT = $tempPoints->min();
                $maxT = $tempPoints->max();
                $rangeT = max(1, (float) $maxT - (float) $minT);
                $chartW = 920;
                $chartH = 220;
                $paddingX = 40;
                $paddingY = 30;
                $pts = collect($hourly ?? [])->values()->map(function ($p, $i) use ($hourly, $chartW, $chartH, $minT, $rangeT, $paddingX, $paddingY) {
                    $count = max(1, count($hourly) - 1);
                    $x = ($i / $count) * ($chartW - 2 * $paddingX) + $paddingX;
                    $y = $chartH - $paddingY - ((((float) ($p['temp'] ?? 0) - (float) $minT) / $rangeT) * ($chartH - 2 * $paddingY));
                    return [round($x, 1), round($y, 1), (float) ($p['temp'] ?? 0)];
                });
                $polyline = $pts->map(fn ($p) => $p[0].','.$p[1])->implode(' ');
                $areaPoints = $polyline !== '' && $pts->isNotEmpty()
                    ? ($pts->map(fn ($p) => $p[0].','.$p[1])->implode(' ').' '.$pts->last()[0].',' . ($chartH - $paddingY).' '.$pts->first()[0].',' . ($chartH - $paddingY))
                    : '';
            @endphp
            <div class="chart-wrapper">
                <div class="chart-legend">
                    <span class="chart-pill">
                        <span class="chart-pill-dot"></span>
                        Temperature (°C)
                    </span>
                </div>
                <svg viewBox="0 0 {{ $chartW }} {{ $chartH }}" style="width: 100%; height: auto;">
                    <defs>
                        <linearGradient id="tempLine" x1="0" y1="0" x2="1" y2="0">
                            <stop offset="0%" stop-color="#38bdf8" />
                            <stop offset="50%" stop-color="#4f8cff" />
                            <stop offset="100%" stop-color="#a855f7" />
                        </linearGradient>
                        <linearGradient id="tempArea" x1="0" y1="0" x2="0" y2="1">
                            <stop offset="0%" stop-color="rgba(79,140,255,0.45)" />
                            <stop offset="100%" stop-color="rgba(15,23,42,0.05)" />
                        </linearGradient>
                    </defs>
                    @for ($i = 0; $i <= 4; $i++)
                        @php
                            $gy = $paddingY + (($chartH - 2 * $paddingY) / 4) * $i;
                        @endphp
                        <line
                            x1="{{ $paddingX }}"
                            y1="{{ $gy }}"
                            x2="{{ $chartW - $paddingX }}"
                            y2="{{ $gy }}"
                            stroke="rgba(37,51,85,0.7)"
                            stroke-width="1"
                            stroke-dasharray="3 4"
                        />
                    @endfor
                    @if ($polyline !== '')
                        <path d="M {{ $areaPoints }}" fill="url(#tempArea)"></path>
                        <polyline fill="none" stroke="url(#tempLine)" stroke-width="3" points="{{ $polyline }}"></polyline>
                        @foreach ($pts as $p)
                            <circle cx="{{ $p[0] }}" cy="{{ $p[1] }}" r="3.2" fill="#0b1220" stroke="#4f8cff" stroke-width="1.4"></circle>
                        @endforeach
                    @endif
                </svg>
            </div>
            <table>
                <thead>
                    <tr>
                        <th>Time</th>
                        <th>Temp (°C)</th>
                        <th>Description</th>
                        <th>Rain (mm)</th>
                        <th>Snow (mm)</th>
                        <th>Rain (%)</th>
                        <th>Snow (%)</th>
                    </tr>
                </thead>
                <tbody>
                    @forelse($hourly ?? [] as $point)
                        <tr>
                            <td>
                                @if (!empty($point['time']))
                                    {{ date('m-d H:i', strtotime($point['time'])) }}
                                @else
                                    -
                                @endif
                            </td>
                            <td>{{ $point['temp'] ?? 0 }}</td>
                            <td>{{ $point['description'] ?? '-' }}</td>
                            <td>{{ $point['rain_mm'] ?? 0 }}</td>
                            <td>{{ $point['snow_mm'] ?? 0 }}</td>
                            <td>{{ $point['rain_percent'] ?? 0 }}%</td>
                            <td>{{ $point['snow_percent'] ?? 0 }}%</td>
                        </tr>
                    @empty
                        <tr>
                            <td colspan="7">No hourly forecast available.</td>
                        </tr>
                    @endforelse
                </tbody>
            </table>

            <h3>Next 7 Days Forecast</h3>
            <table>
                <thead>
                    <tr>
                        <th>Date</th>
                        <th>Low (°C)</th>
                        <th>High (°C)</th>
                        <th>Summary</th>
                        <th>Rain (%)</th>
                        <th>Snow (%)</th>
                    </tr>
                </thead>
                <tbody>
                    @forelse($daily ?? [] as $day)
                        <tr>
                            <td>{{ !empty($day['date']) ? date('D, M d', strtotime($day['date'])) : '-' }}</td>
                            <td>{{ $day['min'] ?? 0 }}</td>
                            <td>{{ $day['max'] ?? 0 }}</td>
                            <td>{{ $day['description'] ?? '-' }}</td>
                            <td>{{ $day['rain_percent'] ?? 0 }}%</td>
                            <td>{{ $day['snow_percent'] ?? 0 }}%</td>
                        </tr>
                    @empty
                        <tr>
                            <td colspan="6">No 7-day forecast available.</td>
                        </tr>
                    @endforelse
                </tbody>
            </table>

            <div class="status-ok">Status: page loaded successfully.</div>
        @endif
    </div>
</body>
</html>

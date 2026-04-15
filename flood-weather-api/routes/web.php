<?php

use App\Services\WeatherService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

Route::get('/', function () {
    return view('welcome');
});

Route::get('/weather', function (Request $request, WeatherService $service) {
    $latRaw = (string) $request->query('lat', '');
    $lonRaw = (string) $request->query('lon', '');

    $result = $request->hasAny(['lat', 'lon'])
        ? $service->fetch($latRaw, $lonRaw)
        : [
            'weather' => null,
            'hourly' => [],
            'daily' => [],
            'air' => null,
            'uv' => null,
            'error' => null,
            'forecastWarnings' => [],
        ];

    return view('weather', array_merge($result, [
        'lat' => $latRaw,
        'lon' => $lonRaw,
    ]));
});

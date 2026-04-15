<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\WeatherService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class WeatherController extends Controller
{
    public function __construct(
        private readonly WeatherService $service
    ) {
    }

    public function show(Request $request): JsonResponse
    {
        $lat = (string) $request->query('lat', '');
        $lon = (string) $request->query('lon', '');

        $validator = validator(
            ['lat' => $lat, 'lon' => $lon],
            [
                'lat' => ['required', 'numeric', 'between:-90,90'],
                'lon' => ['required', 'numeric', 'between:-180,180'],
            ]
        );

        if ($validator->fails()) {
            return response()->json([
                'error' => true,
                'code' => 'validation_error',
                'message' => 'Use numbers only for latitude (-90 to 90) and longitude (-180 to 180).',
                'details' => $validator->errors()->toArray(),
            ], 422);
        }

        $result = $this->service->fetch($lat, $lon);

        return response()->json([
            'lat' => (float) $lat,
            'lon' => (float) $lon,
            'current' => $result['weather'],
            'hourly' => $result['hourly'],
            'daily' => $result['daily'],
            'air' => $result['air'],
            'uv' => $result['uv'],
            'warnings' => $result['forecastWarnings'],
            'error' => $result['error'],
        ]);
    }
}

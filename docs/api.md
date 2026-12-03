# Remote schedule API (stub)

`RemoteProvider` is a stub in this release; the app is fully offline. This document fixes the contract
for a future server so the client can be implemented without changing the UI layer.

## Endpoint

```
GET {baseURL}/schedule?train=016А&date=2026-12-03
Accept: application/json
```

`date` is the local departure date (`yyyy-MM-dd`), `train` is the display train number.

## Response 200

```json
{
  "trips": [
    {
      "id": "B1F0C0DE-0000-4000-8000-000000000001",
      "trainNumber": "016А",
      "startDate": "2026-12-03T11:40:00+03:00",
      "stations": [
        {
          "id": "B1F0C0DE-0000-4000-8000-000000000101",
          "name": "Москва-Павелецкая",
          "timeZoneID": "Europe/Moscow",
          "arrival": null,
          "departure": "2026-12-03T11:40:00+03:00",
          "platform": "unknown",
          "note": null,
          "isTechnical": false
        },
        {
          "id": "B1F0C0DE-0000-4000-8000-000000000102",
          "name": "Рязань-1",
          "timeZoneID": "Europe/Moscow",
          "arrival": "2026-12-03T14:02:00+03:00",
          "departure": "2026-12-03T14:06:00+03:00",
          "platform": "left",
          "note": null,
          "isTechnical": false
        }
      ]
    }
  ]
}
```

## Rules

- All times are absolute instants in ISO 8601 with an explicit offset; `timeZoneID` is an IANA identifier used only
  for local display.
- First station has `arrival: null`, last station has `departure: null`; the client tolerates violations.
- Stations are ordered; `isTechnical: true` marks stops without passenger operations.
- `platform` is `left` | `right` | `unknown`.
- Errors: 4xx/5xx → `ScheduleError.badResponse`; malformed JSON → `.decoding`; offline → the app keeps working
  with the locally stored trip.

## Client behaviour

`RemoteProvider.fetchTrip(trainNumber:date:)` returns the first trip whose `trainNumber` matches. Scheduling,
delay, notifications and widgets never call the network — they consume the stored `Trip` only.

## Yandex Rasp API v3 (`YandexRaspClient`)

Fallback source of real timetables. Requires a free API key from
https://yandex.ru/dev/rasp/ ; the key is entered in Settings and never committed.

### Endpoint

```
GET https://api.rasp.yandex.net/v3.0/search/?apikey=<key>&from=<title>&to=<title>&date=YYYY-MM-DD&transport_types=train&limit=<n>&lang=ru_RU
```

| Param | Value |
| --- | --- |
| `apikey` | User key from Settings. `YandexRaspError.missingKey` when empty. |
| `from`, `to` | Station titles (`Москва-Павелецкая`, `Балаково`) or Yandex codes (`c213`, `s9600213`). |
| `date` | Local calendar day `yyyy-MM-dd`, built with a POSIX/Gregorian formatter. |
| `transport_types` | `train` only — long-distance. Suburban (`электричка`) needs a separate request with `suburban=true`; it is intentionally not mixed in. |
| `limit` | Number of segments, default 10. |
| `lang` | Response language, default `ru_RU`. |

### Response mapping

`segments[i]` → `YandexRaspSegment`:

| API field | Segment field |
| --- | --- |
| `thread.number` | `trainNumber` (display number, e.g. `016А`); `YandexRaspThread.trainNumber` keeps digits only (`016`) |
| `thread.title` | `routeTitle` |
| `from.title` | `from.name` |
| `from.time_zone` / `to.time_zone` (when present) | `from.timeZoneID` / `to.timeZoneID` |
| `departure`, `arrival` | `departure`, `arrival` (`ISO8601DateFormatter`; bare `+03` is normalized to `+03:00`) |
| `stops[]` | `stops[]` (name, arrival, departure, time zone) |

`YandexRaspClient.trip(segment:delay:)` → `Trip`:

| Trip element | Source |
| --- | --- |
| `first station` | `segment.from`; `arrival = nil`, `departure = segment.departure` |
| middle stations | `segment.stops` in order, with their own arrival/departure |
| `last station` | `segment.to`; `arrival = segment.arrival`, `departure = nil` |
| `platform` | `.unknown` |
| `note` | `nil` |
| `isTechnical` | `false` |
| `timeZoneID` | API station zone → `StationCatalog.exact(name)` → segment from/to zone → `Europe/Moscow` |
| `coordinate` | `CoordinateResolver.coordinate(forStationName:)` when known |
| `startDate` | first departure (delay-shifted when `delay` is passed) |

### Errors

| HTTP / condition | `YandexRaspError` |
| --- | --- |
| empty API key | `.missingKey` |
| URL cannot be assembled / empty `from` or `to` | `.badURL` |
| 401 | `.unauthorized` |
| 429 | `.rateLimited` |
| other non-200 | `.badResponse(code)` |
| body is not JSON or misses required fields | `.decoding` |
| 200 with no segments | `.empty` |

### Cache

Successful responses only, one JSON file per `from|to|date|limit` key hashed with SHA-256 under
`Caches/YandexRasp` (override with `cacheDirectory`), TTL 24 h, validated against the injected clock.
Reads and writes happen on a utility queue, never the main thread. 401/429/empty answers are never cached.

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

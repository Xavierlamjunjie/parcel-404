# ByteExpress (Parcel 404)

ByteExpress is a parcel-tracking service with customer accounts, carrier integrations, and an internal dispatch console.

## Challenge Description

Category: Web

ByteExpress has lost parcel `CYB-404`, but its manifest is restricted to staff. Investigate the application, understand how its authentication and carrier integrations work, and find a way to access the restricted dispatch data.

The challenge is hosted by the organizers. No participant files are required from `distrib/`.

## Flag Configuration

Before deployment, set the `FLAG` environment variable to the private challenge flag. For example:

```powershell
$env:FLAG = "CYBLTZ2026{your_actual_flag}"
docker compose up --build
```

Do not commit the actual flag to the repository. If `FLAG` is unset, the application uses `CYBLTZ2026{example_flag}` for local development.

## Hints

- Inspect the client-side code used by the dispatch console.
- Carrier integrations create signing references and secrets. Consider where those values are used during authentication.
- The dispatch console lists every queue it can load, including ones the routine status dropdown never mentions.

## Author

@Xavierlamjunjie

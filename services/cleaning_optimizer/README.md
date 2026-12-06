# Cleaning optimizer

The Python service generates a draft using Google OR-Tools. It forwards the administrator's Supabase access token to the scheduling RPC and uses a publishable project key. The Flutter admin publishes the reviewed draft through Supabase.

## Run locally

From the repository root in PowerShell, use Python 3.12 and the existing Supabase configuration.

```powershell
python -m pip install -r services/cleaning_optimizer/requirements.txt
$uni360Config = Get-Content config/supabase.json -Raw | ConvertFrom-Json
$env:UNI360_SUPABASE_URL = $uni360Config.SUPABASE_URL
$env:UNI360_SUPABASE_PUBLISHABLE_KEY = $uni360Config.SUPABASE_PUBLISHABLE_KEY
python services/cleaning_optimizer/server.py
```

In a second terminal, open the admin app.

```powershell
flutter run -d chrome --dart-define-from-file=config/supabase.json
```

For a hosted admin app, run the service behind HTTPS with the deployed admin origin in `UNI360_ADMIN_ORIGIN`. Set `BIND_HOST` and `PORT` to match the host and point the Flutter build at its HTTPS `/draft` URL.

Local web builds and desktop debug builds use port 8765 by default. To serve a single-port preview, set `UNI360_WEB_ROOT` to the Flutter Web build directory and open `http://127.0.0.1:8765/#/admin`.

## Schedule a day

1. In **Task Template**, create or edit the cleaning checklists and their eligible space types.
2. In **Auto Schedule Task**, choose **Create daily schedule**. Set the locations and earliest start times for the selected templates. With **Sweep floor** and **Mop floor** selected, enable **Alternate sweep and mop every two days** to share one location selection between them. Other selected templates stay daily.
3. Open a row in **Saved schedules**, choose the work date, and generate the draft. The schedule supplies the rules and locations. For shared equipment, use **Shared equipment** to set the available units. A certification requirement matches a verified certification on the worker profile.
4. Expand workers to review their assignments and open **Unassigned tasks** to review coverage. Uni360 keeps the latest draft per schedule and work date. Publishing checks the current work and availability before creating work orders.

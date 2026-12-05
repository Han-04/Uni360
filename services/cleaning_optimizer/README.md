# Cleaning optimizer

The Python service generates a draft using Google OR-Tools. It forwards the administrator's Supabase access token to the scheduling RPC and uses a publishable project key. The Flutter admin publishes the reviewed draft through Supabase.

## Run locally

From the repository root in PowerShell, use Python 3.12 and the existing Supabase configuration.

```powershell
python -m pip install -r services/cleaning_optimizer/requirements.txt
$uni360Config = Get-Content config/supabase.json -Raw | ConvertFrom-Json
$env:UNI360_SUPABASE_URL = $uni360Config.SUPABASE_URL
$env:UNI360_SUPABASE_PUBLISHABLE_KEY = $uni360Config.SUPABASE_PUBLISHABLE_KEY
$env:UNI360_ADMIN_ORIGIN = 'http://localhost:8080'
python services/cleaning_optimizer/server.py
```

In a second terminal, open the admin app.

```powershell
flutter run -d chrome --web-hostname localhost --web-port 8080 --dart-define-from-file=config/supabase.json --dart-define=UNI360_CLEANING_OPTIMIZER_URL=http://127.0.0.1:8765/draft
```

For a hosted admin app, run the service behind HTTPS with the deployed admin origin in `UNI360_ADMIN_ORIGIN`. Set `BIND_HOST` and `PORT` to match the host and point the Flutter build at its HTTPS `/draft` URL.

For a single-port local preview, build Flutter Web with the same optimizer URL and set `UNI360_WEB_ROOT` to the resulting build directory. Set `UNI360_ADMIN_ORIGIN` to `http://127.0.0.1:8765` and open `http://127.0.0.1:8765/#/admin`.

## Schedule a day

1. In **Task Template**, create or edit the cleaning checklists and their eligible space types.
2. In **Auto Schedule Task**, choose **Create daily schedule**. Select one or more checklists and a common first date. Set the fixed locations and one or more earliest start times for each template.
3. Choose the buildings, date, and templates for the draft. For a template with shared equipment, enter its available units using **Shared equipment**. Equipment names match case-insensitively. A certification requirement matches a verified certification on the worker profile.
4. Review the assignments and any unassigned work, then publish. Compare smaller groups of buildings when a single draft exceeds the solver's size limit.

"""Run the authenticated scheduling API. Publishing is done through Supabase."""

import json
import os
from datetime import date, timedelta
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen
from uuid import UUID

from optimizer import optimize
from patrol_optimizer import optimize_patrol


def is_local_web_origin(origin):
    try:
        parsed = urlsplit(origin)
        return (parsed.scheme in ("http", "https")
                and parsed.hostname in ("localhost", "127.0.0.1")
                and parsed.username is None and parsed.password is None
                and not (parsed.path or parsed.query or parsed.fragment))
    except ValueError:
        return False


def selected_templates(request):
    values = request.get("template_ids")
    if values is None:
        return None
    if not isinstance(values, list) or not values or not all(
        isinstance(value, str) for value in values
    ):
        raise ValueError("Select one or more task templates.")
    try:
        return {str(UUID(value)) for value in values}
    except ValueError:
        raise ValueError("Choose valid task templates for this run.") from None


def select_tasks(snapshot, templates):
    tasks = snapshot["tasks"]
    if templates is not None:
        tasks = [task for task in tasks if task["template_id"] in templates]
        snapshot["tasks"] = tasks
    eligibility = snapshot.get("template_eligibility")
    if eligibility is not None:
        for task in tasks:
            task["eligible"] = eligibility[task["template_id"]]
    return tasks


def validate_uuids(values, label):
    if not isinstance(values, list) or not values or not all(
        isinstance(value, str) for value in values
    ):
        raise ValueError(f"Select one or more {label}.")
    try:
        return [str(UUID(value)) for value in values]
    except ValueError:
        raise ValueError(f"Choose valid {label} for this run.") from None


def enrich_assignments(snapshot, result):
    by_id = {task["id"]: task for task in snapshot["tasks"]}
    for row in result.get("assignments", []):
        task = by_id.get(row["task_id"])
        if task is not None:
            row["template_id"] = task.get("template_id")
            row["facility_id"] = task.get("facility_id")
    return result


class DraftHandler(SimpleHTTPRequestHandler):
    def __init__(self, request, client_address, server):
        super().__init__(request, client_address, server, directory=server.web_root)

    def send_head(self):
        if not self.server.web_root:
            self.send_error(404)
            return None
        return super().send_head()

    def reply(self, status, value=None):
        body = json.dumps(value).encode() if value is not None else b""
        self.send_response(status)
        origin = self.headers.get("Origin")
        if origin and (
            origin == self.server.admin_origin
            or (self.server.server_address[0] == "127.0.0.1"
                and is_local_web_origin(self.server.admin_origin) and is_local_web_origin(origin))
        ):
            self.send_header("Access-Control-Allow-Origin", origin)
            self.send_header("Vary", "Origin")
        self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def do_OPTIONS(self):
        self.reply(204 if self.path in ("/draft", "/routine-draft", "/event-draft") else 404)

    def rpc(self, name, params, auth):
        request = Request(
            f"{self.server.supabase_url}/rest/v1/rpc/{name}",
            data=json.dumps(params).encode(),
            headers={"Authorization": auth, "apikey": self.server.supabase_key,
                     "Content-Type": "application/json"},
            method="POST",
        )
        with urlopen(request, timeout=60) as response:
            return json.load(response)

    def do_POST(self):
        if self.path not in ("/draft", "/routine-draft", "/event-draft"):
            self.reply(404, {"message": "Use the cleaning draft endpoint."})
            return
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            self.reply(401, {"message": "Sign in as an administrator."})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 524288:
                raise ValueError("Invalid cleaning draft request size.")
            request = json.loads(self.rfile.read(length))
            if self.path == "/routine-draft":
                self.reply(200, self.routine_draft(request, auth))
                return
            if self.path == "/event-draft":
                self.reply(200, self.event_draft(request, auth))
                return
            saved_schedule = request.get("saved_schedule_id")
            if saved_schedule:
                scope = {"target_schedule": saved_schedule, "work_date": request["work_date"]}
                snapshot = self.rpc("saved_cleaning_optimizer_input", scope, auth)
            else:
                scope = {"work_date": request["work_date"], "building_ids": request["building_ids"],
                         "compact": True}
                snapshot = self.rpc("cleaning_optimizer_input", scope, auth)
            templates = selected_templates(request)
            if not select_tasks(snapshot, templates) and templates is not None:
                raise ValueError("No work is due for the selected templates on this date.")
            result = optimize(snapshot)
            if saved_schedule:
                result = self.rpc("store_saved_cleaning_draft", {**scope, "result": result}, auth)
            self.reply(200, result)
        except HTTPError as error:
            raw_body = error.read().decode("utf-8", errors="replace")
            self.log_error("Supabase RPC HTTPError %s: %s", error.code, raw_body[:500])
            if error.code in (400, 401, 403, 422):
                try:
                    message = json.loads(raw_body).get("message", "The schedule request was rejected.")
                except Exception:
                    message = "The schedule request was rejected."
                self.reply(error.code, {"message": message})
            else:
                self.reply(502, {"message": "Uni360 could not load scheduling data."})
        except (ValueError, KeyError) as error:
            self.reply(400, {"message": str(error)})
        except Exception:
            self.log_error("Could not generate a cleaning draft.")
            self.reply(503, {"message": "The optimizer is unavailable. Try again."})

    def routine_draft(self, request, auth):
        kind = request["schedule_kind"]
        first = date.fromisoformat(request["first_date"])
        last = date.fromisoformat(request["last_date"])
        if "location_ids" in request or "round_times" in request:
            if kind not in ("daily", "weekly", "monthly"):
                raise ValueError("Choose Daily, Weekly, or Monthly.")
            template_ids = validate_uuids(request.get("template_ids"), "task templates")
            raw_locations = request.get("location_ids") or []
            location_ids = validate_uuids(raw_locations, "locations") if raw_locations else []
            round_times = request.get("round_times") or []
            if not location_ids and not round_times:
                raise ValueError("Select one or more locations or patrol round times.")
            snapshots = self.rpc("adhoc_routine_optimizer_inputs", {
                "schedule_kind": kind,
                "template_ids": template_ids,
                "location_ids": location_ids,
                "first_date": first.isoformat(),
                "last_date": last.isoformat(),
                "round_times": round_times,
            }, auth)
            days = []
            for snapshot in snapshots:
                if select_tasks(snapshot, None):
                    result = enrich_assignments(snapshot, optimize(snapshot))
                    days.append({"date": snapshot["date"], **result})
            return {"schedule_kind": kind, "days": days}
        templates = selected_templates(request)
        if kind == "patrol":
            if first.weekday() != 0 or (last - first).days != 6:
                raise ValueError("Choose a Monday through Sunday for patrol.")
            if templates is not None:
                options = self.rpc("schedule_template_options", {"schedule_kind": kind}, auth)
                if templates != {template["id"] for template in options} or len(templates) != 1:
                    raise ValueError("Select the template configured for the fixed patrol route.")
            snapshot = self.rpc("patrol_optimizer_input", {"target_week": first.isoformat()}, auth)
            return {"schedule_kind": kind, **optimize_patrol(snapshot)}
        if kind == "campus_cleaning":
            snapshots = self.campus_cleaning_inputs(first, last, auth)
        elif kind in ("monthly", "weekly"):
            snapshots = self.rpc("maintenance_optimizer_inputs", {
                "schedule_kind": kind,
                "first_date": first.isoformat(),
                "last_date": last.isoformat(),
            }, auth)
        else:
            raise ValueError("Choose daily, weekly, or monthly.")
        days = []
        for snapshot in snapshots:
            if select_tasks(snapshot, templates):
                days.append({"date": snapshot["date"], **optimize(snapshot)})
        return {"schedule_kind": kind, "days": days}

    def event_draft(self, request, auth):
        raw_dates = request.get("event_dates")
        if not isinstance(raw_dates, list) or not raw_dates:
            raise ValueError("Select at least one event date.")
        event_dates = sorted({date.fromisoformat(value).isoformat() for value in raw_dates})
        location_ids = validate_uuids(request.get("location_ids"), "locations")
        task_specs = request.get("task_specs")
        if not isinstance(task_specs, list) or not task_specs:
            raise ValueError("Select at least one task template and start time.")
        allow_overlap = bool(request.get("allow_overlap", False))
        response = self.rpc("event_schedule_optimizer_inputs", {
            "event_dates": event_dates,
            "location_ids": location_ids,
            "task_specs": task_specs,
            "allow_overlap": allow_overlap,
        }, auth)
        conflicts = response.get("conflicts") or []
        if conflicts:
            return {"conflicts": conflicts, "days": []}
        days = []
        for snapshot in response.get("snapshots") or []:
            if select_tasks(snapshot, None):
                result = enrich_assignments(snapshot, optimize(snapshot))
                days.append({"date": snapshot["date"], **result})
        return {"conflicts": [], "days": days}

    def campus_cleaning_inputs(self, first, last, auth):
        horizon = (last - first).days
        if not 0 <= horizon <= 6:
            raise ValueError("Choose up to seven dates for campus cleaning.")
        schedule = self.rpc("fixed_campus_cleaning_schedule", {}, auth)
        for offset in range(horizon + 1):
            work_date = first + timedelta(days=offset)
            if work_date.weekday() < 6:
                yield self.rpc("saved_cleaning_optimizer_input", {
                    "target_schedule": schedule["id"],
                    "work_date": work_date.isoformat(),
                }, auth)


if __name__ == "__main__":
    server = ThreadingHTTPServer((os.environ.get("BIND_HOST", "127.0.0.1"),
                                  int(os.environ.get("PORT", "8765"))), DraftHandler)
    server.supabase_url = os.environ["UNI360_SUPABASE_URL"].rstrip("/")
    server.supabase_key = os.environ["UNI360_SUPABASE_PUBLISHABLE_KEY"]
    server.admin_origin = os.environ.get("UNI360_ADMIN_ORIGIN", "http://127.0.0.1:8765")
    server.web_root = os.environ.get("UNI360_WEB_ROOT")
    server.serve_forever()

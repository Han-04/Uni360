"""Run the authenticated draft API. Publishing is done through Supabase."""

import json
import os
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

from optimizer import optimize


def is_local_web_origin(origin):
    try:
        parsed = urlsplit(origin)
        return (parsed.scheme in ("http", "https")
                and parsed.hostname in ("localhost", "127.0.0.1")
                and parsed.username is None and parsed.password is None
                and not (parsed.path or parsed.query or parsed.fragment))
    except ValueError:
        return False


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
        self.reply(204 if self.path == "/draft" else 404)

    def rpc(self, name, params, auth):
        request = Request(
            f"{self.server.supabase_url}/rest/v1/rpc/{name}",
            data=json.dumps(params).encode(),
            headers={"Authorization": auth, "apikey": self.server.supabase_key,
                     "Content-Type": "application/json"},
            method="POST",
        )
        with urlopen(request, timeout=15) as response:
            return json.load(response)

    def do_POST(self):
        if self.path != "/draft":
            self.reply(404, {"message": "Use the cleaning draft endpoint."})
            return
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            self.reply(401, {"message": "Sign in as an administrator."})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 65536:
                raise ValueError("Invalid cleaning draft request size.")
            request = json.loads(self.rfile.read(length))
            saved_schedule = request.get("saved_schedule_id")
            if saved_schedule:
                scope = {"target_schedule": saved_schedule, "work_date": request["work_date"]}
                snapshot = self.rpc("saved_cleaning_optimizer_input", scope, auth)
            else:
                scope = {"work_date": request["work_date"], "building_ids": request["building_ids"],
                         "compact": True}
                snapshot = self.rpc("cleaning_optimizer_input", scope, auth)
            templates = request.get("template_ids") if not saved_schedule else None
            if templates:
                if not isinstance(templates, list) or not all(isinstance(value, str) for value in templates):
                    raise ValueError("Choose valid task templates for this run.")
                selected = set(templates)
                snapshot["tasks"] = [
                    task for task in snapshot["tasks"] if task["template_id"] in selected
                ]
            eligibility = snapshot["template_eligibility"]
            for task in snapshot["tasks"]:
                task["eligible"] = eligibility[task["template_id"]]
            result = optimize(snapshot)
            if saved_schedule:
                result = self.rpc("store_saved_cleaning_draft", {**scope, "result": result}, auth)
            self.reply(200, result)
        except HTTPError as error:
            if error.code in (400, 401, 403, 422):
                message = json.load(error).get("message", "The schedule request was rejected.")
                self.reply(error.code, {"message": message})
            else:
                self.reply(502, {"message": "Uni360 could not load scheduling data."})
        except (ValueError, KeyError) as error:
            self.reply(400, {"message": str(error)})
        except Exception:
            self.log_error("Could not generate a cleaning draft.")
            self.reply(503, {"message": "The optimizer is unavailable. Try again."})


if __name__ == "__main__":
    server = ThreadingHTTPServer((os.environ.get("BIND_HOST", "127.0.0.1"),
                                  int(os.environ.get("PORT", "8765"))), DraftHandler)
    server.supabase_url = os.environ["UNI360_SUPABASE_URL"].rstrip("/")
    server.supabase_key = os.environ["UNI360_SUPABASE_PUBLISHABLE_KEY"]
    server.admin_origin = os.environ.get("UNI360_ADMIN_ORIGIN", "http://127.0.0.1:8765")
    server.web_root = os.environ.get("UNI360_WEB_ROOT")
    server.serve_forever()

import json
import os
import socket
import subprocess
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit


def query_database():
    secret_response = subprocess.check_output(
        [
            "aws", "secretsmanager", "get-secret-value",
            "--secret-id", os.environ["DB_SECRET_ARN"],
            "--query", "SecretString", "--output", "text",
            "--cli-connect-timeout", "3", "--cli-read-timeout", "4",
        ],
        text=True,
        stderr=subprocess.DEVNULL,
        timeout=8,
    )
    secret = json.loads(secret_response)
    with tempfile.NamedTemporaryFile(mode="w+", encoding="utf-8") as config:
        config.write("[client]\n")
        config.write(f"user={json.dumps(secret['username'])}\n")
        config.write(f"password={json.dumps(secret['password'])}\n")
        config.flush()

        return subprocess.check_output(
            [
                "mysql", f"--defaults-extra-file={config.name}",
                "--protocol=TCP", "--host", os.environ["DB_HOST"],
                "--port", os.environ["DB_PORT"],
                "--ssl-ca=/opt/three-tier/rds-ca.pem", "--ssl-verify-server-cert",
                "--connect-timeout=4", "--batch", "--skip-column-names",
                "--database", os.environ["DB_NAME"], "--execute=SELECT 1",
            ],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=7,
        ).strip()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlsplit(self.path).path
        if path == os.environ["HEALTH_PATH"]:
            self.respond(200, {"status": "ok"})
        elif path == "/api":
            result = {"was": socket.gethostname(), "db": "unavailable"}
            try:
                if query_database() == "1":
                    result["db"] = "ok"
            except (OSError, subprocess.SubprocessError, ValueError, KeyError) as error:
                self.log_error("Database probe failed (%s)", type(error).__name__)
            self.respond(200 if result["db"] == "ok" else 503, result)
        else:
            self.respond(404, {"status": "not found"})

    def respond(self, status, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    port = int(os.environ["LISTEN_PORT"])
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()

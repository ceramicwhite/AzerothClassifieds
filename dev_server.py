"""Serve Azeroth Classifieds releases and receive playtest feedback on the local network."""

import argparse
from datetime import datetime, timezone
from hmac import compare_digest
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import html
import io
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import tempfile
from threading import Lock
from urllib.parse import parse_qs, unquote, urlsplit


ROOT = Path(__file__).resolve().parent
MAX_MESSAGE_BYTES = 64 * 1024
MAX_FILE_BYTES = 30 * 1024 * 1024
MAX_INBOX_BYTES = 300 * 1024 * 1024
ZIP_NAME = re.compile(r"(?:AzerothClassifieds|ChatWatcher_LFG_TRADE)-[a-zA-Z0-9._-]+\.zip")


class FeedbackError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


class FeedbackInbox:
    def __init__(self, directory):
        self.directory = directory
        self.lock = Lock()

    def save(self, name, source, length):
        safe_name = re.sub(r"[^a-zA-Z0-9._-]+", "-", name.strip()).strip("._-")
        safe_name = safe_name[:120] or "attachment"
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        target = self.directory / f"{stamp}-{secrets.token_hex(6)}-{safe_name}"

        with self.lock:
            self.directory.mkdir(mode=0o700, exist_ok=True)
            used = sum(entry.stat().st_size for entry in self.directory.iterdir() if entry.is_file())
            if used + length > MAX_INBOX_BYTES:
                raise FeedbackError(HTTPStatus.INSUFFICIENT_STORAGE, "The feedback inbox is full.")

            with tempfile.NamedTemporaryFile(dir=self.directory, prefix=".incoming-", delete=False) as output:
                temporary = Path(output.name)
                try:
                    remaining = length
                    while remaining:
                        chunk = source.read(min(remaining, 65536))
                        if not chunk:
                            raise FeedbackError(HTTPStatus.BAD_REQUEST, "The upload ended early.")
                        output.write(chunk)
                        remaining -= len(chunk)
                    output.close()
                    os.replace(temporary, target)
                finally:
                    temporary.unlink(missing_ok=True)

        return target.name


class AzerothClassifiedsHandler(BaseHTTPRequestHandler):
    server_version = "AzerothClassifiedsDev/1.0"

    def setup(self):
        self.request.settimeout(15)
        super().setup()

    def send_headers(self, status, media_type, length):
        self.send_response(status)
        self.send_header("Content-Type", media_type)
        self.send_header("Content-Length", str(length))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header(
            "Content-Security-Policy",
            f"default-src 'none'; script-src 'nonce-{self.server.token}'; "
            "style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; "
            "form-action 'self'; frame-ancestors 'none'",
        )
        self.end_headers()

    def send_bytes(self, status, media_type, body, *, head_only=False):
        self.send_headers(status, media_type, len(body))
        if not head_only:
            self.wfile.write(body)

    def send_json(self, status, **payload):
        self.send_bytes(status, "application/json; charset=utf-8", json.dumps(payload).encode())

    def allowed_host(self):
        return self.headers.get("Host") == self.server.public_host

    def release_files(self):
        return {
            path.name: path
            for path in self.server.downloads.iterdir()
            if ZIP_NAME.fullmatch(path.name) and not path.is_symlink() and path.is_file()
        }

    def serve_release(self, *, head_only):
        if not self.allowed_host():
            self.send_error(HTTPStatus.BAD_REQUEST, "Use the server's LAN address")
            return

        try:
            request = urlsplit(self.path)
        except ValueError:
            self.send_error(HTTPStatus.BAD_REQUEST)
            return
        if request.scheme or request.netloc:
            self.send_error(HTTPStatus.BAD_REQUEST)
            return

        releases = self.release_files()
        if request.path == "/":
            names = sorted(releases, reverse=True)
            branded = [name for name in names if name.startswith("AzerothClassifieds-")]
            # The old running server only accepts ChatWatcher filenames. Keep its links
            # valid during upgrades and list the branded copy once this server is restarted.
            aliases = {
                "ChatWatcher_LFG_TRADE-" + name.removeprefix("AzerothClassifieds-").removesuffix(".zip")
                + "-Azeroth-Classifieds.zip"
                for name in branded
            }
            links = "\n".join(
                f'<li><a href="/{name}" download>{html.escape(name)}</a></li>'
                for name in branded + [
                    name for name in names if name.startswith("ChatWatcher_LFG_TRADE-") and name not in aliases
                ]
            ) or "<li>No builds yet.</li>"
            page = self.server.template.replace("@@TOKEN@@", self.server.token).replace("@@DOWNLOADS@@", links)
            self.send_bytes(HTTPStatus.OK, "text/html; charset=utf-8", page.encode(), head_only=head_only)
            return

        path = releases.get(unquote(request.path.removeprefix("/")))
        if not path:
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        try:
            archive = path.open("rb")
        except FileNotFoundError:
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        with archive:
            self.send_headers(HTTPStatus.OK, "application/zip", os.fstat(archive.fileno()).st_size)
            if not head_only:
                shutil.copyfileobj(archive, self.wfile)

    def do_GET(self):
        self.serve_release(head_only=False)

    def do_HEAD(self):
        self.serve_release(head_only=True)

    def do_POST(self):
        if not self.allowed_host():
            self.send_json(HTTPStatus.BAD_REQUEST, error="Use the server's LAN address.")
            return
        if not compare_digest(
            self.headers.get("X-Azeroth-Classifieds-Token", "").encode("latin-1"), self.server.token.encode()
        ):
            self.send_json(HTTPStatus.FORBIDDEN, error="Reload the feedback page and try again.")
            return

        try:
            request = urlsplit(self.path)
            if request.scheme or request.netloc:
                raise FeedbackError(HTTPStatus.BAD_REQUEST, "Invalid submission URL.")
            if request.path == "/feedback/message":
                limit = MAX_MESSAGE_BYTES
                name = "message.txt"
            elif request.path == "/feedback/file":
                limit = MAX_FILE_BYTES
                name = parse_qs(request.query).get("name", [""])[0]
                if not name:
                    raise FeedbackError(HTTPStatus.BAD_REQUEST, "Choose a file first.")
            else:
                raise FeedbackError(HTTPStatus.NOT_FOUND, "Unknown feedback URL.")

            length = int(self.headers.get("Content-Length", "0"))
            if length <= 0:
                raise FeedbackError(HTTPStatus.BAD_REQUEST, "The submission is empty.")
            if length > limit:
                raise FeedbackError(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, "The submission exceeds the size limit.")

            body = self.rfile
            if request.path == "/feedback/message":
                message = self.rfile.read(length)
                if len(message) != length or not message.decode("utf-8").strip():
                    raise FeedbackError(HTTPStatus.BAD_REQUEST, "Enter a feedback message.")
                body = io.BytesIO(message)
            saved = self.server.inbox.save(name, body, length)
        except FeedbackError as error:
            self.send_json(error.status, error=str(error))
        except ValueError:
            self.send_json(HTTPStatus.BAD_REQUEST, error="Invalid submission.")
        except TimeoutError:
            self.send_json(HTTPStatus.REQUEST_TIMEOUT, error="The upload timed out.")
        except OSError as error:
            self.log_error("Could not store feedback: %s", error)
            self.send_json(HTTPStatus.INTERNAL_SERVER_ERROR, error="Could not save the submission.")
        else:
            self.send_json(HTTPStatus.CREATED, saved=saved)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="192.168.1.104")
    parser.add_argument("--port", type=int, default=8003)
    options = parser.parse_args()
    downloads = ROOT / "dist"
    template = (ROOT / "dev_server.html").read_text(encoding="utf-8")
    with ThreadingHTTPServer((options.bind, options.port), AzerothClassifiedsHandler) as server:
        server.public_host = f"{options.bind}:{options.port}"
        server.downloads = downloads
        server.template = template
        server.token = secrets.token_urlsafe(32)
        server.inbox = FeedbackInbox(ROOT / "feedback")
        print(f"Azeroth Classifieds server listening at http://{server.public_host}/", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()

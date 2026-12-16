"""Run a private, persistent Phase 1 preview on an Apple Silicon Mac."""

import base64
import hashlib
import hmac
import http.client
import json
import os
import platform
import secrets
import shutil
import signal
import subprocess
import sys
import tarfile
import time
import urllib.error
import urllib.parse
import urllib.request
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOCAL = ROOT / ".local"
PG, AUTH, REST, WEB = 55461, 55462, 55463, 55460
URL = f"http://127.0.0.1:{WEB}"
EMAIL = "admin@agronova.test"
AUTH_RELEASE = "v2.198.0"
AUTH_SHA = "c28c3d67476cf1a76b0bff40fe8b839cbb8a68cc81d7b135a18c1081de3c6ba8"


def run(*args, **options):
    return subprocess.run(list(map(str, args)), check=True, **options)


def token(secret, role):
    def enc(data):
        return base64.urlsafe_b64encode(data).decode().rstrip("=")

    head = enc(b'{"typ":"JWT","alg":"HS256"}')
    payload = enc(
        json.dumps(
            {"role": role, "iss": "supabase", "exp": int(time.time()) + 31536000}
        ).encode()
    )
    signed = (head + "." + payload).encode()
    return (
        signed.decode()
        + "."
        + enc(hmac.new(secret.encode(), signed, hashlib.sha256).digest())
    )


def fetch_auth():
    folder = LOCAL / "auth"
    if (folder / "auth").exists():
        return folder
    archive = LOCAL / "auth-release.tar.gz"
    urllib.request.urlretrieve(
        f"https://github.com/supabase/auth/releases/download/{AUTH_RELEASE}/auth-{AUTH_RELEASE}-darwin-arm64.tar.gz",
        archive,
    )
    if hashlib.sha256(archive.read_bytes()).hexdigest() != AUTH_SHA:
        raise RuntimeError("Supabase Auth download did not match its pinned digest.")
    folder.mkdir(exist_ok=True)
    with tarfile.open(archive) as bundle:
        for item in bundle:
            if (
                item.isfile()
                and (item.name == "auth" or item.name.startswith("migrations/"))
                and ".." not in Path(item.name).parts
            ):
                bundle.extract(item, folder)
    return folder


def auth_call(route, method="GET", body=None, jwt=None):
    headers = {"Content-Type": "application/json"}
    if jwt:
        headers["Authorization"] = "Bearer " + jwt
    req = urllib.request.Request(
        f"http://127.0.0.1:{AUTH}" + route,
        data=json.dumps(body).encode() if body else None,
        headers=headers,
        method=method,
    )
    with urllib.request.urlopen(req, timeout=8) as res:
        return json.load(res)


class Gateway(SimpleHTTPRequestHandler):
    def dispatch(self):
        paths = {"/rest/v1": REST, "/auth/v1": AUTH}
        prefix = next(
            (v for v in paths if self.path.startswith(v + "/") or self.path == v), None
        )
        if prefix is None:
            if self.command in ("GET", "HEAD"):
                return super().do_GET() if self.command == "GET" else super().do_HEAD()
            return self.send_error(405)
        route = self.path[len(prefix) :] or "/"
        # The local preview has neither a public signup nor an admin endpoint in its browser gateway.
        if prefix == "/auth/v1" and route.split("?")[0] not in (
            "/token",
            "/logout",
            "/user",
            "/health",
        ):
            return self.send_error(404)
        upstream = http.client.HTTPConnection("127.0.0.1", paths[prefix], timeout=20)
        try:
            body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
            headers = {
                k: v
                for k, v in self.headers.items()
                if k.lower()
                not in ("host", "connection", "content-length", "accept-encoding")
            }
            upstream.request(self.command, route, body=body or None, headers=headers)
            response = upstream.getresponse()
            data = response.read()
            self.send_response(response.status)
            for k, v in response.getheaders():
                if k.lower() not in (
                    "connection",
                    "transfer-encoding",
                    "content-length",
                    "server",
                    "date",
                ):
                    self.send_header(k, v)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(data)
        finally:
            upstream.close()

    do_GET = do_POST = do_PATCH = do_PUT = do_DELETE = do_HEAD = dispatch


def main():
    os.umask(0o077)
    LOCAL.mkdir(mode=0o700, exist_ok=True)
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise SystemExit(
            "Use the standard Supabase CLI setup in README.md on this platform."
        )
    pgdir = (
        Path(
            subprocess.check_output(
                ["brew", "--prefix", "postgresql@17"], text=True
            ).strip()
        )
        / "bin"
    )
    for binary in ("postgrest", "flutter"):
        if shutil.which(binary) is None:
            raise SystemExit(binary + " must be installed. See README.md.")
    args = sys.argv[1:]
    if args not in ([], ["--no-open"], ["--backend-only"], ["--show-login"]) and not (
        len(args) == 2 and args[0] == "--add-user"
    ):
        raise SystemExit(
            "Options: --no-open, --backend-only, --show-login, --add-user EMAIL"
        )
    config = LOCAL / "secrets.json"
    if not config.exists():
        config.write_text(
            json.dumps(
                {
                    k: secrets.token_urlsafe(32)
                    for k in ("db", "jwt", "auth", "rest", "password")
                }
            )
        )
    secrets_ = json.loads(config.read_text())
    login = LOCAL / "first-login.txt"
    login.write_text(
        f'Local preview only\n{URL}\nEmail: {EMAIL}\nPassword: {secrets_["password"]}\n'
    )
    if args == ["--show-login"]:
        print(login.read_text())
        return
    if args and args[0] == "--add-user":
        email = args[1]
        password = secrets.token_urlsafe(18)
        auth_call(
            "/admin/users",
            "POST",
            {"email": email, "password": password, "email_confirm": True},
            token(secrets_["jwt"], "service_role"),
        )
        print(f"Local sign-in for {email}\nPassword: {password}")
        return
    folder = fetch_auth()
    pg_env = {
        **os.environ,
        "PGPASSWORD": secrets_["db"],
        "PGHOST": "127.0.0.1",
        "PGPORT": str(PG),
        "PGUSER": "postgres",
        "PGDATABASE": "postgres",
    }

    def sql(script):
        result = run(
            pgdir / "psql",
            "-XAtq",
            "--set",
            "ON_ERROR_STOP=1",
            input=script,
            text=True,
            env=pg_env,
            stdout=subprocess.PIPE,
        )
        return result.stdout.strip()

    data = LOCAL / "pgdata"
    if not (data / "PG_VERSION").exists():
        pw = LOCAL / "pgpass-init"
        pw.write_text(secrets_["db"])
        try:
            run(
                pgdir / "initdb",
                "-D",
                data,
                "-U",
                "postgres",
                "--pwfile",
                pw,
                "--auth=scram-sha-256",
                "--locale=C",
                "--encoding=UTF8",
                stdout=subprocess.DEVNULL,
            )
        finally:
            pw.unlink(missing_ok=True)
    processes = []
    started_pg = False

    def spawn(name, cmd, env, cwd=None):
        log = (LOCAL / (name + ".log")).open("ab")
        try:
            proc = subprocess.Popen(
                cmd,
                env={**os.environ, **env},
                cwd=cwd,
                stdout=log,
                stderr=subprocess.STDOUT,
            )
        finally:
            log.close()
        processes.append(proc)
        return proc

    def wait_http(address, proc):
        for _ in range(120):
            if proc.poll() is not None:
                raise RuntimeError(
                    "A local service exited. See " + str(LOCAL) + " for logs."
                )
            try:
                with urllib.request.urlopen(address, timeout=0.5):
                    return
            except (OSError, urllib.error.URLError):
                time.sleep(0.25)
        raise RuntimeError("Timed out starting " + address)

    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    # Reserve the browser port before touching any running database.
    gateway = ThreadingHTTPServer(
        ("127.0.0.1", WEB), partial(Gateway, directory=str(ROOT / "build/web"))
    )
    try:
        if (
            subprocess.run(
                [str(pgdir / "pg_ctl"), "-D", str(data), "status"],
                stdout=subprocess.DEVNULL,
            ).returncode
            != 0
        ):
            run(
                pgdir / "pg_ctl",
                "-D",
                data,
                "-l",
                LOCAL / "postgres.log",
                "-o",
                f"-p {PG} -h 127.0.0.1 -c unix_socket_directories='' ",
                "-w",
                "start",
                stdout=subprocess.DEVNULL,
            )
            started_pg = True
        if sql("select count(*) from pg_roles where rolname='authenticator';") == "0":
            sql(
                f"""begin; create role anon; create role authenticated; create role service_role bypassrls;
                create role authenticator login noinherit password '{secrets_['rest']}';
                grant anon,authenticated,service_role to authenticator;
                create role supabase_auth_admin login password '{secrets_['auth']}';
                create schema auth authorization supabase_auth_admin;
                grant usage on schema auth to anon,authenticated,service_role;
                alter role supabase_auth_admin set search_path=auth,public;
                create extension if not exists pgcrypto; commit;"""
            )
        auth_env = {
            "DATABASE_URL": f"postgres://supabase_auth_admin:{secrets_['auth']}@127.0.0.1:{PG}/postgres?sslmode=disable",
            "DB_NAMESPACE": "auth",
            "GOTRUE_DB_DRIVER": "postgres",
            "GOTRUE_JWT_SECRET": secrets_["jwt"],
            "GOTRUE_JWT_AUD": "authenticated",
            "GOTRUE_JWT_ADMIN_ROLES": "service_role",
            "GOTRUE_JWT_DEFAULT_GROUP_NAME": "authenticated",
            "GOTRUE_SITE_URL": URL,
            "API_EXTERNAL_URL": URL + "/auth/v1",
            "PORT": str(AUTH),
            "GOTRUE_API_HOST": "127.0.0.1",
            "GOTRUE_DISABLE_SIGNUP": "true",
            "GOTRUE_EXTERNAL_EMAIL_ENABLED": "true",
        }
        with (LOCAL / "auth-migrations.log").open("ab") as log:
            run(
                folder / "auth",
                "migrate",
                cwd=folder,
                env={**os.environ, **auth_env},
                stdout=log,
                stderr=log,
            )
        auth = spawn("auth", [str(folder / "auth"), "serve"], auth_env, folder)
        wait_http(f"http://127.0.0.1:{AUTH}/health", auth)
        sql(
            "create schema if not exists agronova_preview; create table if not exists agronova_preview.migrations(name text primary key);"
        )
        for migration in sorted((ROOT / "supabase/migrations").glob("*.sql")):
            if not sql(
                f"select name from agronova_preview.migrations where name='{migration.name}';"
            ):
                # Single outer transaction also records migration completion.
                text = migration.read_text().strip()
                if text.lower().startswith("begin;") and text.lower().endswith(
                    "commit;"
                ):
                    text = text[6:-7]
                sql(
                    "begin;\n"
                    + text
                    + f"\ninsert into agronova_preview.migrations values ('{migration.name}'); commit;"
                )
        if sql("select count(*) from public.companies;") == "0":
            if sql(f"select count(*) from auth.users where email='{EMAIL}';") == "0":
                auth_call(
                    "/admin/users",
                    "POST",
                    {
                        "email": EMAIL,
                        "password": secrets_["password"],
                        "email_confirm": True,
                    },
                    token(secrets_["jwt"], "service_role"),
                )
            boot = (ROOT / "supabase/bootstrap.sql").read_text()
            for source, target in [
                ("replace-me@example.invalid", EMAIL),
                ("Replace with administrator name", "Local administrator"),
                ("Replace with company name", "AgroNova"),
                ("REPLACE-ME", "AGR"),
            ]:
                boot = boot.replace("'" + source + "'", "'" + target + "'", 1)
            sql(boot)
        rest = spawn(
            "rest",
            ["postgrest"],
            {
                "PGRST_DB_URI": f"postgres://authenticator:{secrets_['rest']}@127.0.0.1:{PG}/postgres",
                "PGRST_DB_SCHEMA": "public",
                "PGRST_DB_ANON_ROLE": "anon",
                "PGRST_JWT_SECRET": secrets_["jwt"],
                "PGRST_SERVER_HOST": "127.0.0.1",
                "PGRST_SERVER_PORT": str(REST),
            },
        )
        wait_http(f"http://127.0.0.1:{REST}/", rest)
        public = LOCAL / "client.json"
        public.write_text(
            json.dumps(
                {
                    "SUPABASE_URL": URL,
                    "SUPABASE_PUBLISHABLE_KEY": token(secrets_["jwt"], "anon"),
                }
            )
        )
        if args != ["--backend-only"]:
            run(
                "flutter",
                "build",
                "web",
                "--release",
                "--no-web-resources-cdn",
                f"--dart-define-from-file={public}",
                cwd=ROOT,
            )
        print(f"Local AgroNova ready at {URL}\nLogin stored in {login}", flush=True)
        if not args:
            run("open", URL)
            run("open", "-a", "TextEdit", login)
        gateway.serve_forever()
    finally:
        gateway.server_close()
        for proc in reversed(processes):
            proc.terminate()
            proc.wait(timeout=10)
        if started_pg:
            run(
                pgdir / "pg_ctl",
                "-D",
                data,
                "-m",
                "fast",
                "stop",
                stdout=subprocess.DEVNULL,
            )


if __name__ == "__main__":
    main()

"""Resilience shim for mcp-proxy named servers.

mcp-proxy 0.8.2 runs every named server in one process and has no per-server
error isolation: if a single backend exits non-zero while a session is being
set up (e.g. slack-mcp-server dying on an expired token), the failure
propagates through the shared anyio TaskGroup and crashes the whole proxy
container — every source then reports 0 tools. See the `just slack-tokens`
recipe for that exact case.

This shim wraps a backend command:
`mcp-resilient [--env-prefix P] [--lazy] <cmd> [args...]`.
It runs the real server with inherited stdio (fully transparent while healthy).
If the real server fails to start / exits non-zero, we degrade to a minimal
MCP stdio server that advertises no tools instead of leaving a dead pipe — so
one bad egg only shows up as an empty source, and the rest of the proxy keeps
serving.

Relies on the real server checking its config/auth and exiting BEFORE it reads
stdin (slack-mcp-server does), so the client's `initialize` request is still
buffered in the pipe for the stub to answer.

With --lazy the shim sits between mcp-proxy and the server instead: it stops
the server after IDLE_S without a request in flight, answers ping and repeated
list requests from what the server last returned, and starts it again for any
other request, replaying the proxy's `initialize` first. mcp-proxy initializes
each backend once at startup, so an idle server costs only this shim.
"""

import json
import os
import subprocess
import sys
import threading
import time

IDLE_S = 600
# Must match envPrefix in mcp-proxy.nix.
ENV_PREFIX_ROOT = "MCPENV_"
INIT_TIMEOUT_S = 120

# MCP stdio transport is newline-delimited JSON-RPC (one message per line).
_EMPTY_RESULTS = {
    "tools/list": {"tools": []},
    "resources/list": {"resources": []},
    "resources/templates/list": {"resourceTemplates": []},
    "prompts/list": {"prompts": []},
    "ping": {},
}

_LIST_CHANGED = {
    "notifications/tools/list_changed": "tools/list",
    "notifications/prompts/list_changed": "prompts/list",
    "notifications/resources/list_changed": "resources/",
}

_out_lock = threading.Lock()


def _write(msg):
    with _out_lock:
        sys.stdout.write(json.dumps(msg) + "\n")
        sys.stdout.flush()


def _stub_answer(msg):
    mid = msg.get("id")
    if mid is None or "method" not in msg:
        return  # notification (e.g. notifications/initialized) — ignore
    method = msg["method"]
    if method == "initialize":
        params = msg.get("params") or {}
        result = {
            "protocolVersion": params.get("protocolVersion", "2025-06-18"),
            "capabilities": {"tools": {}, "resources": {}, "prompts": {}},
            "serverInfo": {"name": "unavailable", "version": "0"},
        }
    else:
        result = _EMPTY_RESULTS.get(method, {})
    _write({"jsonrpc": "2.0", "id": mid, "result": result})


def _messages():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            yield json.loads(line)
        except json.JSONDecodeError:
            continue


def _stub(messages):
    for msg in messages:
        _stub_answer(msg)


def _error(mid, message):
    return {
        "jsonrpc": "2.0",
        "id": mid,
        "error": {"code": -32603, "message": message},
    }


class Lazy:
    def __init__(self, cmd):
        self.cmd = cmd
        self.lock = threading.RLock()  # server start and stop
        self.data = threading.Lock()  # pending and cache, held briefly
        self.proc = None
        self.init_req = None
        self.init_result = None
        self.init_done = threading.Event()
        self.pending = {}  # client request id -> cache key or None
        self.cache = {}
        self.last = time.monotonic()
        self.starts = 0

    def _key(self, msg):
        method = msg.get("method", "")
        if method.endswith("/list"):
            params = json.dumps(msg.get("params") or {}, sort_keys=True)
            return method + " " + params
        return None

    def _start(self):
        """Run the server and replay the handshake; False if it failed."""
        self.starts += 1
        try:
            proc = subprocess.Popen(
                self.cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE
            )
        except OSError:
            return False
        self.proc = proc
        self.init_done.clear()
        self.init_result = None
        init_id = f"lazy-init-{self.starts}"
        threading.Thread(
            target=self._read, args=(proc, init_id), daemon=True
        ).start()
        self._send(proc, dict(self.init_req, id=init_id))
        if not self.init_done.wait(INIT_TIMEOUT_S) or not self.init_result:
            self._stop()
            return False
        self._send(
            proc, {"jsonrpc": "2.0", "method": "notifications/initialized"}
        )
        return True

    def _stop(self):
        proc, self.proc = self.proc, None
        if proc is None:
            return
        proc.terminate()
        try:
            proc.wait(10)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()

    def _send(self, proc, msg):
        try:
            proc.stdin.write((json.dumps(msg) + "\n").encode())
            proc.stdin.flush()
        except (BrokenPipeError, ValueError):
            pass

    def _read(self, proc, init_id):
        for raw in proc.stdout:
            try:
                msg = json.loads(raw)
            except json.JSONDecodeError:
                continue
            mid = msg.get("id")
            if mid == init_id:
                self.init_result = msg.get("result")
                self.init_done.set()
                continue
            with self.data:
                if "method" not in msg and mid in self.pending:
                    key = self.pending.pop(mid)
                    if key and "result" in msg:
                        self.cache[key] = msg["result"]
                    self.last = time.monotonic()
                prefix = _LIST_CHANGED.get(msg.get("method"))
                if prefix:
                    for k in [k for k in self.cache if k.startswith(prefix)]:
                        del self.cache[k]
            _write(msg)
        self.init_done.set()
        if self.proc is proc:
            self.proc = None
        with self.data:
            for mid in list(self.pending):
                del self.pending[mid]
                _write(_error(mid, "server exited"))

    def _reap(self):
        while True:
            time.sleep(min(30, IDLE_S))
            with self.lock:
                with self.data:
                    idle = time.monotonic() - self.last
                    busy = bool(self.pending)
                if self.proc and not busy and idle > IDLE_S:
                    self._stop()

    def run(self, messages):
        for msg in messages:
            if msg.get("method") == "initialize" and self.init_req is None:
                self.init_req = msg
                with self.lock:
                    started = self._start()
                if not started:
                    _stub_answer(msg)
                    _stub(messages)
                    return
                _write({"jsonrpc": "2.0", "id": msg["id"],
                        "result": self.init_result})
                threading.Thread(target=self._reap, daemon=True).start()
                continue
            self._handle(msg)

    def _handle(self, msg):
        mid, method = msg.get("id"), msg.get("method")
        with self.lock:
            self.last = time.monotonic()
            if method is None:  # a response to a server request
                if self.proc:
                    self._send(self.proc, msg)
                return
            if mid is None:  # a notification
                if self.proc and method != "notifications/initialized":
                    self._send(self.proc, msg)
                return
            if method == "ping":
                _write({"jsonrpc": "2.0", "id": mid, "result": {}})
                return
            key = self._key(msg)
            with self.data:
                cached = self.cache.get(key)
            if cached is not None:
                _write({"jsonrpc": "2.0", "id": mid, "result": cached})
                return
            if self.proc is None and not self._start():
                _write(_error(mid, "server failed to start"))
                return
            with self.data:
                self.pending[mid] = key
            self._send(self.proc, msg)


def _scope_env(prefix):
    """Give this server its own values for names other servers also set.

    All servers share one container env, so two servers setting the same
    name (two Slack workspaces) would clash. mcp-proxy.nix also writes each
    server's vars as <prefix><NAME>; copy ours over the shared names and
    drop every server's prefixed copies from what the backend sees.
    """
    own = {
        k[len(prefix):]: v
        for k, v in os.environ.items()
        if k.startswith(prefix)
    }
    for k in [k for k in os.environ if k.startswith(ENV_PREFIX_ROOT)]:
        del os.environ[k]
    os.environ.update(own)


def main():
    args = sys.argv[1:]
    if args[:1] == ["--env-prefix"] and len(args) > 1:
        _scope_env(args[1])
        args = args[2:]
    lazy = args[:1] == ["--lazy"]
    if lazy:
        args = args[1:]
    if not args:
        sys.exit(2)
    if lazy:
        Lazy(args).run(_messages())
        return
    try:
        code = subprocess.call(args)  # inherits stdio + env
    except FileNotFoundError:
        code = 127
    if code != 0:
        _stub(_messages())


if __name__ == "__main__":
    main()

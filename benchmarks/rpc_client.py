"""JSON-RPC client for benchmarking the pi-crust stack.

Adapted from little-coder's benchmarks/rpc_client.py (Apache-2.0). The key
difference: this launches the *pi-crust* configuration, not little-coder's
isolated extension set. Concretely it spawns the `pi` on PATH (the one
pi-crust's install.sh configures via ~/.pi/agent/settings.json) in
`--mode rpc` WITHOUT `--no-extensions`, so the full pi-crust stack loads —
including the vendored little-coder extensions (read-guard, output-parser,
quality-monitor, context-watchdog) and everything else in settings.json.

No AGENTS.md override, no `-e` injection: we assess pi-crust as installed.

Local model: set OMLX_URL (e.g. http://127.0.0.1:8090) so pi-crust's
extensions/omlx.ts registers the provider, then pass model="omlx/<id>".

Provides:
  - prompt_and_collect(): send a user prompt, drain events, return
    assistant text + tool-call summary + reliability signals
  - auto-answers extension UI requests (confirm/select/input) so headless
    runs don't stall on permission-system / sandbox prompts
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import threading
import time
import uuid
from dataclasses import dataclass, field
from typing import Callable, Optional


def _pi_bin() -> str:
    """Resolve the pi CLI. PI_BIN env wins; else the one on PATH."""
    override = os.environ.get("PI_BIN")
    if override:
        return override
    found = shutil.which("pi")
    if not found:
        raise FileNotFoundError(
            "pi CLI not found on PATH and PI_BIN unset. "
            "Install pi or export PI_BIN=/path/to/pi."
        )
    return found


@dataclass
class TurnRecord:
    """One agent turn: the tool calls it made + the usage it consumed.

    Shared token-accounting harness (FUTURE.md §Phase 1/5): `cache-metrics'
    and `measure-edit-format` both consume per-turn usage. A turn here is one
    assistant message; `message_end` carries its `usage`.
    """

    index: int = 0
    tool_calls: list[dict] = field(default_factory=list)  # [{name, args, result_text, is_error}]
    assistant_text: str = ""
    usage_input: int = 0
    usage_output: int = 0
    usage_cache_read: int = 0
    usage_cache_write: int = 0

    @property
    def edit_calls(self) -> list[dict]:
        return [tc for tc in self.tool_calls if tc.get("name") == "edit"]

    @property
    def edit_errors(self) -> list[dict]:
        return [tc for tc in self.edit_calls if tc.get("is_error")]


@dataclass
class PromptResult:
    """Outcome of a single prompt_and_collect() call."""

    assistant_text: str = ""
    tool_calls: list[dict] = field(default_factory=list)  # [{name, args, result_text, is_error}]
    agent_ended: bool = False
    compaction_events: int = 0
    turn_count: int = 0
    notifications: list[dict] = field(default_factory=list)  # ext ctx.ui.notify
    usage_input: int = 0
    usage_output: int = 0
    usage_cache_read: int = 0
    usage_cache_write: int = 0
    turns: list[TurnRecord] = field(default_factory=list)  # per-turn detail (Phase 1/5 harness)

    @property
    def tool_error_count(self) -> int:
        return sum(1 for tc in self.tool_calls if tc.get("is_error"))

    @property
    def edit_calls(self) -> list[dict]:
        return [tc for tc in self.tool_calls if tc.get("name") == "edit"]

    @property
    def edit_error_count(self) -> int:
        return sum(1 for tc in self.edit_calls if tc.get("is_error"))


class PiRpc:
    """One pi subprocess, reused across prompts within a session.

    Single-threaded on the caller side: call prompt_and_collect()
    sequentially. A background reader thread demultiplexes events /
    responses / extension_ui_request messages.
    """

    def __init__(
        self,
        model: str,
        cwd: Optional[str] = None,
        allowed_tools: Optional[list[str]] = None,
        env: Optional[dict] = None,
        extra_args: Optional[list[str]] = None,
    ):
        pi_bin = _pi_bin()

        full_env = dict(os.environ)
        if env:
            full_env.update(env)
        # pi requires *some* api-key env even for local providers.
        full_env.setdefault("LLAMACPP_API_KEY", "noop")
        full_env.setdefault("OLLAMA_API_KEY", "noop")
        full_env.setdefault("OMLX_API_KEY", "omlx")

        cmd = [pi_bin, "--mode", "rpc", "--no-session", "--model", model]
        # Optionally filter the tool SCHEMAS presented to the model. Left off
        # by default so pi-crust is assessed with the tools it actually ships.
        if allowed_tools:
            cmd.extend(["--tools", ",".join(allowed_tools)])
        if extra_args:
            cmd.extend(extra_args)

        self._cmd = cmd
        self._proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=cwd or os.getcwd(),
            env=full_env,
            text=True,
            bufsize=1,  # line-buffered
        )

        # Demultiplexer state
        self._responses: dict[str, dict] = {}
        self._event_q: list[dict] = []
        self._lock = threading.Lock()
        self._cv = threading.Condition(self._lock)
        self._closed = False
        self._stderr_buf: list[str] = []
        self._notifications: list[dict] = []

        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()
        self._stderr_reader = threading.Thread(target=self._read_stderr, daemon=True)
        self._stderr_reader.start()

    # ── Reader threads ──────────────────────────────────────────────────
    def _read_loop(self):
        assert self._proc.stdout is not None
        while True:
            line = self._proc.stdout.readline()
            if not line:
                with self._cv:
                    self._event_q.append({"type": "process_died"})
                    self._cv.notify_all()
                break  # EOF
            line = line.rstrip("\r\n")
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                continue
            if msg.get("type") == "extension_ui_request":
                self._handle_ui_request(msg)
                continue
            with self._cv:
                if msg.get("type") == "response" and msg.get("id"):
                    self._responses[msg["id"]] = msg
                else:
                    self._event_q.append(msg)
                self._cv.notify_all()

    def _read_stderr(self):
        assert self._proc.stderr is not None
        while True:
            line = self._proc.stderr.readline()
            if not line:
                break
            self._stderr_buf.append(line.rstrip())

    # ── extension_ui_request handling ──────────────────────────────────
    def _handle_ui_request(self, req: dict):
        """Auto-answer headless. Permission prompts get accepted so the
        benchmark measures capability, not an unattended human saying no."""
        method = req.get("method")
        rid = req.get("id")
        if method == "input":
            self._send({"type": "extension_ui_response", "id": rid, "value": ""})
        elif method == "confirm":
            self._send({"type": "extension_ui_response", "id": rid, "confirmed": True})
        elif method == "select":
            opts = req.get("options", [])
            self._send({
                "type": "extension_ui_response",
                "id": rid,
                "value": opts[0] if opts else "",
            })
        elif method == "editor":
            prefill = req.get("prefill", "") or ""
            self._send({"type": "extension_ui_response", "id": rid, "value": prefill})
        elif method == "notify":
            with self._lock:
                self._notifications.append({
                    "message": req.get("message", ""),
                    "notifyType": req.get("notifyType", "info"),
                })
        # setStatus / setWidget / setTitle / set_editor_text are fire-and-forget

    # ── Send / recv ────────────────────────────────────────────────────
    def _send(self, obj: dict):
        if self._proc.stdin is None or self._proc.stdin.closed:
            return
        try:
            self._proc.stdin.write(json.dumps(obj) + "\n")
            self._proc.stdin.flush()
        except (BrokenPipeError, ValueError):
            pass

    def _await_response(self, rid: str, timeout: float = 600) -> dict:
        start = time.time()
        with self._cv:
            while True:
                if self._proc.poll() is not None:
                    raise RuntimeError("pi process died unexpectedly")
                if rid in self._responses:
                    return self._responses.pop(rid)
                remaining = timeout - (time.time() - start)
                if remaining <= 0:
                    raise TimeoutError(f"pi did not respond to request {rid} within {timeout}s")
                self._cv.wait(timeout=remaining)

    def _drain_events_until(self, predicate, timeout: float) -> list[dict]:
        start = time.time()
        collected: list[dict] = []
        with self._cv:
            while True:
                if self._proc.poll() is not None:
                    # process died, just return whatever we have
                    return collected
                while self._event_q:
                    ev = self._event_q.pop(0)
                    collected.append(ev)
                    if predicate(ev):
                        return collected
                remaining = timeout - (time.time() - start)
                if remaining <= 0:
                    return collected
                self._cv.wait(timeout=remaining)

    # ── Public API ─────────────────────────────────────────────────────
    def prompt_and_collect(self, message: str, timeout: float = 900) -> PromptResult:
        """Send a prompt, drain events until the agent has fully settled, return summary.

        Drains until `agent_settled` (the "no automatic retry, compaction, or
        queued continuation will run" signal), NOT merely `agent_end` — between
        agent_end and agent_settled the agent may re-stream (compaction retry,
        queued followUp), and sending the next prompt in that window throws
        "Agent is already processing." agent_settled is the true idle marker.
        """
        rid = str(uuid.uuid4())
        # streamingBehavior: queue the prompt rather than reject if the prior
        # agent loop somehow hasn't settled yet (defensive — the drain below
        # should already guarantee idle, but followUp makes a races a clean
        # queue instead of a hard crash).
        self._send({
            "id": rid,
            "type": "prompt",
            "message": message,
            "streamingBehavior": "followUp",
        })
        resp = self._await_response(rid, timeout=120)
        if not resp.get("success"):
            raise RuntimeError(f"pi rejected prompt: {resp.get('error')}")

        events = self._drain_events_until(
            lambda ev: ev.get("type") in ("agent_settled", "process_died"),
            timeout=timeout,
        )

        result = PromptResult()
        pending: dict[str, dict] = {}
        current = TurnRecord(index=0)  # per-turn detail (Phase 1/5 harness)
        turn_open = False
        for ev in events:
            t = ev.get("type")
            if t == "message_update":
                delta = ev.get("assistantMessageEvent", {})
                if delta.get("type") == "text_delta":
                    d = delta.get("delta", "")
                    result.assistant_text += d
                    current.assistant_text += d
                    turn_open = True
            elif t == "tool_execution_start":
                pending[ev.get("toolCallId", "")] = {
                    "name": ev.get("toolName", ""),
                    "args": ev.get("args", {}),
                }
                turn_open = True
            elif t == "tool_execution_end":
                tcid = ev.get("toolCallId", "")
                entry = pending.pop(tcid, {"name": ev.get("toolName", ""), "args": {}})
                res = ev.get("result", {})
                content = res.get("content", [])
                entry["result_text"] = "\n".join(
                    c.get("text", "") for c in content if c.get("type") == "text"
                )
                entry["is_error"] = bool(ev.get("isError"))
                result.tool_calls.append(entry)
                current.tool_calls.append(dict(entry))
            elif t == "message_end":
                usage = ev.get("message", {}).get("usage", {})
                if usage:
                    result.usage_input += usage.get("input", 0)
                    result.usage_output += usage.get("output", 0)
                    result.usage_cache_read += usage.get("cacheRead", 0)
                    result.usage_cache_write += usage.get("cacheWrite", 0)
                    current.usage_input += usage.get("input", 0)
                    current.usage_output += usage.get("output", 0)
                    current.usage_cache_read += usage.get("cacheRead", 0)
                    current.usage_cache_write += usage.get("cacheWrite", 0)
            elif t == "turn_end":
                if turn_open:
                    result.turns.append(current)
                    current = TurnRecord(index=len(result.turns))
                    turn_open = False
                result.turn_count += 1
            elif t == "compaction_end":
                result.compaction_events += 1
            elif t == "agent_end":
                result.agent_ended = True
        with self._lock:
            result.notifications = list(self._notifications)
        return result

    def stderr(self) -> str:
        return "\n".join(self._stderr_buf)

    def notifications(self) -> list[dict]:
        with self._lock:
            return list(self._notifications)

    def close(self, timeout: float = 5):
        if self._closed:
            return
        self._closed = True
        try:
            if self._proc.stdin and not self._proc.stdin.closed:
                self._proc.stdin.close()
        except Exception:
            pass
        try:
            self._proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            self._proc.kill()
            self._proc.wait()

    def __enter__(self):
        return self

    def __exit__(self, *a):
        self.close()

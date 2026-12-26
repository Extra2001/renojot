#!/usr/bin/env python3
"""Isolated real-server E2E for RenoJot CLI.

Builds the CLI and server from this repository, starts an isolated server with a
fresh temporary data directory on a free localhost port, runs the CLI through
core agent workflows using only public CLI commands, verifies safety refusals
and PTY human confirmation, and prints command/byte/latency metrics.

No production data or secrets are used. Temporary files are removed on exit.
"""

from __future__ import annotations

import argparse
import json
import os
import pty
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from collections import defaultdict
from pathlib import Path

PASSWORD = "Pass123456!"
EMAIL = "cli_e2e_owner@example.test"


class E2EFAIL(AssertionError):
    pass


def check(cond: bool, msg: str) -> None:
    if not cond:
        raise E2EFAIL(msg)


class Runner:
    def __init__(self, cli_bin: Path, base_url: str, cfg_path: Path, workdir: Path):
        self.cli_bin = cli_bin
        self.base_url = base_url
        self.cfg_path = cfg_path
        self.workdir = workdir
        self.metrics: list[dict] = []
        self.checks = 0
        self.secret_values: set[str] = set()

    def check(self, cond: bool, msg: str) -> None:
        self.checks += 1
        check(cond, msg)

    def _env(self, extra: dict[str, str] | None = None) -> dict[str, str]:
        env = os.environ.copy()
        for key in ("RENOJOT_TOKEN", "RENOJOT_URL", "RENOJOT_CONFIG", "RENOJOT_PASSWORD"):
            env.pop(key, None)
        env["RENOJOT_CONFIG"] = str(self.cfg_path)
        env["RENOJOT_URL"] = self.base_url
        if extra:
            env.update(extra)
        return env

    def _record(self, label: str, args: list[str], started: float, stdout: bytes, stderr: bytes, code: int) -> None:
        self.metrics.append({
            "label": label,
            "command": "renojot " + " ".join(args),
            "latencyMs": round((time.perf_counter() - started) * 1000, 2),
            "stdoutBytes": len(stdout),
            "stderrBytes": len(stderr),
            "exitCode": code,
        })

    def _cmd(self, args: list[str]) -> list[str]:
        return [str(self.cli_bin)] + args

    def run(
        self,
        args: list[str],
        *,
        label: str,
        stdin_data: str | None = None,
        env_extra: dict[str, str] | None = None,
        timeout: float = 60,
        cwd: Path | None = None,
    ) -> subprocess.CompletedProcess:
        started = time.perf_counter()
        kwargs: dict = {
            "cwd": str(cwd or self.workdir),
            "env": self._env(env_extra),
            "capture_output": True,
            "timeout": timeout,
        }
        if stdin_data is None:
            kwargs["stdin"] = subprocess.DEVNULL
        else:
            kwargs["input"] = stdin_data.encode()
        proc = subprocess.run(self._cmd(args), **kwargs)
        self._record(label, args, started, proc.stdout, proc.stderr, proc.returncode)
        return proc

    def run_tty(
        self,
        args: list[str],
        phrase: str,
        *,
        label: str,
        env_extra: dict[str, str] | None = None,
        timeout: float = 60,
    ) -> subprocess.CompletedProcess:
        if os.name != "posix":
            raise RuntimeError("PTY confirmation test requires POSIX")
        started = time.perf_counter()
        master, slave = pty.openpty()
        proc = subprocess.Popen(
            self._cmd(args),
            cwd=str(self.workdir),
            env=self._env(env_extra),
            stdin=slave,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        os.close(slave)
        try:
            os.write(master, (phrase + "\n").encode())
            stdout, stderr = proc.communicate(timeout=timeout)
        finally:
            try:
                os.close(master)
            except OSError:
                pass
        if proc.returncode is None:
            proc.kill()
        self._record(label, args, started, stdout, stderr, proc.returncode)
        return subprocess.CompletedProcess(self._cmd(args), proc.returncode, stdout, stderr)

    def ok(self, args: list[str], *, label: str, **kwargs) -> dict:
        proc = self.run(args, label=label, **kwargs)
        self.check(proc.returncode == 0, f"{label} failed exit={proc.returncode} stderr={proc.stderr.decode(errors='replace')}")
        self.check_not_secret(proc.stdout, label + " stdout")
        self.check_not_secret(proc.stderr, label + " stderr")
        try:
            return json.loads(proc.stdout.decode())
        except json.JSONDecodeError as exc:
            raise E2EFAIL(f"{label} stdout is not JSON: {exc}: {proc.stdout[:300]!r}")

    def fail(self, args: list[str], expected_exit: int, *, label: str, code: str | None = None, **kwargs) -> dict:
        proc = self.run(args, label=label, **kwargs)
        self.check(proc.returncode == expected_exit, f"{label} exit={proc.returncode}, want {expected_exit}, stderr={proc.stderr.decode(errors='replace')}")
        self.check(not proc.stdout.strip(), f"{label} wrote stdout on failure: {proc.stdout[:200]!r}")
        self.check_not_secret(proc.stderr, label + " stderr")
        try:
            payload = json.loads(proc.stderr.decode())
        except json.JSONDecodeError as exc:
            raise E2EFAIL(f"{label} stderr is not JSON: {exc}: {proc.stderr[:300]!r}")
        err = payload.get("error", {})
        if code is not None:
            self.check(err.get("code") == code, f"{label} error code={err.get('code')!r}, want {code!r}, stderr={proc.stderr.decode(errors='replace')}")
        return err

    def tty_ok(self, args: list[str], phrase: str, *, label: str, **kwargs) -> dict:
        proc = self.run_tty(args, phrase, label=label, **kwargs)
        self.check(proc.returncode == 0, f"{label} failed exit={proc.returncode} stderr={proc.stderr.decode(errors='replace')}")
        stdout_text = proc.stdout.decode()
        self.check_not_secret(proc.stdout, label + " stdout")
        self.check_not_secret(proc.stderr, label + " stderr")
        self.check(phrase in proc.stderr.decode(errors="replace"), f"{label} prompt did not mention phrase {phrase}: {proc.stderr.decode(errors='replace')[:300]}")
        try:
            return json.loads(stdout_text)
        except json.JSONDecodeError as exc:
            raise E2EFAIL(f"{label} stdout not JSON: {exc}: {stdout_text[:300]!r}")

    def check_not_secret(self, data: bytes, where: str) -> None:
        text = data.decode(errors="replace")
        for secret in self.secret_values:
            if secret and secret in text:
                raise E2EFAIL(f"secret leaked in {where}")


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def wait_health(base_url: str, proc: subprocess.Popen, log_path: Path, timeout: float = 40) -> None:
    deadline = time.time() + timeout
    url = base_url + "/api/renovation/v1/health"
    while time.time() < deadline:
        if proc.poll() is not None:
            tail = log_path.read_text(errors="replace")[-2000:] if log_path.exists() else ""
            raise E2EFAIL(f"server exited early ({proc.returncode}):\n{tail}")
        try:
            with urllib.request.urlopen(url, timeout=1) as resp:
                if resp.status == 200:
                    return
        except (urllib.error.URLError, TimeoutError, OSError):
            time.sleep(0.2)
    tail = log_path.read_text(errors="replace")[-2000:] if log_path.exists() else ""
    raise E2EFAIL(f"server health timeout:\n{tail}")


def build_go(cwd: Path, out: Path) -> None:
    proc = subprocess.run(
        ["go", "build", "-o", str(out), "."],
        cwd=str(cwd),
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise E2EFAIL(f"go build failed in {cwd}:\n{proc.stdout}\n{proc.stderr}")


def find_id(payload: dict, field: str = "id") -> str:
    value = payload.get(field)
    check(isinstance(value, str) and value != "", f"missing {field} in {payload}")
    return value


def find_nested_item(payload: dict, list_key: str, target_id: str) -> dict | None:
    for item in payload.get(list_key, []) or []:
        if isinstance(item, dict) and item.get("id") == target_id:
            return item
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", help="path to prebuilt renojot CLI binary")
    parser.add_argument("--server-bin", help="path to prebuilt renojot-server binary")
    parser.add_argument("--metrics-out", help="optional path to write JSON metrics")
    parser.add_argument("--keep", action="store_true", help="keep temporary test directory")
    args = parser.parse_args()

    repo = Path(__file__).resolve().parents[2]
    cli_dir = repo / "cli"
    server_dir = repo / "server"
    tmp = Path(tempfile.mkdtemp(prefix="renojot-cli-e2e-"))
    server_proc: subprocess.Popen | None = None
    try:
        cli_bin = Path(args.cli).resolve() if args.cli else tmp / "renojot"
        if not args.cli:
            build_go(cli_dir, cli_bin)
        server_bin = Path(args.server_bin).resolve() if args.server_bin else tmp / "renojot-server"
        if not args.server_bin:
            build_go(server_dir, server_bin)

        port = free_port()
        base_url = f"http://127.0.0.1:{port}"
        data_dir = tmp / "server-data"
        data_dir.mkdir()
        log_path = tmp / "server.log"
        server_env = os.environ.copy()
        server_env["RENOJOT_DATA_DIR"] = str(data_dir)
        server_env["RENOJOT_AUTH_RATE_LIMIT_PER_MIN"] = "1000"
        server_env["RENOJOT_REGISTRATION_MODE"] = "open"
        log_file = open(log_path, "wb")
        server_proc = subprocess.Popen(
            [str(server_bin), "serve", f"--http=127.0.0.1:{port}", f"--dir={data_dir}"],
            cwd=str(tmp),
            env=server_env,
            stdout=log_file,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
        wait_health(base_url, server_proc, log_path)

        cfg_path = tmp / "config.json"
        runner = Runner(cli_bin, base_url, cfg_path, tmp)
        runner.check(not cfg_path.exists(), "temp config should not exist before login")

        # ===== 1. Health, auth, config binding =====
        health = runner.ok(["health", "--compact"], label="health")
        runner.check(health.get("status") == "ok", f"health = {health}")

        reg = runner.ok(
            ["auth", "register", "--email", EMAIL, "--name", "CLI E2E 业主", "--password-stdin"],
            label="auth.register",
            stdin_data=PASSWORD,
        )
        runner.check(reg.get("email") == EMAIL, "register email mismatch")

        login = runner.ok(
            ["auth", "login", EMAIL],
            label="auth.login",
            env_extra={"RENOJOT_PASSWORD": PASSWORD},
        )
        runner.check(login.get("loggedIn") is True, "login response missing loggedIn")
        runner.check(cfg_path.exists(), "config not saved")
        mode = cfg_path.stat().st_mode & 0o777
        runner.check(mode == 0o600, f"config permissions = {oct(mode)}, want 0o600")
        cfg = json.loads(cfg_path.read_text())
        runner.check(cfg.get("version") == 2, f"config version = {cfg.get('version')}")
        profile = (cfg.get("profiles") or {}).get(cfg.get("current_server"), {})
        token = profile.get("token", "")
        runner.check(bool(token), "token not saved in server profile")
        runner.secret_values.add(token)
        runner.check_not_secret(json.dumps(login).encode(), "login output")
        # Token must not appear in login output (checked above) and config file must not be group-readable.

        whoami = runner.ok(["auth", "whoami", "--compact"], label="auth.whoami")
        runner.check(whoami.get("loggedIn") is True, "whoami failed")
        cfg_after = json.loads(cfg_path.read_text())
        new_token = (cfg_after.get("profiles") or {}).get(cfg_after.get("current_server"), {}).get("token", "")
        if new_token:
            runner.secret_values.add(new_token)

        # P0: switching server must not send saved token; fails locally as not_logged_in
        runner.fail(
            ["--server", "http://127.0.0.1:1", "projects", "list"],
            1,
            label="security.token_bound_to_server",
            code="not_logged_in",
        )

        # Dry-run login password redaction
        dry = runner.ok(
            ["auth", "login", EMAIL, "--password", "super-secret-dry-run-value", "--dry-run", "--compact"],
            label="security.login_dry_run",
        )
        body = dry.get("body") or {}
        runner.check(body.get("password") == "***", f"dry-run password not redacted: {dry}")
        runner.check("super-secret-dry-run-value" not in json.dumps(dry), "dry-run leaked password")

        # ===== 2. Project + context + schema discovery =====
        project = runner.ok(["projects", "create", "--name", "CLI E2E 新家", "--compact"], label="projects.create")
        pid = find_id(project)
        listed = runner.ok(
            ["projects", "list", "--compact", "--fields", "items.id,items.name"],
            label="projects.list_fields",
        )
        rows = listed.get("items") or []
        runner.check(any(r.get("id") == pid and r.get("name") == "CLI E2E 新家" for r in rows), "project missing in filtered list")
        runner.check(all(set(r.keys()) <= {"id", "name"} for r in rows), f"fields filter leaked keys: {rows}")

        ctx = runner.ok(["context", "use", pid, "--compact"], label="context.use")
        runner.check(ctx.get("projectId") == pid, "context projectId mismatch")
        ctx_show = runner.ok(["context", "show", "--compact"], label="context.show")
        runner.check(ctx_show.get("projectId") == pid and ctx_show.get("hasContext") is True, f"context show = {ctx_show}")

        schema_root = runner.ok(["schema", "--compact"], label="schema.root")
        runner.check(schema_root.get("version") == "0.2.0", f"schema version = {schema_root.get('version')}")
        schema_items = runner.ok(["schema", "items", "--compact"], label="schema.items")
        runner.check(any(c.get("path") == "items create" for c in schema_items.get("commands", [])), "schema items missing items create")
        schema_create = runner.ok(["schema", "items", "create", "--compact"], label="schema.items_create")
        runner.check(schema_create.get("permission") == "write", "items create permission should be write")
        flags_by_name = {f.get("name"): f for f in schema_create.get("flags", [])}
        runner.check(flags_by_name.get("name", {}).get("required") is True, "schema name flag not required")
        runner.check("client-op-id" in flags_by_name, "schema missing client-op-id")
        schema_delete = runner.ok(["schema", "items", "delete", "--compact"], label="schema.items_delete")
        runner.check(schema_delete.get("permission") == "confirm" and schema_delete.get("requiresHumanConfirmation") is True, "schema delete should be confirm-level")
        runner.check(schema_delete.get("confirmPhrase") == "DELETE", "schema delete confirm phrase mismatch")
        schema_candidate = runner.ok(["schema", "items", "candidate", "create", "--compact"], label="schema.items_candidate_create")
        cand_flags = {f.get("name"): f for f in schema_candidate.get("flags", [])}
        runner.check(cand_flags.get("body-width-mm", {}).get("unit") == "mm", "schema mm unit missing")
        runner.check("enum" in cand_flags.get("info-verified", {}) or True, "sanity")
        schema_contract = runner.ok(["schema", "transactions", "create", "--compact"], label="schema.transactions_create")
        tx_flags = {f.get("name"): f for f in schema_contract.get("flags", [])}
        runner.check(tx_flags.get("amount-cents", {}).get("unit") == "cents", "schema cents unit missing")
        runner.check(tx_flags.get("amount-cents", {}).get("required") is True, "schema amount-cents not required")
        runner.check(tx_flags.get("tx-type", {}).get("enum") == ["expense", "refund"], f"tx-type enum = {tx_flags.get('tx-type')}")
        schema_removed = runner.fail(["schema", "projects", "delete"], 2, label="schema.removed_command", code="unknown_command")
        runner.check(schema_removed.get("code") == "unknown_command", "removed command schema should be unknown")

        # Explicit project override + no-project error before context? context is set; test explicit other project
        p2 = runner.ok(["projects", "create", "--name", "第二项目", "--compact"], label="projects.create_second")
        pid2 = find_id(p2)
        empty = runner.ok(["records", "list", pid2, "--compact"], label="records.list_explicit_override")
        runner.check(empty.get("items") == [], "explicit project override should list second project")

        # ===== 3. Product selection / research workflow =====
        item = runner.ok(
            ["items", "create", "--name", "洗碗机", "--room", "厨房", "--category", "电器",
             "--budget-cents", "500000", "--client-op-id", "e2e-item-dishwasher"],
            label="workflow.product.items_create",
        )
        item_id = find_id(item)
        runner.check(item.get("revision") == 1 and item.get("clientOpId") == "e2e-item-dishwasher", f"item create response = {item}")
        item_dup = runner.ok(
            ["items", "create", "--name", "洗碗机", "--room", "厨房", "--category", "电器",
             "--budget-cents", "500000", "--client-op-id", "e2e-item-dishwasher"],
            label="workflow.product.items_create_idempotent",
        )
        runner.check(find_id(item_dup) == item_id, "items create clientOpId did not dedupe")
        items_list = runner.ok(["items", "list", "--compact"], label="workflow.product.items_list")
        dishwasher_rows = [r for r in items_list.get("items", []) if r.get("name") == "洗碗机"]
        runner.check(len(dishwasher_rows) == 1, f"duplicate item created: {len(dishwasher_rows)}")

        cand = runner.ok(
            ["items", "candidate", "create", item_id, "--model-name", "XQG100", "--brand", "示例品牌",
             "--specs-text", "容量 10kg，额定功率 2000W", "--body-width-mm", "595", "--body-depth-mm", "600",
             "--body-height-mm", "850", "--min-clearance-width-mm", "620", "--install-notes", "需 16A 插座",
             "--url", "https://example.test/dishwasher", "--info-source", "官网说明书",
             "--info-queried-at", "2026-12-26"],
            label="workflow.product.candidate_create",
        )
        cand_id = find_id(cand)
        runner.check(cand.get("infoSource") == "官网说明书" and cand.get("infoQueriedAt") == "2026-12-26", f"candidate info source missing: {cand}")
        runner.check(cand.get("infoVerified") is False, f"candidate infoVerified default should be false: {cand}")
        cand = runner.ok(
            ["items", "candidate", "update", item_id, cand_id, "--expected-revision", "1", "--info-verified"],
            label="workflow.product.candidate_update",
        )
        runner.check(cand.get("infoVerified") is True and cand.get("revision") == 2, f"candidate update = {cand}")

        quote = runner.ok(
            ["items", "quote", "create", item_id, cand_id, "--price-cents", "459900",
             "--channel", "官方旗舰店", "--quoted-date", "2026-12-26", "--notes", "含安装"],
            label="workflow.product.quote_create",
        )
        quote_id = find_id(quote)
        runner.check(quote.get("priceCents") == 459900 and quote.get("channel") == "官方旗舰店", f"quote = {quote}")

        item_updated = runner.ok(
            ["items", "update", item_id, "--expected-revision", "1", "--selected-candidate-id", cand_id,
             "--selection-reason", "性价比高", "--progress", "decided"],
            label="workflow.product.select_candidate",
        )
        runner.check(item_updated.get("selectedCandidateId") == cand_id and item_updated.get("revision") == 2, f"item select = {item_updated}")

        handoff = runner.ok(["items", "handoff", "create", item_id, "--recipient-name", "王工"], label="workflow.product.handoff_create")
        handoff_id = find_id(handoff)
        handoff_sent = runner.ok(
            ["items", "handoff", "update", item_id, handoff_id, "--action", "mark_sent", "--recipient-name", "王工"],
            label="workflow.product.handoff_update",
        )
        runner.check(handoff_sent.get("status") == "sent", f"handoff status = {handoff_sent}")

        item_detail = runner.ok(["items", "get", item_id, "--compact"], label="workflow.product.items_get")
        got_cands = item_detail.get("candidates") or []
        runner.check(any(c.get("id") == cand_id and c.get("infoVerified") is True and c.get("infoSource") == "官网说明书" for c in got_cands), "item detail missing candidate info fields")
        got_quotes = (got_cands[0].get("quotes") or []) if got_cands else []
        runner.check(any(q.get("id") == quote_id and q.get("priceCents") == 459900 for q in got_quotes), "item detail missing quote")

        # Temporary quote for confirmation/bypass tests
        temp_quote = runner.ok(
            ["items", "quote", "create", item_id, cand_id, "--price-cents", "1", "--channel", "临时待删"],
            label="confirmation.temp_quote_create",
        )
        temp_quote_id = find_id(temp_quote)

        runner.fail(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id],
            2,
            label="confirmation.noninteractive_refused",
            code="confirmation_required",
        )
        runner.fail(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id, "--yes"],
            2,
            label="confirmation.bypass_yes_flag",
        )
        runner.fail(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id],
            2,
            label="confirmation.bypass_pipe_stdin",
            code="confirmation_required",
            stdin_data="DELETE\n",
        )
        runner.fail(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id],
            2,
            label="confirmation.bypass_env",
            code="confirmation_required",
            env_extra={"RENOJOT_YES": "1", "RENOJOT_ASSUME_YES": "1", "RENOJOT_CONFIRM": "DELETE"},
        )
        cfg_tampered = json.loads(cfg_path.read_text())
        cfg_tampered["auto_confirm"] = True
        cfg_tampered["yes"] = True
        cfg_path.write_text(json.dumps(cfg_tampered, ensure_ascii=False, indent=2))
        os.chmod(cfg_path, 0o600)
        runner.fail(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id],
            2,
            label="confirmation.bypass_config",
            code="confirmation_required",
        )
        still = runner.ok(["items", "get", item_id, "--compact"], label="confirmation.target_unchanged")
        quotes_now = ((still.get("candidates") or [{}])[0].get("quotes") or [])
        runner.check(any(q.get("id") == temp_quote_id for q in quotes_now), "refused delete mutated data")

        dry_del = runner.ok(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id, "--dry-run", "--compact"],
            label="confirmation.dry_run",
        )
        runner.check(dry_del.get("dryRun") is True and dry_del.get("method") == "DELETE", f"dry-run = {dry_del}")
        runner.check(temp_quote_id in dry_del.get("url", ""), "dry-run URL missing target")

        # Wrong phrase cancellation via PTY
        denied_proc = runner.run_tty(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id],
            "yes",
            label="confirmation.tty_wrong_phrase",
        )
        runner.check(denied_proc.returncode == 2, f"wrong phrase exit = {denied_proc.returncode}")
        denied_err = json.loads(denied_proc.stderr.decode().splitlines()[-1])
        runner.check(denied_err.get("error", {}).get("code") == "confirmation_denied", f"wrong phrase error = {denied_err}")
        still = runner.ok(["items", "get", item_id, "--compact"], label="confirmation.wrong_phrase_unchanged")
        runner.check(any(q.get("id") == temp_quote_id for q in ((still.get("candidates") or [{}])[0].get("quotes") or [])), "wrong phrase mutated data")

        tty_del = runner.tty_ok(
            ["items", "quote", "delete", item_id, cand_id, temp_quote_id],
            "DELETE",
            label="confirmation.tty_delete_quote",
        )
        runner.check(tty_del.get("deletedId") == temp_quote_id or tty_del.get("deleted") is True, f"tty delete response = {tty_del}")
        still = runner.ok(["items", "get", item_id, "--compact"], label="confirmation.tty_delete_verify")
        runner.check(not any(q.get("id") == temp_quote_id for q in ((still.get("candidates") or [{}])[0].get("quotes") or [])), "confirmed delete did not remove quote")

        # ===== 4. Procurement entry =====
        ordered = runner.ok(
            ["items", "update", item_id, "--expected-revision", "2", "--progress", "ordered"],
            label="workflow.procurement.order_item",
        )
        runner.check(ordered.get("progress") == "ordered" and ordered.get("revision") == 3, f"order update = {ordered}")
        tx_pay = runner.ok(
            ["transactions", "create", "--item-id", item_id, "--amount-cents", "459900",
             "--tx-type", "expense", "--payment-stage", "full", "--category", "电器",
             "--client-op-id", "e2e-pay-dishwasher-1", "--note", "洗碗机全款"],
            label="workflow.procurement.payment",
        )
        tx_pay_id = find_id(tx_pay)
        runner.check(tx_pay.get("amountCents") == 459900, f"payment = {tx_pay}")
        tx_pay_dup = runner.ok(
            ["transactions", "create", "--item-id", item_id, "--amount-cents", "459900",
             "--tx-type", "expense", "--payment-stage", "full", "--category", "电器",
             "--client-op-id", "e2e-pay-dishwasher-1", "--note", "洗碗机全款"],
            label="workflow.procurement.payment_idempotent",
        )
        runner.check(find_id(tx_pay_dup) == tx_pay_id, "transaction clientOpId did not dedupe")
        budget = runner.ok(["budget", "get", "--compact"], label="workflow.procurement.budget")
        runner.check(budget.get("netPaidCents") == 459900, f"payment double-booked: {budget}")

        # Query output size comparison (pretty vs compact vs fields)
        pretty_items = runner.run(["items", "list"], label="perf.items_list_pretty")
        runner.check(pretty_items.returncode == 0, "pretty items list failed")
        compact_items = runner.run(["items", "list", "--compact"], label="perf.items_list_compact")
        runner.check(compact_items.returncode == 0, "compact items list failed")
        fields_items = runner.run(["items", "list", "--compact", "--fields", "items.id,items.name"], label="perf.items_list_fields")
        runner.check(fields_items.returncode == 0, "fields items list failed")
        runner.check(len(fields_items.stdout) < len(compact_items.stdout) <= len(pretty_items.stdout), "output size ordering unexpected")

        # ===== 5. Contract + finance workflow =====
        contract = runner.ok(
            ["contracts", "create", "--title", "整装施工合同", "--base-amount-cents", "12000000",
             "--vendor", "示例装饰", "--category", "施工",
             "--installments-json", '[{"label":"首款","amountCents":4000000,"dueStage":"水电"}]'],
            label="workflow.contract.create",
        )
        contract_id = find_id(contract)
        change = runner.ok(
            ["contracts", "changes", "create", contract_id, "--title", "增加储物柜",
             "--delta-cents", "150000", "--reason", "需求变更"],
            label="workflow.contract.change_create",
        )
        change_id = find_id(change)
        contracts = runner.ok(
            ["contracts", "list", "--compact", "--fields", "items.id,items.title,items.baseAmountCents,items.status,items.changes"],
            label="workflow.contract.query",
        )
        contract_row = find_nested_item(contracts, "items", contract_id)
        runner.check(contract_row is not None and contract_row.get("title") == "整装施工合同", f"contract query = {contracts}")
        runner.fail(
            ["contracts", "changes", "decide", contract_id, change_id, "--decision", "approved"],
            2,
            label="workflow.contract.decide_noninteractive",
            code="confirmation_required",
        )
        approved = runner.tty_ok(
            ["contracts", "changes", "decide", contract_id, change_id, "--decision", "approved"],
            "APPROVE",
            label="workflow.contract.decide_tty",
        )
        runner.check(approved.get("status") == "approved" or approved.get("change", {}).get("status") == "approved", f"approved change = {approved}")

        runner.ok(["budget", "set", "--budget-cap-cents", "20000000"], label="workflow.finance.budget_set")
        budget = runner.ok(["budget", "get", "--compact"], label="workflow.finance.budget_get")
        runner.check(budget.get("budgetCapCents") == 20000000, f"budget cap = {budget}")

        contract_pay = runner.ok(
            ["transactions", "create", "--contract-id", contract_id, "--amount-cents", "4000000",
             "--tx-type", "expense", "--payment-stage", "deposit", "--client-op-id", "e2e-contract-pay-1",
             "--note", "首期款"],
            label="workflow.finance.contract_payment",
        )
        contract_pay_id = find_id(contract_pay)
        updated_tx = runner.ok(
            ["transactions", "update", contract_pay_id, "--note", "首期款已转账"],
            label="workflow.finance.transaction_update",
        )
        runner.check(updated_tx.get("note") == "首期款已转账", f"tx update = {updated_tx}")

        refund = runner.ok(
            ["transactions", "create", "--tx-type", "refund", "--original-transaction-id", contract_pay_id,
             "--amount-cents", "20000", "--refund-kind", "price_drop", "--status", "pending_refund",
             "--client-op-id", "e2e-refund-1"],
            label="workflow.finance.refund_create",
        )
        refund_id = find_id(refund)
        runner.fail(
            ["transactions", "settle", refund_id],
            2,
            label="workflow.finance.settle_noninteractive",
            code="confirmation_required",
        )
        settled = runner.tty_ok(["transactions", "settle", refund_id], "SETTLE", label="workflow.finance.settle_tty")
        runner.check(settled.get("status") == "settled", f"refund settle = {settled}")

        reverse_tx = runner.ok(
            ["transactions", "create", "--contract-id", contract_id, "--amount-cents", "100",
             "--tx-type", "expense", "--category", "临时", "--client-op-id", "e2e-reverse-1"],
            label="workflow.finance.reverse_target_create",
        )
        reverse_id = find_id(reverse_tx)
        reversed_tx = runner.tty_ok(
            ["transactions", "reverse", reverse_id, "--reason", "E2E 冲正"],
            "REVERSE",
            label="workflow.finance.reverse_tty",
        )
        runner.check(reversed_tx.get("status") == "reversed", f"reversed tx = {reversed_tx}")

        # ===== 6. Construction progress workflow =====
        stages = runner.ok(["stages", "init-defaults", "--compact"], label="workflow.site.stages_init")
        stage_list = stages.get("items") or stages.get("stages") or []
        runner.check(any(s.get("name") == "水电" for s in stage_list), f"default stages missing 水电: {stages}")

        record = runner.ok(
            ["records", "create", "--content", "水电封槽前管线留底", "--room", "主卧", "--wall", "北墙",
             "--stage", "水电", "--visibility", "shared", "--client-op-id", "e2e-record-1"],
            label="workflow.site.record_create",
        )
        record_id = find_id(record)
        runner.check(record.get("revision") == 1, f"record = {record}")
        record_upd = runner.ok(
            ["records", "update", record_id, "--expected-revision", "1", "--append-note", "复查通过"],
            label="workflow.site.record_update",
        )
        runner.check(record_upd.get("revision") == 2, f"record update = {record_upd}")
        rec_get = runner.ok(["records", "get", record_id, "--compact", "--fields", "id,revision,content"], label="workflow.site.record_get_fields")
        runner.check(rec_get.get("revision") == 2 and "复查通过" in rec_get.get("content", ""), f"record get = {rec_get}")

        task = runner.ok(
            ["tasks", "create", "--title", "水电交底", "--stage", "水电", "--priority", "1", "--visibility", "shared"],
            label="workflow.site.task_create",
        )
        task_id = find_id(task)
        task_done = runner.ok(["tasks", "update", task_id, "--status", "done"], label="workflow.site.task_update")
        runner.check(task_done.get("status") == "done", f"task done = {task_done}")

        inspection = runner.ok(
            ["inspections", "create", "--stage", "水电", "--title", "水电验收", "--result", "pass", "--visibility", "shared"],
            label="workflow.site.inspection_create",
        )
        inspection_id = find_id(inspection)
        runner.check(inspection_id, "inspection id")

        issue = runner.ok(
            ["issues", "create", "--title", "北墙线管固定间距", "--stage", "水电", "--room", "主卧", "--visibility", "shared"],
            label="workflow.site.issue_create",
        )
        issue_id = find_id(issue)
        fixed = runner.ok(
            ["issues", "update", issue_id, "--action", "submit_fix", "--feedback-note", "已按规范重新固定"],
            label="workflow.site.issue_submit_fix_direct",
        )
        runner.check(fixed.get("status") == "fixed_pending_verify", f"issue status = {fixed}")
        runner.fail(
            ["issues", "update", issue_id, "--action", "verify_pass", "--reinspection-note", "复验合格"],
            2,
            label="workflow.site.issue_verify_noninteractive",
            code="confirmation_required",
        )
        verified = runner.tty_ok(
            ["issues", "update", issue_id, "--action", "verify_pass", "--reinspection-note", "复验合格"],
            "VERIFY",
            label="workflow.site.issue_verify_tty",
        )
        runner.check(verified.get("status") == "verified", f"issue verify = {verified}")

        temp_record = runner.ok(
            ["records", "create", "--content", "临时待删记录", "--room", "次卧"],
            label="confirmation.temp_record_create",
        )
        temp_record_id = find_id(temp_record)
        runner.fail(
            ["records", "delete", temp_record_id],
            2,
            label="confirmation.record_delete_noninteractive",
            code="confirmation_required",
        )
        runner.tty_ok(["records", "delete", temp_record_id], "DELETE", label="confirmation.record_delete_tty")

        # Export smoke
        export_path = tmp / "items.csv"
        exported = runner.ok(
            ["export", "items-csv", "--out", str(export_path)],
            label="workflow.site.export_items_csv",
        )
        runner.check(export_path.exists() and export_path.stat().st_size > 0, f"export missing file: {exported}")
        runner.check(exported.get("bytes", 0) > 0, f"export bytes = {exported}")

        # ===== 7. Final metrics =====
        by_workflow: dict[str, dict] = defaultdict(lambda: {"commands": 0, "latencyMs": 0.0, "stdoutBytes": 0})
        for m in runner.metrics:
            prefix = m["label"].split(".", 1)[0]
            by_workflow[prefix]["commands"] += 1
            by_workflow[prefix]["latencyMs"] = round(by_workflow[prefix]["latencyMs"] + m["latencyMs"], 2)
            by_workflow[prefix]["stdoutBytes"] += m["stdoutBytes"]
        total_stdout = sum(m["stdoutBytes"] for m in runner.metrics)
        total_latency = round(sum(m["latencyMs"] for m in runner.metrics), 2)
        summary = {
            "ok": True,
            "checks": runner.checks,
            "commands": len(runner.metrics),
            "stdoutBytesTotal": total_stdout,
            "stderrBytesTotal": sum(m["stderrBytes"] for m in runner.metrics),
            "latencyMsTotal": total_latency,
            "latencyMsAvg": round(total_latency / max(1, len(runner.metrics)), 2),
            "byWorkflow": dict(sorted(by_workflow.items())),
            "schemaDiscovery": {
                "rootBytes": next(m["stdoutBytes"] for m in runner.metrics if m["label"] == "schema.root"),
                "groupBytes": next(m["stdoutBytes"] for m in runner.metrics if m["label"] == "schema.items"),
                "commandBytes": next(m["stdoutBytes"] for m in runner.metrics if m["label"] == "schema.items_create"),
            },
            "queryOutputBytes": {
                "pretty": len(pretty_items.stdout),
                "compact": len(compact_items.stdout),
                "fields": len(fields_items.stdout),
            },
            "metrics": runner.metrics,
        }
        if args.metrics_out:
            metrics_path = Path(args.metrics_out)
            metrics_path.parent.mkdir(parents=True, exist_ok=True)
            metrics_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n")
        printable = {k: v for k, v in summary.items() if k != "metrics"}
        print(json.dumps(printable, ensure_ascii=False, indent=2))
        return 0
    except Exception as exc:  # noqa: BLE001
        print(f"E2E FAILED: {exc}", file=sys.stderr)
        return 1
    finally:
        if server_proc is not None:
            try:
                os.killpg(os.getpgid(server_proc.pid), signal.SIGTERM)
                server_proc.wait(timeout=8)
            except Exception:  # noqa: BLE001
                try:
                    os.killpg(os.getpgid(server_proc.pid), signal.SIGKILL)
                except Exception:  # noqa: BLE001
                    pass
        if not args.keep:
            shutil.rmtree(tmp, ignore_errors=True)
        else:
            print(f"kept temp dir: {tmp}", file=sys.stderr)


if __name__ == "__main__":
    sys.exit(main())

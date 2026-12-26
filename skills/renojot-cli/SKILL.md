---
name: renojot-cli
description: Operate RenoJot home-renovation projects from a terminal via the `renojot` CLI — query records, procurement, finance, contracts, and site progress; create/edit data with JSON output; and stop for human confirmation before destructive actions. Use when a user asks an agent to read or maintain RenoJot project data through the CLI.
---

# RenoJot Agent Skill

`renojot` is a JSON-first CLI for RenoJot. Use it instead of calling the server HTTP API directly. All business data is project-scoped and enforced by the server (membership and roles).

## 1. Discover commands cheaply

Do not dump `--help` for many commands. Use progressive schema discovery:

```bash
renojot schema --compact                 # groups + global flags
renojot schema items --compact           # commands in a group
renojot schema items create --compact    # full args/flags/enums/units/examples
```

Schema is generated from the real command definitions and reports `permission` (`read`, `write`, `confirm`, `auth`, `local`) and `requiresHumanConfirmation`.

## 2. Authenticate and bind server

- Server: `--server <url>` or `RENOJOT_URL` (default `http://127.0.0.1:8090`).
- Login: `printf '%s' "$PASSWORD" | renojot auth login <email> --password-stdin` or `RENOJOT_PASSWORD`. Prefer `RENOJOT_TOKEN` or stored login over `--token` on the command line.
- Saved tokens are bound to the exact server profile. Changing `--server`/`RENOJOT_URL` never sends another server's saved token; use an explicit `RENOJOT_TOKEN`/`--token` for that server or log in there.
- Never print, log, or commit tokens or config files (`0600`). Login output intentionally omits the token.
- `auth logout` clears the current server's local session. There is no server-side logout endpoint.

## 3. Set default project context

```bash
renojot context use <project-id>
renojot context show
```

After `context use`, omit the first `<project-id>` argument on any project-scoped command; an explicit project id always overrides it. Context is stored per server.

```bash
renojot records list --compact --fields items.id,items.content,items.revision
renojot records list p_other --compact          # explicit override
```

## 4. Output and errors

- Success: JSON on stdout. Use `--compact` for one line and `--fields a,b,c` (dotted paths such as `items.id,items.revision`) to keep only needed fields. Default output stays unchanged (pretty JSON, full payload).
- Failure: JSON on stderr: `{"error":{"code","message","status","details"}}`; stdout has no partial data.
- Exit codes: `0` success or dry-run, `1` API/network/config/auth error, `2` usage/argument/confirmation error.
- Money is integer cents (`--*-cents`, RMB). Dimensions are integer millimeters (`--*-mm`), unknown = omit field.
- Never retry a timed-out or disconnected write blindly. There is no automatic network retry; re-read state first.

## 5. Safety policy (non-negotiable)

Direct without confirmation: queries, stats, exports, file downloads, creates, edits, links, imports, login/register/logout, context.

Requires a real human at an interactive TTY (type the shown phrase such as `DELETE`, `REVERSE`, `VOID`, `SETTLE`, `APPROVE`, `REJECT`, `VERIFY`, `ACCEPT`):

- every business `delete` (records/attachments, items/candidates/quotes/links, transactions, contracts/changes, stages/tasks/inspections/issues)
- `transactions settle` and `transactions reverse`
- `contracts void`, `contracts changes decide`, `contracts changes void`
- `issues update --action verify_pass|verify_fail|accept_with_defect`

Rules:

- `--yes` does not exist. Piping input, redirecting stdin, env vars, or config edits cannot confirm; non-interactive runs fail with `confirmation_required` (exit 2) before mutating.
- If a command returns `confirmation_required`, STOP. Tell the user the exact command and ask them to run it in an interactive terminal. Never simulate terminal input or try to bypass confirmation.
- These high-risk admin operations have no CLI entry at all: project deletion, ownership transfer, member removal, invitation creation/revocation/acceptance, account deletion. If requested, direct the user to the RenoJot app/human admin.
- `--dry-run` previews mutating requests without sending them (sensitive fields redacted). Use it before risky edits; it skips confirmation because nothing executes.
- The server still authorizes every request. 403/404/409 are authoritative; do not try alternate endpoints to work around them.

## 6. Common workflows

### Product selection / research

1. `renojot items create --name ... --room ... --category ... --budget-cents N --client-op-id <unique>` (idempotent).
2. `renojot items candidate create <item-id> --model-name ... --brand ... --url ... --specs-text ... --body-width-mm ... --install-notes ... --info-source ... --info-queried-at ...` — leave `--info-verified` unset/false unless a human verified it. Never present unverified specs as confirmed facts; put uncertain data in notes/specs and mark source/time.
3. `renojot items quote create <item-id> <candidate-id> --price-cents N --channel ... --quoted-date ...`
4. `renojot items get <item-id>` to read `revision`; then `renojot items update <item-id> --expected-revision N --selected-candidate-id <candidate-id> --progress decided --selection-reason ...`.
5. `renojot items handoff create <item-id>` and optionally `handoff update ... --action mark_sent|mark_confirmed`.

### Procurement entry

- Update item progress (`researching/comparing/decided/ordered/delivered/installed/accepted`) with `--expected-revision`.
- Record payments with `renojot transactions create --amount-cents N --item-id ... --client-op-id <unique-payment-key>` (or `--contract-id`). Never use a new idempotency key to retry an uncertain payment; reuse the same `--client-op-id`, or re-query transactions first.
- CSV import: `renojot items import preview --file <csv>` then `commit` (dedupes by `sourceRowId`).

### Construction progress

- `renojot stages init-defaults` (idempotent defaults), `renojot stages list`.
- `renojot records create --content ... --room ... --stage ... [--file ...] [--client-op-id ...]` (photo or sentence is enough).
- `renojot records update <record-id> --expected-revision N ...` (re-read on `revision_conflict`).
- `renojot tasks create ...`; `renojot inspections create --stage ... --title ... --result pass|fail|...`; `renojot issues create ...`; `renojot issues update <issue-id> --action submit_fix ...` (direct); verification actions need human confirmation.

### Contract lookup

- `renojot contracts list --compact --fields items.id,items.title,items.status,items.baseAmountCents,items.changes` (response list key is `items`).
- Propose changes with `contracts changes create`; `changes decide` is human-confirmed; `changes void` too.

### Finance entry

- `renojot budget get`; `renojot budget set --budget-cap-cents N` (or `--clear`).
- `renojot transactions create ... --client-op-id ...`; `transactions list --compact --fields ...`; `transactions update`.
- Deletion, `settle` (refund received), and `reverse` (void/reversal) need human TTY confirmation.

## 7. Reliability and recovery

- Idempotency: pass a stable `--client-op-id` on `records create`, `items create`, `transactions create`, and record attachments; `items link create` and CSV import are naturally idempotent. Other creates have no idempotency key: after a timeout/disconnect, query existing data before retrying.
- Concurrency: records/items/candidates use `--expected-revision`; on `revision_conflict` (409) re-read `details.latest` / `get`, merge deliberately, and retry with the new revision.
- Multi-step flows are not transactional across commands. If step N fails, inspect the created IDs/data from earlier steps and either resume or report partial state; do not recreate successful writes.
- On `confirmation_required` / `confirmation_denied`, nothing was mutated; ask a human.
- On `network_error`/timeout, outcome may be unknown for writes: re-query before retrying; reuse idempotency keys where supported.

## 8. Product facts discipline

- `candidate` fields: brand/model/specs/url/pros/cons, 9 mm dimension fields, `installNotes`, `infoSource`, `infoQueriedAt`, `infoVerified`, quotes (`priceCents`, `channel`, `quotedDate`). Use existing fields; do not invent confirmed dimensions — omit unknown mm and record source/time with `infoVerified=false`. Only set `infoVerified=true` for human-verified data.
- Family-private records, budgets, payments, contracts, candidate quotes remain private; exports and file downloads are authorized by the server. Do not print sensitive project data into shared logs.

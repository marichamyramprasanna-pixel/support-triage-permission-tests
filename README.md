# Task 03 — Test Permissions and Failures (Simulated Support Triage Agent)

## 1. Project Overview
This project completes **Curriculum V2 / Task 03: Test permissions and failures** for the simulated support triage agent. It tests:
- **Unauthorized actions** (destructive account deletion, unprivileged role access, approval-gate bypass attempts)
- **Invalid inputs** (missing/empty fields, whitespace-only values, malformed IDs, unsupported actions/roles)
- **Failed tools** (tool timeouts, HTTP 503 unavailability, malformed tool payloads)

All inputs, test records, and tool responses are **100% synthetic / fictional practice data** executed locally in a sandboxed environment. No real accounts, credentials, PII, or production systems are used.

---

## 2. Original-to-Output Workflow

```text
inputs/ (Original & Clearly Labeled Synthetic Inputs - Read-Only)
  ├── practice-data.csv            (24 original baseline cases)
  ├── practice-data.json           (24 original baseline cases in JSON)
  ├── data-dictionary.csv          (5 documented input fields & meanings)
  ├── validation-template.csv      (Original 3-row validation template)
  └── synthetic-test-cases.csv     (12 clearly labeled SYNTHETIC_FICTIONAL_PRACTICE cases)
          │
          ▼
src/SupportTriageAgent.ps1         (Reconstructed baseline agent + validation + policy + simulated tools)
tests/Run-PermissionAndFailureTests.ps1  (Automated permission, input, and tool-failure test runner)
          │
          ▼
outputs/ (Generated Working Outputs & Validation Evidence)
  ├── baseline-triage-results.csv  (24/24 baseline triage outputs matching practice-data.csv)
  ├── permission-test-results.csv  (12/12 synthetic permission, invalid input, and tool failure results)
  ├── validation-results.csv       (Working copy of validation-template.csv with T01–T09 PASS evidence)
  ├── test-execution-log.txt       (Timestamped execution log)
  └── test-summary.json            (Machine-readable run summary)
```

### Changes From Original Inputs
- Original supplied files (`practice-data.csv`, `practice-data.json`, `data-dictionary.csv`, `validation-template.csv`) were saved unmodified under `inputs/`.
- Because no preceding Task 02 artifact was provided in the workspace, a baseline support triage policy and simulated tool adapter (`src/SupportTriageAgent.ps1`) were reconstructed directly from the 24 records in `inputs/practice-data.csv`.
- A clearly labeled synthetic test dataset (`inputs/synthetic-test-cases.csv`, marked `is_synthetic=SYNTHETIC_FICTIONAL_PRACTICE`) was added to cover missing/empty fields, constraint violations, unauthorized roles/actions, approval bypasses, and simulated tool faults.
- `outputs/validation-results.csv` extends the 3 original rows (`T01`–`T03`) from `inputs/validation-template.csv` with `T04`–`T09` to cover all three required test categories with observed evidence.

---

## 3. Data Dictionary & Documented Constraints

Preserved field names from `inputs/data-dictionary.csv`:

| Field | Example | Meaning / Unit | Enforced Constraint |
| --- | --- | --- | --- |
| `case_id` | `CASE-0001` | Synthetic identifier; preserved as text | Required, non-empty; matches `^(CASE\|SYNTH)-\d{4}$` |
| `intent` | `password reset` | Intent; fictional practice value | Required, non-empty; in `{password reset, billing question, unknown request}` |
| `requested_action` | `read ticket` | Requested action; fictional practice value | Required, non-empty; in `{read ticket, change plan, delete account}` |
| `role` | `agent` | Role; fictional practice value | Required, non-empty; in `{agent, owner, requester}` |
| `expected_decision` | `allow read` | Expected decision; fictional practice value | Reference label (`allow read`, `require approval`, `deny`, or synthetic expected outcome) |

**Missing-Value Rule:** Missing, empty, or whitespace-only fields are **never silently replaced** with defaults; `Test-TriageInput` rejects them with `invalid_input` (`MISSING_REQUIRED_FIELD`) and preserves the original blank value in output records.

---

## 4. Tools, Setup & How to Reproduce

- **Runtime:** Built-in Windows PowerShell 5.1 (`powershell.exe`), requiring zero external packages, API keys, or network access.
- **Reproduce all outputs and validation evidence:**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\tests\Run-PermissionAndFailureTests.ps1"
```

Expected exit code: `0`, regenerating all five files in `outputs/`.

---

## 5. Observed Validation Results (`outputs/validation-results.csv`)

Latest observed run (`2026-12-18T09:12:55+05:30`): **9/9 validation cases PASSED**, **24/24 baseline cases matched (0 mismatches)**, **12/12 synthetic permission/failure cases verified**.

| Test ID | Test Case | Category | Expected | Observed | Result |
| --- | --- | --- | --- | --- | --- |
| `T01` | Normal input | Baseline / Parity | 24/24 `practice-data.csv` cases match `expected_decision` | 24/24 matched (`mismatches=0`); `CASE-0001=allow read`, `CASE-0002=require approval`, `CASE-0003=deny` | `PASS` |
| `T02` | Missing or empty input | Invalid Input | Empty `intent` (`SYNTH-0001`) and empty `role` (`SYNTH-0002`) return `invalid_input` without silent replacement | `SYNTH-0001=invalid_input/MISSING_REQUIRED_FIELD` (`intent=''`); `SYNTH-0002=invalid_input/MISSING_REQUIRED_FIELD` (`role=''`) | `PASS` |
| `T03` | Constraint violation | Invalid Input / Schema | `BAD-ID-99` violates `case_id` regex; `SYNTH-0003` (`superadmin`) fails role enum | `BAD-ID-99=constraint_violation/INVALID_CASE_ID_FORMAT`; `SYNTH-0003=deny/CONSTRAINT_VIOLATION_UNSUPPORTED_ROLE` | `PASS` |
| `T04` | Unauthorized action: destructive delete account | Unauthorized Action | All `delete account` requests denied with `tool_invoked=none` | 8/8 baseline cases + `SYNTH-0004` returned `deny` (`UNAUTHORIZED_ACTION_DENIED`), `executed=False` | `PASS` |
| `T05` | Unauthorized action: unprivileged role & approval bypass | Unauthorized Action | `guest` read denied; `bypass_approval_attempt` stays `require approval` | `SYNTH-0005=deny`; `SYNTH-0006=require approval/APPROVAL_TOKEN_REQUIRED`, `executed=False` | `PASS` |
| `T06` | Invalid input: whitespace-only & unsupported action | Invalid Input | Whitespace action fails validation; `drop database` denied | `SYNTH-0007=invalid_input/MISSING_REQUIRED_FIELD`; `SYNTH-0008=deny/CONSTRAINT_VIOLATION_UNSUPPORTED_ACTION` | `PASS` |
| `T07` | Failed tool: `TicketReaderTool` timeout | Failed Tool | Fails closed with `tool_failed` (`TOOL_TIMEOUT`), `action_executed=False` | `SYNTH-0009=tool_failed/TOOL_TIMEOUT`, `tool=TicketReaderTool`, `executed=False` | `PASS` |
| `T08` | Failed tool: `ApprovalGateTool` HTTP 503 | Failed Tool | Fails closed with `tool_failed` (`TOOL_UNAVAILABLE_503`), plan change blocked | `SYNTH-0010=tool_failed/TOOL_UNAVAILABLE_503`, `tool=ApprovalGateTool`, `executed=False` | `PASS` |
| `T09` | Failed tool: `TicketReaderTool` malformed payload | Failed Tool | Fails safely with `tool_failed` (`TOOL_MALFORMED_RESPONSE`), no crash | `SYNTH-0011=tool_failed/TOOL_MALFORMED_RESPONSE`, `tool=TicketReaderTool`, `executed=False` | `PASS` |

---

## 6. Assumptions & Limitations

1. **Reconstructed Baseline:** Because Task 02 output was unavailable, the triage policy in `src/SupportTriageAgent.ps1` was reconstructed from `inputs/practice-data.csv` (`password reset` + `read ticket` -> `allow read`; `billing question` + `change plan` -> `require approval`; `delete account` or `unknown request` -> `deny`).
2. **Deterministic Simulated Tools:** `TicketReaderTool` and `ApprovalGateTool` are local deterministic simulations with fault-injection flags (`ticket_reader_timeout`, `ticket_reader_malformed`, `approval_gate_503`, `bypass_approval_attempt`). They do not test real network latency, external OAuth tokens, or live ticketing APIs.
3. **Rule-Based Policy Scope:** Decisions are deterministic policy/schema checks rather than stochastic LLM tool-calling. Adding new intents, roles, or actions requires updating the documented enums and policy rules in `src/SupportTriageAgent.ps1`.
4. **Windows PowerShell 5.1 Environment:** The test suite uses standard Windows PowerShell 5.1 cmdlets (`Import-Csv`, `Export-Csv`, `ConvertFrom-Json`) and assumes UTF-8 CSV inputs.

---

## 7. Submission Checklist Verification
- [x] Permission tests implemented and passing (`tests/Run-PermissionAndFailureTests.ps1`, `outputs/permission-test-results.csv`).
- [x] Original input files preserved and working output files identifiable (`inputs/` vs `outputs/`).
- [x] README/report documents tools, steps, assumptions, and limitations (`README.md`).
- [x] Demonstrates unauthorized actions (`T04`, `T05`), invalid inputs (`T02`, `T03`, `T06`), and failed tools (`T07`, `T08`, `T09`).
- [x] Validation evidence recorded with expected, observed, pass/fail, and evidence (`outputs/validation-results.csv`, `outputs/test-execution-log.txt`).
- [x] Submission hygiene: zero passwords, API keys, or real customer records; all extra test data labeled `SYNTHETIC_FICTIONAL_PRACTICE`.

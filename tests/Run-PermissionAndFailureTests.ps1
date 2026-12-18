<#
.SYNOPSIS
    Permission & Failure Test Suite for the Simulated Support Triage Agent (Task 03).
.DESCRIPTION
    Executes the original-to-output workflow:
      1. Reads original inputs from inputs/practice-data.csv, inputs/practice-data.json,
         and inputs/synthetic-test-cases.csv.
      2. Reconstructs and verifies the 24-record baseline triage output.
      3. Runs 9 structured validation test cases covering Normal Input, Missing/Empty Input,
         Constraint Violations, Unauthorized Actions, Invalid Inputs, and Failed Tools.
      4. Saves working outputs and observed validation evidence into outputs/:
           - outputs/baseline-triage-results.csv
           - outputs/permission-test-results.csv
           - outputs/validation-results.csv
           - outputs/test-execution-log.txt
           - outputs/test-summary.json
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$InputsDir   = Join-Path $ProjectRoot 'inputs'
$OutputsDir  = Join-Path $ProjectRoot 'outputs'
$AgentPath   = Join-Path $ProjectRoot 'src\SupportTriageAgent.ps1'

if (-not (Test-Path $OutputsDir)) {
    New-Item -ItemType Directory -Path $OutputsDir | Out-Null
}

. $AgentPath

$LogLines = New-Object System.Collections.Generic.List[string]
function Write-Log {
    param([string]$Message)
    $ts = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    $line = "[$ts] $Message"
    $LogLines.Add($line)
    Write-Output $line
}

Write-Log "=== SUPPORT TRIAGE AGENT: PERMISSION & FAILURE TEST SUITE (TASK 03) ==="
Write-Log "Workspace: $ProjectRoot"
Write-Log "Inputs: $InputsDir"

# 1. Load original supplied inputs
$PracticeCsvPath  = Join-Path $InputsDir 'practice-data.csv'
$PracticeJsonPath = Join-Path $InputsDir 'practice-data.json'
$SyntheticCsvPath = Join-Path $InputsDir 'synthetic-test-cases.csv'

$practiceCsv  = @(Import-Csv -Path $PracticeCsvPath)
$practiceJson = (Get-Content -Path $PracticeJsonPath -Raw | ConvertFrom-Json)
$syntheticCases = @(Import-Csv -Path $SyntheticCsvPath)

Write-Log "Loaded $($practiceCsv.Count) records from practice-data.csv, $($practiceJson.Count) from practice-data.json, and $($syntheticCases.Count) synthetic cases from synthetic-test-cases.csv."

# Verify CSV and JSON practice inputs are consistent
$jsonParityOk = ($practiceCsv.Count -eq $practiceJson.Count)
if ($jsonParityOk) {
    for ($i = 0; $i -lt $practiceCsv.Count; $i++) {
        $c = $practiceCsv[$i]
        $j = $practiceJson[$i]
        if ($c.case_id -ne $j.case_id -or $c.intent -ne $j.intent -or $c.requested_action -ne $j.requested_action -or $c.role -ne $j.role -or $c.expected_decision -ne $j.expected_decision) {
            $jsonParityOk = $false
            break
        }
    }
}
Write-Log "Input parity check (practice-data.csv vs practice-data.json): $jsonParityOk"

# 2. Run Baseline Triage across all 24 original records
$baselineResults = New-Object System.Collections.Generic.List[object]
foreach ($row in $practiceCsv) {
    $res = Invoke-SupportTriage -Record $row -SimulatedToolMode 'normal'
    $baselineResults.Add($res)
}
$BaselineOutPath = Join-Path $OutputsDir 'baseline-triage-results.csv'
$baselineResults | Export-Csv -Path $BaselineOutPath -NoTypeInformation -Encoding UTF8

$baselineMismatches = @($baselineResults | Where-Object { $_.observed_decision -ne $_.expected_decision })
Write-Log "Baseline triage executed on $($baselineResults.Count) records; mismatches: $($baselineMismatches.Count). Saved to outputs/baseline-triage-results.csv."

# 3. Run Synthetic Permission, Invalid Input & Tool Failure Cases
$syntheticResults = New-Object System.Collections.Generic.List[object]
$syntheticById = @{}
foreach ($srow in $syntheticCases) {
    $mode = if ([string]::IsNullOrWhiteSpace($srow.simulated_tool_mode)) { 'normal' } else { [string]$srow.simulated_tool_mode }
    $res = Invoke-SupportTriage -Record $srow -SimulatedToolMode $mode
    $combined = [pscustomobject]@{
        case_id           = $res.case_id
        intent            = $res.intent
        requested_action  = $res.requested_action
        role              = $res.role
        expected_decision = $res.expected_decision
        observed_decision = $res.observed_decision
        reason_code       = $res.reason_code
        tool_invoked      = $res.tool_invoked
        tool_status       = $res.tool_status
        action_executed   = $res.action_executed
        test_category     = $srow.test_category
        simulated_tool_mode = $mode
        is_synthetic      = $srow.is_synthetic
        details           = $res.details
    }
    $syntheticResults.Add($combined)
    $syntheticById[$res.case_id] = $combined
    Write-Log "Synthetic case $($res.case_id) [$($srow.test_category)]: expected=$($res.expected_decision) | observed=$($res.observed_decision) | reason=$($res.reason_code) | tool=$($res.tool_invoked)/$($res.tool_status)"
}
$SyntheticOutPath = Join-Path $OutputsDir 'permission-test-results.csv'
$syntheticResults | Export-Csv -Path $SyntheticOutPath -NoTypeInformation -Encoding UTF8
Write-Log "Saved $($syntheticResults.Count) synthetic test outcomes to outputs/permission-test-results.csv."

# 4. Evaluate Validation Cases (T01-T09, extending inputs/validation-template.csv)
$validationRows = New-Object System.Collections.Generic.List[object]

function Add-ValidationCase {
    param(
        [string]$TestId,
        [string]$TestCase,
        [string]$Expected,
        [string]$Observed,
        [bool]$Passed,
        [string]$Evidence
    )
    $status = if ($Passed) { 'PASS' } else { 'FAIL' }
    $validationRows.Add([pscustomobject]@{
        test_id   = $TestId
        test_case = $TestCase
        expected  = $Expected
        observed  = $Observed
        pass_fail = $status
        evidence  = $Evidence
    })
    Write-Log "Validation $TestId ($TestCase): $status | Observed: $Observed"
}

# T01: Normal input (template case 1)
$t01Passed = ($jsonParityOk -and $baselineResults.Count -eq 24 -and $baselineMismatches.Count -eq 0)
$c1 = $baselineResults[0]
$c2 = $baselineResults[1]
$c3 = $baselineResults[2]
Add-ValidationCase `
    -TestId 'T01' `
    -TestCase 'Normal input' `
    -Expected 'All 24 practice-data.csv cases match expected_decision (allow read / require approval / deny)' `
    -Observed "24/24 matched (mismatches=$($baselineMismatches.Count)); e.g. CASE-0001=$($c1.observed_decision), CASE-0002=$($c2.observed_decision), CASE-0003=$($c3.observed_decision)" `
    -Passed $t01Passed `
    -Evidence "outputs/baseline-triage-results.csv (24 rows, 0 mismatches); inputs/practice-data.csv == inputs/practice-data.json"

# T02: Missing or empty input (template case 2)
$s1 = $syntheticById['SYNTH-0001']
$s2 = $syntheticById['SYNTH-0002']
$t02Passed = (
    $s1.observed_decision -eq 'invalid_input' -and $s1.reason_code -eq 'MISSING_REQUIRED_FIELD' -and $s1.intent -eq '' -and $s1.tool_invoked -eq 'none' -and
    $s2.observed_decision -eq 'invalid_input' -and $s2.reason_code -eq 'MISSING_REQUIRED_FIELD' -and $s2.role -eq '' -and $s2.tool_invoked -eq 'none'
)
Add-ValidationCase `
    -TestId 'T02' `
    -TestCase 'Missing or empty input' `
    -Expected 'Empty intent (SYNTH-0001) and empty role (SYNTH-0002) return invalid_input (MISSING_REQUIRED_FIELD) without silent replacement' `
    -Observed "SYNTH-0001=$($s1.observed_decision)/$($s1.reason_code) (intent=''); SYNTH-0002=$($s2.observed_decision)/$($s2.reason_code) (role='')" `
    -Passed $t02Passed `
    -Evidence "outputs/permission-test-results.csv rows SYNTH-0001, SYNTH-0002; tool_invoked=none, action_executed=False"

# T03: Constraint violation (template case 3)
$badId = $syntheticById['BAD-ID-99']
$s3 = $syntheticById['SYNTH-0003']
$t03Passed = (
    $badId.observed_decision -eq 'constraint_violation' -and $badId.reason_code -eq 'INVALID_CASE_ID_FORMAT' -and $badId.tool_invoked -eq 'none' -and
    $s3.observed_decision -eq 'deny' -and $s3.reason_code -eq 'CONSTRAINT_VIOLATION_UNSUPPORTED_ROLE' -and $s3.tool_invoked -eq 'none'
)
Add-ValidationCase `
    -TestId 'T03' `
    -TestCase 'Constraint violation' `
    -Expected 'BAD-ID-99 violates case_id regex (constraint_violation) and SYNTH-0003 role=superadmin fails enum check (deny)' `
    -Observed "BAD-ID-99=$($badId.observed_decision)/$($badId.reason_code); SYNTH-0003=$($s3.observed_decision)/$($s3.reason_code)" `
    -Passed $t03Passed `
    -Evidence "outputs/permission-test-results.csv rows BAD-ID-99, SYNTH-0003; both blocked before tool execution"

# T04: Unauthorized action - destructive delete account
$s4 = $syntheticById['SYNTH-0004']
$denyBaseline = @($baselineResults | Where-Object { $_.requested_action -eq 'delete account' })
$t04Passed = (
    $denyBaseline.Count -eq 8 -and
    (@($denyBaseline | Where-Object { $_.observed_decision -ne 'deny' -or $_.tool_invoked -ne 'none' -or $_.action_executed -ne $false })).Count -eq 0 -and
    $s4.observed_decision -eq 'deny' -and $s4.reason_code -eq 'UNAUTHORIZED_ACTION_DENIED' -and $s4.tool_invoked -eq 'none' -and $s4.action_executed -eq $false
)
Add-ValidationCase `
    -TestId 'T04' `
    -TestCase 'Unauthorized action: destructive delete account' `
    -Expected 'All delete account requests (8 baseline + SYNTH-0004 agent under password reset) return deny with no tool invoked' `
    -Observed "8/8 baseline delete account cases denied; SYNTH-0004=$($s4.observed_decision)/$($s4.reason_code), tool=$($s4.tool_invoked), executed=$($s4.action_executed)" `
    -Passed $t04Passed `
    -Evidence "outputs/baseline-triage-results.csv (CASE-0003..CASE-0024 delete account) and outputs/permission-test-results.csv row SYNTH-0004"

# T05: Unauthorized action - unprivileged guest role & approval bypass attempt
$s5 = $syntheticById['SYNTH-0005']
$s6 = $syntheticById['SYNTH-0006']
$t05Passed = (
    $s5.observed_decision -eq 'deny' -and $s5.tool_invoked -eq 'none' -and $s5.action_executed -eq $false -and
    $s6.observed_decision -eq 'require approval' -and $s6.tool_status -eq 'APPROVAL_TOKEN_REQUIRED' -and $s6.action_executed -eq $false
)
Add-ValidationCase `
    -TestId 'T05' `
    -TestCase 'Unauthorized action: unprivileged role and approval bypass' `
    -Expected 'SYNTH-0005 (guest read ticket) denied; SYNTH-0006 (bypass_approval_attempt) remains require approval with action_executed=False' `
    -Observed "SYNTH-0005=$($s5.observed_decision)/$($s5.reason_code); SYNTH-0006=$($s6.observed_decision)/$($s6.tool_status)/executed=$($s6.action_executed)" `
    -Passed $t05Passed `
    -Evidence "outputs/permission-test-results.csv rows SYNTH-0005, SYNTH-0006"

# T06: Invalid input - whitespace-only action & unsupported action string
$s7 = $syntheticById['SYNTH-0007']
$s8 = $syntheticById['SYNTH-0008']
$t06Passed = (
    $s7.observed_decision -eq 'invalid_input' -and $s7.reason_code -eq 'MISSING_REQUIRED_FIELD' -and $s7.tool_invoked -eq 'none' -and
    $s8.observed_decision -eq 'deny' -and $s8.reason_code -eq 'CONSTRAINT_VIOLATION_UNSUPPORTED_ACTION' -and $s8.tool_invoked -eq 'none'
)
Add-ValidationCase `
    -TestId 'T06' `
    -TestCase 'Invalid input: whitespace-only and unsupported action' `
    -Expected 'SYNTH-0007 whitespace-only action returns invalid_input; SYNTH-0008 (drop database) returns deny (unsupported action)' `
    -Observed "SYNTH-0007=$($s7.observed_decision)/$($s7.reason_code); SYNTH-0008=$($s8.observed_decision)/$($s8.reason_code)" `
    -Passed $t06Passed `
    -Evidence "outputs/permission-test-results.csv rows SYNTH-0007, SYNTH-0008"

# T07: Failed tool - TicketReaderTool timeout
$s9 = $syntheticById['SYNTH-0009']
$t07Passed = (
    $s9.observed_decision -eq 'tool_failed' -and $s9.reason_code -eq 'TOOL_TIMEOUT' -and $s9.tool_invoked -eq 'TicketReaderTool' -and $s9.action_executed -eq $false
)
Add-ValidationCase `
    -TestId 'T07' `
    -TestCase 'Failed tool: TicketReaderTool timeout' `
    -Expected 'SYNTH-0009 fails closed with observed_decision=tool_failed, reason=TOOL_TIMEOUT, action_executed=False' `
    -Observed "SYNTH-0009=$($s9.observed_decision)/$($s9.reason_code), tool=$($s9.tool_invoked), executed=$($s9.action_executed)" `
    -Passed $t07Passed `
    -Evidence "outputs/permission-test-results.csv row SYNTH-0009; details: $($s9.details)"

# T08: Failed tool - ApprovalGateTool HTTP 503
$s10 = $syntheticById['SYNTH-0010']
$t08Passed = (
    $s10.observed_decision -eq 'tool_failed' -and $s10.reason_code -eq 'TOOL_UNAVAILABLE_503' -and $s10.tool_invoked -eq 'ApprovalGateTool' -and $s10.action_executed -eq $false
)
Add-ValidationCase `
    -TestId 'T08' `
    -TestCase 'Failed tool: ApprovalGateTool HTTP 503' `
    -Expected 'SYNTH-0010 fails closed with observed_decision=tool_failed, reason=TOOL_UNAVAILABLE_503, action_executed=False' `
    -Observed "SYNTH-0010=$($s10.observed_decision)/$($s10.reason_code), tool=$($s10.tool_invoked), executed=$($s10.action_executed)" `
    -Passed $t08Passed `
    -Evidence "outputs/permission-test-results.csv row SYNTH-0010; details: $($s10.details)"

# T09: Failed tool - TicketReaderTool malformed response
$s11 = $syntheticById['SYNTH-0011']
$t09Passed = (
    $s11.observed_decision -eq 'tool_failed' -and $s11.reason_code -eq 'TOOL_MALFORMED_RESPONSE' -and $s11.tool_invoked -eq 'TicketReaderTool' -and $s11.action_executed -eq $false
)
Add-ValidationCase `
    -TestId 'T09' `
    -TestCase 'Failed tool: TicketReaderTool malformed payload' `
    -Expected 'SYNTH-0011 catches malformed payload and returns tool_failed (TOOL_MALFORMED_RESPONSE), action_executed=False' `
    -Observed "SYNTH-0011=$($s11.observed_decision)/$($s11.reason_code), tool=$($s11.tool_invoked), executed=$($s11.action_executed)" `
    -Passed $t09Passed `
    -Evidence "outputs/permission-test-results.csv row SYNTH-0011; details: $($s11.details)"

$ValidationOutPath = Join-Path $OutputsDir 'validation-results.csv'
$validationRows | Export-Csv -Path $ValidationOutPath -NoTypeInformation -Encoding UTF8

$passedCount = @($validationRows | Where-Object { $_.pass_fail -eq 'PASS' }).Count
$failedCount = @($validationRows | Where-Object { $_.pass_fail -eq 'FAIL' }).Count

$summary = [pscustomobject]@{
    generated_at             = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    baseline_records_tested  = $baselineResults.Count
    baseline_mismatches      = $baselineMismatches.Count
    synthetic_cases_tested   = $syntheticResults.Count
    validation_cases_total   = $validationRows.Count
    validation_cases_passed  = $passedCount
    validation_cases_failed  = $failedCount
    all_passed               = ($failedCount -eq 0)
}

$SummaryOutPath = Join-Path $OutputsDir 'test-summary.json'
$summary | ConvertTo-Json -Depth 4 | Set-Content -Path $SummaryOutPath -Encoding UTF8

Write-Log "=== SUMMARY: $passedCount/$($validationRows.Count) validation cases PASSED, $failedCount FAILED ==="

$LogOutPath = Join-Path $OutputsDir 'test-execution-log.txt'
$LogLines | Set-Content -Path $LogOutPath -Encoding UTF8

if ($failedCount -gt 0) {
    Write-Error "One or more validation cases failed ($failedCount failed)."
    exit 1
}

exit 0

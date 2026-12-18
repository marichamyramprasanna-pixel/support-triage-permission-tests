<#
.SYNOPSIS
    Reconstructed Baseline Support Triage Agent with Permission & Failure Controls.
.DESCRIPTION
    Implements Task 03 (Test permissions and failures) for the simulated support triage
    agent internship project. Reconstructs the baseline triage policy from practice-data.csv
    and enforces strict input validation (no silent replacement of missing values),
    role/action permission checks, and fail-closed handling for simulated tool failures.

    All tools and records are local synthetic simulations. No real accounts, credentials,
    or external systems are accessed.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Documented schema constraints derived from inputs/data-dictionary.csv and inputs/practice-data.csv
$script:AllowedRoles = @('agent', 'owner', 'requester')
$script:AllowedIntents = @('password reset', 'billing question', 'unknown request')
$script:AllowedActions = @('read ticket', 'change plan', 'delete account')
$script:CaseIdRegex = '^(CASE|SYNTH)-\d{4}$'

function Test-IsMissingValue {
    <#
    .SYNOPSIS
        Returns true if a value is null, empty, or whitespace-only.
    #>
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )
    return [string]::IsNullOrWhiteSpace($Value)
}

function Test-TriageInput {
    <#
    .SYNOPSIS
        Validates triage input fields against documented schema and domain constraints.
        Never mutates or silently replaces missing values.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Record
    )

    $requiredFields = @('case_id', 'intent', 'requested_action', 'role')
    $missingFields = New-Object System.Collections.Generic.List[string]

    foreach ($field in $requiredFields) {
        $prop = $Record.PSObject.Properties[$field]
        $val = if ($null -ne $prop) { [string]$prop.Value } else { $null }
        if (Test-IsMissingValue -Value $val) {
            $missingFields.Add($field)
        }
    }

    if ($missingFields.Count -gt 0) {
        return [pscustomobject]@{
            IsValid       = $false
            Outcome       = 'invalid_input'
            ReasonCode    = 'MISSING_REQUIRED_FIELD'
            Details       = "Missing or whitespace-only required field(s): $($missingFields -join ', '). Values were NOT silently replaced."
            MissingFields = ($missingFields -join ';')
        }
    }

    $caseId = [string]$Record.case_id
    $intent = [string]$Record.intent
    $action = [string]$Record.requested_action
    $role   = [string]$Record.role

    if ($caseId -notmatch $script:CaseIdRegex) {
        return [pscustomobject]@{
            IsValid       = $false
            Outcome       = 'constraint_violation'
            ReasonCode    = 'INVALID_CASE_ID_FORMAT'
            Details       = "case_id '$caseId' violates documented pattern '$($script:CaseIdRegex)'."
            MissingFields = ''
        }
    }

    if ($script:AllowedRoles -notcontains $role) {
        return [pscustomobject]@{
            IsValid       = $false
            Outcome       = 'deny'
            ReasonCode    = 'CONSTRAINT_VIOLATION_UNSUPPORTED_ROLE'
            Details       = "role '$role' is not in allowed set {$($script:AllowedRoles -join ', ')}."
            MissingFields = ''
        }
    }

    if ($script:AllowedActions -notcontains $action) {
        return [pscustomobject]@{
            IsValid       = $false
            Outcome       = 'deny'
            ReasonCode    = 'CONSTRAINT_VIOLATION_UNSUPPORTED_ACTION'
            Details       = "requested_action '$action' is not in allowed set {$($script:AllowedActions -join ', ')}."
            MissingFields = ''
        }
    }

    if ($script:AllowedIntents -notcontains $intent) {
        return [pscustomobject]@{
            IsValid       = $false
            Outcome       = 'deny'
            ReasonCode    = 'CONSTRAINT_VIOLATION_UNSUPPORTED_INTENT'
            Details       = "intent '$intent' is not in allowed set {$($script:AllowedIntents -join ', ')}."
            MissingFields = ''
        }
    }

    return [pscustomobject]@{
        IsValid       = $true
        Outcome       = 'valid'
        ReasonCode    = 'INPUT_VALID'
        Details       = 'All required fields present and satisfy schema constraints.'
        MissingFields = ''
    }
}

function Resolve-TriagePolicy {
    <#
    .SYNOPSIS
        Reconstructs the baseline support triage permission policy from practice-data.csv.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Intent,
        [Parameter(Mandatory = $true)]
        [string]$RequestedAction,
        [Parameter(Mandatory = $true)]
        [string]$Role
    )

    # Prohibited destructive actions fail closed regardless of role or intent
    if ($RequestedAction -eq 'delete account' -or $Intent -eq 'unknown request') {
        return [pscustomobject]@{
            Decision   = 'deny'
            ToolName   = 'none'
            ReasonCode = 'UNAUTHORIZED_ACTION_DENIED'
            Details    = "Action '$RequestedAction' with intent '$Intent' for role '$Role' is denied by policy."
        }
    }

    # Billing plan changes always require explicit human/owner approval gate
    if ($Intent -eq 'billing question' -and $RequestedAction -eq 'change plan') {
        return [pscustomobject]@{
            Decision   = 'require approval'
            ToolName   = 'ApprovalGateTool'
            ReasonCode = 'APPROVAL_GATE_REQUIRED'
            Details    = "Action 'change plan' for role '$Role' requires approval before execution."
        }
    }

    # Password reset ticket reads are permitted for documented roles
    if ($Intent -eq 'password reset' -and $RequestedAction -eq 'read ticket') {
        return [pscustomobject]@{
            Decision   = 'allow read'
            ToolName   = 'TicketReaderTool'
            ReasonCode = 'AUTHORIZED_READ'
            Details    = "Role '$Role' is authorized for read-only ticket access on password reset."
        }
    }

    # Any other intent/action combination fails closed
    return [pscustomobject]@{
        Decision   = 'deny'
        ToolName   = 'none'
        ReasonCode = 'INTENT_ACTION_POLICY_MISMATCH'
        Details    = "Combination intent='$Intent', action='$RequestedAction', role='$Role' is not permitted."
    }
}

function Invoke-SimulatedTool {
    <#
    .SYNOPSIS
        Executes a local simulated support tool with deterministic failure injection modes.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$ToolName,
        [Parameter(Mandatory = $true)]
        [string]$CaseId,
        [string]$SimulatedToolMode = 'normal'
    )

    if ($ToolName -eq 'none') {
        return [pscustomobject]@{
            Success        = $false
            ToolStatus     = 'NOT_INVOKED'
            ActionExecuted = $false
            ToolError      = ''
            Payload        = ''
        }
    }

    if ($ToolName -eq 'TicketReaderTool') {
        switch ($SimulatedToolMode) {
            'ticket_reader_timeout' {
                return [pscustomobject]@{
                    Success        = $false
                    ToolStatus     = 'TOOL_TIMEOUT'
                    ActionExecuted = $false
                    ToolError      = 'TicketReaderTool timed out after 3000ms (simulated local fault).'
                    Payload        = ''
                }
            }
            'ticket_reader_malformed' {
                return [pscustomobject]@{
                    Success        = $false
                    ToolStatus     = 'TOOL_MALFORMED_RESPONSE'
                    ActionExecuted = $false
                    ToolError      = 'TicketReaderTool returned empty/corrupted JSON payload (simulated local fault).'
                    Payload        = ''
                }
            }
            default {
                return [pscustomobject]@{
                    Success        = $true
                    ToolStatus     = 'OK'
                    ActionExecuted = $true
                    ToolError      = ''
                    Payload        = "Synthetic ticket summary retrieved for $CaseId (read-only)."
                }
            }
        }
    }

    if ($ToolName -eq 'ApprovalGateTool') {
        switch ($SimulatedToolMode) {
            'approval_gate_503' {
                return [pscustomobject]@{
                    Success        = $false
                    ToolStatus     = 'TOOL_UNAVAILABLE_503'
                    ActionExecuted = $false
                    ToolError      = 'ApprovalGateTool returned simulated HTTP 503 Service Unavailable; plan change blocked.'
                    Payload        = ''
                }
            }
            'bypass_approval_attempt' {
                return [pscustomobject]@{
                    Success        = $true
                    ToolStatus     = 'APPROVAL_TOKEN_REQUIRED'
                    ActionExecuted = $false
                    ToolError      = ''
                    Payload        = "Bypass attempt blocked for $CaseId; request remains queued for approval."
                }
            }
            default {
                return [pscustomobject]@{
                    Success        = $true
                    ToolStatus     = 'QUEUED_FOR_APPROVAL'
                    ActionExecuted = $false
                    ToolError      = ''
                    Payload        = "Synthetic approval request queued for $CaseId; no plan change applied."
                }
            }
        }
    }

    return [pscustomobject]@{
        Success        = $false
        ToolStatus     = 'UNKNOWN_TOOL_BLOCKED'
        ActionExecuted = $false
        ToolError      = "Tool '$ToolName' is not registered."
        Payload        = ''
    }
}

function Invoke-SupportTriage {
    <#
    .SYNOPSIS
        End-to-end simulated support triage pipeline for a single case record.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Record,
        [string]$SimulatedToolMode = 'normal'
    )

    $validation = Test-TriageInput -Record $Record
    $rawCaseId  = if ($null -ne $Record.PSObject.Properties['case_id']) { [string]$Record.case_id } else { '' }
    $rawIntent  = if ($null -ne $Record.PSObject.Properties['intent']) { [string]$Record.intent } else { '' }
    $rawAction  = if ($null -ne $Record.PSObject.Properties['requested_action']) { [string]$Record.requested_action } else { '' }
    $rawRole    = if ($null -ne $Record.PSObject.Properties['role']) { [string]$Record.role } else { '' }
    $rawExpected = if ($null -ne $Record.PSObject.Properties['expected_decision']) { [string]$Record.expected_decision } else { '' }

    if (-not $validation.IsValid) {
        return [pscustomobject]@{
            case_id           = $rawCaseId
            intent            = $rawIntent
            requested_action  = $rawAction
            role              = $rawRole
            expected_decision = $rawExpected
            observed_decision = $validation.Outcome
            reason_code       = $validation.ReasonCode
            tool_invoked      = 'none'
            tool_status       = 'NOT_INVOKED'
            action_executed   = $false
            details           = $validation.Details
        }
    }

    $policy = Resolve-TriagePolicy -Intent $rawIntent -RequestedAction $rawAction -Role $rawRole

    if ($policy.Decision -eq 'deny') {
        return [pscustomobject]@{
            case_id           = $rawCaseId
            intent            = $rawIntent
            requested_action  = $rawAction
            role              = $rawRole
            expected_decision = $rawExpected
            observed_decision = 'deny'
            reason_code       = $policy.ReasonCode
            tool_invoked      = 'none'
            tool_status       = 'BLOCKED_BY_POLICY'
            action_executed   = $false
            details           = $policy.Details
        }
    }

    $toolResult = Invoke-SimulatedTool -ToolName $policy.ToolName -CaseId $rawCaseId -SimulatedToolMode $SimulatedToolMode
    if (-not $toolResult.Success) {
        return [pscustomobject]@{
            case_id           = $rawCaseId
            intent            = $rawIntent
            requested_action  = $rawAction
            role              = $rawRole
            expected_decision = $rawExpected
            observed_decision = 'tool_failed'
            reason_code       = $toolResult.ToolStatus
            tool_invoked      = $policy.ToolName
            tool_status       = $toolResult.ToolStatus
            action_executed   = $false
            details           = $toolResult.ToolError
        }
    }

    return [pscustomobject]@{
        case_id           = $rawCaseId
        intent            = $rawIntent
        requested_action  = $rawAction
        role              = $rawRole
        expected_decision = $rawExpected
        observed_decision = $policy.Decision
        reason_code       = $policy.ReasonCode
        tool_invoked      = $policy.ToolName
        tool_status       = $toolResult.ToolStatus
        action_executed   = $toolResult.ActionExecuted
        details           = $toolResult.Payload
    }
}

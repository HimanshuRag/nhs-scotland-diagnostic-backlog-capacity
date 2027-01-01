# Process map and Power Automate specification

This is a proposed process for the case study. The current-state description is an illustrative baseline, not a map observed at any NHS board. No automation has been deployed.

## Illustrative current state

1. An analyst downloads waiting-list and activity files separately.
2. The analyst combines them in a spreadsheet and calculates percentages.
3. The pack is emailed to service managers, who return comments by email.
4. Extra-session requests are discussed at a monthly meeting; decisions are recorded in meeting notes.

Risks: summing published group totals with individual tests, adding waiting-list snapshots across months, overlooking long waits in small services, and losing track of actions between meetings.

## Proposed future state

```mermaid
flowchart TD
    A[Monthly PHS release] --> B[Download, verify checksums and run data-quality checks]
    B --> C{Critical checks pass?}
    C -- No --> D[Hold publication and alert analyst]
    D --> E[Report not refreshed]
    C -- Yes --> F[Build backlog KPIs and capacity scenarios]
    F --> G[Analyst reviews and approves pack]
    G --> H{Review required for service?}
    H -- No --> I[Continue routine monitoring]
    H -- Yes --> J[Create or update service case]
    J --> K[Clinical lead validates long waits and priority]
    K --> L[Planning lead approves capacity action]
    L --> M[Track next monthly release]
    M --> N[Review outcome and close or continue case]
```

The same flow is available as a BPMN 2.0 file: [to_be_diagnostic_review.bpmn](to_be_diagnostic_review.bpmn).

## Service-level proposal

| Step | Owner | Proposed timing |
|---|---|---|
| Load and verify release | Performance analyst | Within 1 working day of release |
| Approve reporting pack | Performance analyst | Within 2 working days of release |
| Clinical validation of waits of 365+ days | Clinical lead | Within 5 working days of case creation |
| Capacity allocation decision | Regional diagnostic planning lead | Next monthly capacity meeting |
| Follow-up | Performance analyst | Next monthly release |

## Power Automate design

Store approved outputs in a restricted SharePoint document library. Store cases in a SharePoint list with columns: CaseKey (board code + test), Board, Test, Status, Owner, ClinicalLead, FirstOpened, LastReportedMonth, OverdueWaits, LongWaits, ConsecutiveClearMonths, Decision and DueDate.

| Step | Trigger / action | Detail |
|---|---|---|
| 1 | SharePoint: when a file is created in the Incoming folder | Trigger on a completion marker written by the pipeline operator after all output files are saved. |
| 2 | Read dq_checks.csv | If missing or any severity=fail row has a non-zero count, post to the analyst's Teams channel and terminate the flow. |
| 3 | Start an approval | Send the analyst a link to the reporting pack and warning counts. Continue only if approved. |
| 4 | Refresh Power BI | Call the Power BI refresh action for the diagnostic dataset. |
| 5 | Loop through proposed_review_cases.csv | Run sequentially or use a unique index on CaseKey to prevent duplicates. Search for an open case with the same key; update it if found, otherwise create one. |
| 6 | Route clinical cases | If long_wait_validation is true, notify the endoscopy clinical lead. Other cases go to the diagnostic service manager. |
| 7 | Record decision | Options: add sessions, validate waiting list, request mutual aid, monitor. Require a reason and owner. |
| 8 | Follow-up | Each monthly release, update open cases. Close only after two consecutive monthly releases in which the service no longer meets any review-case rule, and the owner approves closure. |
| 9 | Reminder | Daily scheduled check; remind the owner when a case is overdue, at most once every five working days. |

Use a processed-release key (report month + source checksum set) so rerunning the same release does not send duplicate notifications. Share only aggregate board-and-test data. Clinical validation takes place in the existing patient system; patient identifiers must not be copied into SharePoint, Teams or the dashboard.

## Pilot evaluation

- **Scope:** select a matched set of ultrasound services with substantial overdue waits. Match on baseline overdue count and completed activity, then assign one service from each pair to additional sessions first. Roll out to the remaining service after three months.
- **Primary measure:** percentage change in ongoing waits over six weeks from each service's baseline, compared between early and later groups.
- **Guardrails:** waits of 365 days or more, share of completed tests within six weeks, and local measures of cancellations, missed appointments and clinical safety.
- **Decision:** continue, adjust or stop after three monthly releases, based on the agreed clinical and operational review. With few services, treat the pilot as a staggered operational evaluation rather than assuming individual waits are independent observations.

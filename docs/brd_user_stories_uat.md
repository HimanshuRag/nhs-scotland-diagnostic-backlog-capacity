# Business requirements, user stories and UAT

**Status:** proposed case-study requirements; not approved or implemented by NHS Scotland.

## Business requirements

| ID | Requirement | Priority | Measure of acceptance |
|---|---|---|---|
| BR-01 | Provide one monthly view of diagnostic backlog by treating provider and test | Must | National totals reconcile to published PHS figures |
| BR-02 | Distinguish total waits, waits over six weeks and waits of 365 days or more | Must | Age bands match [KPI definitions](kpi_definitions.md) |
| BR-03 | Prevent double counting of published group totals and national figures | Must | Only eight individual tests from board files enter the fact table |
| BR-04 | Stop publication when critical data-quality checks fail | Must | A critical failure exits the pipeline with an error |
| BR-05 | Show completed activity alongside implied net inflow | Must | Opening waits + implied net inflow - completed tests = closing waits |
| BR-06 | Compare capacity scenarios for 3, 6 and 12 months | Should | Scenarios available for every service |
| BR-07 | Give long waits a separate clinical review route | Must | Every service with a wait of 365+ days appears in the review cases |
| BR-08 | Track ownership and decisions for monthly review cases | Should | Each case has an owner, decision, due date and status |
| BR-09 | Use aggregate data only | Must | No patient-level records in outputs |

## In scope and out of scope

In scope: the eight key diagnostic tests, board and Scotland reconciliation, monthly reporting, capacity scenario planning and administrative review.

Out of scope: non-key tests, individual patient scheduling, clinical triage decisions, costing of additional sessions and automated transfer of patients between providers.

## Stakeholders

| Stakeholder | Interest |
|---|---|
| Regional diagnostic planning lead | Allocates extra sessions and chairs the monthly review |
| Board diagnostic service manager | Confirms local capacity, staffing and reasons for delay |
| Clinical lead for endoscopy or radiology | Determines clinical priority and validates long waits |
| Performance analyst | Runs and checks the monthly refresh |
| Information governance lead | Confirms that reporting and sharing use aggregate data |

RACI: the planning lead is accountable for the allocation decision; service managers and clinical leads are responsible for local review; the analyst is responsible for the data pack; information governance is consulted on sharing arrangements.

## User stories and acceptance criteria

| ID | Story | Acceptance criteria | Requirement |
|---|---|---|---|
| US-01 | As a planning lead, I want to see overdue waits by board and test so that I can focus the monthly review. | Filter by month, board, test and test group; totals equal the sum of selected services for one month. | BR-01, BR-02 |
| US-02 | As a clinical lead, I want to see every service with waits of 365 days or more, including small services. | Long-wait flag is independent of service size. | BR-07 |
| US-03 | As an analyst, I want the refresh to stop if source files fail checks. | Checksum, duplicate, or reconciliation failures prevent release of a refreshed report. | BR-03, BR-04 |
| US-04 | As a service manager, I want to compare clearance horizons before requesting extra sessions. | Display 3-, 6- and 12-month stable-flow and pressure scenarios with assumptions. | BR-06 |
| US-05 | As a planning lead, I want to see whether the waiting list is growing despite high activity. | Show completed tests, implied net inflow and change in waiting list together. | BR-05 |
| US-06 | As a service manager, I want one case per service rather than duplicate monthly tasks. | A new release updates an existing open case with the same board and test. | BR-08 |
| US-07 | As a dashboard user, I want unavailable history to be visibly unavailable. | March and April 2020 national age measures appear blank, not zero. | BR-02 |

## UAT plan

UAT status for all cases below: **not executed with business users**. Automated tests cover the data and calculation checks; they do not replace user acceptance testing.

| ID | Test | Expected result | Stories |
|---|---|---|---|
| UAT-01 | Run the pinned release and open the overview at 31 October 2026 | 111,036 ongoing waits; 33,228 over six weeks; 615 of 365 days or more | US-01 |
| UAT-02 | Select September 2026 and compare with October 2026 | September shows 112,103 ongoing waits; selecting both months in card visuals prompts the user to select one month | US-01 |
| UAT-03 | Filter to endoscopy, October 2026 | 24,062 ongoing waits and all 615 waits of 365 days or more | US-01, US-02 |
| UAT-04 | Open March 2020 on the trend chart | Total waits visible; overdue-wait line has a gap | US-07 |
| UAT-05 | Alter a copy of a source file and run verification | Checksum mismatch and non-zero exit | US-03 |
| UAT-06 | Change the capacity horizon from 6 to 3 and 12 months | Scenario totals match outputs/tables/capacity_scenario_summary.csv | US-04 |
| UAT-07 | Check November 2025-October 2026 flow | 140,074 opening + 944,203 implied net inflow - 973,241 completed = 111,036 closing | US-05 |
| UAT-08 | Load the same review-case file twice in a test workflow | No duplicate open case for the same board and test | US-06 |
| UAT-09 | Simulate a failed data-quality check in the test workflow | Teams alert sent to the analyst; no review cases or dashboard refresh published | US-03 |
| UAT-10 | Confirm user access with a board manager | Manager can edit only cases for their own provider; reports contain aggregate data only | US-06 |

Sign-off: planning lead, clinical lead and performance analyst. Any failed UAT case is logged with severity, owner and retest result.

/*
GAV CLINICAL V8.2 — SCHEDULING COVERAGE CORRECTION | 2026-11-24
Baseline: GAV_Clinical_V8_1_Normalized_Duration_20261124.sql.
Changes limited to coverage sources, process labels and BT Removal display name.
12111 + NEED BT - Partial Hours -> Partial Schedule Coverage - Time to Resolution.
14662 + NEED BT - Underserved 0 -> Zero Schedule Coverage - Time to Resolution.
Both under Scheduling Coverage / Scheduling / Ownership; order 2 retained.
21030 + BT Removal -> BT Removal - Time to Completion; same Case Removal source,
2026 window, client-only rules and NULL ValidDuration policy as V8.1.
The renamed BT Removal step is also updated in the validity CASE.
All three are task-closure proxies, not independently verified service outcomes.
Rename existing ClinicalTargets KPI keys and process mappings, do not append duplicates.
Targets are not stored or changed here. 19 output columns retained.
Read-only SELECT; SQL Server execution and Power BI refresh not performed here.
Historical comments below describe earlier versions, not current coverage scope.
*/

/*
GAV CLINICAL V8.1 — NORMALIZED RECORDED DURATION | 2026-11-24
Baseline: GAV_Clinical_V8_CONSOLIDATED_DEV_20261123.sql.
MetricMinutes > 0 with start/end: DurationHours=minutes/60,
DurationDays=minutes/1440 (24-hour equivalents), ValidDuration=1.
Recorded minutes take precedence over elapsed time; no KPI-specific DAX needed
for duration normalization. Existing V5/V7 proxy exclusions and all source CTEs
are unchanged. 19 output columns, same names/order; no new target or SLA.
IMPORTANT MODEL CONTRACT: ValidDuration is not SLA eligibility. Existing
CompletedOnTime DAX must return BLANK when RELATED(TargetDays) is BLANK;
otherwise untargeted positive durations can be scored as late. Also note that
unfiltered generic duration averages now include these valid service rows.
Read only; Azure SQL execution and current report Case Status DAX not verified.
*/

/*
GAV CLINICAL V8 — CONSOLIDATED DEV | 2026-11-23
Based on V7.1. SQL body unchanged; final candidate audit reconciled.
#32: retain exact task title and templates 13791 + 18105.
2026: 910 unique client tasks, 877 closed / 33 open, no negative duration.
All source dates: 3736 tasks, 3735 expected joined rows (one invalid legacy row).
Do not add 20931, 20932, 20974, 21304 without functional confirmation.
#18: false 12114 mapping removed in V7.1; retire its historical active target separately.
#9 and #19: provider-grain tasks do not belong in this client-grain fact.
Other investigated unsupported steps are not introduced. See decision tracker.
#17: retain client-only task closure proxy (449 rows in 2026; client-only closure split not supplied).
Legacy Underserved branches are preserved for backwards compatibility only;
not confirmed evidence of an immediate removal. Review their active scoring with Quality.
#17 remains restricted to 2026 by inherited logic; review reporting horizon before 2027.
No new target or approval inferred. Existing SQL includes 19 output columns.
READ ONLY; no live execution or publication performed by this deliverable.
*/

/*
GAV CLINICAL V7.1 DEV — 2026-11-23
Delta A: Include RA Stage2 1-of-a-Kid (TaskTemplateId 18105) alongside 13791
         for the EXISTING ProcessStep 'Reassessment Authorization' (#32).
         Supplied 2026 QA: 6/6 rows completed for 18105; ClientId/Join
         confirmed by final supplied QA; business-event equivalence pending Quality. The 904 legacy 13791
         source records remain unchanged.
Delta B: Suppress legacy false mapping #18 from the Clinical fact:
         12114 'Replacement BT Needed' is NOT evidence of
         'BT Remaining until a Specific Date'. It remains in STG.Task.
         Its historical 17-day/60% target also requires separate
         exclusion from the ACTIVE Power BI scoring/mapping.
Quality #34 ('Enter Auth in client profile once received') EXCLUDED:
         PayorAuthorization AuthEntryDate is not a confirmed receipt date,
         and no corresponding Task-driven event has been identified.
Other V7 steps, targets, output columns and duration definitions unchanged.
READ ONLY. Not deployed, not verified live. Do not count as Quality signoff.
*/

/*
GAV Clinical V7 DEV (2026-11-23) -- built from V6.1 unchanged logic.
New row: Quality step #17 candidate; CLIENT-ONLY, TASK-CLOSURE PROXY.
2026 supplied QA: exact 21030 + BT Removal = 457 tasks;
449 ClientOnly, 6 ProviderOnly, 2 invalid. 442 closed / 15 open
across all 457; counts by contact type / completion require independent QA.
Do NOT equate TaskCompletedDate to effective BT removal, do NOT
merge 21030 with historical Underserved templates, and do NOT apply
legacy day targets to this proxy. Read-only SELECT only.
*/
/*
GAV CLINICAL PROCESS STEPS V6.1 - INTEGRATED (2026-11-23)
NEW IN V6: Schedule supervision time (97155 hours completed)
V5 KPI RETAINED: BCBA 2 supervision sessions of at least 1 hour each.
Quality mapping: Clinical Calls > Clinical > Client Experience; measurement = % completed.
New source: distinct, converted STG.Scheduling service code 97155 events,
  event-level MAX(SchedulingEventMins), one CLIENT-MONTH cohort row when any 97155 exists.
Completed means >=2 DISTINCT 97155 events of >=60 minutes in calendar month.
StartEvent = first 97155 event in the client-month; EndEvent = second eligible 97155.
V5 DURATION FIX: For client-months with two >=60-minute 97155 sessions,
  DurationHours / DurationDays now measure elapsed time from first eligible
  session to second eligible session (not sum of services rendered).
  In incomplete months, completed durations remain NULL; OpenHours/OpenDays
  show time observed from first eligible session (fallback first 97155)
  to month-end or current time, whichever occurs first. This is NOT an SLA.
  V5 monthly coverage measure and completed count are unchanged.
  Do NOT score this KPI using old day-based On-Time measures or roll into
  Principle averages without official business approval.
This is an OBSERVED 97155 CLIENT-MONTH COVERAGE PROXY. Denominator is NOT all
  clients requiring two BCBA sessions; BT/BCBA pairing and official cadence
  have not been validated by Quality; historical undercoverage is possible.
Existing V5 CLIENT-MONTH grain and pass/fail outcomes: UNCHANGED.
  V5 start events and duration-related columns intentionally updated.
New V6 event rows are a PROXY: converted 97155 minutes are not proof of
actual BCBA supervision unless Clinical Quality approves. No writes.
Validation needed on actual Azure SQL; QA script accompanying this file.
*/

WITH TaskBase AS (
    SELECT
        t.taskid,
        t.TaskOnBehalfOfContactId AS clientid,
        t.taskcreationdate,
        t.taskcompleteddate,
        t.taskname,
        t.tasktemplatename
    FROM stg.task t
    WHERE t.taskisdeleted = 0
      AND t.taskstatus <> 'Cancelled'
),

/* =====================================================
   CLINICAL CALLS — CORRECTED SUPERVISION LOGIC
   ===================================================== */

LabeledSessions AS (
    SELECT
        s.schedulingeventid,
        s.schedulingprincipal2id AS clientid,
        s.schedulingdate,
        s.schedulingsegmentstartdatetime,
        s.schedulingname,
        s.billingcode
    FROM stg.Scheduling s
    WHERE s.schedulingdeleted = 0
      AND s.schedulingcancelled = 0
      AND s.SchedulingConvertedToTimesheet = 1
      AND EXISTS (
          SELECT 1
          FROM STG.ScheduleToLabelBridge b
          WHERE b.scheduleeventid = s.schedulingeventid
            AND b.scheduleeventlabelid IN (28925, 38292)
            AND b.scheduleeventlabelremovedon IS NULL
      )
),

FirstSession AS (
    SELECT *
    FROM (
        SELECT
            ls.*,
            ROW_NUMBER() OVER (
                PARTITION BY ls.clientid
                ORDER BY
                    ls.schedulingsegmentstartdatetime ASC,
                    ls.schedulingeventid ASC
            ) AS rn
        FROM LabeledSessions ls
    ) x
    WHERE x.rn = 1
),

Sessions97155 AS (
    SELECT
        s.schedulingeventid,
        s.schedulingprincipal2id AS clientid,
        s.schedulingdate,
        s.schedulingsegmentstartdatetime,
        s.schedulingname,
        s.billingcode
    FROM stg.Scheduling s
    INNER JOIN stg.servicecode sc
        ON sc.servicecodeid = s.billingcode
    WHERE s.schedulingdeleted = 0
      AND s.schedulingcancelled = 0
      AND s.SchedulingConvertedToTimesheet = 1
      AND sc.servicecode = '97155'
),

NextSessionAfterFirst AS (
    SELECT
        f.schedulingeventid AS first_schedulingid,
        f.clientid,
        n.schedulingeventid AS next_schedulingid,
        n.schedulingdate AS next_schedulingdate,
        n.schedulingsegmentstartdatetime
            AS next_schedulingsegmentstartdatetime,
        n.schedulingname AS next_schedulingname,
        n.billingcode AS next_billingcode,

        ROW_NUMBER() OVER (
            PARTITION BY f.schedulingeventid
            ORDER BY
                n.schedulingsegmentstartdatetime ASC,
                n.schedulingeventid ASC
        ) AS rn

    FROM FirstSession f

    INNER JOIN Sessions97155 n
        ON n.clientid = f.clientid
       AND n.schedulingeventid <> f.schedulingeventid
       AND n.schedulingsegmentstartdatetime
            >= f.schedulingsegmentstartdatetime
),

NextSessionFinal AS (
    SELECT *
    FROM NextSessionAfterFirst
    WHERE rn = 1
),

/* =====================================================
   V5 NEW QUALITY KPI: CLIENT-MONTH 97155 EVENT COVERAGE
   Uses SAME event identity / duration as previously executed audit.
   One row per distinct (client, month) having >=1 97155 event.
   ===================================================== */

Supervision97155Events AS (
    SELECT
        s.SchedulingEventId,
        s.SchedulingPrincipal2Id AS ClientId,
        CAST(s.SchedulingDate AS DATE) AS ServiceDate,
        MIN(COALESCE(
            s.SchedulingSegmentStartDateTime,
            CAST(s.SchedulingDate AS DATETIME2)
        )) AS EventAt,
        MIN(s.SchedulingName) AS EventName,
        MAX(TRY_CONVERT(FLOAT, s.SchedulingEventMins)) AS EventMins
    FROM STG.Scheduling AS s
    INNER JOIN STG.ServiceCode AS sc
        ON sc.ServiceCodeId = s.BillingCode
    WHERE s.SchedulingOrganizationId = 1223005
      AND s.SchedulingDeleted = 0
      AND s.SchedulingCancelled = 0
      AND s.SchedulingConvertedToTimesheet = 1
      AND sc.ServiceCode = '97155'
      AND s.SchedulingDate >= '2026-01-01'
      AND s.SchedulingEventId IS NOT NULL
      AND s.SchedulingPrincipal2Id > 0
    GROUP BY
        s.SchedulingEventId,
        s.SchedulingPrincipal2Id,
        CAST(s.SchedulingDate AS DATE)
),

Supervision97155Ordered AS (
    SELECT
        e.*,
        DATEFROMPARTS(YEAR(e.ServiceDate), MONTH(e.ServiceDate), 1)
            AS MonthStart,
        ROW_NUMBER() OVER (
            PARTITION BY e.ClientId, YEAR(e.ServiceDate), MONTH(e.ServiceDate)
            ORDER BY e.EventAt, e.SchedulingEventId, e.ServiceDate
        ) AS EventSequence,
        SUM(CASE WHEN e.EventMins >= 60 THEN 1 ELSE 0 END) OVER (
            PARTITION BY e.ClientId, YEAR(e.ServiceDate), MONTH(e.ServiceDate)
            ORDER BY e.EventAt, e.SchedulingEventId, e.ServiceDate
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS EligibleEventSequence
    FROM Supervision97155Events AS e
),

SupervisionClientMonth AS (
    SELECT
        ClientId,
        MonthStart,
        MAX(CASE WHEN EventSequence = 1 THEN SchedulingEventId END)
            AS FirstEventId,
        MAX(CASE WHEN EventSequence = 1 THEN EventAt END)
            AS FirstEventAt,
        MAX(CASE WHEN EventSequence = 1 THEN EventName END)
            AS FirstEventName,
        MAX(CASE WHEN EventMins >= 60 AND EligibleEventSequence = 1
                 THEN SchedulingEventId END) AS FirstEligibleEventId,
        MAX(CASE WHEN EventMins >= 60 AND EligibleEventSequence = 1
                 THEN EventAt END) AS FirstEligibleEventAt,
        MAX(CASE WHEN EventMins >= 60 AND EligibleEventSequence = 1
                 THEN EventName END) AS FirstEligibleEventName,
        MAX(CASE WHEN EventMins >= 60 AND EligibleEventSequence = 2
                 THEN SchedulingEventId END) AS SecondEligibleEventId,
        MAX(CASE WHEN EventMins >= 60 AND EligibleEventSequence = 2
                 THEN EventAt END) AS SecondEligibleEventAt,
        COUNT_BIG(*) AS Events97155,
        SUM(CASE WHEN EventMins >= 60 THEN 1 ELSE 0 END)
            AS EligibleEvents
    FROM Supervision97155Ordered
    GROUP BY ClientId, MonthStart
),

/* =====================================================
   V8.2 — SCHEDULING COVERAGE (task closure proxies)
   12111: exact partial-hours request; exclude monitoring/check status.
   14662: exact underserved-0 request.
   One row per source task; all historical source dates retained.
   Client-only scope, same organization as audited candidates.
   Closing a request is not evidence that coverage was restored.
   ===================================================== */

RelevantTasks AS (
    SELECT
        t.TaskId AS taskid,
        t.TaskOnBehalfOfContactId AS clientid,
        t.TaskCreationDate AS taskcreationdate,
        t.TaskCompletedDate AS taskcompleteddate,
        LTRIM(RTRIM(t.TaskName)) AS taskname,
        CASE
            WHEN t.TaskTemplateId = 12111
                THEN 'Partial Schedule Coverage - Time to Resolution'
            WHEN t.TaskTemplateId = 14662
                THEN 'Zero Schedule Coverage - Time to Resolution'
        END AS ProcessStep
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = 1223005
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND t.TaskCreationDate IS NOT NULL
      AND t.TaskOnBehalfOfContactId > 0
      AND (
          (t.TaskTemplateId = 12111
           AND LTRIM(RTRIM(t.TaskName)) = 'NEED BT - Partial Hours')
          OR
          (t.TaskTemplateId = 14662
           AND LTRIM(RTRIM(t.TaskName)) = 'NEED BT - Underserved 0')
      )
      AND EXISTS (
          SELECT 1 FROM STG.Client AS c
          WHERE c.ClientId = t.TaskOnBehalfOfContactId
      )
      AND NOT EXISTS (
          SELECT 1 FROM STG.Provider AS p
          WHERE p.ProviderId = t.TaskOnBehalfOfContactId
      )
),

/* =====================================================
   V7 - Quality #17 CANDIDATE (DEV ONLY)
   Template 21030, exact TaskName BT Removal.
   Measures task CREATION -> task CLOSURE, not the true effective
   date/time a BT was removed or an assignment-to-completion SLA.
   449 client-only rows in supplied 2026 QA; 6 provider-only and 2
   invalid contact rows are excluded from this CLIENT-grain fact.
   Keep BT/Client Removal variant out pending specific approval.
   V8.2 separates 12111/14662 into Scheduling Coverage; 21030 source unchanged.
   ===================================================== */
BTRemovalTaskClosureCandidate AS (
    SELECT
        t.TaskId AS TaskId,
        t.TaskOnBehalfOfContactId AS ClientId,
        t.TaskCreationDate AS TaskCreatedAt,
        t.TaskCompletedDate AS TaskClosedAt
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = 1223005
      AND t.TaskTemplateId = 21030
      AND LTRIM(RTRIM(t.TaskName)) = 'BT Removal'
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND t.TaskCreationDate >= '2026-01-01'
      AND t.TaskCreationDate < '2027-01-01'
      AND t.TaskOnBehalfOfContactId > 0
      AND EXISTS (
          SELECT 1 FROM STG.Client AS c
          WHERE c.ClientId = t.TaskOnBehalfOfContactId
      )
      AND NOT EXISTS (
          SELECT 1 FROM STG.Provider AS p
          WHERE p.ProviderId = t.TaskOnBehalfOfContactId
      )
),

/* =====================================================
   REASSESSMENT
   ===================================================== */

/* Reassessment Authorization legacy label retained for ClinicalTargets matching.
   STRICT DEV source from focused Quality audit; not 'assigned to Auth' handoff. */
ReassessmentAuthTasks AS (
    SELECT
        t.TaskId AS taskid,
        t.TaskOnBehalfOfContactId AS clientid,
        t.TaskCreationDate AS taskcreationdate,
        t.TaskCompletedDate AS taskcompleteddate,
        t.TaskTemplateName AS tasktemplatename
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = 1223005
      -- Stage 2 standard (13791) + Stage 2 '1 of a Kid' (18105).
      -- Same exact task title; technical source candidate until Quality signoff.
      AND t.TaskTemplateId IN (13791, 18105)
      AND LTRIM(RTRIM(t.TaskName)) = '1. Request Reassessment Authorization'
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND t.TaskOnBehalfOfContactId IS NOT NULL
      AND t.TaskCreationDate IS NOT NULL
),

/* KF standard Stage-3 + '1 of a Kid' Stage-3 template. Both share the
   exact task name. 18106 inclusion restores 11 V2 rows; semantic signoff pending. */
NotifyApprovalsTasks AS (
    SELECT
        t.TaskId AS taskid,
        t.TaskOnBehalfOfContactId AS clientid,
        t.TaskCreationDate AS taskcreationdate,
        t.TaskCompletedDate AS taskcompleteddate,
        t.TaskTemplateName AS tasktemplatename
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = 1223005
      AND t.TaskTemplateId IN (16381, 18106)
      AND LTRIM(RTRIM(t.TaskName)) = '1. Notify of Approvals/Push Out Schedule'
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND t.TaskOnBehalfOfContactId IS NOT NULL
      AND t.TaskCreationDate IS NOT NULL
),

/* =====================================================
   IA CONVERSION RATE
   ===================================================== */

ConductAssessmentRaw AS (
    SELECT
        tb.taskid AS IATaskID,
        tb.clientid,
        tb.taskcompleteddate AS IACompletedDate
    FROM TaskBase tb
    WHERE
        LTRIM(RTRIM(tb.tasktemplatename))
            = 'Stage #4.5 Initial Assessment in Progress'
        AND LTRIM(RTRIM(tb.taskname))
            = '1. Conduct Assessment'
        AND tb.taskcompleteddate IS NOT NULL
),

ConductAssessmentCycles AS (
    SELECT
        IATaskID,
        clientid,
        IACompletedDate,

        LEAD(IACompletedDate) OVER (
            PARTITION BY clientid
            ORDER BY
                IACompletedDate,
                IATaskID
        ) AS NextIACompletedDate

    FROM ConductAssessmentRaw
),

Stage6Tasks AS (
    SELECT
        tb.taskid AS Stage6TaskID,
        tb.clientid,
        tb.taskcreationdate AS Stage6CreatedDate,
        tb.tasktemplatename
    FROM TaskBase tb
    WHERE
        LTRIM(RTRIM(tb.tasktemplatename))
            = 'Stage #6 Service Authorization (ABA)'
        AND tb.taskcreationdate IS NOT NULL
),

IAConversionMatched AS (
    SELECT
        ia.IATaskID,
        ia.clientid,
        ia.IACompletedDate,
        ia.NextIACompletedDate,
        s6.Stage6TaskID,
        s6.Stage6CreatedDate,
        s6.tasktemplatename AS Stage6TemplateName

    FROM ConductAssessmentCycles ia

    OUTER APPLY (
        SELECT TOP 1
            s.Stage6TaskID,
            s.Stage6CreatedDate,
            s.tasktemplatename

        FROM Stage6Tasks s

        WHERE s.clientid = ia.clientid
          AND s.Stage6CreatedDate >= ia.IACompletedDate
          AND (
                ia.NextIACompletedDate IS NULL
                OR s.Stage6CreatedDate < ia.NextIACompletedDate
              )

        ORDER BY
            s.Stage6CreatedDate ASC,
            s.Stage6TaskID ASC
    ) s6
),

/* =====================================================
   DEV ONLY - QUALITY: NOTIFY BCBA OF UPCOMING REASSESSMENT
   Source: TaskTemplateId 16382 / exact task name
   Date semantics: TaskCreationDate -> TaskCompletedDate
   This measures TASK closure, NOT verified BCBA notification.
   Keep provisional; do not count toward official scorecard until approved.
   Rejects sentinel ClientId (-1). V3 final JOIN already dropped the row.
   ===================================================== */

NotifyBCBAUpcomingRATasks AS (
    SELECT
        t.TaskId AS taskid,
        t.TaskOnBehalfOfContactId AS clientid,
        t.TaskCreationDate AS taskcreationdate,
        t.TaskCompletedDate AS taskcompleteddate,
        t.TaskName AS taskname,
        t.TaskTemplateName AS tasktemplatename
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = 1223005
      AND t.TaskTemplateId = 16382
      AND LTRIM(RTRIM(t.TaskName)) = '1. Notify BCBA/Complete RA'
      AND t.TaskOnBehalfOfContactId > 0
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND t.TaskOnBehalfOfContactId IS NOT NULL
      AND t.TaskCreationDate IS NOT NULL
),

/* =====================================================
   ALL NORMALIZED PROCESS STEPS
   ===================================================== */

AllStepsRaw AS (

    /* 1. CLINICAL CALLS */

    SELECT
        'Clinical Calls' AS Process,
        'Clinical' AS Department,
        1 AS ProcessStepOrder,
        'Supervision Session Within First Week'
            AS ProcessStep,
        'CE' AS Principle,

        f.clientid AS ClientId,
        f.schedulingeventid AS StartEventID,
        f.schedulingsegmentstartdatetime AS StartEvent,
        f.schedulingname AS StartEventName,

        CASE
            WHEN sc_first.servicecode = '97155'
                THEN f.schedulingeventid
            WHEN sc_next.servicecode = '97155'
                THEN ns.next_schedulingid
            ELSE NULL
        END AS EndEventID,

        CASE
            WHEN sc_first.servicecode = '97155'
                THEN f.schedulingsegmentstartdatetime
            WHEN sc_next.servicecode = '97155'
                THEN ns.next_schedulingsegmentstartdatetime
            ELSE NULL
        END AS EndEvent,

        CASE
            WHEN sc_first.servicecode = '97155'
                THEN f.schedulingname
            WHEN sc_next.servicecode = '97155'
                THEN ns.next_schedulingname
            ELSE NULL
        END AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes

    FROM FirstSession f

    LEFT JOIN stg.servicecode sc_first
        ON sc_first.servicecodeid = f.billingcode

    LEFT JOIN NextSessionFinal ns
        ON ns.first_schedulingid = f.schedulingeventid

    LEFT JOIN stg.servicecode sc_next
        ON sc_next.servicecodeid = ns.next_billingcode

    UNION ALL

    /* V5: QUALITY BCBA 2 x >=60-minute supervision events.
       Monthly coverage PROXY with elapsed interval once met.
       Use first ELIGIBLE >=60m as START; second ELIGIBLE as END.
       For 0 eligible, retain first observed event as START of observation.
       Unmet client-months retain NULL completion duration and use
       OpenHours/OpenDays as observed time to month cutoff, NOT an SLA. */

    SELECT
        'Clinical Calls' AS Process,
        'Clinical' AS Department,
        1 AS ProcessStepOrder,
        'BCBA 2 supervision sessions of at least 1 hour each' AS ProcessStep,
        'CE' AS Principle,

        sm.ClientId AS ClientId,
        COALESCE(sm.FirstEligibleEventId, sm.FirstEventId) AS StartEventID,
        COALESCE(sm.FirstEligibleEventAt, sm.FirstEventAt) AS StartEvent,
        COALESCE(sm.FirstEligibleEventName, sm.FirstEventName,
                 'First 97155 in client-month') AS StartEventName,
        sm.SecondEligibleEventId AS EndEventID,
        sm.SecondEligibleEventAt AS EndEvent,
        CASE WHEN sm.EligibleEvents >= 2
             THEN 'Second 97155 session >= 60 minutes'
             ELSE NULL END AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes
    FROM SupervisionClientMonth AS sm

    UNION ALL


    /* V6 NEW: Schedule supervision time (hours completed).
       Proxy source: each DISTINCT converted 97155 event with positive EventMins.
       Event end timestamp is DERIVED from EventAt + recorded minutes;
       DurationHours uses source MetricMinutes, not DATEDIFF.
       No day-based SLA, target, or Principle on-time scoring. */

    SELECT
        'Clinical Calls' AS Process,
        'Clinical' AS Department,
        1 AS ProcessStepOrder,
        'Schedule supervision time' AS ProcessStep,
        'CE' AS Principle,

        se.ClientId AS ClientId,
        se.SchedulingEventId AS StartEventID,
        se.EventAt AS StartEvent,
        COALESCE(se.EventName, '97155 converted supervision event') AS StartEventName,
        se.SchedulingEventId AS EndEventID,
        DATEADD(SECOND, CONVERT(INT, ROUND(se.EventMins * 60.0, 0)), se.EventAt) AS EndEvent,
        'Derived end from recorded SchedulingEventMins' AS EndEventName,
        CAST(se.EventMins AS FLOAT) AS MetricMinutes
    FROM Supervision97155Events AS se
    WHERE se.EventMins > 0

    UNION ALL

    /* 2. SCHEDULING COVERAGE — exact coverage-request tasks */

    SELECT
        'Scheduling Coverage' AS Process,
        'Scheduling' AS Department,
        2 AS ProcessStepOrder,
        rt.ProcessStep AS ProcessStep,
        'Ownership' AS Principle,

        rt.clientid AS ClientId,
        rt.taskid AS StartEventID,
        rt.taskcreationdate AS StartEvent,
        CONCAT(rt.taskname, ' - task created') AS StartEventName,
        CASE WHEN rt.taskcompleteddate IS NOT NULL THEN rt.taskid ELSE NULL END AS EndEventID,
        rt.taskcompleteddate AS EndEvent,
        CASE WHEN rt.taskcompleteddate IS NOT NULL
             THEN CONCAT(rt.taskname, ' - task completed') ELSE NULL END AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes

    FROM RelevantTasks rt

    UNION ALL

    /* V7 DEV - task closure duration PROXY for Quality #17.
       Excludes provider-only and invalid contacts, by design.
       DAX: do NOT use in official Compliance/On-Time until Quality signoff. */

    SELECT
        'Case Removal' AS Process,
        'Scheduling' AS Department,
        2 AS ProcessStepOrder,
        'BT Removal - Time to Completion' AS ProcessStep,
        'Ownership' AS Principle,

        br.ClientId AS ClientId,
        br.TaskId AS StartEventID,
        br.TaskCreatedAt AS StartEvent,
        'BT Removal task created' AS StartEventName,
        CASE WHEN br.TaskClosedAt IS NOT NULL THEN br.TaskId ELSE NULL END AS EndEventID,
        br.TaskClosedAt AS EndEvent,
        CASE WHEN br.TaskClosedAt IS NOT NULL
             THEN 'BT Removal task closed' ELSE NULL END AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes

    FROM BTRemovalTaskClosureCandidate AS br

    UNION ALL

    /* 3. REASSESSMENT AUTHORIZATION */

    SELECT
        'Reassessment' AS Process,
        'Clinical & Auth' AS Department,
        3 AS ProcessStepOrder,
        'Reassessment Authorization' AS ProcessStep,
        'Growth' AS Principle,

        rat.clientid AS ClientId,
        rat.taskid AS StartEventID,
        rat.taskcreationdate AS StartEvent,
        rat.tasktemplatename AS StartEventName,
        rat.taskid AS EndEventID,
        rat.taskcompleteddate AS EndEvent,
        rat.tasktemplatename AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes

    FROM ReassessmentAuthTasks rat

    UNION ALL

    /* 4. NOTIFY APPROVALS */

    SELECT
        'Reassessment' AS Process,
        'Scheduling' AS Department,
        4 AS ProcessStepOrder,
        'Notify of Approvals/Push Out Schedule'
            AS ProcessStep,
        'Growth' AS Principle,

        nat.clientid AS ClientId,
        nat.taskid AS StartEventID,
        nat.taskcreationdate AS StartEvent,
        nat.tasktemplatename AS StartEventName,
        nat.taskid AS EndEventID,
        nat.taskcompleteddate AS EndEvent,
        nat.tasktemplatename AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes

    FROM NotifyApprovalsTasks nat

    UNION ALL

    /* DEV 4A. QUALITY - NOTIFY BCBA OF UPCOMING REASSESSMENT
       Provisional TASK-completion proxy; confirm actual notification event. */

    SELECT
        'Reassessment' AS Process,
        'Clinical' AS Department,
        3 AS ProcessStepOrder,
        'Notify BCBA of Upcoming Reassessment' AS ProcessStep,
        'Ownership' AS Principle,

        nb.clientid AS ClientId,
        nb.taskid AS StartEventID,
        nb.taskcreationdate AS StartEvent,
        nb.tasktemplatename AS StartEventName,
        nb.taskid AS EndEventID,
        nb.taskcompleteddate AS EndEvent,
        nb.taskname AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes

    FROM NotifyBCBAUpcomingRATasks nb

    UNION ALL

    /* 5. IA CONVERSION RATE */

    SELECT
        'Outcome Goals' AS Process,
        'Clinical' AS Department,
        5 AS ProcessStepOrder,
        'IA Conversion Rate' AS ProcessStep,
        'Outcome Goals' AS Principle,

        ia.clientid AS ClientId,
        ia.IATaskID AS StartEventID,
        ia.IACompletedDate AS StartEvent,
        '1. Conduct Assessment - Completed'
            AS StartEventName,
        ia.Stage6TaskID AS EndEventID,
        ia.Stage6CreatedDate AS EndEvent,
        ia.Stage6TemplateName AS EndEventName,
        CAST(NULL AS FLOAT) AS MetricMinutes

    FROM IAConversionMatched ia
),

/* =====================================================
   DURATION CALCULATIONS
   ===================================================== */

AllStepsWithDuration AS (
    SELECT
        *,
        CASE
            WHEN EndEvent IS NULL
                THEN NULL
            ELSE
                DATEDIFF(
                    MINUTE,
                    StartEvent,
                    EndEvent
                )
        END AS RawDurationMinutes,
        CASE
            WHEN ProcessStep = 'BCBA 2 supervision sessions of at least 1 hour each'
             AND EndEvent IS NULL
             AND StartEvent IS NOT NULL
            THEN
                CASE
                    WHEN GETDATE() < StartEvent THEN StartEvent
                    WHEN GETDATE() < DATEADD(DAY, 1, EOMONTH(StartEvent))
                        THEN GETDATE()
                    ELSE DATEADD(DAY, 1, EOMONTH(StartEvent))
                END
            ELSE NULL
        END AS V5ObservationEnd
    FROM AllStepsRaw
)

/* =====================================================
   FINAL OUTPUT — SAME COLUMN NAMES
   ===================================================== */

SELECT
    C.ClientID AS ClientId,
    C.ClientFullName AS ClientFullName,

    ASD.Process,
    ASD.Department,
    ASD.ProcessStepOrder,
    ASD.ProcessStep,
    ASD.Principle,

    ASD.StartEventID,
    ASD.StartEvent,
    ASD.StartEventName,
    ASD.EndEventID,
    ASD.EndEvent,
    ASD.EndEventName,

    ND.NormalizedDurationMinutes / 60.0 AS DurationHours,
    ND.NormalizedDurationMinutes / 1440.0 AS DurationDays,

    CASE
        -- Recorded service duration is independent of the presence of an SLA.
        -- ValidDuration is a data-quality flag, not an on-time flag.
        WHEN ASD.MetricMinutes IS NOT NULL
            THEN CASE WHEN ASD.MetricMinutes > 0
                        AND ASD.StartEvent IS NOT NULL
                        AND ASD.EndEvent IS NOT NULL
                      THEN 1 ELSE 0 END
        -- Preserve the other proxy exclusions from V8 unchanged.
        WHEN ASD.ProcessStep IN (
            'BCBA 2 supervision sessions of at least 1 hour each',
            'Schedule supervision time',
            'BT Removal - Time to Completion'
        ) THEN NULL
        WHEN ASD.RawDurationMinutes IS NULL
            THEN NULL
        WHEN ASD.RawDurationMinutes >= -1440
            THEN 1
        ELSE 0
    END AS ValidDuration,

    CASE
        WHEN ASD.ProcessStep = 'BCBA 2 supervision sessions of at least 1 hour each'
            THEN CASE WHEN ASD.EndEvent IS NULL
                        AND ASD.StartEvent IS NOT NULL
                        AND ASD.V5ObservationEnd IS NOT NULL
                      THEN DATEDIFF(MINUTE, ASD.StartEvent, ASD.V5ObservationEnd) / 60.0
                      ELSE NULL END
        WHEN ASD.MetricMinutes IS NOT NULL
          OR ASD.ProcessStep = 'Schedule supervision time' THEN NULL
        WHEN ASD.EndEvent IS NULL
        THEN
            DATEDIFF(
                MINUTE,
                ASD.StartEvent,
                GETDATE()
            ) / 60.0
        ELSE NULL
    END AS OpenHours,

    CASE
        WHEN ASD.ProcessStep = 'BCBA 2 supervision sessions of at least 1 hour each'
            THEN CASE WHEN ASD.EndEvent IS NULL
                        AND ASD.StartEvent IS NOT NULL
                        AND ASD.V5ObservationEnd IS NOT NULL
                      THEN DATEDIFF(MINUTE, ASD.StartEvent, ASD.V5ObservationEnd) / 1440.0
                      ELSE NULL END
        WHEN ASD.MetricMinutes IS NOT NULL
          OR ASD.ProcessStep = 'Schedule supervision time' THEN NULL
        WHEN ASD.EndEvent IS NULL
        THEN
            DATEDIFF(
                MINUTE,
                ASD.StartEvent,
                GETDATE()
            ) / 1440.0
        ELSE NULL
    END AS OpenDays,

    CASE
        WHEN ASD.EndEvent IS NOT NULL
            THEN 'Completed'
        ELSE 'Open'
    END AS ProcessStatus

FROM AllStepsWithDuration ASD

-- Common duration normalization: recorded minutes take precedence over
-- the interval between event timestamps. Keep all legacy elapsed rules.
CROSS APPLY (
    SELECT CASE
        WHEN ASD.MetricMinutes IS NOT NULL
            THEN CASE WHEN ASD.MetricMinutes > 0
                        AND ASD.StartEvent IS NOT NULL
                        AND ASD.EndEvent IS NOT NULL
                      THEN ASD.MetricMinutes ELSE NULL END
        WHEN ASD.ProcessStep = 'BCBA 2 supervision sessions of at least 1 hour each'
            THEN CASE WHEN ASD.RawDurationMinutes >= 0
                      THEN ASD.RawDurationMinutes ELSE NULL END
        WHEN ASD.ProcessStep = 'Schedule supervision time' THEN NULL
        WHEN ASD.RawDurationMinutes IS NULL THEN NULL
        WHEN ASD.RawDurationMinutes < 0
             AND ASD.RawDurationMinutes >= -1440 THEN 0
        ELSE ASD.RawDurationMinutes
    END AS NormalizedDurationMinutes
) AS ND

INNER JOIN STG.Client C
    ON ASD.ClientId = C.ClientID

ORDER BY
    C.ClientID,
    ASD.ProcessStepOrder;

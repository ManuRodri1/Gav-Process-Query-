/*
GAV Scorecards | OutcomeGoalDetail (PROTOTYPE READ-ONLY)
Source: kfanalytics / STG.Task / ETL.TimeBilling / STG.ServiceCode
One row per Stage-1 cohort contact; one row per distinct billing entry/month.
No CREATE/UPDATE/DELETE. No client names. Data contains internal identifiers:
restrict report access and apply appropriate organization-level security.

IMPORTANT:
- INTAKE_CONVERSION and UNBILLABLE_RATE retain the previous SQL.
- PROSPECT_OUTREACH, SCHEDULE_FOR_TX and AUTH_UTILIZATION are UNAPPROVED proxies.
- INTAKE_CONVERSION is Stage 1 -> Eligibility proxy, not actual packet completion.
- Billing is NOT yet filtered by organization, to reproduce existing monthly totals.
  Company scope MUST be verified before productive use.
- Date is SQL DATE; Auth uses the FIRST DAY OF MONTH as its monthly allocated date;
  the others use the real event/cohort date; prefer full-month filters.
- MonthStart is for reconciliation with existing OutcomeGoalResults.
- Current month cutoff uses SQL GETDATE(); refresh timing matters.
*/

DECLARE @OrgId BIGINT = 1223005;
DECLARE @FromDate DATE = '2026-01-01';
DECLARE @ToDateExclusive DATE = '2027-01-01';
DECLARE @AsOfDate DATE = CONVERT(DATE, GETDATE());
DECLARE @AsOfExclusive DATE = DATEADD(DAY, 1, @AsOfDate);

;WITH
Stage1Candidates AS (
    SELECT
        t.TaskOnBehalfOfContactId AS ContactId,
        t.TaskId AS Stage1TaskId,
        t.TaskCreationDate AS FirstStage1Date,
        ROW_NUMBER() OVER (
            PARTITION BY t.TaskOnBehalfOfContactId
            ORDER BY t.TaskCreationDate, t.TaskId
        ) AS rn
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = @OrgId
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) = 'stage #1 new potential client'
      AND t.TaskCreationDate IS NOT NULL
      AND t.TaskOnBehalfOfContactId IS NOT NULL
),
Stage1Cohort AS (
    SELECT
        s.ContactId, s.Stage1TaskId, s.FirstStage1Date,
        DATEFROMPARTS(YEAR(s.FirstStage1Date), MONTH(s.FirstStage1Date), 1) AS MonthStart,
        DATEADD(DAY, 1,
            CASE WHEN EOMONTH(s.FirstStage1Date) < @AsOfDate
                 THEN EOMONTH(s.FirstStage1Date)
                 ELSE @AsOfDate END
        ) AS CutoffExclusive
    FROM Stage1Candidates AS s
    WHERE s.rn = 1
      AND s.FirstStage1Date >= @FromDate
      AND s.FirstStage1Date < @ToDateExclusive
      AND s.FirstStage1Date < @AsOfExclusive
),
IntakeDetails AS (
    SELECT
        c.ContactId, c.Stage1TaskId, c.FirstStage1Date,
        c.MonthStart, e.TaskId AS EligibilityTaskId,
        e.TaskCompletedDate AS EligibilityCompletedDate,
        CAST(CASE WHEN e.TaskId IS NOT NULL THEN 1 ELSE 0 END AS INT) AS NumeratorFlag
    FROM Stage1Cohort AS c
    OUTER APPLY (
        SELECT TOP (1) t.TaskId, t.TaskCompletedDate
        FROM STG.Task AS t
        WHERE t.TaskOrganizationId = @OrgId
          AND t.TaskOnBehalfOfContactId = c.ContactId
          AND t.TaskIsDeleted = 0
          AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
          AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) = 'stage #1.5 eligibility (aba)'
          AND t.TaskCompletedDate >= c.FirstStage1Date
          AND t.TaskCompletedDate < c.CutoffExclusive
        ORDER BY t.TaskCompletedDate, t.TaskId
    ) AS e
),
BillingRaw AS (
    SELECT
        tb.TimeBillingId,
        tb.TimeBillingClientId AS ContactId,
        tb.TimeBillingServiceCodeId AS ServiceCodeId,
        TRY_CONVERT(DATE, tb.TimeBillingServiceDate) AS ServiceDate
    FROM ETL.TimeBilling AS tb
    WHERE tb.TimeBillingDeletedDate IS NULL
),
BillingDetails AS (
    SELECT
        DATEFROMPARTS(YEAR(b.ServiceDate), MONTH(b.ServiceDate), 1) AS MonthStart,
        b.TimeBillingId,
        MIN(b.ServiceDate) AS ServiceDate,
        MAX(b.ContactId) AS ContactId,
        MAX(b.ServiceCodeId) AS ServiceCodeId,
        MAX(sc.ServiceCode) AS ServiceCode,
        MAX(CASE WHEN sc.ServiceCodeBillableStatus = 'nonBillable' THEN 1 ELSE 0 END) AS NumeratorFlag,
        MAX(CASE WHEN sc.ServiceCodeId IS NOT NULL THEN 1 ELSE 0 END) AS HasServiceCodeMatch
    FROM BillingRaw AS b
    LEFT JOIN STG.ServiceCode AS sc
      ON sc.ServiceCodeId = b.ServiceCodeId
    WHERE b.ServiceDate >= @FromDate
      AND b.ServiceDate < @ToDateExclusive
      AND b.ServiceDate > '2019-12-31'
    GROUP BY
        DATEFROMPARTS(YEAR(b.ServiceDate), MONTH(b.ServiceDate), 1),
        b.TimeBillingId
),
ProspectTasks AS (
    SELECT
        t.TaskOnBehalfOfContactId AS ContactId,
        t.TaskId,
        t.TaskCreationDate,
        t.TaskCompletedDate,
        DATEFROMPARTS(YEAR(t.TaskCreationDate), MONTH(t.TaskCreationDate), 1) AS MonthStart,
        CASE
            WHEN EOMONTH(t.TaskCreationDate) < @AsOfDate
            THEN DATEADD(DAY, 1, EOMONTH(t.TaskCreationDate))
            ELSE @AsOfExclusive
        END AS CutoffExclusive
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = @OrgId
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND t.TaskOnBehalfOfContactId IS NOT NULL
      AND t.TaskCreationDate >= @FromDate
      AND t.TaskCreationDate < @ToDateExclusive
      AND t.TaskCreationDate < @AsOfExclusive
      AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) = 'stage #1 new potential client'
      AND LOWER(LTRIM(RTRIM(t.TaskName))) LIKE '%new potential client%'
),
ProspectContactMonth AS (
    SELECT
        t.ContactId,
        t.MonthStart,
        MAX(CASE WHEN t.TaskCompletedDate >= t.TaskCreationDate
                  AND t.TaskCompletedDate < t.CutoffExclusive
                  THEN 1 ELSE 0 END) AS CompletedFlag
    FROM ProspectTasks AS t
    GROUP BY t.ContactId, t.MonthStart
),
ProspectMonthly AS (
    SELECT
        p.MonthStart,
        SUM(CONVERT(BIGINT, p.CompletedFlag)) AS Numerator,
        COUNT_BIG(*) AS Denominator
    FROM ProspectContactMonth AS p
    GROUP BY p.MonthStart
),
/* ================================================================
   SCHEDULE FOR TX -- task completion proxy from Operations Step 17.
   A month is the TASK CREATION cohort month. One contact / month.
   A completion must occur by the earlier of cohort month-end or as-of.
   The template task completion is NOT evidence of first treatment.
   Exclude currently active Lost Lead label as Operations does.
   ================================================================ */
LostLeadClientsForSchedule AS (
    SELECT DISTINCT cel.contactId AS ContactId
    FROM STG.ContactEntityLabel AS cel
    INNER JOIN STG.ContactLabel AS cl ON cl.id = cel.labelId
    WHERE LOWER(cl.name) LIKE '%lost lead%'
      AND cel.labelRemovedOn IS NULL
),
ScheduleTasks AS (
    SELECT
        t.TaskOnBehalfOfContactId AS ContactId,
        t.TaskId,
        t.TaskCreationDate,
        t.TaskCompletedDate,
        DATEFROMPARTS(YEAR(t.TaskCreationDate), MONTH(t.TaskCreationDate), 1) AS MonthStart,
        CASE WHEN EOMONTH(t.TaskCreationDate) < @AsOfDate
             THEN DATEADD(DAY, 1, EOMONTH(t.TaskCreationDate))
             ELSE @AsOfExclusive END AS CutoffExclusive
    FROM STG.Task AS t
    INNER JOIN STG.Client AS c ON c.ClientId = t.TaskOnBehalfOfContactId
    LEFT JOIN LostLeadClientsForSchedule AS ll
      ON ll.ContactId = t.TaskOnBehalfOfContactId
    WHERE t.TaskOrganizationId = @OrgId
      AND t.TaskTemplateId = 12107
      AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) = 'schedule for treatment (aba coordination)'
      AND LOWER(LTRIM(RTRIM(t.TaskName))) = 'need bt - initial services'
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND ll.ContactId IS NULL
      AND t.TaskOnBehalfOfContactId IS NOT NULL
      AND t.TaskCreationDate >= @FromDate
      AND t.TaskCreationDate < @ToDateExclusive
      AND t.TaskCreationDate < @AsOfExclusive
),
ScheduleContactMonth AS (
    SELECT
        ContactId, MonthStart,
        MAX(CASE WHEN TaskCompletedDate >= TaskCreationDate
                   AND TaskCompletedDate < CutoffExclusive
                 THEN 1 ELSE 0 END) AS CompletedFlag
    FROM ScheduleTasks
    GROUP BY ContactId, MonthStart
),
ScheduleMonthly AS (
    SELECT MonthStart,
           SUM(CONVERT(BIGINT, CompletedFlag)) AS Numerator,
           COUNT_BIG(*) AS Denominator
    FROM ScheduleContactMonth
    GROUP BY MonthStart
),
/* ================================================================
   AUTH UTILIZATION -- NEW CANDIDATE MODEL, NOT legacy DAX equivalent.

   Audit 2026-11-20: 1 positive AuthLineHours auth overlaps 2026,
   whereas ~2,800 AuthIds/month have positive group hour fields.

   Denominator: one positive candidate group-hour budget per
   AuthGroupId + ContactId (or AuthId when group missing); prefer
   AuthGroupTotalHours, fall back to AuthGroupHours. Allocate hours
   proportionally by calendar days within authorization validity and
   the month / as-of date. NEVER sum full group hours for each line.

   Numerator: STG.Scheduling event minutes/60 for the same authorization
   IDs, not deleted/cancelled, converted to timesheet, deduplicated
   by AuthId + SchedulingEventId + SessionDate using MAX(EventMins).

   Both hour fields and the converted flag are PROXIES, not verified
   TotalAuthHours or Happened from original Power BI calculations.
   ================================================================ */
Months AS (
    SELECT DATEFROMPARTS(YEAR(@FromDate), v.m, 1) AS MonthStart
    FROM (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12)) AS v(m)
    WHERE DATEFROMPARTS(YEAR(@FromDate),v.m,1) < @ToDateExclusive
      AND DATEFROMPARTS(YEAR(@FromDate),v.m,1) <= @AsOfDate
),
AuthSource AS (
    SELECT
        a.AuthId,
        a.AuthClientId AS ContactId,
        CASE WHEN a.AuthGroupId IS NOT NULL
             THEN CONCAT('G-',CONVERT(VARCHAR(32),a.AuthGroupId))
             ELSE CONCAT('A-',CONVERT(VARCHAR(32),a.AuthId))
        END AS GroupKey,
        TRY_CONVERT(DATE,a.AuthStartDate) AS AuthStart,
        TRY_CONVERT(DATE,a.AuthEndDate) AS AuthEnd,
        TRY_CONVERT(DATE,a.AuthGroupStartDate) AS RawGroupStart,
        TRY_CONVERT(DATE,a.AuthGroupEndDate) AS RawGroupEnd,
        TRY_CONVERT(DECIMAL(24,6),a.AuthGroupTotalHours) AS GroupTotalHours,
        TRY_CONVERT(DECIMAL(24,6),a.AuthGroupHours) AS GroupHours,
        ROW_NUMBER() OVER (
            PARTITION BY a.AuthId ORDER BY a.AuthEntryDate DESC, a.AuthId
        ) AS rn
    FROM STG.PayorAuthorization AS a
    WHERE a.AuthOrganizationId = @OrgId
      AND a.AuthId IS NOT NULL
      AND a.AuthClientId IS NOT NULL
      AND a.AuthDeletedDate IS NULL
      AND a.AuthGroupDeletedOn IS NULL
      AND (a.AuthNumber IS NULL OR LTRIM(RTRIM(a.AuthNumber)) NOT IN
          ('00','0000','00000','000000','0000000','123456',
           '123456 Test','1235456 Test'))
),
AuthLines AS (
    SELECT *,
        COALESCE(RawGroupStart, AuthStart) AS GroupStart,
        COALESCE(RawGroupEnd, AuthEnd) AS GroupEnd
    FROM AuthSource
    WHERE rn = 1
      AND AuthStart IS NOT NULL
      AND AuthEnd IS NOT NULL
      AND AuthEnd >= AuthStart
      AND AuthStart > '2019-12-31'
),
AuthGroupsRaw AS (
    SELECT
        GroupKey, ContactId,
        MIN(GroupStart) AS GroupStart,
        MAX(GroupEnd) AS GroupEnd,
        MAX(CASE WHEN GroupTotalHours > 0 THEN GroupTotalHours END) AS TotalHoursCandidate,
        MAX(CASE WHEN GroupHours > 0 THEN GroupHours END) AS HoursFallback,
        COUNT_BIG(*) AS AuthLineCount,
        MIN(AuthId) AS SampleAuthId
    FROM AuthLines
    WHERE GroupStart IS NOT NULL
      AND GroupEnd IS NOT NULL
      AND GroupEnd >= GroupStart
    GROUP BY GroupKey, ContactId
),
AuthGroups AS (
    SELECT
        GroupKey, ContactId, GroupStart, GroupEnd,
        COALESCE(TotalHoursCandidate, HoursFallback) AS AuthorizedGroupHours,
        CASE WHEN TotalHoursCandidate IS NOT NULL
             THEN 'AUTH_GROUP_TOTAL_HOURS'
             ELSE 'AUTH_GROUP_HOURS_FALLBACK' END AS BudgetSource,
        AuthLineCount, SampleAuthId
    FROM AuthGroupsRaw
    WHERE COALESCE(TotalHoursCandidate, HoursFallback) > 0
      AND GroupStart < @ToDateExclusive
      AND GroupEnd >= @FromDate
),
AuthGroupMonthBoundaries AS (
    SELECT
        g.*, m.MonthStart,
        CASE WHEN g.GroupStart > m.MonthStart THEN g.GroupStart
             ELSE m.MonthStart END AS OverlapStart,
        CASE WHEN DATEADD(DAY,1,g.GroupEnd) < DATEADD(MONTH,1,m.MonthStart)
             THEN DATEADD(DAY,1,g.GroupEnd)
             ELSE DATEADD(MONTH,1,m.MonthStart) END AS OverlapEndBeforeAsOf
    FROM AuthGroups AS g
    CROSS JOIN Months AS m
    WHERE g.GroupStart < DATEADD(MONTH,1,m.MonthStart)
      AND g.GroupEnd >= m.MonthStart
),
AuthGroupMonth AS (
    SELECT
        a.GroupKey, a.ContactId, a.MonthStart,
        a.GroupStart, a.GroupEnd,
        a.BudgetSource, a.AuthLineCount, a.SampleAuthId,
        CAST(
          a.AuthorizedGroupHours *
          CONVERT(DECIMAL(19,6),DATEDIFF(DAY,a.OverlapStart,c.OverlapEnd))
          / NULLIF(CONVERT(DECIMAL(19,6),
                DATEDIFF(DAY,a.GroupStart,DATEADD(DAY,1,a.GroupEnd))),0)
          AS DECIMAL(28,6)
        ) AS CandidateAuthorizedHours
    FROM AuthGroupMonthBoundaries AS a
    CROSS APPLY (VALUES (
        CASE WHEN a.OverlapEndBeforeAsOf < @AsOfExclusive
             THEN a.OverlapEndBeforeAsOf ELSE @AsOfExclusive END
    )) AS c(OverlapEnd)
    WHERE c.OverlapEnd > a.OverlapStart
),
SchedulingEventCandidates AS (
    SELECT
        s.SchedulingAuth AS AuthId,
        s.SchedulingEventId,
        TRY_CONVERT(DATE,s.SchedulingDate) AS SessionDate,
        MAX(CASE WHEN TRY_CONVERT(INT,s.SchedulingConvertedToTimesheet)=1
                 THEN 1 ELSE 0 END) AS CandidateConverted,
        MAX(TRY_CONVERT(DECIMAL(19,4),s.SchedulingEventMins)) AS EventMins,
        COUNT_BIG(*) AS SourceSegmentRows
    FROM STG.Scheduling AS s
    WHERE s.SchedulingOrganizationId = @OrgId
      AND ISNULL(s.SchedulingDeleted,0)=0
      AND ISNULL(s.SchedulingCancelled,0)=0
      AND s.SchedulingAuth IS NOT NULL
      AND s.SchedulingEventId IS NOT NULL
      AND TRY_CONVERT(DATE,s.SchedulingDate) >= @FromDate
      AND TRY_CONVERT(DATE,s.SchedulingDate) < @ToDateExclusive
      AND TRY_CONVERT(DATE,s.SchedulingDate) <= @AsOfDate
    GROUP BY s.SchedulingAuth, s.SchedulingEventId,
             TRY_CONVERT(DATE,s.SchedulingDate)
),
AuthGroupUsedMonth AS (
    SELECT
        l.GroupKey, l.ContactId,
        DATEFROMPARTS(YEAR(s.SessionDate),MONTH(s.SessionDate),1) AS MonthStart,
        SUM(COALESCE(s.EventMins,0)/60.0) AS CandidateUsedHours,
        COUNT_BIG(*) AS CandidateHeldEvents
    FROM AuthLines AS l
    INNER JOIN AuthGroups AS g
      ON g.GroupKey=l.GroupKey AND g.ContactId=l.ContactId
    INNER JOIN SchedulingEventCandidates AS s
      ON s.AuthId=l.AuthId
     AND s.CandidateConverted=1
     AND s.SessionDate BETWEEN l.AuthStart AND l.AuthEnd
     AND s.SessionDate BETWEEN g.GroupStart AND g.GroupEnd
    GROUP BY
        l.GroupKey,l.ContactId,
        DATEFROMPARTS(YEAR(s.SessionDate),MONTH(s.SessionDate),1)
),
AuthMonthly AS (
    SELECT
        a.MonthStart,
        SUM(CAST(COALESCE(u.CandidateUsedHours,0) AS DECIMAL(28,6))) AS Numerator,
        SUM(CAST(a.CandidateAuthorizedHours AS DECIMAL(28,6))) AS Denominator
    FROM AuthGroupMonth AS a
    LEFT JOIN AuthGroupUsedMonth AS u
      ON u.GroupKey=a.GroupKey
     AND u.ContactId=a.ContactId
     AND u.MonthStart=a.MonthStart
    GROUP BY a.MonthStart
),
ExistingDetails AS (
SELECT
    CAST('INTAKE_CONVERSION' AS VARCHAR(40)) AS GoalKey,
    CAST('Intake Packet Conversion Rate' AS VARCHAR(100)) AS GoalName,
    CAST(i.FirstStage1Date AS DATE) AS [Date],
    CAST(i.MonthStart AS DATE) AS MonthStart,
    CAST('STAGE1_COHORT' AS VARCHAR(30)) AS RecordType,
    CAST(i.Stage1TaskId AS VARCHAR(40)) AS RecordId,
    CAST(i.ContactId AS BIGINT) AS ContactId,
    CAST(i.Stage1TaskId AS BIGINT) AS StartTaskId,
    CAST(i.EligibilityTaskId AS BIGINT) AS EndTaskId,
    CAST(NULL AS BIGINT) AS TimeBillingId,
    CAST(NULL AS BIGINT) AS ServiceCodeId,
    CAST(NULL AS VARCHAR(80)) AS ServiceCode,
    CAST(i.FirstStage1Date AS DATETIME2(3)) AS StartDateTime,
    CAST(i.EligibilityCompletedDate AS DATETIME2(3)) AS EndDateTime,
    CAST(1 AS INT) AS DenominatorFlag,
    i.NumeratorFlag,
    CAST(CASE WHEN i.NumeratorFlag = 1
         THEN 'Converted in cohort month' ELSE 'Not converted by cohort cutoff' END
         AS VARCHAR(90)) AS DetailStatus,
    CAST('PROVISIONAL_STAGE1_TO_ELIGIBILITY' AS VARCHAR(60)) AS DefinitionStatus,
    CAST('ORG_1223005' AS VARCHAR(40)) AS DataScope
FROM IntakeDetails AS i

UNION ALL

SELECT
    CAST('UNBILLABLE_RATE' AS VARCHAR(40)),
    CAST('Unbillable Session Rate' AS VARCHAR(100)),
    CAST(b.ServiceDate AS DATE),
    CAST(b.MonthStart AS DATE),
    CAST('BILLING_ENTRY' AS VARCHAR(30)),
    CAST(b.TimeBillingId AS VARCHAR(40)),
    CAST(b.ContactId AS BIGINT),
    CAST(NULL AS BIGINT),
    CAST(NULL AS BIGINT),
    CAST(b.TimeBillingId AS BIGINT),
    CAST(b.ServiceCodeId AS BIGINT),
    CAST(b.ServiceCode AS VARCHAR(80)),
    CAST(b.ServiceDate AS DATETIME2(3)),
    CAST(NULL AS DATETIME2(3)),
    CAST(1 AS INT),
    CAST(b.NumeratorFlag AS INT),
    CAST(CASE
        WHEN b.NumeratorFlag = 1 THEN 'Nonbillable'
        WHEN b.HasServiceCodeMatch = 0 THEN 'Service code not matched'
        ELSE 'Other billing entry'
    END AS VARCHAR(90)),
    CAST('PENDING_COMPANY_SCOPE_CONFIRMATION' AS VARCHAR(60)),
    CAST('UNFILTERED_ETL_TIMEBILLING' AS VARCHAR(40))
FROM BillingDetails AS b
),
ProspectContactMonthDetails AS (
    SELECT
        p.ContactId,
        p.MonthStart,
        MIN(p.TaskCreationDate) AS FirstStart,
        MIN(CASE WHEN p.TaskCompletedDate >= p.TaskCreationDate
                  AND p.TaskCompletedDate < p.CutoffExclusive
                 THEN p.TaskCompletedDate END) AS FirstCompleted,
        MAX(CASE WHEN p.TaskCompletedDate >= p.TaskCreationDate
                  AND p.TaskCompletedDate < p.CutoffExclusive
                 THEN 1 ELSE 0 END) AS NumeratorFlag,
        COUNT_BIG(*) AS TaskCount
    FROM ProspectTasks p
    GROUP BY p.ContactId, p.MonthStart
),
ProspectDetailed AS (
    SELECT
        p.*,
        first_t.TaskId AS FirstTaskId,
        done_t.TaskId AS FinishedTaskId
    FROM ProspectContactMonthDetails p
    OUTER APPLY (
        SELECT TOP (1) t.TaskId
        FROM ProspectTasks t
        WHERE t.ContactId=p.ContactId AND t.MonthStart=p.MonthStart
        ORDER BY t.TaskCreationDate, t.TaskId
    ) first_t
    OUTER APPLY (
        SELECT TOP (1) t.TaskId
        FROM ProspectTasks t
        WHERE t.ContactId=p.ContactId AND t.MonthStart=p.MonthStart
          AND t.TaskCompletedDate >= t.TaskCreationDate
          AND t.TaskCompletedDate < t.CutoffExclusive
        ORDER BY t.TaskCompletedDate, t.TaskId
    ) done_t
),
ScheduleContactMonthFacts AS (
    SELECT
        s.ContactId, s.MonthStart,
        MIN(s.TaskCreationDate) AS FirstStart,
        MIN(CASE WHEN s.TaskCompletedDate >= s.TaskCreationDate
                  AND s.TaskCompletedDate < s.CutoffExclusive
                 THEN s.TaskCompletedDate END) AS FirstCompleted,
        MAX(CASE WHEN s.TaskCompletedDate >= s.TaskCreationDate
                  AND s.TaskCompletedDate < s.CutoffExclusive
                 THEN 1 ELSE 0 END) AS CompletedFlag,
        COUNT_BIG(*) AS TaskCount,
        MIN(s.TaskId) AS MinTaskId
    FROM ScheduleTasks AS s
    GROUP BY s.ContactId,s.MonthStart
),
ScheduleContactMonthDetails AS (
    SELECT
        d.*, t0.TaskId AS FirstTaskId, t1.TaskId AS FinishedTaskId
    FROM ScheduleContactMonthFacts AS d
    OUTER APPLY (
        SELECT TOP (1) s.TaskId
        FROM ScheduleTasks AS s
        WHERE s.ContactId=d.ContactId AND s.MonthStart=d.MonthStart
        ORDER BY s.TaskCreationDate,s.TaskId
    ) AS t0
    OUTER APPLY (
        SELECT TOP (1) s.TaskId
        FROM ScheduleTasks AS s
        WHERE s.ContactId=d.ContactId AND s.MonthStart=d.MonthStart
          AND s.TaskCompletedDate >= s.TaskCreationDate
          AND s.TaskCompletedDate < s.CutoffExclusive
        ORDER BY s.TaskCompletedDate,s.TaskId
    ) AS t1
),
AllDetail AS (
    SELECT
        e.GoalKey,
        e.GoalName,
        e.[Date],
        e.MonthStart,
        e.RecordType,
        e.RecordId,
        e.ContactId,
        e.StartTaskId,
        e.EndTaskId,
        e.TimeBillingId,
        e.ServiceCodeId,
        e.ServiceCode,
        e.StartDateTime,
        e.EndDateTime,
        e.DenominatorFlag,
        e.NumeratorFlag,
        e.DetailStatus,
        e.DefinitionStatus,
        e.DataScope,
        CAST(e.NumeratorFlag AS DECIMAL(28,6)) AS MetricNumerator,
        CAST(e.DenominatorFlag AS DECIMAL(28,6)) AS MetricDenominator,
        CAST('COUNT' AS VARCHAR(12)) AS MetricUnit,
        CAST(NULL AS BIGINT) AS AuthId,
        CAST(NULL AS BIGINT) AS SchedulingEventId,
        CAST(NULL AS BIGINT) AS SourceRows
    FROM ExistingDetails e

    UNION ALL

    SELECT
        CAST('PROSPECT_OUTREACH' AS VARCHAR(40)) AS GoalKey,
        CAST('Prospect Outreach Rate' AS VARCHAR(100)) AS GoalName,
        CAST(p.FirstStart AS DATE) AS [Date],
        CAST(p.MonthStart AS DATE) AS MonthStart,
        CAST('CONTACT_MONTH_TASK' AS VARCHAR(30)) AS RecordType,
        CAST(CONCAT(p.ContactId,'_',CONVERT(CHAR(10),p.MonthStart,23)) AS VARCHAR(40)) AS RecordId,
        CAST(p.ContactId AS BIGINT),
        CAST(p.FirstTaskId AS BIGINT),
        CAST(p.FinishedTaskId AS BIGINT),
        CAST(NULL AS BIGINT),
        CAST(NULL AS BIGINT),
        CAST(NULL AS VARCHAR(80)),
        CAST(p.FirstStart AS DATETIME2(3)),
        CAST(p.FirstCompleted AS DATETIME2(3)),
        CAST(1 AS INT),
        CAST(p.NumeratorFlag AS INT),
        CAST(CASE WHEN p.NumeratorFlag = 1 THEN 'Task completed within cohort month'
                  ELSE 'Task not completed by cohort cutoff' END AS VARCHAR(90)),
        CAST('PROVISIONAL_TASK_COMPLETION_NOT_CONTACT' AS VARCHAR(60)),
        CAST('ORG_1223005' AS VARCHAR(40)),
        CAST(p.NumeratorFlag AS DECIMAL(28,6)),
        CAST(1 AS DECIMAL(28,6)),
        CAST('COUNT' AS VARCHAR(12)),
        CAST(NULL AS BIGINT),
        CAST(NULL AS BIGINT),
        CAST(p.TaskCount AS BIGINT)
    FROM ProspectDetailed p

    UNION ALL

    SELECT
        CAST('SCHEDULE_FOR_TX' AS VARCHAR(40)) AS GoalKey,
        CAST('Schedule for Tx' AS VARCHAR(100)) AS GoalName,
        CAST(sd.FirstStart AS DATE) AS [Date],
        CAST(sd.MonthStart AS DATE) AS MonthStart,
        CAST('CONTACT_MONTH_SCHED' AS VARCHAR(30)) AS RecordType,
        CAST(CONCAT(sd.ContactId,'_',CONVERT(CHAR(10),sd.MonthStart,23)) AS VARCHAR(40)) AS RecordId,
        CAST(sd.ContactId AS BIGINT) AS ContactId,
        CAST(sd.FirstTaskId AS BIGINT) AS StartTaskId,
        CAST(sd.FinishedTaskId AS BIGINT) AS EndTaskId,
        CAST(NULL AS BIGINT) AS TimeBillingId,
        CAST(NULL AS BIGINT) AS ServiceCodeId,
        CAST(NULL AS VARCHAR(80)) AS ServiceCode,
        CAST(sd.FirstStart AS DATETIME2(3)) AS StartDateTime,
        CAST(sd.FirstCompleted AS DATETIME2(3)) AS EndDateTime,
        CAST(1 AS INT) AS DenominatorFlag,
        CAST(sd.CompletedFlag AS INT) AS NumeratorFlag,
        CAST(CASE WHEN sd.CompletedFlag=1 THEN 'NEED BT task completed within cohort month'
                  ELSE 'NEED BT task not completed by cohort cutoff' END AS VARCHAR(90)) AS DetailStatus,
        CAST('PROVISIONAL_NEED_BT_TASK_COMPLETION' AS VARCHAR(60)) AS DefinitionStatus,
        CAST('ORG_1223005' AS VARCHAR(40)) AS DataScope,
        CAST(sd.CompletedFlag AS DECIMAL(28,6)) AS MetricNumerator,
        CAST(1 AS DECIMAL(28,6)) AS MetricDenominator,
        CAST('COUNT' AS VARCHAR(12)) AS MetricUnit,
        CAST(NULL AS BIGINT) AS AuthId,
        CAST(NULL AS BIGINT) AS SchedulingEventId,
        CAST(sd.TaskCount AS BIGINT) AS SourceRows
    FROM ScheduleContactMonthDetails AS sd

    UNION ALL

    SELECT
        CAST('AUTH_UTILIZATION' AS VARCHAR(40)) AS GoalKey,
        CAST('Auth Utilization' AS VARCHAR(100)) AS GoalName,
        CAST(a.MonthStart AS DATE) AS [Date],
        CAST(a.MonthStart AS DATE) AS MonthStart,
        CAST('AUTH_GROUP_MONTH' AS VARCHAR(30)) AS RecordType,
        CAST(CONCAT(a.GroupKey,'_',a.ContactId,'_',CONVERT(CHAR(10),a.MonthStart,23)) AS VARCHAR(80)) AS RecordId,
        CAST(a.ContactId AS BIGINT) AS ContactId,
        CAST(NULL AS BIGINT) AS StartTaskId,
        CAST(NULL AS BIGINT) AS EndTaskId,
        CAST(NULL AS BIGINT) AS TimeBillingId,
        CAST(NULL AS BIGINT) AS ServiceCodeId,
        CAST(NULL AS VARCHAR(80)) AS ServiceCode,
        CAST(a.GroupStart AS DATETIME2(3)) AS StartDateTime,
        CAST(a.GroupEnd AS DATETIME2(3)) AS EndDateTime,
        CAST(0 AS INT) AS DenominatorFlag,
        CAST(0 AS INT) AS NumeratorFlag,
        CAST(CASE WHEN a.BudgetSource='AUTH_GROUP_HOURS_FALLBACK'
                  THEN 'GroupHours fallback - review authorization budget'
                  WHEN COALESCE(u.CandidateHeldEvents,0)>0
                  THEN 'Converted scheduling events (proxy)'
                  ELSE 'No converted scheduling events' END AS VARCHAR(90)) AS DetailStatus,
        CAST('PROVISIONAL_GROUP_HOURS_PRORATED_CONVERTED' AS VARCHAR(60)) AS DefinitionStatus,
        CAST('ORG_1223005' AS VARCHAR(40)) AS DataScope,
        CAST(COALESCE(u.CandidateUsedHours,0) AS DECIMAL(28,6)) AS MetricNumerator,
        CAST(a.CandidateAuthorizedHours AS DECIMAL(28,6)) AS MetricDenominator,
        CAST('HOURS' AS VARCHAR(12)) AS MetricUnit,
        CAST(a.SampleAuthId AS BIGINT) AS AuthId,
        CAST(NULL AS BIGINT) AS SchedulingEventId,
        CAST(a.AuthLineCount AS BIGINT) AS SourceRows
    FROM AuthGroupMonth AS a
    LEFT JOIN AuthGroupUsedMonth AS u
      ON u.GroupKey=a.GroupKey
     AND u.ContactId=a.ContactId
     AND u.MonthStart=a.MonthStart
)
SELECT
    GoalKey, GoalName, [Date], MonthStart,
    RecordType, RecordId, ContactId,
    StartTaskId, EndTaskId, TimeBillingId,
    ServiceCodeId, ServiceCode,
    StartDateTime, EndDateTime,
    DenominatorFlag, NumeratorFlag,
    DetailStatus, DefinitionStatus, DataScope,
    MetricNumerator, MetricDenominator, MetricUnit,
    AuthId, SchedulingEventId, SourceRows
FROM AllDetail;

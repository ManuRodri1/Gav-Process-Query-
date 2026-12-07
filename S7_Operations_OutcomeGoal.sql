/*
GAV Scorecards | OutcomeGoalResults | SQL SELECT for Power BI (DEVELOPMENT ONLY)
Database: kfanalytics (Azure SQL)
Read-only SELECT. NO CREATE / ALTER / INSERT / UPDATE / DELETE.

Scope for DEVELOPMENT VALIDATION:
  INTAKE_CONVERSION    - Stage 1 -> Eligibility completed proxy
  UNBILLABLE_RATE      - Distinct billing entries nonBillable / all entries
  PROSPECT_OUTREACH added as provisional recorded task-completion proxy.
  AUTH_UTILIZATION revised using group-level budget prorated by overlap days;
  still NOT equivalent to missing TotalAuthHours/Happened calculated columns.
  SCHEDULE_FOR_TX added from the existing Operations Schedule for Treatment task.

Date is a real SQL date, always the FIRST DAY OF THE MONTH. Relate
OutcomeGoalResults[Date] to CalendarTab[Date] (1:* from CalendarTab).
Use month/year slicers; daily selections excluding the 1st are not valid
for monthly-aggregated measures.

MANDATORY pre-publish checks:
  - Intake is a Stage1->Eligibility proxy, NOT verified packet completion.
  - Confirm ETL.TimeBilling company scope: no organization filter is applied
    because this was not validated in the tested source SQL.
  - Check Date/time semantics and monthly results against legacy model.
  - 2026 current month is partial, cut off at SQL server GETDATE() date.
  - Auth uses group-level hours allocated by valid calendar days within month;
    proxy requires approval against original DAX. Event-minutes de-duplicated.
  - SQL Server clock timezone may differ from business timezone.
  - Auth, Outreach, and Schedule values are NOT approved production outcomes.
*/

DECLARE @OrgId BIGINT = 1223005;
DECLARE @FromDate DATE = '2026-01-01';
DECLARE @ToDateExclusive DATE = '2027-01-01';
DECLARE @AsOfDate DATE = CONVERT(DATE, GETDATE());
DECLARE @AsOfExclusive DATE = DATEADD(DAY, 1, @AsOfDate);

;WITH
Stage1 AS (
    SELECT
        t.TaskOnBehalfOfContactId AS ContactId,
        MIN(t.TaskCreationDate) AS FirstStage1Date
    FROM STG.Task AS t
    WHERE t.TaskOrganizationId = @OrgId
      AND t.TaskIsDeleted = 0
      AND (t.TaskStatus IS NULL OR t.TaskStatus <> 'Cancelled')
      AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) = 'stage #1 new potential client'
      AND t.TaskCreationDate IS NOT NULL
      AND t.TaskOnBehalfOfContactId IS NOT NULL
    GROUP BY t.TaskOnBehalfOfContactId
),
Cohort AS (
    SELECT
        s.ContactId,
        s.FirstStage1Date,
        DATEFROMPARTS(YEAR(s.FirstStage1Date), MONTH(s.FirstStage1Date), 1) AS MonthStart,
        DATEADD(DAY, 1,
            CASE
                WHEN EOMONTH(s.FirstStage1Date) < @AsOfDate
                    THEN EOMONTH(s.FirstStage1Date)
                ELSE @AsOfDate
            END
        ) AS CutoffExclusive
    FROM Stage1 AS s
    WHERE s.FirstStage1Date >= @FromDate
      AND s.FirstStage1Date < @ToDateExclusive
      AND s.FirstStage1Date < @AsOfExclusive
),
CohortFlag AS (
    SELECT
        c.MonthStart,
        CASE WHEN EXISTS (
            SELECT 1
            FROM STG.Task AS e
            WHERE e.TaskOrganizationId = @OrgId
              AND e.TaskOnBehalfOfContactId = c.ContactId
              AND e.TaskIsDeleted = 0
              AND (e.TaskStatus IS NULL OR e.TaskStatus <> 'Cancelled')
              AND LOWER(LTRIM(RTRIM(e.TaskTemplateName))) = 'stage #1.5 eligibility (aba)'
              AND e.TaskCompletedDate >= c.FirstStage1Date
              AND e.TaskCompletedDate < c.CutoffExclusive
        ) THEN 1 ELSE 0 END AS Converted
    FROM Cohort AS c
),
IntakeMonthly AS (
    SELECT
        cf.MonthStart,
        SUM(CONVERT(BIGINT, cf.Converted)) AS Numerator,
        COUNT_BIG(*) AS Denominator
    FROM CohortFlag AS cf
    GROUP BY cf.MonthStart
),
Billing AS (
    SELECT
        tb.TimeBillingId,
        tb.TimeBillingServiceCodeId,
        TRY_CONVERT(DATE, tb.TimeBillingServiceDate) AS ServiceDate
    FROM ETL.TimeBilling AS tb
    WHERE tb.TimeBillingDeletedDate IS NULL
),
PeriodBilling AS (
    SELECT
        b.TimeBillingId,
        b.TimeBillingServiceCodeId,
        DATEFROMPARTS(YEAR(b.ServiceDate), MONTH(b.ServiceDate), 1) AS MonthStart
    FROM Billing AS b
    WHERE b.ServiceDate >= @FromDate
      AND b.ServiceDate < @ToDateExclusive
      AND b.ServiceDate > '2019-12-31'
),
UnbillableMonthly AS (
    SELECT
        b.MonthStart,
        COUNT_BIG(DISTINCT CASE WHEN sc.ServiceCodeBillableStatus = 'nonBillable'
                         THEN b.TimeBillingId END) AS Numerator,
        COUNT_BIG(DISTINCT b.TimeBillingId) AS Denominator
    FROM PeriodBilling AS b
    LEFT JOIN STG.ServiceCode AS sc
      ON sc.ServiceCodeId = b.TimeBillingServiceCodeId
    GROUP BY b.MonthStart
),

/* ================================================================
   OUTREACH — distinct contact + task creation month
   Completed by end of cohort month = technical proxy ONLY.
   It does NOT confirm successful parent contact.
   ================================================================ */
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
Combined AS (
    SELECT
        'INTAKE_CONVERSION' AS GoalKey,
        CAST('Intake Packet Conversion Rate' AS VARCHAR(100)) AS GoalName,
        CAST(m.MonthStart AS DATE) AS [Date],
        m.Numerator,
        m.Denominator,
        CAST('PROVISIONAL_STAGE1_TO_ELIGIBILITY' AS VARCHAR(60)) AS DefinitionStatus
    FROM IntakeMonthly AS m

    UNION ALL

    SELECT
        'UNBILLABLE_RATE' AS GoalKey,
        CAST('Unbillable Session Rate' AS VARCHAR(100)) AS GoalName,
        CAST(m.MonthStart AS DATE) AS [Date],
        m.Numerator,
        m.Denominator,
        CAST('PENDING_COMPANY_SCOPE_CONFIRMATION' AS VARCHAR(60)) AS DefinitionStatus
    FROM UnbillableMonthly AS m

    UNION ALL

    SELECT
        'PROSPECT_OUTREACH' AS GoalKey,
        CAST('Prospect Outreach Rate' AS VARCHAR(100)) AS GoalName,
        CAST(m.MonthStart AS DATE) AS [Date],
        m.Numerator,
        m.Denominator,
        CAST('PROVISIONAL_TASK_COMPLETION_NOT_CONTACT' AS VARCHAR(60)) AS DefinitionStatus
    FROM ProspectMonthly AS m

    UNION ALL

    SELECT
        'AUTH_UTILIZATION' AS GoalKey,
        CAST('Auth Utilization' AS VARCHAR(100)) AS GoalName,
        CAST(m.MonthStart AS DATE) AS [Date],
        m.Numerator,
        m.Denominator,
        CAST('PROVISIONAL_GROUP_HOURS_PRORATED_CONVERTED' AS VARCHAR(60)) AS DefinitionStatus
    FROM AuthMonthly AS m

    UNION ALL

    SELECT
        'SCHEDULE_FOR_TX' AS GoalKey,
        CAST('Schedule for Tx' AS VARCHAR(100)) AS GoalName,
        CAST(m.MonthStart AS DATE) AS [Date],
        m.Numerator,
        m.Denominator,
        CAST('PROVISIONAL_NEED_BT_TASK_COMPLETION' AS VARCHAR(60)) AS DefinitionStatus
    FROM ScheduleMonthly AS m
)
SELECT
    GoalKey,
    GoalName,
    CAST([Date] AS DATE) AS [Date],
    CAST([Date] AS DATE) AS MonthStart,
    Numerator,
    Denominator,
    CAST(
        CAST(Numerator AS DECIMAL(24, 8))
        / NULLIF(CAST(Denominator AS DECIMAL(24, 8)), 0)
        AS DECIMAL(19, 8)
    ) AS GoalRate,
    DefinitionStatus
FROM Combined
ORDER BY [Date], GoalKey;

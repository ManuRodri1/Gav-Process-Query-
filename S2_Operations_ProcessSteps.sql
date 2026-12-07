
WITH TaskBase AS (
    SELECT
        taskOnBehalfOfContactID,
        TaskID,
        TaskName,
        TaskTemplateName,
        TaskTemplateId,
        TaskOrganizationId,
        TaskCreationDate,
        TaskCompletedDate
    FROM STG.Task
    WHERE TaskIsDeleted = 0
        AND TaskStatus <> 'Cancelled'
),
 
/* ===============================================================
   V3 NEW STEPS -- QA PROXIES, NOT CONFIRMED BUSINESS EVENTS
   =============================================================== */
NewProspectTaskCandidates AS (
    SELECT
        t.taskOnBehalfOfContactID AS ClientID,
        t.TaskID,
        t.TaskName,
        t.TaskTemplateName,
        t.TaskCreationDate,
        t.TaskCompletedDate
    FROM TaskBase t
    WHERE LOWER(LTRIM(RTRIM(t.TaskTemplateName))) =
          'stage #1 new potential client'
      AND LOWER(LTRIM(RTRIM(t.TaskName))) LIKE '%new potential client%'
      AND t.TaskCreationDate IS NOT NULL
      AND t.taskOnBehalfOfContactID IS NOT NULL
),
NewProspectTaskCycles AS (
    SELECT
        n.*,
        LEAD(n.TaskCreationDate) OVER (
            PARTITION BY n.ClientID
            ORDER BY n.TaskCreationDate, n.TaskID
        ) AS NextProspectTaskCreatedOn
    FROM NewProspectTaskCandidates n
),
-- clientes con label "lost lead" (o variantes) ACTIVO ahora mismo
LostLeadClients AS (
    SELECT DISTINCT
        CEL.contactId AS ClientID
    FROM STG.ContactEntityLabel CEL
    INNER JOIN STG.ContactLabel CL
        ON CEL.labelId = CL.id
    WHERE CL.name LIKE '%lost lead%'
        AND CEL.labelRemovedOn IS NULL
),
 
CompleteClientProfileAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName IN (
        'Stage #1 - Potential Client (ABA)  ',
        'Stage #2 Intake Started ( ABA)'
    )
        AND TaskCreationDate IS NOT NULL
),
 
ClientReadyForIntakeAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName = 'Stage #1- Client ready for Intake ( ABA)'
        AND TaskCreationDate IS NOT NULL
),
 

/* =======================================================================
   KIDFIRST QA PATCH - PROVISIONAL STEP 1 / ELIGIBILITY -> PRE INTAKE

   Start: completion of task in Stage #1.5 Eligibility (ABA)
   End: creation of first Stage #2 Pre Intake ( ABA) for same client
        AFTER completion, but BEFORE a later Eligibility completion.

   One row per COMPLETED Eligibility task/cycle (includes still-open
   handoffs); do not limit to only already-matched handoffs. No assumed
   cutoff date or 1:1 equivalence between stages and tasks.
   This is PROVISIONAL, awaiting Eduardo/Emily's process approval.
   ======================================================================= */
EligibilityCompletedForKPI AS (
    SELECT
        t.taskOnBehalfOfContactID AS ClientID,
        t.TaskID AS EligibilityTaskID,
        t.TaskTemplateName AS EligibilityTemplateName,
        t.TaskCreationDate AS EligibilityTaskCreatedOn,
        t.TaskCompletedDate AS EligibilityCompletedOn,
        LEAD(t.TaskCompletedDate) OVER (
            PARTITION BY t.taskOnBehalfOfContactID
            ORDER BY t.TaskCompletedDate ASC, t.TaskID ASC
        ) AS NextEligibilityCompletedOn
    FROM TaskBase t
    WHERE t.TaskOrganizationId = 1223005
      AND t.TaskTemplateId = 11004
      AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) =
          'stage #1.5 eligibility (aba)'
      AND LOWER(LTRIM(RTRIM(t.TaskName))) LIKE '%verify eligibility%'
      AND t.TaskCompletedDate IS NOT NULL
      AND t.TaskCreationDate >= '20260101'
      AND t.taskOnBehalfOfContactID IS NOT NULL
),
EligibilityToPreIntakeForKPI AS (
    SELECT
        e.ClientID,
        e.EligibilityTaskID AS StartTaskID,
        e.EligibilityTemplateName AS StartEventName,
        e.EligibilityCompletedOn AS StartDateTime,
        e.EligibilityTaskCreatedOn AS StartTaskCreationDate,
        pre.TaskID AS EndTaskID,
        pre.TaskTemplateName AS EndEventName,
        pre.TaskCreationDate AS EndDateTime,
        pre.TaskCreationDate AS EndTaskCreationDate
    FROM EligibilityCompletedForKPI e
    OUTER APPLY (
        SELECT TOP (1)
            p.TaskID, p.TaskTemplateName, p.TaskCreationDate
        FROM TaskBase p
        WHERE p.taskOnBehalfOfContactID = e.ClientID
          AND p.TaskOrganizationId = 1223005
          AND p.TaskTemplateId = 11003
          AND LOWER(LTRIM(RTRIM(p.TaskTemplateName))) =
              'stage #2 pre intake ( aba)'
          AND p.TaskCreationDate >= e.EligibilityCompletedOn
          AND (
              e.NextEligibilityCompletedOn IS NULL
              OR p.TaskCreationDate < e.NextEligibilityCompletedOn
          )
        ORDER BY p.TaskCreationDate ASC, p.TaskID ASC
    ) pre
),
/* ===============================================================
   V5 DEV / PROVISIONAL: 3 missing Operations KPIs.
   01: Contact completion -> Verify Eligibility completion.
   02: Existing Eligibility -> Pre-Intake transition is REUSED by
       relabeling ProcessStepOrder 3, not duplicated.
   03: Check-in intro and confirmation created in same second for
       SAME contact, organization & template; one each only.

   These are event proxies, NOT approved business-event definitions.
   Do not activate their targets in official KPI mapping until approved.
   =============================================================== */
ProspectContactCompletedForKPI AS (
    SELECT
        t.taskOnBehalfOfContactID AS ClientID,
        t.TaskID AS ContactTaskID,
        t.TaskName AS ContactTaskName,
        t.TaskCreationDate AS ContactTaskCreatedOn,
        t.TaskCompletedDate AS ContactCompletedOn,
        LEAD(t.TaskCompletedDate) OVER (
            PARTITION BY t.taskOnBehalfOfContactID
            ORDER BY t.TaskCompletedDate, t.TaskID
        ) AS NextContactCompletedOn
    FROM TaskBase t
    WHERE t.TaskOrganizationId = 1223005
      AND t.TaskTemplateId = 22836
      AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) =
          'stage #1 new potential client'
      AND LOWER(LTRIM(RTRIM(t.TaskName))) LIKE
          '%contact the parent and welcome%'
      AND t.TaskCreationDate >= '20260101'
      AND t.TaskCompletedDate IS NOT NULL
      AND t.taskOnBehalfOfContactID IS NOT NULL
),
ContactToEligibilityForKPI AS (
    SELECT
        p.ClientID,
        p.ContactTaskID AS StartTaskID,
        p.ContactTaskName AS StartEventName,
        p.ContactCompletedOn AS StartDateTime,
        p.ContactTaskCreatedOn AS StartTaskCreationDate,
        e.EligibilityTaskID AS EndTaskID,
        e.EligibilityTemplateName AS EndEventName,
        e.EligibilityCompletedOn AS EndDateTime,
        e.EligibilityTaskCreatedOn AS EndTaskCreationDate
    FROM ProspectContactCompletedForKPI p
    OUTER APPLY (
        SELECT TOP (1)
            e.EligibilityTaskID,
            e.EligibilityTemplateName,
            e.EligibilityCompletedOn,
            e.EligibilityTaskCreatedOn
        FROM EligibilityCompletedForKPI e
        WHERE e.ClientID = p.ClientID
          AND e.EligibilityCompletedOn >= p.ContactCompletedOn
          AND (
              p.NextContactCompletedOn IS NULL
              OR e.EligibilityCompletedOn < p.NextContactCompletedOn
          )
        ORDER BY e.EligibilityCompletedOn, e.EligibilityTaskID
    ) e
),
CheckInTasksV5 AS (
    SELECT
        t.taskOnBehalfOfContactID AS ClientID,
        t.TaskId,
        t.TaskName,
        t.TaskCreationDate,
        t.TaskCompletedDate,
        DATEDIFF_BIG(SECOND, CONVERT(datetime, '20000101'),
                     t.TaskCreationDate) AS CreationSecond,
        CASE
            WHEN LOWER(LTRIM(RTRIM(t.TaskName))) LIKE
                 '1. send aba team intro%' THEN 'INTRO'
            WHEN LOWER(LTRIM(RTRIM(t.TaskName))) LIKE
                 '%confirm sessions started%' THEN 'CONFIRM'
            ELSE 'OTHER'
        END AS TaskRole
    FROM TaskBase t
    WHERE t.TaskOrganizationId = 1223005
      AND t.TaskTemplateId = 15061
      AND LOWER(LTRIM(RTRIM(t.TaskTemplateName))) =
          'scheduled start-up check in'
      AND t.TaskCreationDate >= '20260101'
      AND t.taskOnBehalfOfContactID IS NOT NULL
),
CheckInBatchesV5 AS (
    SELECT
        ClientID,
        CreationSecond,
        SUM(CASE WHEN TaskRole = 'INTRO' THEN 1 ELSE 0 END) AS IntroCount,
        SUM(CASE WHEN TaskRole = 'CONFIRM' THEN 1 ELSE 0 END) AS ConfirmCount,
        MAX(CASE WHEN TaskRole = 'INTRO' THEN TaskId END) AS StartTaskID,
        MAX(CASE WHEN TaskRole = 'INTRO' THEN TaskName END) AS StartEventName,
        MAX(CASE WHEN TaskRole = 'INTRO' THEN TaskCreationDate END) AS StartDateTime,
        MAX(CASE WHEN TaskRole = 'CONFIRM' THEN TaskId END) AS EndTaskID,
        MAX(CASE WHEN TaskRole = 'CONFIRM' THEN TaskName END) AS EndEventName,
        MAX(CASE WHEN TaskRole = 'CONFIRM' THEN TaskCreationDate END) AS EndTaskCreationDate,
        MAX(CASE WHEN TaskRole = 'CONFIRM' THEN TaskCompletedDate END) AS EndDateTime
    FROM CheckInTasksV5
    GROUP BY ClientID, CreationSecond
),
CheckInOneToOneForKPI AS (
    SELECT
        ClientID,
        StartTaskID,
        StartEventName,
        StartDateTime,
        StartDateTime AS StartTaskCreationDate,
        EndTaskID,
        EndEventName,
        EndDateTime,
        EndTaskCreationDate
    FROM CheckInBatchesV5
    WHERE IntroCount = 1 AND ConfirmCount = 1
      -- Do not turn an inconsistent completed pair into a fake open cycle.
      AND (EndDateTime IS NULL OR EndDateTime >= StartDateTime)
),
/* Stage 2 provisional END can be claimed by multiple Eligibility
   subtasks. Keep one START for each matched END; preserve unmatched
   starts separately (they remain not verified as open cycles). */
EligibilityToPreIntakeDedupV5 AS (
    SELECT *
    FROM (
        SELECT
            m.*,
            ROW_NUMBER() OVER (
                PARTITION BY m.ClientID, m.EndTaskID
                ORDER BY m.StartDateTime DESC, m.StartTaskID DESC
            ) AS MatchRank
        FROM EligibilityToPreIntakeForKPI m
        WHERE m.EndTaskID IS NOT NULL
    ) ranked
    WHERE MatchRank = 1
),
IntakeCycleStart AS (
    SELECT
        AllIntakeClients.ClientID,
        COALESCE(CRFI.TaskCreationDate, CCP.TaskCreationDate) AS IntakeCycleStartDate
    FROM (
        SELECT ClientID FROM ClientReadyForIntakeAll WHERE rn = 1
        UNION
        SELECT ClientID FROM CompleteClientProfileAll WHERE rn = 1
    ) AllIntakeClients
    LEFT JOIN ClientReadyForIntakeAll CRFI
        ON AllIntakeClients.ClientID = CRFI.ClientID
        AND CRFI.rn = 1
    LEFT JOIN CompleteClientProfileAll CCP
        ON AllIntakeClients.ClientID = CCP.ClientID
        AND CCP.rn = 1
),
 
RequestInitialAuthorizationAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName = 'Stage #3.5 Request Initial Authorization'
        AND TaskCreationDate IS NOT NULL
),
 
AssignBCBAAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName = 'Stage #3 Assign BCBA (ABA)'
        AND TaskCreationDate IS NOT NULL
),
 
ReadyForInitialAssessmentAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName IN (
        'Stage #4 Ready for Initial Assessment',
        'Stage #4 Initial Assessment request (ABA)  '
    )
        AND TaskCreationDate IS NOT NULL
),
 
/* V4.1: For Step 10 only, distinguish actual Stage 4 readiness from
   the older authorization-follow-up subtask in the same template. */
ReadyForIAHandoffAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID, TaskName, TaskTemplateName,
        TaskCreationDate, TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCompletedDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE LOWER(LTRIM(RTRIM(TaskTemplateName))) =
          'stage #4 ready for initial assessment'
      AND LOWER(LTRIM(RTRIM(TaskName))) IN (
          'client ready for initial assessment',
          'ready for initial assessment'
      )
      AND TaskCreationDate IS NOT NULL
      AND TaskCompletedDate IS NOT NULL
),

ServiceAuthorizationAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName = 'Stage #6 Service Authorization (ABA)'
        AND TaskCreationDate IS NOT NULL
),
 
ConductAssessmentAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskName,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName = 'Stage #4.5 Initial Assessment in Progress'
        AND TaskName LIKE '1. Conduct assessment%'
        AND TaskCreationDate IS NOT NULL
),
 
ScheduleForTreatmentAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID,
        TaskTemplateName,
        TaskCreationDate,
        TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE TaskTemplateName = 'Schedule for Treatment (ABA Coordination)'
        AND TaskCreationDate IS NOT NULL
),
 

StartOfCheckIn AS (
    SELECT
        SFT.ClientID,

        SOC.TaskID AS EndTaskID,
        SOC.TaskName AS EndEventName,
        SOC.TaskCreationDate AS EndDateTime,
        SOC.TaskCompletedDate AS TaskCompletedDate,

        1 AS rn

    FROM ScheduleForTreatmentAll SFT

    OUTER APPLY (
        SELECT TOP (1)
            T.TaskID,
            T.TaskName,
            T.TaskCreationDate,
            T.TaskCompletedDate

        FROM TaskBase T

        WHERE T.taskOnBehalfOfContactID = SFT.ClientID

          AND T.TaskTemplateName =
              'Scheduled Start-Up Check In'

          AND T.TaskName LIKE
              '1. Send ABA Team Intro%'

          AND T.TaskCreationDate >=
              SFT.TaskCompletedDate

        ORDER BY
            T.TaskCreationDate ASC,
            T.TaskID ASC
    ) SOC

    WHERE SFT.rn = 1
      AND SFT.TaskCompletedDate IS NOT NULL
),


/* New Stage 5 and Stage 6.5 event candidates.
   NOTE: multiple subtasks per client may exist; selected latest candidate
   is intentionally a QA proxy, not proof of a completed stage. */
Stage5ReviewAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID, TaskName, TaskTemplateName,
        TaskCreationDate, TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE LOWER(LTRIM(RTRIM(TaskTemplateName))) = 'stage #5 ia under review'
      AND LOWER(LTRIM(RTRIM(TaskName))) =
          '1. review & finalize treatment plan'
      AND TaskCreationDate IS NOT NULL
),
Stage65IntroAll AS (
    SELECT
        taskOnBehalfOfContactID AS ClientID,
        TaskID, TaskName, TaskTemplateName,
        TaskCreationDate, TaskCompletedDate,
        ROW_NUMBER() OVER (
            PARTITION BY taskOnBehalfOfContactID
            ORDER BY TaskCreationDate DESC, TaskID DESC
        ) AS rn
    FROM TaskBase
    WHERE LOWER(LTRIM(RTRIM(TaskTemplateName))) = 'stage #6.5 - intro client coordinator'
      AND TaskCreationDate IS NOT NULL
),

ProcessStepsRaw AS (

    -- STAGE 1: New Prospect Outreach (recorded task completion proxy)
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Intake' AS Department,
        1 AS ProcessStepOrder,
        'New Prospect Outreach' AS ProcessStep,
        N.TaskID AS StartTaskID,
        N.TaskName AS StartEventName,
        N.TaskCreationDate AS StartDateTime,
        N.TaskID AS EndTaskID,
        N.TaskName AS EndEventName,
        N.TaskCompletedDate AS EndDateTime,
        N.TaskCreationDate AS StartTaskCreationDate,
        N.TaskCreationDate AS EndTaskCreationDate
    FROM NewProspectTaskCycles N
    INNER JOIN STG.Client C ON C.ClientID = N.ClientID

    UNION ALL

    -- V5 DEV STEP 2: Contact complete -> Eligibility Verify complete
    -- No unmatched contact rows are treated as SLA breaches: the
    -- pipeline may have switched workflows after 2026-11-04.
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Intake' AS Department,
        2 AS ProcessStepOrder,
        'Assign 1.5 Eligibility & Run' AS ProcessStep,
        M.StartTaskID,
        M.StartEventName,
        M.StartDateTime,
        M.EndTaskID,
        M.EndEventName,
        M.EndDateTime,
        M.StartTaskCreationDate,
        M.EndTaskCreationDate
    FROM ContactToEligibilityForKPI M
    INNER JOIN STG.Client C ON C.ClientID = M.ClientID
    WHERE M.EndTaskID IS NOT NULL -- confirmed chronological pair only

    UNION ALL

    -- STAGE 3 - INTAKE | Eligibility completion -> Pre Intake creation
    -- One row per completed Eligibility cycle, including still-open handoffs.
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Intake' AS Department,
        3 AS ProcessStepOrder,
        'Parent Next Steps Call / Assign Stage 2 Pre-Intake' AS ProcessStep,
        M.StartTaskID,
        M.StartEventName,
        M.StartDateTime,
        M.EndTaskID,
        M.EndEventName,
        M.EndDateTime,
        M.StartTaskCreationDate,
        M.EndTaskCreationDate
    FROM EligibilityToPreIntakeDedupV5 M
    INNER JOIN STG.Client C ON C.ClientID = M.ClientID

    UNION ALL

    -- STEP 2 - INTAKE
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Intake' AS Department,
        4 AS ProcessStepOrder,
        'Intake Started (Packet and Profile Completed)' AS ProcessStep,
        CCP.TaskID AS StartTaskID,
        CCP.TaskTemplateName AS StartEventName,
        CCP.TaskCreationDate AS StartDateTime,
        CCP.TaskID AS EndTaskID,
        CCP.TaskTemplateName AS EndEventName,
        CCP.TaskCompletedDate AS EndDateTime,
        CCP.TaskCreationDate AS StartTaskCreationDate,
        CCP.TaskCreationDate AS EndTaskCreationDate
    FROM CompleteClientProfileAll CCP
    INNER JOIN STG.Client C
        ON CCP.ClientID = C.ClientID
    WHERE CCP.rn = 1
 
    UNION ALL

    -- STEP 3 - INTAKE
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Intake' AS Department,
        5 AS ProcessStepOrder,
        'Coordinate BCBA Assignment and Notify the Family' AS ProcessStep,
        ABCBA.TaskID AS StartTaskID,
        ABCBA.TaskTemplateName AS StartEventName,
        ABCBA.TaskCreationDate AS StartDateTime,
        ABCBA.TaskID AS EndTaskID,
        ABCBA.TaskTemplateName AS EndEventName,
        ABCBA.TaskCompletedDate AS EndDateTime,
        ABCBA.TaskCreationDate AS StartTaskCreationDate,
        ABCBA.TaskCreationDate AS EndTaskCreationDate
    FROM AssignBCBAAll ABCBA
    INNER JOIN STG.Client C
        ON ABCBA.ClientID = C.ClientID
    WHERE ABCBA.rn = 1
 
    UNION ALL

    -- STEP 4 - INTAKE
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Intake' AS Department,
        6 AS ProcessStepOrder,
        'Assign/Request Initial Authorization' AS ProcessStep,
        ABCBA.TaskID AS StartTaskID,
        ABCBA.TaskTemplateName AS StartEventName,
        ABCBA.TaskCompletedDate AS StartDateTime,
        RIA.TaskID AS EndTaskID,
        RIA.TaskTemplateName AS EndEventName,
        RIA.TaskCreationDate AS EndDateTime,
        ABCBA.TaskCreationDate AS StartTaskCreationDate,
        RIA.TaskCreationDate AS EndTaskCreationDate
    FROM AssignBCBAAll ABCBA
    LEFT JOIN RequestInitialAuthorizationAll RIA
        ON ABCBA.ClientID = RIA.ClientID
        AND RIA.rn = 1
    INNER JOIN STG.Client C
        ON ABCBA.ClientID = C.ClientID
    WHERE ABCBA.rn = 1
        AND ABCBA.TaskCompletedDate IS NOT NULL
 
    UNION ALL

    -- STEP 5 - AUTH
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Auth' AS Department,
        7 AS ProcessStepOrder,
        'Complete Initial Authorization' AS ProcessStep,
        RIA.TaskID AS StartTaskID,
        RIA.TaskTemplateName AS StartEventName,
        RIA.TaskCreationDate AS StartDateTime,
        RIA.TaskID AS EndTaskID,
        RIA.TaskTemplateName AS EndEventName,
        RIA.TaskCompletedDate AS EndDateTime,
        RIA.TaskCreationDate AS StartTaskCreationDate,
        RIA.TaskCreationDate AS EndTaskCreationDate
    FROM RequestInitialAuthorizationAll RIA
    INNER JOIN STG.Client C
        ON RIA.ClientID = C.ClientID
    WHERE RIA.rn = 1
 
    UNION ALL

    -- STEP 6 - AUTH
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Auth' AS Department,
        8 AS ProcessStepOrder,
        'Assign Client Ready for Initial Assessment Task' AS ProcessStep,
        RIA.TaskID AS StartTaskID,
        RIA.TaskTemplateName AS StartEventName,
        RIA.TaskCompletedDate AS StartDateTime,
        RFIA.TaskID AS EndTaskID,
        RFIA.TaskTemplateName AS EndEventName,
        RFIA.TaskCreationDate AS EndDateTime,
        RIA.TaskCreationDate AS StartTaskCreationDate,
        RFIA.TaskCreationDate AS EndTaskCreationDate
    FROM RequestInitialAuthorizationAll RIA
    LEFT JOIN ReadyForInitialAssessmentAll RFIA
        ON RIA.ClientID = RFIA.ClientID
        AND RFIA.rn = 1
    INNER JOIN STG.Client C
        ON RIA.ClientID = C.ClientID
    WHERE RIA.rn = 1
        AND RIA.TaskCompletedDate IS NOT NULL
 
    UNION ALL

    -- STEP 7 - INTAKE & CLINICAL
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Intake' AS Department,
        9 AS ProcessStepOrder,
        'Ready for IA (Notify the Family)' AS ProcessStep,
        RFIA.TaskID AS StartTaskID,
        RFIA.TaskTemplateName AS StartEventName,
        RFIA.TaskCreationDate AS StartDateTime,
        RFIA.TaskID AS EndTaskID,
        RFIA.TaskTemplateName AS EndEventName,
        RFIA.TaskCompletedDate AS EndDateTime,
        RFIA.TaskCreationDate AS StartTaskCreationDate,
        RFIA.TaskCreationDate AS EndTaskCreationDate
    FROM ReadyForInitialAssessmentAll RFIA
    INNER JOIN STG.Client C
        ON RFIA.ClientID = C.ClientID
    WHERE RFIA.rn = 1
 
    UNION ALL

    -- V4.1 STEP 10 - INTAKE | Stage 4 readiness specifically completed
    -- rather than 1.Request/Follow up on Authorization -> Stage 4.5
    SELECT
        C.ClientID, C.ClientFullName,
        'Intake' AS Department, 10 AS ProcessStepOrder,
        'Assign Stage 4.5 to Clinical' AS ProcessStep,
        RFIA.TaskID AS StartTaskID,
        RFIA.TaskTemplateName AS StartEventName,
        RFIA.TaskCompletedDate AS StartDateTime,
        CA.TaskID AS EndTaskID,
        CA.TaskTemplateName AS EndEventName,
        CA.TaskCreationDate AS EndDateTime,
        RFIA.TaskCreationDate AS StartTaskCreationDate,
        CA.TaskCreationDate AS EndTaskCreationDate
    FROM ReadyForIAHandoffAll RFIA
    LEFT JOIN ConductAssessmentAll CA
      ON CA.ClientID = RFIA.ClientID
     AND CA.rn = 1
     AND CA.TaskCreationDate >= RFIA.TaskCompletedDate
    INNER JOIN STG.Client C ON C.ClientID = RFIA.ClientID
    WHERE RFIA.rn = 1 AND RFIA.TaskCompletedDate IS NOT NULL

    UNION ALL

    -- STEP 8 - CLINICAL
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Clinical' AS Department,
        11 AS ProcessStepOrder,
        'Perform and Review Initial Assessment' AS ProcessStep,
        CA.TaskID AS StartTaskID,
        CA.TaskName AS StartEventName,
        CA.TaskCreationDate AS StartDateTime,
        CA.TaskID AS EndTaskID,
        CA.TaskName AS EndEventName,
        CA.TaskCompletedDate AS EndDateTime,
        CA.TaskCreationDate AS StartTaskCreationDate,
        CA.TaskCreationDate AS EndTaskCreationDate
    FROM ConductAssessmentAll CA
    INNER JOIN STG.Client C
        ON CA.ClientID = C.ClientID
    WHERE CA.rn = 1

 
    UNION ALL

    -- V4 STEP 12 - CLINICAL | Assessment task completed -> Stage 5 created
    SELECT
        C.ClientID, C.ClientFullName,
        'Clinical' AS Department, 12 AS ProcessStepOrder,
        'Assign Stage 5 to Clinical - IA Under Review' AS ProcessStep,
        CA.TaskID AS StartTaskID,
        CA.TaskName AS StartEventName,
        CA.TaskCompletedDate AS StartDateTime,
        ST5.TaskID AS EndTaskID,
        ST5.TaskTemplateName AS EndEventName,
        ST5.TaskCreationDate AS EndDateTime,
        CA.TaskCreationDate AS StartTaskCreationDate,
        ST5.TaskCreationDate AS EndTaskCreationDate
    FROM ConductAssessmentAll CA
    LEFT JOIN Stage5ReviewAll ST5
      ON ST5.ClientID = CA.ClientID
     AND ST5.rn = 1
     AND ST5.TaskCreationDate >= CA.TaskCompletedDate
    INNER JOIN STG.Client C ON C.ClientID = CA.ClientID
    WHERE CA.rn = 1 AND CA.TaskCompletedDate IS NOT NULL

    UNION ALL

    -- V4.1 STEP 13 - CLINICAL | new Stage 5 review begins ->
    -- completed review AND handoff to Stage 6 creation. QA proxy.
    SELECT
        C.ClientID, C.ClientFullName,
        'Clinical' AS Department, 13 AS ProcessStepOrder,
        'Review/Edit IA and Assign Stage 6 to Auth' AS ProcessStep,
        ST5.TaskID AS StartTaskID,
        ST5.TaskName AS StartEventName,
        ST5.TaskCreationDate AS StartDateTime,
        SA.TaskID AS EndTaskID,
        SA.TaskTemplateName AS EndEventName,
        SA.TaskCreationDate AS EndDateTime,
        ST5.TaskCreationDate AS StartTaskCreationDate,
        SA.TaskCreationDate AS EndTaskCreationDate
    FROM Stage5ReviewAll ST5
    LEFT JOIN ServiceAuthorizationAll SA
        ON SA.ClientID = ST5.ClientID
       AND SA.rn = 1
       AND ST5.TaskCompletedDate IS NOT NULL
       AND SA.TaskCreationDate >= ST5.TaskCompletedDate
    INNER JOIN STG.Client C ON C.ClientID = ST5.ClientID
    WHERE ST5.rn = 1

    UNION ALL

    -- STEP 9 - AUTH
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Auth' AS Department,
        14 AS ProcessStepOrder,
        'Complete Service Authorization' AS ProcessStep,
        SA.TaskID AS StartTaskID,
        SA.TaskTemplateName AS StartEventName,
        SA.TaskCreationDate AS StartDateTime,
        SA.TaskID AS EndTaskID,
        SA.TaskTemplateName AS EndEventName,
        SA.TaskCompletedDate AS EndDateTime,
        SA.TaskCreationDate AS StartTaskCreationDate,
        SA.TaskCreationDate AS EndTaskCreationDate
    FROM ServiceAuthorizationAll SA
    INNER JOIN STG.Client C
        ON SA.ClientID = C.ClientID
    WHERE SA.rn = 1
 
    UNION ALL

    -- V4 STEP 15 - AUTH | Stage 6 completed -> Stage 6.5 created
    SELECT
        C.ClientID, C.ClientFullName,
        'Auth' AS Department, 15 AS ProcessStepOrder,
        'Assign Stage 6.5 to Intake' AS ProcessStep,
        SA.TaskID AS StartTaskID,
        SA.TaskTemplateName AS StartEventName,
        SA.TaskCompletedDate AS StartDateTime,
        ST65.TaskID AS EndTaskID,
        ST65.TaskTemplateName AS EndEventName,
        ST65.TaskCreationDate AS EndDateTime,
        SA.TaskCreationDate AS StartTaskCreationDate,
        ST65.TaskCreationDate AS EndTaskCreationDate
    FROM ServiceAuthorizationAll SA
    LEFT JOIN Stage65IntroAll ST65
      ON ST65.ClientID = SA.ClientID
     AND ST65.rn = 1
     AND ST65.TaskCreationDate >= SA.TaskCompletedDate
    INNER JOIN STG.Client C ON C.ClientID = SA.ClientID
    WHERE SA.rn = 1 AND SA.TaskCompletedDate IS NOT NULL

    UNION ALL

    -- V4.1 STEP 16 | Stage 6.5 created -> both Coordinator Intro
    -- completed AND Schedule-for-Treatment task created. QA proxy:
    -- Coordinator Intro completion is NOT proven equivalent to parent email.
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Auth' AS Department,
        16 AS ProcessStepOrder,
        'Assign/Request Schedule for Treatment' AS ProcessStep,
        ST65.TaskID AS StartTaskID,
        ST65.TaskTemplateName AS StartEventName,
        ST65.TaskCreationDate AS StartDateTime,
        CASE
            WHEN ST65.TaskCompletedDate IS NOT NULL
             AND SFT.TaskCreationDate >= ST65.TaskCreationDate
            THEN CASE WHEN ST65.TaskCompletedDate >= SFT.TaskCreationDate
                      THEN ST65.TaskID ELSE SFT.TaskID END
        END AS EndTaskID,
        CASE
            WHEN ST65.TaskCompletedDate IS NOT NULL
             AND SFT.TaskCreationDate >= ST65.TaskCreationDate
            THEN CASE WHEN ST65.TaskCompletedDate >= SFT.TaskCreationDate
                      THEN ST65.TaskName ELSE SFT.TaskTemplateName END
        END AS EndEventName,
        CASE
            WHEN ST65.TaskCompletedDate IS NOT NULL
             AND SFT.TaskCreationDate >= ST65.TaskCreationDate
            THEN CASE WHEN ST65.TaskCompletedDate >= SFT.TaskCreationDate
                      THEN ST65.TaskCompletedDate ELSE SFT.TaskCreationDate END
        END AS EndDateTime,
        ST65.TaskCreationDate AS StartTaskCreationDate,
        CASE
            WHEN ST65.TaskCompletedDate IS NOT NULL
             AND SFT.TaskCreationDate >= ST65.TaskCreationDate
            THEN CASE WHEN ST65.TaskCompletedDate >= SFT.TaskCreationDate
                      THEN ST65.TaskCreationDate ELSE SFT.TaskCreationDate END
        END AS EndTaskCreationDate
    FROM Stage65IntroAll ST65
    LEFT JOIN ScheduleForTreatmentAll SFT
        ON ST65.ClientID = SFT.ClientID
       AND SFT.rn = 1
       AND SFT.TaskCreationDate >= ST65.TaskCreationDate
    INNER JOIN STG.Client C ON ST65.ClientID = C.ClientID
    WHERE ST65.rn = 1

    UNION ALL

    -- STEP 11 - SCHEDULING & INTAKE
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Scheduling & Intake' AS Department,
        17 AS ProcessStepOrder,
        'Schedule for Treatment' AS ProcessStep,
        SFT.TaskID AS StartTaskID,
        SFT.TaskTemplateName AS StartEventName,
        SFT.TaskCreationDate AS StartDateTime,
        SFT.TaskID AS EndTaskID,
        SFT.TaskTemplateName AS EndEventName,
        SFT.TaskCompletedDate AS EndDateTime,
        SFT.TaskCreationDate AS StartTaskCreationDate,
        SFT.TaskCreationDate AS EndTaskCreationDate
    FROM ScheduleForTreatmentAll SFT
    INNER JOIN STG.Client C
        ON SFT.ClientID = C.ClientID
    WHERE SFT.rn = 1
 
    UNION ALL

    -- STEP 12 - SCHEDULING
    SELECT
        C.ClientID,
        C.ClientFullName,
        'Scheduling' AS Department,
        18 AS ProcessStepOrder,
        'Assign/Request Startup Check-in' AS ProcessStep,
        SFT.TaskID AS StartTaskID,
        SFT.TaskTemplateName AS StartEventName,
        SFT.TaskCompletedDate AS StartDateTime,
        SOC.EndTaskID,
        SOC.EndEventName,
        SOC.EndDateTime,
        SFT.TaskCreationDate AS StartTaskCreationDate,
        SOC.EndDateTime AS EndTaskCreationDate
    FROM ScheduleForTreatmentAll SFT
    LEFT JOIN StartOfCheckIn SOC
        ON SFT.ClientID = SOC.ClientID
        AND SOC.rn = 1
    INNER JOIN STG.Client C
        ON SFT.ClientID = C.ClientID
    WHERE SFT.rn = 1
        AND SFT.TaskCompletedDate IS NOT NULL

    UNION ALL

    -- V5 DEV STEP 19: assigned check-in -> completed confirmation
    -- Both tasks originate in the same contact/second/template batch.
    -- TaskCreationDate is a proxy for assignment; completion of a
    -- confirmation task is a proxy for check-in completion.
    SELECT
        C.ClientID,
        C.ClientFullName,
        'ClientCareCoord' AS Department,
        19 AS ProcessStepOrder,
        'Complete Scheduled Start-up Check-in' AS ProcessStep,
        B.StartTaskID,
        B.StartEventName,
        B.StartDateTime,
        CASE WHEN B.EndDateTime IS NOT NULL THEN B.EndTaskID ELSE NULL END,
        CASE WHEN B.EndDateTime IS NOT NULL THEN B.EndEventName ELSE NULL END,
        B.EndDateTime,
        B.StartTaskCreationDate,
        B.EndTaskCreationDate
    FROM CheckInOneToOneForKPI B
    INNER JOIN STG.Client C ON C.ClientID = B.ClientID

),

ProcessStepsCycleChecked AS (
    SELECT
        PSR.ClientID,
        PSR.ClientFullName,
        PSR.Department,
        PSR.ProcessStepOrder,
        PSR.ProcessStep,
        PSR.StartTaskID,
        PSR.StartEventName,
        PSR.StartDateTime,
        CASE
            WHEN PSR.ProcessStepOrder IN (1, 2, 3, 10, 12, 13, 15, 19) THEN PSR.EndTaskID
            WHEN ICS.IntakeCycleStartDate IS NOT NULL
                AND PSR.EndTaskCreationDate IS NOT NULL
                AND PSR.EndTaskCreationDate < ICS.IntakeCycleStartDate
            THEN NULL
            ELSE PSR.EndTaskID
        END AS EndTaskID,
        CASE
            WHEN PSR.ProcessStepOrder IN (1, 2, 3, 10, 12, 13, 15, 19) THEN PSR.EndEventName
            WHEN ICS.IntakeCycleStartDate IS NOT NULL
                AND PSR.EndTaskCreationDate IS NOT NULL
                AND PSR.EndTaskCreationDate < ICS.IntakeCycleStartDate
            THEN NULL
            ELSE PSR.EndEventName
        END AS EndEventName,
        CASE
            WHEN PSR.ProcessStepOrder IN (1, 2, 3, 10, 12, 13, 15, 19) THEN PSR.EndDateTime
            WHEN ICS.IntakeCycleStartDate IS NOT NULL
                AND PSR.EndTaskCreationDate IS NOT NULL
                AND PSR.EndTaskCreationDate < ICS.IntakeCycleStartDate
            THEN NULL
            ELSE PSR.EndDateTime
        END AS EndDateTime,
        CASE WHEN PSR.ProcessStepOrder IN (1, 2, 3, 10, 12, 13, 15, 19)
             THEN PSR.StartDateTime
             ELSE ICS.IntakeCycleStartDate
        END AS IntakeCycleStartDate
    FROM ProcessStepsRaw PSR
    LEFT JOIN IntakeCycleStart ICS
        ON PSR.ClientID = ICS.ClientID
    WHERE PSR.ProcessStepOrder IN (1, 2, 3, 10, 12, 13, 15, 19)
        OR ICS.IntakeCycleStartDate IS NULL
        OR PSR.StartTaskCreationDate >= ICS.IntakeCycleStartDate
),
 
ProcessStepsWithDuration AS (
    SELECT
        *,
        CASE
            WHEN EndDateTime IS NULL THEN NULL
            ELSE DATEDIFF(MINUTE, StartDateTime, EndDateTime)
        END AS RawDurationMinutes
    FROM ProcessStepsCycleChecked
)
 
SELECT
    PSWD.ClientID,
    PSWD.ClientFullName,
    PSWD.IntakeCycleStartDate,
    Department,
    ProcessStepOrder,
    ProcessStep,
    CASE
        WHEN ProcessStep = 'New Prospect Outreach'
            THEN 'CE'
        WHEN ProcessStep = 'Assign 1.5 Eligibility & Run'
            THEN 'Ownership'
        WHEN ProcessStep = 'Parent Next Steps Call / Assign Stage 2 Pre-Intake'
            THEN 'CE' 
        WHEN ProcessStep = 'Intake Started (Packet and Profile Completed)'
            THEN 'Ownership'
        WHEN ProcessStep = 'Assign/Request Initial Authorization'
            THEN 'Ownership'
        WHEN ProcessStep = 'Coordinate BCBA Assignment and Notify the Family'
            THEN 'CE'
        WHEN ProcessStep = 'Ready for IA (Notify the Family)'
            THEN 'CE'
        WHEN ProcessStep = 'Complete Initial Authorization'
            THEN 'Growth'
        WHEN ProcessStep = 'Assign Client Ready for Initial Assessment Task'
            THEN 'Ownership'
        WHEN ProcessStep = 'Complete Service Authorization'
            THEN 'Growth'
        WHEN ProcessStep = 'Assign/Request Schedule for Treatment'
            THEN 'Ownership'
        WHEN ProcessStep = 'Perform and Review Initial Assessment'
            THEN 'CE'
        WHEN ProcessStep = 'Schedule for Treatment'
            THEN 'Growth'
        WHEN ProcessStep = 'Assign/Request Startup Check-in'
            THEN 'Ownership'
        WHEN ProcessStep = 'Complete Scheduled Start-up Check-in'
            THEN 'Ownership' 
        WHEN ProcessStep = 'Assign Stage 4.5 to Clinical'
            THEN 'Ownership'
        WHEN ProcessStep = 'Assign Stage 5 to Clinical - IA Under Review'
            THEN 'Ownership'
        WHEN ProcessStep = 'Review/Edit IA and Assign Stage 6 to Auth'
            THEN 'Ownership'
        WHEN ProcessStep = 'Assign Stage 6.5 to Intake'
            THEN 'Ownership'
        ELSE NULL
    END AS Principle,
    StartTaskID,
    StartEventName,
    StartDateTime,
    EndTaskID,
    EndEventName,
    EndDateTime,
 
    CASE
        WHEN RawDurationMinutes IS NULL THEN NULL
        WHEN RawDurationMinutes < 0 AND ProcessStepOrder IN (2, 3, 10, 11, 12, 13, 15, 16, 19) THEN NULL
        WHEN RawDurationMinutes < 0 AND RawDurationMinutes >= -1440 THEN 0
        ELSE RawDurationMinutes
    END / 60.0 AS DurationHours,
 
    CASE
        WHEN RawDurationMinutes IS NULL THEN NULL
        WHEN RawDurationMinutes < 0 AND ProcessStepOrder IN (2, 3, 10, 11, 12, 13, 15, 16, 19) THEN NULL
        WHEN RawDurationMinutes < 0 AND RawDurationMinutes >= -1440 THEN 0
        ELSE RawDurationMinutes
    END / 1440.0 AS DurationDays,
 
    CASE
        WHEN RawDurationMinutes IS NULL THEN NULL
        WHEN RawDurationMinutes < 0 AND ProcessStepOrder IN (2, 3, 10, 11, 12, 13, 15, 16, 19) THEN 0
        WHEN RawDurationMinutes >= -1440 THEN 1
        ELSE 0
    END AS ValidDuration,
 
    CASE
        WHEN EndDateTime IS NULL
        THEN DATEDIFF(
            MINUTE,
            StartDateTime,
            GETDATE()
        ) / 60.0
        ELSE NULL
    END AS OpenHours,
    CASE
        WHEN EndDateTime IS NULL
        THEN DATEDIFF(
            MINUTE,
            StartDateTime,
            GETDATE()
        ) / 1440.0
        ELSE NULL
    END AS OpenDays,
    CASE
        WHEN EndDateTime IS NOT NULL THEN 'Completed'
        ELSE 'Open'
    END AS ProcessStatus,
    CASE
        WHEN Department = 'Intake' THEN 1
        WHEN Department = 'Intake & Clinical' THEN 2
        WHEN Department = 'Auth' THEN 3
        WHEN Department = 'Clinical' THEN 4
        WHEN Department = 'Scheduling & Intake' THEN 5
        WHEN Department = 'Scheduling' THEN 6
        WHEN Department = 'ClientCareCoord' THEN 7
        ELSE 99
    END AS DepartmentSort
FROM ProcessStepsWithDuration PSWD
LEFT JOIN LostLeadClients LLC
    ON PSWD.ClientID = LLC.ClientID
WHERE LLC.ClientID IS NULL;

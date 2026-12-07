* GAV Clinical Outcome Goals V3 DEV | kfanalytics | SELECT only
   Contract recovered from OutcomeGoalDetail - OPS and OutcomeGoal - OPS in
   Texto pegado(20261123-211319).txt (prototype export; verify against live model).
   2026 scope matches Operations. All 5 branches provisional; no Quality signoff.
   IA: assessment closure -> next Stage 6 creation before next IA; exact 14-day timestamp.
   BCBA: observed employee provider-month, BCBA credential token, converted events,
     event minutes not yet reconciled with RealHours/SchedulingBCBA; current month pending.
   Re-staffing: distinct tasks, not verified distinct staffing episodes/outcomes.
   Auth Integrity: Stage 2 task closed by TaskDueDate, NOT verified submission.
     Due-date cohort; include overdue open tasks; exclude inverted due/closure timestamps.
     Future due dates pending even if already closed; missing due dates outside cohort.
     No PayorAuthorization temporal join; no cross-server dependencies.
   Referral: prospect entry (11003/22836 + potential client template wording) ->
     first observed converted 97153. One client per cohort; prior service excluded.
     As-of cumulative conversion, not verified referral receipt; no 90-day target.
     Cohort month is entry month; new starts update older cohorts at refresh.
     Treatment end timestamp is date-only (midnight); same-day treated as eligible.
     SourceRows for referral = all qualifying prospect tasks observed for the client.
     STG.TimeBilling returned no matches in prior QA; NOT used pending reconciliation.
   Each goal uses its own natural grain. ContactId is provider ID for PROVIDER_MONTH only.
   No writes; use same refresh cutoff for detail and results. Do not combine unrelated goal ratios.
*/
DECLARE @OrgId bigint=1223005;
DECLARE @FromDate date='20260101', @ToDateExclusive date='20270101';
DECLARE @AsOf datetime2(3)=SYSDATETIME();
DECLARE @AsOfDate date=CONVERT(date,@AsOf);
DECLARE @BCBAHours decimal(12,2)=118.25;
;WITH
ClientKeys AS (
 SELECT DISTINCT ClientId FROM STG.Client WHERE ClientOrganizationId=@OrgId AND ClientId>0
),
T AS (
 SELECT t.TaskId,t.TaskTemplateId,t.TaskOnBehalfOfContactId AS ContactId,
 LTRIM(RTRIM(t.TaskTemplateName)) AS TemplateName,LTRIM(RTRIM(t.TaskName)) AS TaskName,
 t.TaskCreationDate,t.TaskCompletedDate,t.TaskDueDate
 FROM STG.Task t JOIN ClientKeys c ON c.ClientId=t.TaskOnBehalfOfContactId
 WHERE t.TaskOrganizationId=@OrgId AND t.TaskIsDeleted=0
 AND (t.TaskStatus IS NULL OR t.TaskStatus<>'Cancelled')
 AND t.TaskCreationDate<=@AsOf AND t.TaskId>0
),
IA AS (
 SELECT TaskId,ContactId,TaskCompletedDate AS IAAt,
 LEAD(TaskCompletedDate) OVER(PARTITION BY ContactId ORDER BY TaskCompletedDate,TaskId) AS NextIAAt
 FROM T WHERE TemplateName='Stage #4.5 Initial Assessment in Progress'
 AND TaskName='1. Conduct Assessment' AND TaskCompletedDate<=@AsOf
),
IAMatched AS (
 SELECT i.*,s.Stage6TaskId,s.Stage6At
 FROM IA i OUTER APPLY (
 SELECT TOP (1) t.TaskId AS Stage6TaskId,t.TaskCreationDate AS Stage6At
 FROM T t WHERE t.ContactId=i.ContactId AND t.TemplateName='Stage #6 Service Authorization (ABA)'
 AND t.TaskCreationDate>=i.IAAt AND (i.NextIAAt IS NULL OR t.TaskCreationDate<i.NextIAAt)
 ORDER BY t.TaskCreationDate,t.TaskId
 ) s WHERE i.IAAt>=@FromDate AND i.IAAt<@ToDateExclusive
),
IAFlags AS (
 SELECT *,CASE WHEN Stage6At IS NOT NULL OR @AsOf>DATEADD(day,14,IAAt) THEN 1 ELSE 0 END AS Den,
 CASE WHEN Stage6At<=DATEADD(day,14,IAAt) THEN 1 ELSE 0 END AS Num
 FROM IAMatched
),
ProviderDim AS (
 SELECT ProviderId,MAX(NULLIF(LTRIM(RTRIM(ProviderCredentials)),'')) AS Credentials,
 MAX(NULLIF(LTRIM(RTRIM(ProviderEmployeeType)),'')) AS EmployeeType,
 COUNT_BIG(*) AS DimRows
 FROM STG.Provider WHERE ProviderOrganizationId=@OrgId AND ProviderId>0 GROUP BY ProviderId
),
BCBAProviders AS (
 SELECT ProviderId FROM ProviderDim WHERE DimRows=1 AND EmployeeType='employee'
 AND ','+REPLACE(UPPER(Credentials),' ','')+',' LIKE '%,BCBA,%'
),
Codes AS (
 SELECT DISTINCT ServiceCodeId,LTRIM(RTRIM(ServiceCode)) AS Code FROM STG.ServiceCode
 WHERE LTRIM(RTRIM(ServiceCode)) IN ('97151','97155','97156','H0032')
),
BCBAEvents AS (
 SELECT s.SchedulingPrincipal1Id AS ProviderId,s.SchedulingEventId,
 TRY_CONVERT(date,s.SchedulingDate) AS ServiceDate,c.Code,
 MAX(TRY_CONVERT(decimal(19,4),s.SchedulingEventMins)) AS Minutes
 FROM STG.Scheduling s JOIN Codes c ON c.ServiceCodeId=s.BillingCode
 JOIN BCBAProviders p ON p.ProviderId=s.SchedulingPrincipal1Id
 WHERE s.SchedulingOrganizationId=@OrgId AND s.SchedulingDeleted=0 AND s.SchedulingCancelled=0
 AND s.SchedulingConvertedToTimesheet=1 AND s.SchedulingEventId IS NOT NULL
 AND TRY_CONVERT(date,s.SchedulingDate)>=@FromDate AND TRY_CONVERT(date,s.SchedulingDate)<@ToDateExclusive
 AND TRY_CONVERT(date,s.SchedulingDate)<=@AsOfDate
 GROUP BY s.SchedulingPrincipal1Id,s.SchedulingEventId,TRY_CONVERT(date,s.SchedulingDate),c.Code
),
BCBAMonth AS (
 SELECT ProviderId,DATEFROMPARTS(YEAR(ServiceDate),MONTH(ServiceDate),1) AS MonthStart,
 SUM(CASE WHEN Minutes>0 THEN Minutes ELSE 0 END)/60.0 AS Hours,
 COUNT_BIG(*) AS EventCount,SUM(CASE WHEN Minutes IS NULL OR Minutes<=0 THEN 1 ELSE 0 END) AS InvalidEvents
 FROM BCBAEvents GROUP BY ProviderId,DATEFROMPARTS(YEAR(ServiceDate),MONTH(ServiceDate),1)
),
BCBAFlags AS (
 SELECT *,CASE WHEN EOMONTH(MonthStart)<@AsOfDate AND InvalidEvents=0 THEN 1 ELSE 0 END AS Den,
 CASE WHEN EOMONTH(MonthStart)<@AsOfDate AND InvalidEvents=0 AND Hours>=@BCBAHours THEN 1 ELSE 0 END AS Num
 FROM BCBAMonth
),
Restaff AS (
 SELECT *,CASE WHEN TaskCompletedDate BETWEEN TaskCreationDate AND @AsOf THEN 1 ELSE 0 END AS Den,
 CASE WHEN TaskCompletedDate BETWEEN TaskCreationDate AND @AsOf AND TaskCompletedDate<=DATEADD(day,30,TaskCreationDate) THEN 1 ELSE 0 END AS Num
 FROM T WHERE TaskCreationDate>=@FromDate AND TaskCreationDate<@ToDateExclusive
 AND ((TaskTemplateId=12111 AND TaskName='NEED BT - Partial Hours')
 OR (TaskTemplateId=14662 AND TaskName='NEED BT - Underserved 0')
 OR (TaskTemplateId=12114 AND TaskName='NEED BT - Replacement'))
),
AuthIntegrity AS (
 SELECT t.*,
 CASE WHEN TaskDueDate < TaskCreationDate
        OR TaskCompletedDate < TaskCreationDate THEN 0
      WHEN TaskDueDate <= @AsOf THEN 1 ELSE 0 END AS Den,
 CASE WHEN TaskDueDate >= TaskCreationDate
        AND TaskDueDate <= @AsOf
        AND TaskCompletedDate BETWEEN TaskCreationDate AND TaskDueDate
      THEN 1 ELSE 0 END AS Num
 FROM T t
 WHERE TaskTemplateId IN (13791,18105)
   AND TaskName='1. Request Reassessment Authorization'
   AND TaskDueDate>=@FromDate AND TaskDueDate<@ToDateExclusive
),
/* Earliest prospect task across available history; only then restrict cohort.
   Same prospect predicate as focused referral QA (not all template tasks).
   Do not require a referral label: labels may be absent or added later. */
ReferralTaskRank AS (
 SELECT ContactId,TaskId,TaskCreationDate,
 ROW_NUMBER() OVER(PARTITION BY ContactId ORDER BY TaskCreationDate,TaskId) AS rn,
 COUNT_BIG(*) OVER(PARTITION BY ContactId) AS ProspectTaskRows
 FROM T
 WHERE TaskTemplateId IN (11003,22836)
   AND LOWER(TemplateName) LIKE '%potential client%'
),
ReferralCohort AS (
 SELECT ContactId,TaskId,TaskCreationDate,ProspectTaskRows
 FROM ReferralTaskRank
 WHERE rn=1 AND TaskCreationDate>=@FromDate AND TaskCreationDate<@ToDateExclusive
),
ReferralTreatmentCodes AS (
 SELECT DISTINCT ServiceCodeId FROM STG.ServiceCode
 WHERE LTRIM(RTRIM(ServiceCode))='97153'
),
ReferralTreatmentEvents AS (
 SELECT s.SchedulingPrincipal2Id AS ContactId,
        s.SchedulingEventId,s.BillingCode AS TreatmentCodeId,
        TRY_CONVERT(date,s.SchedulingDate) AS TreatmentDate
 FROM STG.Scheduling s JOIN ReferralCohort r ON r.ContactId=s.SchedulingPrincipal2Id
 WHERE s.SchedulingOrganizationId=@OrgId AND s.SchedulingDeleted=0
   AND s.SchedulingCancelled=0 AND s.SchedulingConvertedToTimesheet=1
   AND s.SchedulingEventId>0
   AND TRY_CONVERT(decimal(19,4),s.SchedulingEventMins)>0
   AND TRY_CONVERT(date,s.SchedulingDate)<=@AsOfDate
   AND EXISTS(SELECT 1 FROM ReferralTreatmentCodes c WHERE c.ServiceCodeId=s.BillingCode)
 GROUP BY s.SchedulingPrincipal2Id,s.SchedulingEventId,s.BillingCode,TRY_CONVERT(date,s.SchedulingDate)
),
ReferralTreatmentRank AS (
 SELECT *,ROW_NUMBER() OVER(PARTITION BY ContactId ORDER BY TreatmentDate,SchedulingEventId,TreatmentCodeId) AS rn
 FROM ReferralTreatmentEvents
),
ReferralFlags AS (
 SELECT r.*,s.TreatmentDate,s.SchedulingEventId,s.TreatmentCodeId,
 CASE WHEN s.TreatmentDate<CONVERT(date,r.TaskCreationDate) THEN 0 ELSE 1 END AS Den,
 CASE WHEN s.TreatmentDate>=CONVERT(date,r.TaskCreationDate) THEN 1 ELSE 0 END AS Num
 FROM ReferralCohort r LEFT JOIN ReferralTreatmentRank s ON s.ContactId=r.ContactId AND s.rn=1
),
RawDetail AS (
 SELECT 'IA_CONVERSION' AS GoalKey,'IA Conversion Rate' AS GoalName,
 CONVERT(date,IAAt) AS [Date],DATEFROMPARTS(YEAR(IAAt),MONTH(IAAt),1) AS MonthStart,
 'IA_CYCLE' AS RecordType,CONCAT('IA_',TaskId) AS RecordId,ContactId,
 TaskId AS StartTaskId,Stage6TaskId AS EndTaskId,IAAt AS StartDateTime,Stage6At AS EndDateTime,
 Den,Num,CASE WHEN Den=0 THEN 'Pending 14-day window' WHEN Num=1 THEN 'Stage 6 created within 14 days'
 WHEN Stage6At IS NULL THEN 'Overdue - no matched Stage 6' ELSE 'Stage 6 created late' END AS DetailStatus,
 'PROVISIONAL_IA_TO_STAGE6' AS DefinitionStatus,CAST(1 AS bigint) AS SourceRows,
 CAST(NULL AS bigint) AS EvidenceSchedulingEventId,CAST(NULL AS bigint) AS EvidenceServiceCodeId,CAST(NULL AS varchar(80)) AS EvidenceServiceCode
 FROM IAFlags
 UNION ALL
 SELECT 'BCBA_BILLABLE_ATTAINMENT','BCBA Billable Hour Attainment',MonthStart,MonthStart,
 'PROVIDER_MONTH',CONCAT('BCBA_',ProviderId,'_',CONVERT(char(10),MonthStart,23)),ProviderId,
 NULL,NULL,CAST(MonthStart AS datetime2(3)),CAST(EOMONTH(MonthStart) AS datetime2(3)),Den,Num,
 CONCAT(CASE WHEN InvalidEvents>0 THEN 'Invalid event minutes' WHEN Den=0 THEN 'Pending month'
 WHEN Num=1 THEN 'Hours target met' ELSE 'Below hours target' END,
 '; hours=',CONVERT(varchar(25),CAST(Hours AS decimal(19,2))),'; target=',CONVERT(varchar(25),@BCBAHours)),
 'PROVISIONAL_OBSERVED_BCBA_EVENT_HOURS',EventCount,NULL,NULL,NULL
 FROM BCBAFlags
 UNION ALL
 SELECT 'RE_STAFFING','Re-Staffing Rate',CONVERT(date,TaskCreationDate),
 DATEFROMPARTS(YEAR(TaskCreationDate),MONTH(TaskCreationDate),1),
 'RESTAFF_TASK',CONCAT('TASK_',TaskId),ContactId,TaskId,
 CASE WHEN Den=1 THEN TaskId END,TaskCreationDate,CASE WHEN TaskCompletedDate<=@AsOf THEN TaskCompletedDate END,
 Den,Num,CASE WHEN TaskCompletedDate<TaskCreationDate THEN 'Invalid closure timestamp'
 WHEN Den=0 THEN 'Open - excluded from closed-task ratio' WHEN Num=1 THEN 'Task closed within 30 days' ELSE 'Task closed late' END,
 'PROVISIONAL_RESTAFF_TASK_CLOSURE',CAST(1 AS bigint),NULL,NULL,NULL
 FROM Restaff
 UNION ALL
 SELECT 'AUTH_INTEGRITY','Auth Integrity',CONVERT(date,TaskDueDate),
 DATEFROMPARTS(YEAR(TaskDueDate),MONTH(TaskDueDate),1),
 'RA_DUE_TASK',CONCAT('RA_',TaskId),ContactId,TaskId,
 CASE WHEN TaskCompletedDate BETWEEN TaskCreationDate AND @AsOf THEN TaskId END,
 TaskCreationDate,CASE WHEN TaskCompletedDate<=@AsOf THEN TaskCompletedDate END,
 Den,Num,
 CONCAT(CASE WHEN TaskDueDate<TaskCreationDate THEN 'Invalid due date'
 WHEN TaskCompletedDate<TaskCreationDate THEN 'Invalid closure timestamp'
 WHEN TaskDueDate>@AsOf THEN 'Pending due date'
 WHEN Num=1 THEN 'Task closed by due date'
 WHEN TaskCompletedDate IS NULL OR TaskCompletedDate>@AsOf THEN 'Overdue - open'
 ELSE 'Task closed late' END,
 '; due=',CONVERT(varchar(23),TaskDueDate,121)),
 'PROVISIONAL_RA_TASK_DUE_CLOSURE',CAST(1 AS bigint),NULL,NULL,NULL
 FROM AuthIntegrity
 UNION ALL
 SELECT 'REFERRAL_CONVERSION','Referral Conversion Rate',CONVERT(date,TaskCreationDate),
 DATEFROMPARTS(YEAR(TaskCreationDate),MONTH(TaskCreationDate),1),
 'PROSPECT_CLIENT',CONCAT('REF_CLIENT_',ContactId),ContactId,TaskId,NULL,
 TaskCreationDate,CAST(TreatmentDate AS datetime2(3)),Den,Num,
 CASE WHEN Den=0 THEN 'Excluded - prior observed treatment'
      WHEN Num=1 THEN 'Started treatment after prospect entry'
      ELSE 'No treatment observed as of refresh' END,
 'PROVISIONAL_POTENTIAL_CLIENT_ASOF',ProspectTaskRows,
 SchedulingEventId,TreatmentCodeId,CASE WHEN TreatmentDate IS NOT NULL THEN '97153' END
 FROM ReferralFlags
),
AllDetail AS (
 SELECT CAST(GoalKey AS varchar(40)) AS GoalKey,CAST(GoalName AS varchar(100)) AS GoalName,
 CAST([Date] AS date) AS [Date],CAST(MonthStart AS date) AS MonthStart,
 CAST(RecordType AS varchar(30)) AS RecordType,CAST(RecordId AS varchar(80)) AS RecordId,
 CAST(ContactId AS bigint) AS ContactId,CAST(StartTaskId AS bigint) AS StartTaskId,CAST(EndTaskId AS bigint) AS EndTaskId,
 CAST(NULL AS bigint) AS TimeBillingId,CAST(EvidenceServiceCodeId AS bigint) AS ServiceCodeId,CAST(EvidenceServiceCode AS varchar(80)) AS ServiceCode,
 CAST(StartDateTime AS datetime2(3)) AS StartDateTime,CAST(EndDateTime AS datetime2(3)) AS EndDateTime,
 CAST(Den AS int) AS DenominatorFlag,CAST(Num AS int) AS NumeratorFlag,
 CAST(DetailStatus AS varchar(90)) AS DetailStatus,CAST(DefinitionStatus AS varchar(60)) AS DefinitionStatus,
 CAST('ORG_1223005' AS varchar(40)) AS DataScope,
 CAST(Num AS decimal(28,6)) AS MetricNumerator,CAST(Den AS decimal(28,6)) AS MetricDenominator,
 CAST('COUNT' AS varchar(12)) AS MetricUnit,CAST(NULL AS bigint) AS AuthId,CAST(EvidenceSchedulingEventId AS bigint) AS SchedulingEventId,
 CAST(SourceRows AS bigint) AS SourceRows
 FROM RawDetail
)
 , Monthly AS (
 SELECT GoalKey,GoalName,MonthStart,SUM(MetricNumerator) AS Numerator,SUM(MetricDenominator) AS Denominator,DefinitionStatus
 FROM AllDetail GROUP BY GoalKey,GoalName,MonthStart,DefinitionStatus
)
SELECT GoalKey,GoalName,CAST(MonthStart AS date) AS [Date],CAST(MonthStart AS date) AS MonthStart,
 CAST(Numerator AS decimal(28,6)) AS Numerator,CAST(Denominator AS decimal(28,6)) AS Denominator,
 CAST(CAST(Numerator AS decimal(24,8))/NULLIF(CAST(Denominator AS decimal(24,8)),0) AS decimal(19,8)) AS GoalRate,
 DefinitionStatus
FROM Monthly ORDER BY [Date],GoalKey;

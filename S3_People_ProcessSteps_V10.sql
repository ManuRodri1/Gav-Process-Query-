/* GAV People V10 - POWER BI IMPORT DETAIL, HR REVIEW ONLY
   Run in kfanalytics (org 1223005), SSMS. Temporary tables only.
   Single result set: one review row per metric/anchor. SQL Server Import / native query.
   Retains all V4 metrics, adds four task proxies plus event pilots. 28 metric definitions.
   Review rows deliberately overlap across indicators; NEVER count as unique work or employees.
   No evidence is NOT open work or noncompliance. All targets are pending HR approval.
   DurationDays is elapsed calendar time; certification-date pairs are day precision.
   No raw comment bodies, names, email addresses, or payroll amounts returned.
   Scope: 2026; historical pairing from 2025 where available. Task cohort vs event cohort differs.
   Static assembly of previously executed audits; rerun QA before connecting to Power BI.
*/
SET NOCOUNT ON;
IF DB_NAME() <> 'kfanalytics' THROW 50001,'Run in kfanalytics only',1;
DECLARE @Org bigint=1223005,@From date='20260101',@To date='20270101',@History date='20250101',@AsOf datetime2(3)=SYSDATETIME();
DROP TABLE IF EXISTS #Review;
CREATE TABLE #Review (
 ProcessStepOrder int NOT NULL, ProviderId bigint NOT NULL, TemplateId bigint NULL,
 StartEventID bigint NOT NULL, StartEvent datetime2(3) NOT NULL, StartEventName nvarchar(4000) NOT NULL,
 EndEventID bigint NULL, EndEvent datetime2(3) NULL, EndEventName nvarchar(4000) NOT NULL,
 StartSource varchar(40) NOT NULL, EndSource varchar(40) NOT NULL,
 EvidenceStatus varchar(80) NOT NULL, ProcessStatus varchar(30) NOT NULL,
 DurationDays decimal(19,8) NULL, ValidDuration int NULL, OpenDays decimal(19,8) NULL,
 DurationPrecision varchar(20) NOT NULL
);
;WITH M AS (
 SELECT * FROM (VALUES
    (1, N'Onboarding', N'Call BT and Send Documents', N'Ownership', 18696, N'1. Call BT and Send Documents', N'DIRECT'),
    (1, N'Onboarding', N'Call BT and Send Documents', N'Ownership', 21227, N'1. Call Level 1 BT and Send Documents', N'DIRECT'),
    (1, N'Onboarding', N'Call BT and Send Documents', N'Ownership', 20096, N'1. Call BT and Send Documents', N'DIRECT'),
    (1, N'Onboarding', N'Call BT and Send Documents', N'Ownership', 21307, N'Call BT and send Documents', N'DIRECT_AK'),
    (2, N'Onboarding', N'Verify employment eligibility', N'Ownership', 18696, N'2. Finish employment documents', N'LEGACY_PROXY'),
    (2, N'Onboarding', N'Verify employment eligibility', N'Ownership', 21227, N'2. Finish employment documents', N'LEGACY_PROXY'),
    (2, N'Onboarding', N'Verify employment eligibility', N'Ownership', 20096, N'2. Finish employment documents', N'LEGACY_PROXY'),
    (2, N'Onboarding', N'Verify employment eligibility', N'Ownership', 21307, N'Finish Employment Documents', N'PROXY_AK'),
    (3, N'Onboarding', N'Set up email and assign trainings', N'Ownership', 18698, N'1. Set up email and assign trainings', N'LEGACY_COMBINED'),
    (3, N'Onboarding', N'Set up email and assign trainings', N'Ownership', 20097, N'1. Set up email and assign trainings', N'LEGACY_COMBINED'),
    (3, N'Onboarding', N'Set up email and assign trainings', N'Ownership', 21314, N'Set up email and Assign Trainings', N'COMBINED_AK'),
    (4, N'Onboarding', N'Add to accounts and spreadsheets', N'Ownership', 18698, N'2. Add to accounts and spreadsheets', N'DIRECT'),
    (4, N'Onboarding', N'Add to accounts and spreadsheets', N'Ownership', 20097, N'2. Add to accounts and spreadsheets', N'DIRECT'),
    (4, N'Onboarding', N'Add to accounts and spreadsheets', N'Ownership', 21314, N'Add to Accounts and Spreadsheets', N'DIRECT_AK'),
    (5, N'Field Training', N'Monitor RBT course completion', N'Growth', 21227, N'3. Follow up/Complete 40-hour Course', N'LEGACY_PROXY'),
    (5, N'Field Training', N'Monitor RBT course completion', N'Growth', 21949, N'1. Follow up on RBT Course Completion', N'LEGACY_PROXY'),
    (5, N'Field Training', N'Monitor RBT course completion', N'Growth', 20098, N'1. Follow up/Complete 40 hours Course', N'LEGACY_TEMPLATE_PROXY'),
    (5, N'Field Training', N'Monitor RBT course completion', N'Growth', 20098, N'1. Follow up/Complete 40-hour Course', N'LEGACY_TEMPLATE_PROXY'),
    (6, N'Field Training', N'Orientation', N'Ownership', 18699, N'Assign orientation / Collect HR certificates', N'LEGACY_NOT_IN_MAPPING'),
    (6, N'Field Training', N'Orientation', N'Ownership', 21010, N'Ready for GA Orientation', N'LEGACY_NOT_IN_MAPPING'),
    (7, N'Field Training', N'Coordinate RBT Initial Competency Assessment', N'Ownership', 21947, N'2. Administer Competency Assessment', N'LEGACY_PROXY'),
    (7, N'Field Training', N'Coordinate RBT Initial Competency Assessment', N'Ownership', 20099, N'1. Administer Competency Assessment', N'LEGACY_TEMPLATE_PROXY'),
    (7, N'Field Training', N'Coordinate RBT Initial Competency Assessment', N'Ownership', 20099, N'2. Administer Competency Assessment', N'LEGACY_TEMPLATE_PROXY'),
    (8, N'Field Training', N'Monitor application submission and RBT exam', N'Growth', 21950, N'3. Submit RBT App & Schedule Exam', N'LEGACY_WRONG_INTERVAL'),
    (9, N'Termination', N'Document and Terminate in Systems', N'Revenue Quality', 19028, N'1. Document and Terminate in systems', N'LEGACY_COMBINED'),
    (10, N'Termination', N'Notify Team of Termination', N'Ownership', 19029, N'1. Notify team of termination', N'ASSIGNMENT_PROXY'),
    (11, N'Field Training', N'Activate the employee’s CR profile', N'Ownership', 20097, N'3. Make Central Reach Profile Active', N'NEW_TASK_PROXY'),
    (11, N'Field Training', N'Activate the employee’s CR profile', N'Ownership', 21314, N'3. Make Central Reach Profile Active', N'NEW_TASK_PROXY_AK'),
    (12, N'Field Training', N'Add RBT to the BACB account', N'Ownership', 20682, N'1. Add RBT to the BACB account', N'NEW_TASK_PROXY'),
    (12, N'Field Training', N'Add RBT to the BACB account', N'Ownership', 21315, N'Add RBT to BACB account', N'NEW_TASK_PROXY_AK'),
    (13, N'Termination', N'Update CR', N'Revenue Quality', 19030, N'1. CR Follow up', N'PROVISIONAL_CR_FOLLOW_UP_PROXY'),
    (14,N'Field Training',N'Collect training certificates',N'Ownership',18699,N'1. Collect training certificates',N'COLLECTION_NOT_UPLOAD'),
    (15,N'Onboarding',N'Schedule new hire technician for services',N'Growth',13823,N'1. Schedule New Hire Technician for Services',N'SCHEDULING_WORK_NOT_HANDOFF'),
    (15,N'Onboarding',N'Schedule new hire technician for services',N'Growth',19300,N'1. Schedule New Hire Technician for Services (GA)',N'SCHEDULING_WORK_NOT_HANDOFF'),
    (16,N'Field Training',N'Assign credentialing and next steps',N'Growth',20097,N'4. Assign Credentialing and Next Steps',N'NEXT_STEPS_NOT_DIRECTOR_HANDOFF'),
    (17,N'Onboarding',N'Inform Scheduling and assign attendance label',N'Growth',15389,N'1. Assign attendance label/Inform Scheduling',N'COMBINED_NOTIFY_NOT_ASSIGN')
 ) v(ProcessStepOrder,Process,ProcessStep,Principle,TemplateId,ExpectedName,EvidenceClass)
), P AS (
 SELECT ProviderId,COUNT_BIG(*) AS DimRows FROM STG.Provider
 WHERE ProviderOrganizationId=@Org AND ProviderId>0 GROUP BY ProviderId
), C AS (
 SELECT DISTINCT ClientId FROM STG.Client WHERE ClientOrganizationId=@Org AND ClientId>0
), T0 AS (
 SELECT t.TaskId,t.TaskTemplateId,t.TaskName,t.TaskOnBehalfOfContactId AS ProviderId,
 t.TaskCreationDate,t.TaskCompletedDate,t.TaskIsDeleted,t.TaskStatus,
 LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(CONVERT(nvarchar(4000),t.TaskName),NCHAR(160),N' '),NCHAR(9),N' '),NCHAR(13),N' '),NCHAR(10),N' '),NCHAR(8203),N'')))) AS Name0
 FROM STG.Task t
 WHERE t.TaskOrganizationId=@Org AND t.TaskCreationDate>=@From AND t.TaskCreationDate<@To AND t.TaskCreationDate<=@AsOf
 AND t.TaskTemplateId IN (SELECT TemplateId FROM M)
), T AS (
 SELECT t0.*,LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(Name0,N'  ',N' '),N'  ',N' '),N'  ',N' ')))) AS NormalName,
 CASE WHEN TaskId>0 AND TaskIsDeleted=0 AND (TaskStatus IS NULL OR TaskStatus<>'Cancelled') THEN 1 ELSE 0 END AS Eligible
 FROM T0 t0
), Matched AS (
 SELECT m.*,t.TaskId,t.ProviderId,t.TaskName,t.TaskCreationDate,t.TaskCompletedDate,t.Eligible,
 p.DimRows,CASE WHEN c.ClientId IS NOT NULL THEN 1 ELSE 0 END AS IsClient
 FROM M m JOIN T t ON t.TaskTemplateId=m.TemplateId AND t.NormalName=LOWER(m.ExpectedName)
 LEFT JOIN P p ON p.ProviderId=t.ProviderId LEFT JOIN C c ON c.ClientId=t.ProviderId
), DuplicateKeys AS (
 -- Count across the entire organization for candidate task keys (not just mapped rows).
 SELECT t.TaskId FROM STG.Task t
 JOIN (SELECT DISTINCT TaskId FROM Matched WHERE TaskId>0) k ON k.TaskId=t.TaskId
 WHERE t.TaskOrganizationId=@Org GROUP BY t.TaskId HAVING COUNT_BIG(*)>1
), Accepted AS (
 SELECT m.*,CASE WHEN m.TaskCompletedDate<=@AsOf THEN m.TaskCompletedDate END AS EndAt
 FROM Matched m WHERE m.Eligible=1 AND m.DimRows=1 AND m.IsClient=0
 AND NOT EXISTS(SELECT 1 FROM DuplicateKeys d WHERE d.TaskId=m.TaskId)
), D AS (
 SELECT *, CASE WHEN EndAt IS NOT NULL THEN DATEDIFF_BIG(minute,TaskCreationDate,EndAt) END AS RawMinutes
 FROM Accepted
)
INSERT #Review
SELECT ProcessStepOrder,ProviderId,TemplateId,TaskId,TaskCreationDate,ExpectedName,
 TaskId,EndAt,ExpectedName,'STG.Task','STG.Task',EvidenceClass,
 CASE WHEN EndAt IS NULL THEN 'Open' ELSE 'Completed' END,
 CAST(RawMinutes/1440.0 AS decimal(19,8)),
 CASE WHEN EndAt IS NULL THEN NULL WHEN EndAt>=TaskCreationDate THEN 1 ELSE 0 END,
 CASE WHEN EndAt IS NULL THEN CAST(DATEDIFF_BIG(minute,TaskCreationDate,@AsOf)/1440.0 AS decimal(19,8)) END,'MINUTE'
FROM D;

-- LM pilots
DROP TABLE IF EXISTS #LM_P,#LM_M,#LM_Task0,#LM_Task,#LM_PilotCandidates,#LM_Pilot;

-- Only unique provider rows; no client/provider overlap; no raw PII output.
SELECT p.ProviderId,MAX(p.ProviderCreatedDate) CreatedAt,MAX(p.ProviderHireDate) HireAt,
 MAX(TRY_CONVERT(date,p.ProviderTerminationDate)) TermDate,
 MAX(p.ProviderLastDeactivatedOn) DeactivatedAt,MAX(p.ProviderLastReactivatedOn) ReactivatedAt,
 MAX(CASE WHEN NULLIF(LTRIM(RTRIM(p.ProviderEmailAddress)),'') IS NOT NULL THEN 1 ELSE 0 END) HasEmail
INTO #LM_P FROM STG.Provider p
WHERE p.ProviderOrganizationId=@Org AND p.ProviderId>0
 AND NOT EXISTS(SELECT 1 FROM STG.Client c WHERE c.ClientOrganizationId=@Org AND c.ClientId=p.ProviderId)
GROUP BY p.ProviderId HAVING COUNT_BIG(*)=1;
CREATE UNIQUE CLUSTERED INDEX IX_P ON #LM_P(ProviderId);

SELECT * INTO #LM_M FROM (VALUES
('EMAIL_ONLY',15446,N'1. Set up BT Email account'),
('CR_SETUP_LM',12274,N'1. Set Up BT Central Reach Account'),
('TRAIN_COMBINED',12274,N'6. Assign and Complete Trainings')
) v(Kind,TemplateId,ExpectedName);

SELECT t.TaskId,t.TaskTemplateId,t.TaskOnBehalfOfContactId ProviderId,
 CAST(t.TaskCreationDate AS datetime2(3)) StartAt,CAST(t.TaskCompletedDate AS datetime2(3)) RawEndAt,
 t.TaskIsReassigned,t.TaskAssignedToEmployeeId,t.TaskIsDeleted,t.TaskStatus,
 LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(n.Name0,N'  ',N' '),N'  ',N' '),N'  ',N' ')))) NormalName
INTO #LM_Task0 FROM STG.Task t
CROSS APPLY (SELECT REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(CONVERT(nvarchar(4000),t.TaskName),NCHAR(160),N' '),NCHAR(9),N' '),NCHAR(13),N' '),NCHAR(10),N' '),NCHAR(8203),N'') Name0)n
WHERE t.TaskOrganizationId=@Org AND t.TaskCreationDate>=@History AND t.TaskCreationDate<@To AND t.TaskCreationDate<=@AsOf
AND t.TaskTemplateId IN (SELECT TemplateId FROM #LM_M);
;WITH Matched AS (
 SELECT t.*,m.Kind FROM #LM_Task0 t JOIN #LM_M m ON m.TemplateId=t.TaskTemplateId AND LOWER(m.ExpectedName)=t.NormalName
 WHERE t.TaskId>0 AND t.TaskIsDeleted=0 AND (t.TaskStatus IS NULL OR t.TaskStatus<>'Cancelled')
), Dup AS (
 SELECT t.TaskId FROM STG.Task t JOIN (SELECT DISTINCT TaskId FROM Matched) m ON m.TaskId=t.TaskId
 WHERE t.TaskOrganizationId=@Org GROUP BY t.TaskId HAVING COUNT_BIG(*)>1
)
SELECT m.TaskId,m.TaskTemplateId,m.ProviderId,m.Kind,m.StartAt,
 CASE WHEN m.RawEndAt BETWEEN m.StartAt AND @AsOf THEN m.RawEndAt END EndAt,
 CASE WHEN m.RawEndAt<m.StartAt THEN 1 ELSE 0 END InvalidEnd,
 CASE WHEN m.RawEndAt>@AsOf THEN 1 ELSE 0 END FutureEnd,
 CASE WHEN m.TaskAssignedToEmployeeId>0 THEN 1 ELSE 0 END HasAssignee,
 CASE WHEN m.TaskIsReassigned=1 THEN 1 ELSE 0 END Reassigned
INTO #LM_Task FROM Matched m JOIN #LM_P p ON p.ProviderId=m.ProviderId
WHERE NOT EXISTS(SELECT 1 FROM Dup d WHERE d.TaskId=m.TaskId);
CREATE UNIQUE CLUSTERED INDEX IX_Task ON #LM_Task(TaskId);
CREATE INDEX IX_TaskProvider ON #LM_Task(ProviderId,Kind,StartAt);

-- Include 2025 anchors when bounding next episode, then filter to 2026.
;WITH A0 AS (
 SELECT t.ProviderId,t.TaskId,t.StartAt,t.EndAt,
 LEAD(t.StartAt) OVER(PARTITION BY t.ProviderId ORDER BY t.StartAt,t.TaskId) NextStart,
 COUNT(*) OVER(PARTITION BY t.ProviderId,t.StartAt) SameStart
 FROM #LM_Task t WHERE t.Kind='EMAIL_ONLY'
), A1 AS (
 SELECT t.ProviderId,t.TaskId,t.StartAt,t.EndAt,
 LEAD(t.EndAt) OVER(PARTITION BY t.ProviderId ORDER BY t.EndAt,t.TaskId) NextClose,
 COUNT(*) OVER(PARTITION BY t.ProviderId,t.EndAt) SameClose
 FROM #LM_Task t WHERE t.Kind='EMAIL_ONLY' AND t.EndAt IS NOT NULL
), A AS (
 SELECT 'O01' KPI,ProviderId,TaskId AnchorId,StartAt AnchorAt,EndAt EmailClose,NextStart NextAnchor,SameStart SameAnchor,'CR_SETUP_LM' EndKind FROM A0
 UNION ALL
 SELECT 'O02',ProviderId,TaskId,EndAt,EndAt,NextClose,SameClose,'TRAIN_COMBINED' FROM A1
)
SELECT a.*,q.EndCount,q.EndId,q.EndAt
INTO #LM_PilotCandidates
FROM A a OUTER APPLY (
 SELECT COUNT(*) EndCount,MIN(t.TaskId) EndId,MIN(v.EventAt) EndAt
 FROM #LM_Task t CROSS APPLY(SELECT CASE WHEN a.KPI='O01' THEN t.EndAt ELSE t.StartAt END EventAt)v
 WHERE t.ProviderId=a.ProviderId AND t.Kind=a.EndKind
 AND v.EventAt>=a.AnchorAt AND v.EventAt<=DATEADD(day,30,a.AnchorAt)
 AND (a.NextAnchor IS NULL OR v.EventAt<a.NextAnchor)
 AND a.EmailClose IS NOT NULL AND v.EventAt>=a.EmailClose
) q;
;WITH Reuse AS (
 SELECT KPI,EndId,COUNT(*) EndUses FROM #LM_PilotCandidates WHERE EndCount=1 GROUP BY KPI,EndId
), P AS (
 SELECT a.*,COALESCE(r.EndUses,0) EndUses,
 CASE WHEN a.SameAnchor>1 THEN 'AMBIGUOUS_ANCHOR'
 WHEN a.EmailClose IS NULL THEN 'EMAIL_NOT_CLOSED_OR_INVALID'
 WHEN a.EndCount>1 THEN 'MULTIPLE_ENDS'
 WHEN r.EndUses>1 THEN 'REUSED_END'
 WHEN a.EndCount=1 THEN 'MATCHED_PROXY'
 WHEN DATEADD(day,30,a.AnchorAt)>@AsOf THEN 'PARTIAL_WINDOW'
 ELSE 'NO_MATCH' END MatchStatus
 FROM #LM_PilotCandidates a LEFT JOIN Reuse r ON r.KPI=a.KPI AND r.EndId=a.EndId AND a.EndCount=1
 WHERE a.AnchorAt>=@From AND a.AnchorAt<@To AND a.AnchorAt<=@AsOf
)
SELECT *,CASE WHEN MatchStatus='MATCHED_PROXY' THEN CAST(DATEDIFF_BIG(millisecond,AnchorAt,EndAt)/86400000.0 AS decimal(19,8)) END DurationDays
INTO #LM_Pilot FROM P;
INSERT #Review
SELECT CASE WHEN KPI='O01' THEN 18 ELSE 19 END,ProviderId,15446,AnchorId,AnchorAt,
 CASE WHEN KPI='O01' THEN N'Email setup task created' ELSE N'Email setup task completed' END,
 CASE WHEN MatchStatus='MATCHED_PROXY' THEN EndId END,CASE WHEN MatchStatus='MATCHED_PROXY' THEN EndAt END,
 CASE WHEN KPI='O01' THEN N'CR setup task completed' ELSE N'Training task created' END,
 'STG.Task','STG.Task',MatchStatus,CASE WHEN MatchStatus='MATCHED_PROXY' THEN 'Observed' ELSE 'Unknown' END,
 DurationDays,CASE WHEN MatchStatus='MATCHED_PROXY' THEN 1 END,NULL,'MILLISECOND' FROM #LM_Pilot;
DROP TABLE IF EXISTS #LM_P,#LM_M,#LM_Task0,#LM_Task,#LM_PilotCandidates,#LM_Pilot;

-- O07 pilot
DROP TABLE IF EXISTS #O07T0,#O07T,#O07C0,#O07C,#O07E,#O07R;
;WITH P AS (
 SELECT p.ProviderId FROM STG.Provider p
 WHERE p.ProviderOrganizationId=@Org AND p.ProviderId>0
 AND NOT EXISTS (SELECT 1 FROM STG.Client c WHERE c.ClientOrganizationId=@Org AND c.ClientId=p.ProviderId)
 GROUP BY p.ProviderId HAVING COUNT_BIG(*)=1
)
SELECT t.TaskId,p.ProviderId,t.TaskCreationDate StartAt,
 CASE WHEN t.TaskCompletedDate BETWEEN t.TaskCreationDate AND @AsOf THEN t.TaskCompletedDate END EndAt,
 CASE WHEN t.TaskCompletedDate<t.TaskCreationDate THEN 1 ELSE 0 END InvalidEnd,
 CASE WHEN t.TaskCompletedDate>@AsOf THEN 1 ELSE 0 END FutureEnd,
 t.TaskIsReassigned
INTO #O07T0 FROM STG.Task t JOIN P p ON p.ProviderId=t.TaskOnBehalfOfContactId
WHERE t.TaskOrganizationId=@Org AND t.TaskId>0 AND t.TaskTemplateId=21227
 AND LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(CONVERT(nvarchar(4000),t.TaskName),NCHAR(160),N' '),NCHAR(9),N' '),NCHAR(13),N' '),NCHAR(10),N' '))))=N'1. call level 1 bt and send documents'
 AND t.TaskIsDeleted=0 AND (t.TaskStatus IS NULL OR t.TaskStatus<>'Cancelled')
 AND t.TaskCreationDate>=@From AND t.TaskCreationDate<@To AND t.TaskCreationDate<=@AsOf;
;WITH D AS (
 SELECT t.TaskId FROM STG.Task t JOIN (SELECT DISTINCT TaskId FROM #O07T0) k ON k.TaskId=t.TaskId
 WHERE t.TaskOrganizationId=@Org GROUP BY t.TaskId HAVING COUNT_BIG(*)>1
)
SELECT t.* INTO #O07T FROM #O07T0 t WHERE NOT EXISTS (SELECT 1 FROM D WHERE D.TaskId=t.TaskId);
CREATE UNIQUE CLUSTERED INDEX IX_O07T ON #O07T(TaskId);
SELECT c.TaskCommentId,c.TaskId,c.TaskCommentCreationDate CommentAt,
 c.TaskCommentIsDeleted,c.TaskCommentDeletedDate,
 LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(CONVERT(nvarchar(max),c.TaskCommentDescription),NCHAR(160),N' '),NCHAR(13),N' '),NCHAR(10),N' '),NCHAR(9),N' ')))) Body
INTO #O07C0 FROM STG.TaskComments c JOIN #O07T t ON t.TaskId=c.TaskId
WHERE c.TaskCommentOrganizationId=@Org AND c.TaskCommentCreationDate>=@From
 AND c.TaskCommentCreationDate<@To AND c.TaskCommentCreationDate<=@AsOf;
;WITH D AS (
 SELECT c.TaskCommentId FROM STG.TaskComments c JOIN (SELECT DISTINCT TaskCommentId FROM #O07C0 WHERE TaskCommentId>0) k ON k.TaskCommentId=c.TaskCommentId
 WHERE c.TaskCommentOrganizationId=@Org GROUP BY c.TaskCommentId HAVING COUNT_BIG(*)>1
)
SELECT c.TaskCommentId,c.TaskId,c.CommentAt,
 CONCAT(N' ',REPLACE(REPLACE(REPLACE(REPLACE(c.Body,N'&nbsp;',N' '),N'  ',N' '),N'  ',N' '),N'  ',N' '),N' ') Body
INTO #O07C FROM #O07C0 c WHERE c.TaskCommentId>0 AND c.TaskCommentIsDeleted=0
 AND c.TaskCommentDeletedDate IS NULL AND NULLIF(c.Body,N'') IS NOT NULL
 AND NOT EXISTS (SELECT 1 FROM D WHERE D.TaskCommentId=c.TaskCommentId);
CREATE UNIQUE CLUSTERED INDEX IX_O07C ON #O07C(TaskCommentId);
SELECT c.TaskCommentId,c.TaskId,c.CommentAt,
 CASE WHEN c.Body LIKE N'%offer letter sent%' OR c.Body LIKE N'%sent the offer letter%'
 OR c.Body LIKE N'%sent offer letter%' OR c.Body LIKE N'%emailed the offer letter%' THEN 1 ELSE 0 END StrongPhrase,
 CASE WHEN c.Body LIKE N'%not %' OR c.Body LIKE N'%pending%' OR c.Body LIKE N'%please%' OR c.Body LIKE N'%need to%'
 OR c.Body LIKE N'%will %' OR c.Body LIKE N'%reminder%' OR c.Body LIKE N'%unable%' OR c.Body LIKE N'%waiting%'
 OR c.Body LIKE N'%to be %' OR c.Body LIKE N'%?%' OR c.Body LIKE N'%should %' OR c.Body LIKE N'%if %' OR c.Body LIKE N'%haven''t%'
 OR c.Body LIKE N'%hasn''t%' OR c.Body LIKE N'%didn''t%' THEN 1 ELSE 0 END ContextFlag,
 CASE WHEN c.CommentAt>=t.StartAt AND t.InvalidEnd=0 THEN 1 ELSE 0 END Chronological,
 CASE WHEN c.CommentAt BETWEEN t.StartAt AND t.EndAt THEN 1 ELSE 0 END WithinClosed
INTO #O07E FROM #O07C c JOIN #O07T t ON t.TaskId=c.TaskId
WHERE c.Body LIKE N'%offer letter%' AND (c.Body LIKE N'%sent%' OR c.Body LIKE N'%emailed%');
CREATE INDEX IX_O07E ON #O07E(TaskId,CommentAt,TaskCommentId);
;WITH A AS (
 SELECT t.TaskId,COUNT(e.TaskCommentId) CandidateComments,
 SUM(CASE WHEN e.ContextFlag=0 AND e.Chronological=1 THEN 1 ELSE 0 END) UnflaggedChronological,
 SUM(CASE WHEN e.ContextFlag=0 AND e.Chronological=1 AND e.StrongPhrase=1 THEN 1 ELSE 0 END) StrictChronological,
 SUM(CASE WHEN e.ContextFlag=0 AND e.WithinClosed=1 THEN 1 ELSE 0 END) UnflaggedInsideClosed,
 SUM(CASE WHEN e.ContextFlag=0 AND e.WithinClosed=1 AND e.StrongPhrase=1 THEN 1 ELSE 0 END) StrictInsideClosed
 FROM #O07T t LEFT JOIN #O07E e ON e.TaskId=t.TaskId GROUP BY t.TaskId
), B AS (
 SELECT t.*,a.CandidateComments,a.UnflaggedChronological,a.StrictChronological,a.UnflaggedInsideClosed,a.StrictInsideClosed,
 b.TaskCommentId FirstBroadCommentId,b.CommentAt FirstBroadAt,
 s.TaskCommentId FirstStrictCommentId,s.CommentAt FirstStrictAt
 FROM #O07T t JOIN A a ON a.TaskId=t.TaskId
 OUTER APPLY (SELECT TOP (1) e.TaskCommentId,e.CommentAt FROM #O07E e
 WHERE e.TaskId=t.TaskId AND e.ContextFlag=0 AND e.WithinClosed=1 ORDER BY e.CommentAt,e.TaskCommentId) b
 OUTER APPLY (SELECT TOP (1) e.TaskCommentId,e.CommentAt FROM #O07E e
 WHERE e.TaskId=t.TaskId AND e.ContextFlag=0 AND e.WithinClosed=1 AND e.StrongPhrase=1 ORDER BY e.CommentAt,e.TaskCommentId) s
)
SELECT b.*,
 CASE WHEN InvalidEnd=1 THEN 'INVALID_TASK_END'
 WHEN StrictInsideClosed>0 THEN 'STRICT_CLOSED_WINDOW_CANDIDATE'
 WHEN UnflaggedInsideClosed>0 THEN 'BROAD_CLOSED_WINDOW_CANDIDATE'
 WHEN UnflaggedChronological>0 THEN 'UNFLAGGED_OUTSIDE_CLOSED_WINDOW'
 WHEN CandidateComments>0 THEN 'FLAGGED_OR_NONCHRONOLOGICAL_ONLY'
 ELSE 'NO_MATCHING_COMMENT' END EvidenceStatus,
 CAST(DATEDIFF_BIG(millisecond,StartAt,FirstBroadAt)/86400000.0 AS decimal(19,8)) BroadDocumentationDays,
 CAST(DATEDIFF_BIG(millisecond,StartAt,FirstStrictAt)/86400000.0 AS decimal(19,8)) StrictDocumentationDays
INTO #O07R FROM B b;
INSERT #Review
SELECT 20,ProviderId,21227,TaskId,StartAt,N'Call BT task created',COALESCE(FirstStrictCommentId,FirstBroadCommentId),COALESCE(FirstStrictAt,FirstBroadAt),N'Offer sent candidate comment',
 'STG.Task','STG.TaskComments',EvidenceStatus,CASE WHEN FirstBroadAt IS NOT NULL THEN 'Observed' ELSE 'Unknown' END,
 COALESCE(StrictDocumentationDays,BroadDocumentationDays),CASE WHEN FirstBroadAt IS NOT NULL THEN 1 END,NULL,'MILLISECOND' FROM #O07R;
DROP TABLE IF EXISTS #O07R,#O07E,#O07C,#O07C0,#O07T,#O07T0;

-- V5.1 tag and document candidates
DROP TABLE IF EXISTS #V5_P,#V5_M,#V5_Task0,#V5_Task,#V5_E,#V5_A,#V5_Rules,#V5_Pairs,#V5_R,#V5_Reuse,#V5_TagHistory,#V5_CourseQA,#V5_CohortPairs,#V5_DirectorLabels;

-- Only unique provider rows; no client/provider overlap; no raw PII output.
SELECT p.ProviderId,MAX(p.ProviderCreatedDate) CreatedAt,MAX(p.ProviderHireDate) HireAt,
 MAX(TRY_CONVERT(date,p.ProviderTerminationDate)) TermDate,
 MAX(p.ProviderLastDeactivatedOn) DeactivatedAt,MAX(p.ProviderLastReactivatedOn) ReactivatedAt,
 MAX(CASE WHEN NULLIF(LTRIM(RTRIM(p.ProviderEmailAddress)),'') IS NOT NULL THEN 1 ELSE 0 END) HasEmail
INTO #V5_P FROM STG.Provider p
WHERE p.ProviderOrganizationId=@Org AND p.ProviderId>0
 AND NOT EXISTS(SELECT 1 FROM STG.Client c WHERE c.ClientOrganizationId=@Org AND c.ClientId=p.ProviderId)
GROUP BY p.ProviderId HAVING COUNT_BIG(*)=1;
CREATE UNIQUE CLUSTERED INDEX IX_P ON #V5_P(ProviderId);

SELECT * INTO #V5_M FROM (VALUES
('TERM1',19028,N'1. Document and Terminate in systems'),
('TERM2',19029,N'1. Notify team of termination'),
('TERM3',19030,N'1. CR Follow up'),
('COURSE',21227,N'3. Follow up/Complete 40-hour Course'),
('COURSE',21949,N'1. Follow up on RBT Course Completion'),
('COURSE_LEGACY',20098,N'1. Follow up/Complete 40 hours Course'),
('COURSE_LEGACY',20098,N'1. Follow up/Complete 40-hour Course'),
('COMPETENCY',21947,N'2. Administer Competency Assessment'),
('COMP_LEGACY',20099,N'1. Administer Competency Assessment'),
('COMP_LEGACY',20099,N'2. Administer Competency Assessment'),
('COLLECT_CERT',18699,N'1. Collect training certificates'),
('ORIENT_COMBINED',18699,N'Assign orientation / Collect HR certificates'),
('ORIENT_GA',21010,N'Ready for GA Orientation'),
('ORIENT_AK',21316,N'Ready for AK Orientation'),
('EMAIL_TRAIN',18698,N'1. Set up email and assign trainings'),
('EMAIL_TRAIN',20097,N'1. Set up email and assign trainings'),
('EMAIL_TRAIN',21314,N'Set up email and Assign Trainings'),
('EMAIL_ONLY',15446,N'1. Set up BT Email account'),
('CR_SETUP_LM',12274,N'1. Set Up BT Central Reach Account'),
('TRAIN_COMBINED',12274,N'6. Assign and Complete Trainings'),
('TRAIN_COMBINED',20097,N'3. Assign Trainings/ Credentialing'),
('TRAIN_COMBINED',21314,N'Assign Trainings/ Credentialing'),
('TRAIN_REQUIRED',13579,N'1. Complete Anti-Harassment Training'),
('TRAIN_REQUIRED',13579,N'2. Complete ABA visualized Training'),
('TRAIN_REQUIRED',13579,N'3. Complete Cultural Competency Training'),
('TRAIN_REQUIRED',13579,N'4. Complete Mandated Reporter Training'),
('DOCS',18696,N'2. Finish employment documents'),
('DOCS',21227,N'2. Finish employment documents'),
('DOCS',20096,N'2. Finish employment documents'),
('DOCS',21307,N'Finish Employment Documents'),
('SCHED_NY',13823,N'1. Schedule New Hire Technician for Services'),
('SCHED_GA',19300,N'1. Schedule New Hire Technician for Services (GA)'),
('NOTIFY_SCHED',15389,N'1. Assign attendance label/Inform Scheduling'),
('EXAM_SCHED',21950,N'3. Submit RBT App & Schedule Exam'),
('EXAM_SCHED_LEGACY',20100,N'1. Confirm Application Submission/Exam date'),
('EXAM_SCHED_LEGACY',20100,N'3. Confirm Application Submission/Exam date'),
('EXAM_PASS_TASK',20925,N'RBT passed Exam'),
('NEXT_STEPS',20097,N'4. Assign Credentialing and Next Steps'),
('ACTIVATE_CR',20097,N'3. Make Central Reach Profile Active'),
('ACTIVATE_CR',21314,N'3. Make Central Reach Profile Active'),
('BACB',20682,N'1. Add RBT to the BACB account'),
('BACB',21315,N'Add RBT to BACB account')
) v(Kind,TemplateId,ExpectedName);

SELECT t.TaskId,t.TaskTemplateId,t.TaskOnBehalfOfContactId ProviderId,
 CAST(t.TaskCreationDate AS datetime2(3)) StartAt,CAST(t.TaskCompletedDate AS datetime2(3)) RawEndAt,
 t.TaskIsReassigned,t.TaskAssignedToEmployeeId,t.TaskIsDeleted,t.TaskStatus,
 LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(n.Name0,N'  ',N' '),N'  ',N' '),N'  ',N' ')))) NormalName
INTO #V5_Task0 FROM STG.Task t
CROSS APPLY (SELECT REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(CONVERT(nvarchar(4000),t.TaskName),NCHAR(160),N' '),NCHAR(9),N' '),NCHAR(13),N' '),NCHAR(10),N' '),NCHAR(8203),N'') Name0)n
WHERE t.TaskOrganizationId=@Org AND t.TaskCreationDate>=@History AND t.TaskCreationDate<@To AND t.TaskCreationDate<=@AsOf
AND t.TaskTemplateId IN (SELECT TemplateId FROM #V5_M);
;WITH Matched AS (
 SELECT t.*,m.Kind FROM #V5_Task0 t JOIN #V5_M m ON m.TemplateId=t.TaskTemplateId AND LOWER(m.ExpectedName)=t.NormalName
 WHERE t.TaskId>0 AND t.TaskIsDeleted=0 AND (t.TaskStatus IS NULL OR t.TaskStatus<>'Cancelled')
), Dup AS (
 SELECT t.TaskId FROM STG.Task t JOIN (SELECT DISTINCT TaskId FROM Matched) m ON m.TaskId=t.TaskId
 WHERE t.TaskOrganizationId=@Org GROUP BY t.TaskId HAVING COUNT_BIG(*)>1
)
SELECT m.TaskId,m.TaskTemplateId,m.ProviderId,m.Kind,m.StartAt,
 CASE WHEN m.RawEndAt BETWEEN m.StartAt AND @AsOf THEN m.RawEndAt END EndAt,
 CASE WHEN m.RawEndAt<m.StartAt THEN 1 ELSE 0 END InvalidEnd,
 CASE WHEN m.RawEndAt>@AsOf THEN 1 ELSE 0 END FutureEnd,
 CASE WHEN m.TaskAssignedToEmployeeId>0 THEN 1 ELSE 0 END HasAssignee,
 CASE WHEN m.TaskIsReassigned=1 THEN 1 ELSE 0 END Reassigned
INTO #V5_Task FROM Matched m JOIN #V5_P p ON p.ProviderId=m.ProviderId
WHERE NOT EXISTS(SELECT 1 FROM Dup d WHERE d.TaskId=m.TaskId);
CREATE UNIQUE CLUSTERED INDEX IX_Task ON #V5_Task(TaskId);
CREATE INDEX IX_TaskProvider ON #V5_Task(ProviderId,Kind,StartAt);

-- Build event inventory: one source ID / provider / event kind. Exclude duplicates instead of picking arbitrary rows.
CREATE TABLE #V5_E(Kind varchar(40) NOT NULL,EventId bigint NOT NULL,ProviderId bigint NOT NULL,EventAt datetime2(3) NOT NULL,DateOnly bit NOT NULL);
INSERT #V5_E SELECT CONCAT(Kind,'_START'),TaskId,ProviderId,StartAt,0 FROM #V5_Task;
INSERT #V5_E SELECT CONCAT(Kind,'_CLOSE'),TaskId,ProviderId,EndAt,0 FROM #V5_Task WHERE EndAt IS NOT NULL;
-- A resource can match more than one class. Strict and broad candidates stay separate.
;WITH R0 AS (
 SELECT r.ResourceId,r.ResourceContactId ProviderId,r.ResourceCreationDate EventAt,
 LOWER(CONCAT(r.ResourceName,' ',r.ResourceFileDescription)) Terms
 FROM STG.Resource r JOIN #V5_P p ON p.ProviderId=r.ResourceContactId
 WHERE r.OrganizationId=@Org AND r.ResourceId>0 AND r.ResourceIsMedicalRecord=0
 AND r.ResourceCreationDate>=@History AND r.ResourceCreationDate<=@AsOf AND (r.ResourceDeletedDate IS NULL OR r.ResourceDeletedDate>@AsOf)
), R AS (SELECT r.* FROM R0 r WHERE NOT EXISTS(SELECT 1 FROM STG.Resource x WHERE x.OrganizationId=@Org AND x.ResourceId=r.ResourceId GROUP BY x.ResourceId HAVING COUNT_BIG(*)>1)),
Terms AS (
 SELECT ResourceId,Terms FROM R
 UNION ALL SELECT d.ResourceId,LOWER(CONCAT(d.DocumentTypeName,' ',d.DocumentTemplateName,' ',d.DocumentTemplateGroupName)) FROM STG.Document d JOIN R r ON r.ResourceId=d.ResourceId WHERE d.OrganizationId=@Org
 UNION ALL SELECT b.ResourceId,LOWER(l.ResourceLabelName) FROM STG.ResourceEntityLabel b JOIN R r ON r.ResourceId=b.ResourceId
 JOIN STG.ResourceLabel l ON l.ResourceLabelId=b.ResourceLabelId AND l.ResourceLabelOrganizationId=@Org
 WHERE b.ResourceLabelOrganizationId=@Org AND b.ResourceLabelAddedOn<=@AsOf AND (b.ResourceLabelRemovedOn IS NULL OR b.ResourceLabelRemovedOn>@AsOf)
), Hits AS (
 SELECT DISTINCT t.ResourceId,v.Kind FROM Terms t CROSS APPLY (VALUES
 ('COURSE_DOC_BROAD',CASE WHEN t.Terms LIKE '%40%hour%' OR t.Terms LIKE '%rbt%course%' OR t.Terms LIKE '%course%certif%' THEN 1 ELSE 0 END),
 ('COURSE_DOC_STRICT',CASE WHEN (t.Terms LIKE '%40%hour%' OR t.Terms LIKE '%rbt%course%') AND t.Terms LIKE '%certif%' THEN 1 ELSE 0 END),
 ('EXAM_DOC_BROAD',CASE WHEN t.Terms LIKE '%rbt%exam%' OR t.Terms LIKE '%exam%result%' THEN 1 ELSE 0 END),
 ('EXAM_DOC_RESULT',CASE WHEN (t.Terms LIKE '%exam%' AND (t.Terms LIKE '%pass%' OR t.Terms LIKE '%result%' OR t.Terms LIKE '%score%')) AND (t.Terms LIKE '%rbt%' OR t.Terms LIKE '%behavior%technician%') THEN 1 ELSE 0 END),
 ('RBT_CERT_DOC',CASE WHEN (t.Terms LIKE '%rbt%certif%' OR t.Terms LIKE '%registered behavior%technician%') AND t.Terms NOT LIKE '%course%' AND t.Terms NOT LIKE '%40%hour%' THEN 1 ELSE 0 END)
 )v(Kind,Hit) WHERE v.Hit=1
)
INSERT #V5_E SELECT h.Kind,r.ResourceId,r.ProviderId,r.EventAt,0 FROM Hits h JOIN R r ON r.ResourceId=h.ResourceId;
-- Certification date is a date, not exam date or timestamp of CR update.
INSERT #V5_E SELECT 'RBT_CERT_DATE',c.CertificationId,c.CertificationContactId,CAST(c.CertificationCertificationDate AS datetime2(3)),1
FROM STG.Certifications c JOIN #V5_P p ON p.ProviderId=c.CertificationContactId
WHERE c.OrganizationId=@Org AND c.CertificationId>0 AND c.CertificationCertificationDate BETWEEN @History AND CONVERT(date,@AsOf)
AND (LOWER(c.CertificationName) LIKE '%rbt%' OR LOWER(c.CertificationName) LIKE '%registered behavior%technician%')
AND NOT EXISTS(SELECT 1 FROM STG.Certifications x WHERE x.OrganizationId=@Org AND x.CertificationId=c.CertificationId GROUP BY x.CertificationId HAVING COUNT_BIG(*)>1);
-- Historical additions, not just current active labels. Exclude invalid intervals.
INSERT #V5_E SELECT v.Kind,b.ContactEntityLabelId,b.contactId,b.labelAddedOn,0
FROM STG.ContactEntityLabel b JOIN #V5_P p ON p.ProviderId=b.contactId
JOIN (VALUES(1101782,'RBT_TAG'),(1005296,'DIRECTOR_TAG'),(1063703,'RHE_TAG'),(919379,'ONBOARDING_TAG'))v(LabelId,Kind) ON v.LabelId=b.labelId
WHERE b.labelOrganizationId=@Org AND b.ContactEntityLabelId>0 AND b.labelAddedOn BETWEEN @History AND @AsOf
AND (b.labelRemovedOn IS NULL OR b.labelRemovedOn>=b.labelAddedOn)
AND NOT EXISTS(SELECT 1 FROM STG.ContactEntityLabel x WHERE x.labelOrganizationId=@Org AND x.ContactEntityLabelId=b.ContactEntityLabelId GROUP BY x.ContactEntityLabelId HAVING COUNT_BIG(*)>1);
CREATE UNIQUE CLUSTERED INDEX IX_E ON #V5_E(Kind,EventId);
CREATE INDEX IX_EProvider ON #V5_E(ProviderId,Kind,EventAt) INCLUDE(EventId,DateOnly);


-- V5: first recorded RBT label addition over ALL available history, not just 2025+.
-- Invalid intervals and duplicate bridge keys are excluded; report incomplete history separately.
SELECT b.contactId ProviderId,b.ContactEntityLabelId EventId,b.labelAddedOn AddedAt,b.labelRemovedOn RemovedAt
INTO #V5_TagHistory FROM STG.ContactEntityLabel b JOIN #V5_P p ON p.ProviderId=b.contactId
WHERE b.labelOrganizationId=@Org AND b.labelId=1101782 AND b.ContactEntityLabelId>0
 AND b.labelAddedOn<=@AsOf AND (b.labelRemovedOn IS NULL OR b.labelRemovedOn>=b.labelAddedOn)
 AND NOT EXISTS(SELECT 1 FROM STG.ContactEntityLabel x WHERE x.labelOrganizationId=@Org AND x.ContactEntityLabelId=b.ContactEntityLabelId GROUP BY x.ContactEntityLabelId HAVING COUNT_BIG(*)>1);
CREATE INDEX IX_TagHistory ON #V5_TagHistory(ProviderId,AddedAt) INCLUDE(EventId,RemovedAt);
;WITH H AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY ProviderId ORDER BY AddedAt,EventId) rn FROM #V5_TagHistory)
INSERT #V5_E SELECT 'RBT_FIRST_OBSERVED_TAG',EventId,ProviderId,AddedAt,0 FROM H WHERE rn=1;
-- All accepted course templates, including historical variants validated in residual QA.
INSERT #V5_E SELECT 'COURSE_ALL_START',TaskId,ProviderId,StartAt,0 FROM #V5_Task WHERE Kind IN ('COURSE','COURSE_LEGACY');
INSERT #V5_E SELECT 'COURSE_ALL_CLOSE',TaskId,ProviderId,EndAt,0 FROM #V5_Task WHERE Kind IN ('COURSE','COURSE_LEGACY') AND EndAt IS NOT NULL;
;WITH C AS (
 SELECT t.*,LEAD(StartAt) OVER(PARTITION BY ProviderId ORDER BY StartAt,TaskId) NextCourseStart,
 COUNT(*) OVER(PARTITION BY ProviderId,StartAt) SameStart
 FROM #V5_Task t WHERE Kind IN ('COURSE','COURSE_LEGACY')
)
SELECT c.TaskId,c.ProviderId,c.TaskTemplateId,c.StartAt,c.EndAt,c.NextCourseStart,c.SameStart,
 MIN(h.AddedAt) FirstAddedAt,
 SUM(CASE WHEN h.AddedAt<c.EndAt THEN 1 ELSE 0 END) PriorAdds,
 SUM(CASE WHEN h.AddedAt<=c.EndAt AND (h.RemovedAt IS NULL OR h.RemovedAt>c.EndAt) THEN 1 ELSE 0 END) ActiveAtClose,
 SUM(CASE WHEN h.AddedAt>=c.EndAt AND h.AddedAt<=DATEADD(day,180,c.EndAt) AND (c.NextCourseStart IS NULL OR h.AddedAt<c.NextCourseStart) THEN 1 ELSE 0 END) FutureAdds,
 CASE WHEN c.NextCourseStart IS NOT NULL AND c.NextCourseStart<=c.EndAt THEN 1 ELSE 0 END OverlapCourse,
 CASE WHEN DATEADD(day,180,c.EndAt)<=@AsOf AND (c.NextCourseStart IS NULL OR c.NextCourseStart>=DATEADD(day,180,c.EndAt)) THEN 1 ELSE 0 END Full180
INTO #V5_CourseQA FROM C c
LEFT JOIN #V5_TagHistory h ON h.ProviderId=c.ProviderId
WHERE c.EndAt>=@From AND c.EndAt<@To
GROUP BY c.TaskId,c.ProviderId,c.TaskTemplateId,c.StartAt,c.EndAt,c.NextCourseStart,c.SameStart;
-- Check whether the first observed label truly follows the closed course in the bounded episode.
-- Same instant is separated; dates are not target compliance.
;WITH Q AS (
 SELECT *,CASE WHEN SameStart>1 OR OverlapCourse=1 THEN 'AMBIGUOUS_COURSE'
 WHEN PriorAdds>0 THEN 'PRIOR_RBT_LABEL'
 WHEN FirstAddedAt=EndAt THEN 'SAME_TIMESTAMP'
 WHEN FirstAddedAt>EndAt AND FirstAddedAt<=DATEADD(day,180,EndAt) AND (NextCourseStart IS NULL OR FirstAddedAt<NextCourseStart) THEN 'FIRST_OBSERVED_AFTER_COURSE'
 WHEN Full180=1 THEN 'NO_FIRST_LABEL_IN_FULL_WINDOW'
 ELSE 'WINDOW_INCOMPLETE_OR_NEXT_COURSE' END Classification
 FROM #V5_CourseQA
)
INSERT #Review
SELECT 21,q.ProviderId,q.TaskTemplateId,q.TaskId,q.EndAt,N'Course task closed',
 CASE WHEN q.Classification='FIRST_OBSERVED_AFTER_COURSE' THEN h.EventId END,
 CASE WHEN q.Classification='FIRST_OBSERVED_AFTER_COURSE' THEN h.EventAt END,N'First observed RBT tag',
 'STG.Task','STG.ContactEntityLabel',q.Classification,
 CASE WHEN q.Classification='FIRST_OBSERVED_AFTER_COURSE' THEN 'Observed' ELSE 'Unknown' END,
 CASE WHEN q.Classification='FIRST_OBSERVED_AFTER_COURSE' THEN CAST(DATEDIFF_BIG(second,q.EndAt,h.EventAt)/86400.0 AS decimal(19,8)) END,
 CASE WHEN q.Classification='FIRST_OBSERVED_AFTER_COURSE' THEN 1 END,NULL,'SECOND'
FROM Q q LEFT JOIN #V5_E h ON h.ProviderId=q.ProviderId AND h.Kind='RBT_FIRST_OBSERVED_TAG';
-- F01: course task creation -> strict document candidate during course. Do not reuse documents.
;WITH Hit AS (
 SELECT c.TaskId,c.ProviderId,c.TaskTemplateId,c.StartAt,c.EndAt,e.EventId,e.EventAt,
 COUNT(*) OVER(PARTITION BY c.TaskId) EndCount,
 COUNT(*) OVER(PARTITION BY e.EventId) EndUses,
 ROW_NUMBER() OVER(PARTITION BY c.TaskId ORDER BY e.EventAt,e.EventId) rn
 FROM #V5_CourseQA c JOIN #V5_E e ON e.ProviderId=c.ProviderId AND e.Kind='COURSE_DOC_STRICT'
 AND e.EventAt BETWEEN c.StartAt AND c.EndAt AND (c.NextCourseStart IS NULL OR e.EventAt<c.NextCourseStart)
 WHERE c.SameStart=1 AND c.OverlapCourse=0
)
INSERT #Review
SELECT 23,c.ProviderId,c.TaskTemplateId,c.TaskId,c.StartAt,N'Course task created',
 CASE WHEN h.EndCount=1 AND h.EndUses=1 THEN h.EventId END,
 CASE WHEN h.EndCount=1 AND h.EndUses=1 THEN h.EventAt END,N'Course certificate resource created',
 'STG.Task','STG.Resource',CASE WHEN c.SameStart>1 OR c.OverlapCourse=1 THEN 'AMBIGUOUS_COURSE' WHEN h.EndCount=1 AND h.EndUses=1 THEN 'STRICT_METADATA_CANDIDATE' WHEN h.EventId IS NOT NULL THEN 'AMBIGUOUS_DOCUMENT' ELSE 'NO_STRICT_DOCUMENT_DURING_TASK' END,
 CASE WHEN h.EndCount=1 AND h.EndUses=1 THEN 'Observed' ELSE 'Unknown' END,
 CASE WHEN h.EndCount=1 AND h.EndUses=1 THEN CAST(DATEDIFF_BIG(second,c.StartAt,h.EventAt)/86400.0 AS decimal(19,8)) END,
 CASE WHEN h.EndCount=1 AND h.EndUses=1 THEN 1 END,NULL,'SECOND'
FROM #V5_CourseQA c LEFT JOIN Hit h ON h.TaskId=c.TaskId AND h.rn=1;
SELECT * INTO #V5_Rules FROM (VALUES ('V5_06_F10','RBT_CERT_DATE','RBT_FIRST_OBSERVED_TAG',90))v(ResultSet,StartKind,EndKind,WindowDays);
-- Anchor episode guard: next event of the SAME start kind. Cross-kind repeat diagnostics below.
-- Ties are flagged and cannot be considered unambiguous; not a true episode ID.
SELECT e.*,LEAD(EventAt) OVER(PARTITION BY ProviderId,Kind ORDER BY EventAt,EventId) NextAnchor,
 COUNT(*) OVER(PARTITION BY ProviderId,Kind,EventAt) SameTimeAnchors,
 COUNT(*) OVER(PARTITION BY ProviderId,Kind) ProviderAnchorCount
INTO #V5_A FROM #V5_E e WHERE EXISTS(SELECT 1 FROM #V5_Rules r WHERE r.StartKind=e.Kind);
CREATE INDEX IX_A ON #V5_A(Kind,ProviderId,EventAt);

-- Match candidates after anchor, before the next same-kind anchor and diagnostic horizon.
-- For certification dates, use calendar-day comparison and flag same-day precision.
-- BeforeAnchor30d and beyond-bound diagnostics reveal reversed / truncated sequences.
;WITH CandidateFlags AS (
 SELECT r.ResultSet,r.StartKind,r.EndKind,a.EventId AnchorId,e.EventId CandidateId,
 CASE WHEN a.DateOnly=1 OR e.DateOnly=1 THEN CASE WHEN CONVERT(date,e.EventAt)>=CONVERT(date,a.EventAt) THEN 1 ELSE 0 END ELSE CASE WHEN e.EventAt>=a.EventAt THEN 1 ELSE 0 END END IsAfter,
 CASE WHEN a.DateOnly=1 OR e.DateOnly=1 THEN CASE WHEN CONVERT(date,e.EventAt)<=CONVERT(date,DATEADD(day,r.WindowDays,a.EventAt)) THEN 1 ELSE 0 END ELSE CASE WHEN e.EventAt<=DATEADD(day,r.WindowDays,a.EventAt) THEN 1 ELSE 0 END END InWindow,
 CASE WHEN a.NextAnchor IS NULL THEN 1 WHEN a.DateOnly=1 OR e.DateOnly=1 THEN CASE WHEN CONVERT(date,e.EventAt)<CONVERT(date,a.NextAnchor) THEN 1 ELSE 0 END ELSE CASE WHEN e.EventAt<a.NextAnchor THEN 1 ELSE 0 END END BeforeNext,
 CASE WHEN e.EventAt>=DATEADD(day,-30,a.EventAt) THEN 1 ELSE 0 END InPrior30,
 CASE WHEN (a.DateOnly=1 OR e.DateOnly=1) AND CONVERT(date,e.EventAt)=CONVERT(date,a.EventAt) THEN 1 ELSE 0 END IsSameDayDateOnly
 FROM #V5_Rules r JOIN #V5_A a ON a.Kind=r.StartKind
 LEFT JOIN #V5_E e ON e.ProviderId=a.ProviderId AND e.Kind=r.EndKind
 AND e.EventAt>=DATEADD(day,-31,a.EventAt) AND e.EventAt<DATEADD(day,r.WindowDays+1,a.EventAt)
 WHERE a.EventAt>=@From AND a.EventAt<@To AND a.EventAt<=@AsOf
), CandidateCounts AS (
 SELECT ResultSet,StartKind,EndKind,AnchorId,
 SUM(CASE WHEN CandidateId IS NOT NULL AND IsAfter=1 AND InWindow=1 AND BeforeNext=1 THEN 1 ELSE 0 END) Candidates,
 SUM(CASE WHEN CandidateId IS NOT NULL AND IsAfter=0 AND InPrior30=1 THEN 1 ELSE 0 END) BeforeAnchor30d,
 SUM(CASE WHEN CandidateId IS NOT NULL AND IsAfter=1 AND InWindow=1 AND BeforeNext=0 THEN 1 ELSE 0 END) ExcludedByNextAnchor,
 SUM(CASE WHEN CandidateId IS NOT NULL AND IsAfter=1 AND InWindow=1 AND BeforeNext=1 AND IsSameDayDateOnly=1 THEN 1 ELSE 0 END) SameDayDateOnly
 FROM CandidateFlags GROUP BY ResultSet,StartKind,EndKind,AnchorId
)
SELECT r.ResultSet,r.StartKind,r.EndKind,r.WindowDays,a.ProviderId,a.EventId AnchorId,a.EventAt AnchorAt,
 a.DateOnly AnchorDateOnly,a.NextAnchor,a.SameTimeAnchors,a.ProviderAnchorCount,
 CASE WHEN DATEADD(day,r.WindowDays,a.EventAt)<=@AsOf AND (a.NextAnchor IS NULL OR a.NextAnchor>=DATEADD(day,r.WindowDays,a.EventAt)) THEN 1 ELSE 0 END FullWindowObserved,
 q.Candidates,q.BeforeAnchor30d,q.ExcludedByNextAnchor,q.SameDayDateOnly,
 f.EventId EndId,f.EventAt EndAt,f.DateOnly EndDateOnly
INTO #V5_Pairs FROM #V5_Rules r JOIN #V5_A a ON a.Kind=r.StartKind
JOIN CandidateCounts q ON q.ResultSet=r.ResultSet AND q.StartKind=r.StartKind AND q.EndKind=r.EndKind AND q.AnchorId=a.EventId
OUTER APPLY (
 SELECT TOP(1) e.EventId,e.EventAt,e.DateOnly FROM #V5_E e
 WHERE e.ProviderId=a.ProviderId AND e.Kind=r.EndKind
 AND (CASE WHEN a.DateOnly=1 OR e.DateOnly=1 THEN CASE WHEN CONVERT(date,e.EventAt)>=CONVERT(date,a.EventAt) AND CONVERT(date,e.EventAt)<=CONVERT(date,DATEADD(day,r.WindowDays,a.EventAt)) AND (a.NextAnchor IS NULL OR CONVERT(date,e.EventAt)<CONVERT(date,a.NextAnchor)) THEN 1 ELSE 0 END
 ELSE CASE WHEN e.EventAt>=a.EventAt AND e.EventAt<=DATEADD(day,r.WindowDays,a.EventAt) AND (a.NextAnchor IS NULL OR e.EventAt<a.NextAnchor) THEN 1 ELSE 0 END END)=1
 ORDER BY e.EventAt,e.EventId
)f
WHERE a.EventAt>=@From AND a.EventAt<@To AND a.EventAt<=@AsOf;

-- Reuse is checked within each alternative rule, not across intentionally competing rules.
SELECT ResultSet,StartKind,EndKind,EndId,COUNT(*) ReuseCount INTO #V5_Reuse
FROM #V5_Pairs WHERE EndId IS NOT NULL GROUP BY ResultSet,StartKind,EndKind,EndId;
SELECT p.*,COALESCE(u.ReuseCount,0) ReuseCount,
 CASE WHEN p.EndId IS NULL THEN NULL WHEN p.AnchorDateOnly=1 OR p.EndDateOnly=1 THEN CAST(DATEDIFF(day,CONVERT(date,p.AnchorAt),CONVERT(date,p.EndAt)) AS decimal(19,4))
 ELSE CAST(DATEDIFF_BIG(second,p.AnchorAt,p.EndAt)/86400.0 AS decimal(19,4)) END DaysDiagnostic
INTO #V5_R FROM #V5_Pairs p LEFT JOIN #V5_Reuse u ON u.ResultSet=p.ResultSet AND u.StartKind=p.StartKind AND u.EndKind=p.EndKind AND u.EndId=p.EndId;

INSERT #Review
SELECT 22,ProviderId,NULL,AnchorId,AnchorAt,N'RBT certification date',
 CASE WHEN Candidates=1 AND ReuseCount=1 AND SameTimeAnchors=1 AND SameDayDateOnly=0 THEN EndId END,
 CASE WHEN Candidates=1 AND ReuseCount=1 AND SameTimeAnchors=1 AND SameDayDateOnly=0 THEN EndAt END,N'First observed RBT tag',
 'STG.Certifications','STG.ContactEntityLabel',
 CASE WHEN EndId IS NULL THEN CASE WHEN FullWindowObserved=1 THEN 'NO_MATCH_FULL_WINDOW' ELSE 'WINDOW_INCOMPLETE' END
 WHEN SameDayDateOnly>0 THEN 'DATE_ONLY_SAME_DAY' WHEN Candidates<>1 OR ReuseCount<>1 OR SameTimeAnchors<>1 THEN 'AMBIGUOUS_PAIR' ELSE 'UNIQUE_DATE_PAIR' END,
 CASE WHEN EndId IS NOT NULL AND Candidates=1 AND ReuseCount=1 AND SameTimeAnchors=1 AND SameDayDateOnly=0 THEN 'Observed' ELSE 'Unknown' END,
 CASE WHEN EndId IS NOT NULL AND Candidates=1 AND ReuseCount=1 AND SameTimeAnchors=1 AND SameDayDateOnly=0 THEN DaysDiagnostic END,
 CASE WHEN EndId IS NOT NULL AND Candidates=1 AND ReuseCount=1 AND SameTimeAnchors=1 AND SameDayDateOnly=0 THEN 1 END,NULL,'CALENDAR_DAY'
FROM #V5_R;
DROP TABLE IF EXISTS #V5_P,#V5_M,#V5_Task0,#V5_Task,#V5_E,#V5_A,#V5_Rules,#V5_Pairs,#V5_R,#V5_Reuse,#V5_TagHistory,#V5_CourseQA,#V5_CohortPairs,#V5_DirectorLabels;

-- V7 comment pairs and evidence
DROP TABLE IF EXISTS #V7_P,#V7_T0,#V7_T,#V7_C0,#V7_C,#V7_Rule,#V7_Hit,#V7_Ev,#V7_FirstEvent,#V7_PairRule,#V7_Anchor,#V7_Candidates,#V7_Chosen,#V7_Reuse,#V7_Summary;
SELECT p.ProviderId INTO #V7_P FROM STG.Provider p
WHERE p.ProviderOrganizationId=@Org AND p.ProviderId>0
AND NOT EXISTS(SELECT 1 FROM STG.Client c WHERE c.ClientOrganizationId=@Org AND c.ClientId=p.ProviderId)
GROUP BY p.ProviderId HAVING COUNT_BIG(*)=1;
CREATE UNIQUE CLUSTERED INDEX IX_P ON #V7_P(ProviderId);
SELECT t.TaskId,t.TaskTemplateId,p.ProviderId,t.TaskCreationDate StartAt,
 LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(CONVERT(nvarchar(4000),t.TaskName),NCHAR(160),N' '),NCHAR(9),N' '),NCHAR(13),N' '),NCHAR(10),N' ')))) AS NormalName,
 CASE WHEN t.TaskCompletedDate BETWEEN t.TaskCreationDate AND @AsOf THEN t.TaskCompletedDate END EndAt,
 CASE WHEN t.TaskCompletedDate<t.TaskCreationDate THEN 1 ELSE 0 END InvalidEnd,
 CASE WHEN t.TaskTemplateId IN (19028,19029,19030) THEN 'TERMINATION'
 WHEN t.TaskTemplateId IN (20098,21227,21949,20099,21947,21950,20100,20925,20682,21315,18699,21010,21316) THEN 'TRAINING_OR_MIXED'
 WHEN t.TaskTemplateId IN (18696,20096,21307,18698,20097,21314,15446,12273,12274,13579,15389) THEN 'ONBOARDING'
 WHEN t.TaskTemplateId IN (13823,19300) THEN 'SCHEDULING' ELSE 'OTHER_PROVIDER_TASK' END TaskFamily
INTO #V7_T0 FROM STG.Task t JOIN #V7_P p ON p.ProviderId=t.TaskOnBehalfOfContactId
WHERE t.TaskOrganizationId=@Org AND t.TaskId>0 AND t.TaskIsDeleted=0
 AND (t.TaskStatus IS NULL OR t.TaskStatus<>'Cancelled')
 AND t.TaskCreationDate>=@History AND t.TaskCreationDate<@To AND t.TaskCreationDate<=@AsOf;
;WITH D AS (SELECT x.TaskId FROM STG.Task x JOIN (SELECT DISTINCT TaskId FROM #V7_T0) k ON k.TaskId=x.TaskId
 WHERE x.TaskOrganizationId=@Org GROUP BY x.TaskId HAVING COUNT_BIG(*)>1)
SELECT t.*,CAST(CASE
 WHEN TaskTemplateId=21227 AND NormalName=N'1. call level 1 bt and send documents' THEN N'1. Call Level 1 BT and Send Documents'
 WHEN TaskTemplateId=21227 AND NormalName=N'2. finish employment documents' THEN N'2. Finish employment documents'
 WHEN TaskTemplateId=21227 AND NormalName=N'3. follow up/complete 40-hour course' THEN N'3. Follow up/Complete 40-hour Course'
 WHEN TaskTemplateId=21949 AND NormalName=N'1. follow up on rbt course completion' THEN N'1. Follow up on RBT Course Completion'
 WHEN TaskTemplateId=20098 AND NormalName IN (N'1. follow up/complete 40 hours course',N'1. follow up/complete 40-hour course') THEN N'Legacy 40-hour course'
 WHEN TaskTemplateId=19028 AND NormalName=N'1. document and terminate in systems' THEN N'1. Document and Terminate in systems'
 WHEN TaskTemplateId=21950 AND NormalName=N'3. submit rbt app & schedule exam' THEN N'3. Submit RBT App & Schedule Exam'
 ELSE N'OTHER_NAME_NOT_CLASSIFIED' END AS nvarchar(150)) AS NameGroup INTO #V7_T FROM #V7_T0 t WHERE NOT EXISTS(SELECT 1 FROM D WHERE D.TaskId=t.TaskId);
CREATE UNIQUE CLUSTERED INDEX IX_T ON #V7_T(TaskId);
-- Restrict to 2026 comments. Keep deletion flags explicit; no text in outputs.
SELECT c.TaskCommentId,c.TaskId,c.TaskCommentCreationDate CommentAt,c.TaskCommentCreatedByContactId AuthorId,
 c.TaskCommentIsDeleted,c.TaskCommentDeletedDate,
 LOWER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(CONVERT(nvarchar(max),c.TaskCommentDescription),NCHAR(160),N' '),NCHAR(13),N' '),NCHAR(10),N' '),NCHAR(9),N' ')))) Body
INTO #V7_C0 FROM STG.TaskComments c JOIN #V7_T t ON t.TaskId=c.TaskId
WHERE c.TaskCommentOrganizationId=@Org AND c.TaskCommentCreationDate>=@From
 AND c.TaskCommentCreationDate<@To AND c.TaskCommentCreationDate<=@AsOf;
;WITH D AS (SELECT x.TaskCommentId FROM STG.TaskComments x JOIN (SELECT DISTINCT TaskCommentId FROM #V7_C0 WHERE TaskCommentId>0) k ON k.TaskCommentId=x.TaskCommentId
 WHERE x.TaskCommentOrganizationId=@Org GROUP BY x.TaskCommentId HAVING COUNT_BIG(*)>1)
SELECT c.TaskCommentId,c.TaskId,c.CommentAt,c.AuthorId,
 CONCAT(N' ',REPLACE(REPLACE(REPLACE(REPLACE(c.Body,N'&nbsp;',N' '),N'  ',N' '),N'  ',N' '),N'  ',N' '),N' ') Body
INTO #V7_C FROM #V7_C0 c WHERE c.TaskCommentId>0 AND c.TaskCommentIsDeleted=0
 AND c.TaskCommentDeletedDate IS NULL AND NULLIF(c.Body,N'') IS NOT NULL
 AND NOT EXISTS(SELECT 1 FROM D WHERE D.TaskCommentId=c.TaskCommentId);
CREATE UNIQUE CLUSTERED INDEX IX_C ON #V7_C(TaskCommentId);
CREATE INDEX IX_C_Task ON #V7_C(TaskId,CommentAt);

-- Exact known task names only in the output; arbitrary task titles stay OTHER.
CREATE TABLE #V7_Rule(Kind varchar(30),A nvarchar(100),B nvarchar(100),Phrase nvarchar(150));
INSERT #V7_Rule VALUES
 ('OFFER_SENT',N'offer letter',N'sent',N'offer letter sent'),
 ('OFFER_SENT',N'offer letter',N'sent',N'sent the offer letter'),
 ('OFFER_SENT',N'offer letter',N'sent',N'sent offer letter'),
 ('OFFER_SENT',N'offer letter',N'emailed',N'emailed the offer letter'),
 ('OFFER_SIGNED',N'offer letter',N'signed',N'signed offer letter received'),
 ('OFFER_SIGNED',N'offer letter',N'signed',N'received signed offer letter'),
 ('OFFER_SIGNED',N'offer letter',N'signed',N'offer letter signed'),
 ('OFFER_UPLOADED',N'signed offer',N'uploaded',N'signed offer letter uploaded'),
 ('EXAM_PASS',N'exam',N'passed',N'passed the exam'),
 ('EXAM_PASS',N'exam',N'passed',N'passed rbt exam'),
 ('EXAM_PASS',N'exam',N'passed',N'exam passed'),
 ('EXAM_COMPLETE',N'exam',N'completed',N'completed the exam'),
 ('EXAM_COMPLETE',N'exam',N'completed',N'exam completed'),
 ('EXAM_FAIL',N'exam',N'failed',N'failed the exam'),
 ('CREDENTIALS',N'credentials',N'sent',N'credentials sent'),
 ('CREDENTIALS',N'credentials',N'emailed',N'credentials emailed'),
 ('TRAINING_LINK',N'training link',N'sent',N'training link sent'),
 ('TRAINING_LINK',N'training link',N'sent',N'sent training link'),
 ('EMAIL_DELETED',N'email',N'deleted',N'email deleted'),
 ('EMAIL_DELETED',N'email',N'deleted',N'deleted email'),
 ('OFFER_RESCINDED',N'offer',N'rescinded',N'offer rescinded'),
 ('OFFER_RESCINDED',N'offer',N'rescinded',N'rescinded the offer'),
 ('COURSE_INCOMPLETE',N'course',N'not completed',N'course not completed'),
 ('COURSE_INCOMPLETE',N'course',N'incomplete',N'incomplete course'),
 ('COURSE_INCOMPLETE',N'training',N'dropped out',N'dropped out of training');
-- Broad candidate rules reproduced where possible; contiguous wording is a separate flag.
SELECT r.Kind,c.TaskCommentId,c.TaskId,MAX(CASE WHEN CHARINDEX(r.Phrase,c.Body)>0 THEN 1 ELSE 0 END) StrongPhrase
INTO #V7_Hit FROM #V7_C c JOIN #V7_Rule r ON CHARINDEX(r.A,c.Body)>0 AND CHARINDEX(r.B,c.Body)>0
GROUP BY r.Kind,c.TaskCommentId,c.TaskId;
SELECT h.Kind,c.TaskCommentId,c.TaskId,t.ProviderId,t.TaskTemplateId,t.TaskFamily,t.NameGroup,t.StartAt,t.EndAt,c.CommentAt,
 h.StrongPhrase,
 CASE WHEN c.Body LIKE N'%not %' OR c.Body LIKE N'%pending%' OR c.Body LIKE N'%please%' OR c.Body LIKE N'%need to%'
 OR c.Body LIKE N'%will %' OR c.Body LIKE N'%reminder%' OR c.Body LIKE N'%unable%' OR c.Body LIKE N'%waiting%'
 OR c.Body LIKE N'%to be %' OR c.Body LIKE N'%?%' OR c.Body LIKE N'%should %' OR c.Body LIKE N'%if %' OR c.Body LIKE N'%haven''t%'
 OR c.Body LIKE N'%hasn''t%' OR c.Body LIKE N'%didn''t%' OR (h.Kind='EXAM_PASS' AND c.Body LIKE N'%failed%') THEN 1 ELSE 0 END ContextFlag,
 CASE WHEN c.CommentAt>=t.StartAt AND t.InvalidEnd=0 THEN 1 ELSE 0 END Chronological,
 CASE WHEN c.CommentAt BETWEEN t.StartAt AND t.EndAt THEN 1 ELSE 0 END WithinClosed
INTO #V7_Ev FROM #V7_Hit h JOIN #V7_C c ON c.TaskCommentId=h.TaskCommentId JOIN #V7_T t ON t.TaskId=c.TaskId;
CREATE INDEX IX_Ev ON #V7_Ev(Kind,ProviderId,CommentAt);
-- First unflagged chronological comment per kind and task (not necessarily true first action).
;WITH R AS (SELECT *,ROW_NUMBER() OVER(PARTITION BY Kind,TaskId ORDER BY CommentAt,TaskCommentId) rn
 FROM #V7_Ev WHERE ContextFlag=0 AND Chronological=1 AND Kind<>'EXAM_FAIL')
SELECT Kind,TaskId,ProviderId,TaskCommentId,CommentAt,StrongPhrase INTO #V7_FirstEvent FROM R WHERE rn=1;
-- Cohorts: offer and credential comments in 2026; course tasks created AND closed in 2026.
CREATE TABLE #V7_PairRule(RuleCode varchar(50) PRIMARY KEY,StartKind varchar(30),EndKind varchar(30),WindowDays int,SameTask bit);
INSERT #V7_PairRule VALUES
 ('O07_F02_SAME_PROVIDER','OFFER_SENT','OFFER_SIGNED',90,0),
 ('F08_COURSE_PASS','COURSE_CLOSE','EXAM_PASS',180,0),
 ('O03_CREDENTIALS_LINK_SAME_TASK','CREDENTIALS','TRAINING_LINK',30,1);
;WITH E AS (
 SELECT Kind,TaskId,ProviderId,TaskCommentId StartCommentId,CommentAt StartEvent,StrongPhrase FROM #V7_FirstEvent
 WHERE Kind IN ('OFFER_SENT','CREDENTIALS')
 UNION ALL
 SELECT 'COURSE_CLOSE',TaskId,ProviderId,CAST(NULL AS bigint),EndAt,0 FROM #V7_T
 WHERE StartAt>=@From AND EndAt>=@From AND EndAt<@To AND NameGroup IN
 (N'3. Follow up/Complete 40-hour Course',N'1. Follow up on RBT Course Completion',N'Legacy 40-hour course')
), B AS (SELECT *,LEAD(StartEvent) OVER(PARTITION BY Kind,ProviderId ORDER BY StartEvent,TaskId) NextStart FROM E)
SELECT IDENTITY(bigint,1,1) AnchorId,r.RuleCode,r.EndKind,r.WindowDays,r.SameTask,b.* INTO #V7_Anchor
FROM B b JOIN #V7_PairRule r ON r.StartKind=b.Kind;
-- Join first, then aggregate (avoids SQL Server 8124). End candidates use ALL unflagged
-- chronological comments, not just the first per task. Same-provider is diagnostic only.
SELECT a.AnchorId,a.RuleCode,e.TaskCommentId EndCommentId,e.TaskId EndTaskId,e.CommentAt EndEvent,e.StrongPhrase EndStrong,
 ROW_NUMBER() OVER(PARTITION BY a.AnchorId ORDER BY e.CommentAt,e.TaskCommentId) rn,
 COUNT(*) OVER(PARTITION BY a.AnchorId) EndCount
INTO #V7_Candidates FROM #V7_Anchor a JOIN #V7_Ev e ON e.Kind=a.EndKind AND e.ProviderId=a.ProviderId
 AND (a.SameTask=0 OR a.TaskId=e.TaskId) AND e.ContextFlag=0 AND e.Chronological=1
 AND e.CommentAt>=a.StartEvent AND e.CommentAt<=DATEADD(day,a.WindowDays,a.StartEvent)
 AND (a.NextStart IS NULL OR e.CommentAt<a.NextStart);
SELECT * INTO #V7_Chosen FROM #V7_Candidates WHERE rn=1;
SELECT RuleCode,EndCommentId,COUNT(*) EndUses INTO #V7_Reuse FROM #V7_Chosen GROUP BY RuleCode,EndCommentId;
SELECT a.RuleCode,a.AnchorId,a.ProviderId,a.StartEvent,a.WindowDays,a.NextStart,c.EndEvent,c.EndCount,c.EndStrong,
 ISNULL(r.EndUses,0) EndUses,CASE WHEN c.EndTaskId=a.TaskId THEN 1 ELSE 0 END SameTaskMatch,
 CASE WHEN c.EndEvent IS NOT NULL THEN CAST(DATEDIFF_BIG(second,a.StartEvent,c.EndEvent)/86400.0 AS decimal(19,6)) END DaysDiagnostic
INTO #V7_Summary FROM #V7_Anchor a LEFT JOIN #V7_Chosen c ON c.AnchorId=a.AnchorId
LEFT JOIN #V7_Reuse r ON r.RuleCode=c.RuleCode AND r.EndCommentId=c.EndCommentId;
-- Exploratory paired events. Only unique candidate + non-reused end gets duration.
INSERT #Review
SELECT CASE a.RuleCode WHEN 'O07_F02_SAME_PROVIDER' THEN 24 WHEN 'F08_COURSE_PASS' THEN 25 ELSE 26 END,
 a.ProviderId,t.TaskTemplateId,COALESCE(a.StartCommentId,a.TaskId),a.StartEvent,
 CASE a.RuleCode WHEN 'O07_F02_SAME_PROVIDER' THEN N'Offer sent candidate comment' WHEN 'F08_COURSE_PASS' THEN N'Course task closed' ELSE N'Credentials candidate comment' END,
 CASE WHEN s.EndCount=1 AND s.EndUses=1 THEN ch.EndCommentId END,
 CASE WHEN s.EndCount=1 AND s.EndUses=1 THEN ch.EndEvent END,
 CASE a.RuleCode WHEN 'O07_F02_SAME_PROVIDER' THEN N'Signed offer candidate comment' WHEN 'F08_COURSE_PASS' THEN N'Exam passed candidate comment' ELSE N'Training link candidate comment' END,
 CASE WHEN a.StartCommentId IS NULL THEN 'STG.Task' ELSE 'STG.TaskComments' END,'STG.TaskComments',
 CASE WHEN s.EndCount=1 AND s.EndUses=1 THEN CASE WHEN s.EndStrong=1 THEN 'UNIQUE_STRICT_END_CANDIDATE' ELSE 'UNIQUE_BROAD_END_CANDIDATE' END
 WHEN s.EndEvent IS NOT NULL THEN 'AMBIGUOUS_PAIR' WHEN DATEADD(day,a.WindowDays,a.StartEvent)<=@AsOf AND (a.NextStart IS NULL OR a.NextStart>DATEADD(day,a.WindowDays,a.StartEvent)) THEN 'NO_MATCH_FULL_WINDOW' ELSE 'WINDOW_INCOMPLETE_OR_NEXT_ANCHOR' END,
 CASE WHEN s.EndCount=1 AND s.EndUses=1 THEN 'Observed' ELSE 'Unknown' END,
 CASE WHEN s.EndCount=1 AND s.EndUses=1 THEN s.DaysDiagnostic END,
 CASE WHEN s.EndCount=1 AND s.EndUses=1 THEN 1 END,NULL,'SECOND'
FROM #V7_Anchor a JOIN #V7_Summary s ON s.AnchorId=a.AnchorId JOIN #V7_T t ON t.TaskId=a.TaskId LEFT JOIN #V7_Chosen ch ON ch.AnchorId=a.AnchorId
WHERE a.RuleCode IN ('O07_F02_SAME_PROVIDER','F08_COURSE_PASS','O03_CREDENTIALS_LINK_SAME_TASK');
-- T02: only contiguous, unflagged, in-window candidates on exact termination task.
-- F07: broad study/assigned candidate; no proof of Institute assignment.
;WITH H AS (
 SELECT 27 StepOrder,e.TaskId,e.TaskCommentId,e.CommentAt FROM #V7_Ev e
 WHERE e.Kind='EMAIL_DELETED' AND e.TaskTemplateId=19028 AND e.NameGroup=N'1. Document and Terminate in systems' AND e.StrongPhrase=1 AND e.ContextFlag=0 AND e.WithinClosed=1
 UNION ALL
 SELECT 28,t.TaskId,c.TaskCommentId,c.CommentAt FROM #V7_C c JOIN #V7_T t ON t.TaskId=c.TaskId
 WHERE t.TaskTemplateId=21950 AND t.NameGroup=N'3. Submit RBT App & Schedule Exam' AND c.CommentAt BETWEEN t.StartAt AND t.EndAt
 AND c.Body LIKE N'%study%' AND c.Body LIKE N'%assigned%'
 AND c.Body NOT LIKE N'%not %' AND c.Body NOT LIKE N'%pending%' AND c.Body NOT LIKE N'%please%' AND c.Body NOT LIKE N'%need to%' AND c.Body NOT LIKE N'%will %' AND c.Body NOT LIKE N'%reminder%' AND c.Body NOT LIKE N'%unable%' AND c.Body NOT LIKE N'%waiting%' AND c.Body NOT LIKE N'%to be %' AND c.Body NOT LIKE N'%?%' AND c.Body NOT LIKE N'%should %' AND c.Body NOT LIKE N'%if %' AND c.Body NOT LIKE N'%haven''t%' AND c.Body NOT LIKE N'%hasn''t%' AND c.Body NOT LIKE N'%didn''t%'
), Ranked AS (SELECT *,COUNT(*) OVER(PARTITION BY StepOrder,TaskId) EndCount,ROW_NUMBER() OVER(PARTITION BY StepOrder,TaskId ORDER BY CommentAt,TaskCommentId) rn FROM H)
INSERT #Review
SELECT v.StepOrder,t.ProviderId,t.TaskTemplateId,t.TaskId,t.StartAt,t.NameGroup,
 CASE WHEN h.EndCount=1 THEN h.TaskCommentId END,CASE WHEN h.EndCount=1 THEN h.CommentAt END,
 CASE WHEN v.StepOrder=27 THEN N'Email deletion candidate comment' ELSE N'Study assignment candidate comment' END,
 'STG.Task','STG.TaskComments',CASE WHEN h.EndCount=1 THEN CASE WHEN v.StepOrder=27 THEN 'STRICT_COMMENT_CANDIDATE' ELSE 'BROAD_COMMENT_CANDIDATE' END WHEN h.EndCount>1 THEN 'MULTIPLE_COMMENTS' ELSE 'NO_MATCHING_COMMENT' END,
 CASE WHEN h.EndCount=1 THEN 'Observed' ELSE 'Unknown' END,
 CASE WHEN h.EndCount=1 THEN CAST(DATEDIFF_BIG(second,t.StartAt,h.CommentAt)/86400.0 AS decimal(19,8)) END,
 CASE WHEN h.EndCount=1 THEN 1 END,NULL,'SECOND'
FROM #V7_T t CROSS APPLY (VALUES(CASE WHEN t.TaskTemplateId=19028 AND t.NameGroup=N'1. Document and Terminate in systems' THEN 27 WHEN t.TaskTemplateId=21950 AND t.NameGroup=N'3. Submit RBT App & Schedule Exam' THEN 28 END))v(StepOrder)
LEFT JOIN Ranked h ON h.StepOrder=v.StepOrder AND h.TaskId=t.TaskId AND h.rn=1
WHERE v.StepOrder IS NOT NULL AND t.StartAt>=@From AND t.StartAt<@To;
DROP TABLE IF EXISTS #V7_Summary,#V7_Reuse,#V7_Chosen,#V7_Candidates,#V7_Anchor,#V7_PairRule,#V7_FirstEvent,#V7_Ev,#V7_Hit,#V7_Rule,#V7_C,#V7_C0,#V7_T,#V7_T0,#V7_P;

-- Review output
DROP TABLE IF EXISTS #Catalog;
SELECT ProcessStepOrder,Process,ProcessStep,Principle,MappingIDs,ReviewTier,TargetPlanning,
 CAST(HistoricalTargetDays AS decimal(10,2)) HistoricalTargetDays,CAST(HistoricalTargetCompliance AS decimal(10,4)) HistoricalTargetCompliance
INTO #Catalog FROM (VALUES
(1,N'Onboarding',N'Call BT and Send Documents',N'Ownership',N'O04',N'TASK_BASELINE',N'TARGET_REVIEW',1.96,0.89),
(2,N'Onboarding',N'Verify employment eligibility',N'Ownership',N'O05',N'TASK_BASELINE',N'TARGET_REVIEW',7.14,0.8),
(3,N'Onboarding',N'Set up email and assign trainings',N'Ownership',N'O01/O02',N'TASK_BASELINE',N'TARGET_REVIEW',0.09,0.95),
(4,N'Onboarding',N'Add to accounts and spreadsheets',N'Ownership',N'O06',N'TASK_BASELINE',N'TARGET_REVIEW',0.2,0.91),
(5,N'Field Training',N'Monitor RBT course completion',N'Growth',N'F05',N'TASK_BASELINE',N'HR_DEFINITION_FIRST',24.5,0.7),
(6,N'Field Training',N'Orientation',N'Ownership',N'LEGACY',N'TASK_BASELINE',N'HR_DEFINITION_FIRST',4.33,0.67),
(7,N'Field Training',N'Coordinate RBT Initial Competency Assessment',N'Ownership',N'F06',N'TASK_BASELINE',N'HR_DEFINITION_FIRST',22.58,0.47),
(8,N'Field Training',N'Monitor application submission and RBT exam',N'Growth',N'F08',N'TASK_BASELINE',N'HR_DEFINITION_FIRST',24.5,0.7),
(9,N'Termination',N'Document and Terminate in Systems',N'Revenue Quality',N'T01-T05 (combined only)',N'TASK_BASELINE',N'TARGET_REVIEW',1.11,0.88),
(10,N'Termination',N'Notify Team of Termination',N'Ownership',N'T07',N'TASK_BASELINE',N'TARGET_REVIEW',0.63,0.89),
(11,N'Field Training',N'Activate the employee’s CR profile',N'Ownership',N'F04',N'TASK_BASELINE',N'HR_DEFINITION_FIRST',NULL,NULL),
(12,N'Field Training',N'Add RBT to the BACB account',N'Ownership',N'F11',N'TASK_BASELINE',N'HR_DEFINITION_FIRST',NULL,NULL),
(13,N'Termination',N'Update CR',N'Revenue Quality',N'T06',N'TASK_BASELINE',N'TARGET_REVIEW',NULL,NULL),
(14,N'Field Training',N'Collect training certificates',N'Ownership',N'F01',N'NEW_TASK_PROXY',N'HR_DEFINITION_FIRST',NULL,NULL),
(15,N'Onboarding',N'Schedule new hire technician for services',N'Growth',N'O08 (adjacent)',N'NEW_TASK_PROXY',N'HR_DEFINITION_FIRST',NULL,NULL),
(16,N'Field Training',N'Assign credentialing and next steps',N'Growth',N'F09',N'NEW_TASK_PROXY',N'HR_DEFINITION_FIRST',NULL,NULL),
(17,N'Onboarding',N'Inform Scheduling and assign attendance label',N'Growth',N'O08',N'NEW_TASK_PROXY',N'HR_DEFINITION_FIRST',NULL,NULL),
(18,N'Onboarding',N'Email and CR account setup (LM proxy)',N'Ownership',N'O01',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(19,N'Onboarding',N'Email completion to training task creation (LM proxy)',N'Ownership',N'O02',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(20,N'Onboarding',N'Offer letter sending documentation (NY L1 proxy)',N'Revenue Quality',N'O07',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(21,N'Field Training',N'Course completion to first observed RBT tag',N'Growth',N'F08 (alternative)',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(22,N'Field Training',N'Certification date to first observed RBT tag',N'Ownership',N'F10',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(23,N'Field Training',N'Course task to certificate resource creation',N'Ownership',N'F01',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(24,N'Field Training',N'Offer sent to signed offer documentation',N'Ownership',N'F02 (not upload)',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(25,N'Field Training',N'Course completion to exam pass documentation',N'Growth',N'F08',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(26,N'Onboarding',N'Credentials to training link documentation',N'Ownership',N'O03 (not full task)',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(27,N'Termination',N'Email deletion documentation',N'Revenue Quality',N'T02',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL),
(28,N'Field Training',N'Study assignment documentation',N'Ownership',N'F07',N'EVENT_PILOT',N'EVIDENCE_ONLY',NULL,NULL)
)v(ProcessStepOrder,Process,ProcessStep,Principle,MappingIDs,ReviewTier,TargetPlanning,HistoricalTargetDays,HistoricalTargetCompliance);
-- No current target is approved. Task status and event-pilot status remain different.
 SELECT r.ProviderId,c.Process,c.ProcessStepOrder,c.ProcessStep,c.Principle,r.StartEventID,r.StartEvent,r.StartEventName,
 r.EndEventID,r.EndEvent,r.EndEventName,CAST(r.DurationDays*24 AS decimal(19,6)) DurationHours,
 CAST(r.DurationDays AS decimal(19,6)) DurationDays,r.ValidDuration,
 CAST(r.OpenDays*24 AS decimal(19,6)) OpenHours,CAST(r.OpenDays AS decimal(19,6)) OpenDays,r.ProcessStatus,
 c.MappingIDs,c.ReviewTier,c.TargetPlanning,r.TemplateId,r.EvidenceStatus,r.StartSource,r.EndSource,r.DurationPrecision,
 c.HistoricalTargetDays,c.HistoricalTargetCompliance,CAST(0 AS bit) AS ApprovedForScorecard
 FROM #Review r JOIN #Catalog c ON c.ProcessStepOrder=r.ProcessStepOrder
;
DROP TABLE IF EXISTS #Catalog,#Review;

public with sharing class AbsProjectTemplateCreatorController {
    private static final Set<String> FINAL_JOB_STATUSES = new Set<String>{
        'Completed',
        'Failed',
        'Canceled'
    };

    @AuraEnabled
    public static AbsProjectTemplateCreatorTypes.ValidationResult validateCreateRequest(
        String requestJson
    ) {
        try {
            return new AbsProjectTemplateCreatorService().validateCreateRequest(
                parseRequest(requestJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsProjectTemplateCreatorTypes.StartResult startCreation(String requestJson) {
        try {
            AbsProjectTemplateCreatorTypes.CreateRequest request = parseRequest(requestJson);
            AbsProjectTemplateCreatorTypes.ValidationResult validationResult =
                new AbsProjectTemplateCreatorService().validateCreateRequest(request);
            if (!validationResult.canDeploy) {
                throw new AbsProjectTemplateCreatorService.CreatorException(
                    'Fix the validation issues before deploying.'
                );
            }

            Abs_Project_Template_Creator_Job__c jobRecord =
                new Abs_Project_Template_Creator_Job__c(
                    TemplateName__c = request.templateName,
                    Status__c = 'Queued',
                    ProgressPercent__c = 10,
                    Log__c = 'Validation passed.\nDeployment queued.',
                    CancelRequested__c = false
                );
            insert jobRecord;

            Id asyncApexJobId = System.enqueueJob(
                new AbsProjectTemplateCreatorAsyncJob(jobRecord.Id, requestJson)
            );
            update new Abs_Project_Template_Creator_Job__c(
                Id = jobRecord.Id,
                AsyncApexJobId__c = String.valueOf(asyncApexJobId),
                Status__c = 'Running',
                ProgressPercent__c = 25
            );

            AbsProjectTemplateCreatorTypes.StartResult result =
                new AbsProjectTemplateCreatorTypes.StartResult();
            result.jobRecordId = jobRecord.Id;
            result.asyncApexJobId = asyncApexJobId;
            result.status = 'Running';
            return result;
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption> getProjectUserLookupFields() {
        try {
            return new AbsProjectTemplateCreatorService().getCompatibleProjectUserLookupFields();
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsProjectTemplateCreatorTypes.JobStatus getCreationJobStatus(Id jobRecordId) {
        try {
            if (jobRecordId == null) {
                return null;
            }

            Abs_Project_Template_Creator_Job__c jobRecord = [
                SELECT Id,
                    AsyncApexJobId__c,
                    CancelRequested__c,
                    CompletedAt__c,
                    CreatedTemplateId__c,
                    ErrorMessage__c,
                    Log__c,
                    ProgressPercent__c,
                    Status__c,
                    TemplateName__c
                FROM Abs_Project_Template_Creator_Job__c
                WHERE Id = :jobRecordId
                LIMIT 1
            ];

            AsyncApexJob asyncJob = null;
            if (String.isNotBlank(jobRecord.AsyncApexJobId__c)) {
                Id asyncApexJobId = (Id) jobRecord.AsyncApexJobId__c;
                List<AsyncApexJob> jobs = [
                    SELECT Id, Status, NumberOfErrors, ExtendedStatus
                    FROM AsyncApexJob
                    WHERE Id = :asyncApexJobId
                    LIMIT 1
                ];
                asyncJob = jobs.isEmpty() ? null : jobs[0];
            }

            return toJobStatus(jobRecord, asyncJob);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsProjectTemplateCreatorTypes.TemplateFinalizeResult finalizeCreatedTemplate(
        Id templateId
    ) {
        try {
            return new AbsProjectTemplateCreatorService().finalizeCreatedTemplate(templateId);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static void cancelCreation(Id jobRecordId) {
        try {
            if (jobRecordId == null) {
                return;
            }

            Abs_Project_Template_Creator_Job__c jobRecord = [
                SELECT Id, CancelRequested__c, Log__c, Status__c
                FROM Abs_Project_Template_Creator_Job__c
                WHERE Id = :jobRecordId
                LIMIT 1
            ];
            if (FINAL_JOB_STATUSES.contains(jobRecord.Status__c)) {
                return;
            }

            String nextLog = appendLogLine(jobRecord.Log__c, 'Cancellation requested.');
            update new Abs_Project_Template_Creator_Job__c(
                Id = jobRecord.Id,
                CancelRequested__c = true,
                Log__c = nextLog
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsProjectTemplateCreatorTypes.ScoutResponse generateScoutTemplate(
        String prompt,
        String filesJson
    ) {
        try {
            return new AbsProjectTemplateCreatorScoutService().generateTemplate(
                prompt,
                parseScoutFiles(filesJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsProjectTemplateCreatorTypes.ScoutResponse enhanceScoutPrompt(
        String prompt,
        String contextPrompt
    ) {
        try {
            return new AbsProjectTemplateCreatorScoutService().enhancePrompt(
                prompt,
                contextPrompt
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @TestVisible
    public static AbsProjectTemplateCreatorTypes.CreateRequest parseRequest(String requestJson) {
        if (String.isBlank(requestJson)) {
            return new AbsProjectTemplateCreatorTypes.CreateRequest();
        }

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            (AbsProjectTemplateCreatorTypes.CreateRequest) System.JSON.deserialize(
                requestJson,
                AbsProjectTemplateCreatorTypes.CreateRequest.class
            );
        return request == null
            ? new AbsProjectTemplateCreatorTypes.CreateRequest()
            : request;
    }

    @TestVisible
    static List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> parseScoutFiles(
        String filesJson
    ) {
        if (String.isBlank(filesJson)) {
            return new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>();
        }

        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files =
            (List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>) System.JSON.deserialize(
                filesJson,
                List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>.class
            );
        return files == null
            ? new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
            : files;
    }

    @TestVisible
    static AbsProjectTemplateCreatorTypes.JobStatus toJobStatus(
        Abs_Project_Template_Creator_Job__c jobRecord,
        AsyncApexJob asyncJob
    ) {
        AbsProjectTemplateCreatorTypes.JobStatus status =
            new AbsProjectTemplateCreatorTypes.JobStatus();
        status.jobRecordId = jobRecord.Id;
        status.asyncApexJobId = String.isBlank(jobRecord.AsyncApexJobId__c)
            ? null
            : (Id) jobRecord.AsyncApexJobId__c;
        status.templateName = jobRecord.TemplateName__c;
        status.cancelRequested = jobRecord.CancelRequested__c;
        status.errorMessage = jobRecord.ErrorMessage__c;
        status.createdTemplateId = String.isBlank(jobRecord.CreatedTemplateId__c)
            ? null
            : (Id) jobRecord.CreatedTemplateId__c;
        status.createdTemplateUrl = status.createdTemplateId == null
            ? null
            : '/lightning/r/' +
                AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT +
                '/' +
                status.createdTemplateId +
                '/view';
        status.completedDate = jobRecord.CompletedAt__c;
        status.logLines = splitLog(jobRecord.Log__c);

        String effectiveStatus = jobRecord.Status__c;
        if (!FINAL_JOB_STATUSES.contains(effectiveStatus) && asyncJob != null) {
            if ('Completed'.equalsIgnoreCase(asyncJob.Status)) {
                if (asyncJob.NumberOfErrors == null || asyncJob.NumberOfErrors == 0) {
                    effectiveStatus = 'Completed';
                } else {
                    effectiveStatus = 'Failed';
                    if (String.isBlank(status.errorMessage)) {
                        status.errorMessage = String.isBlank(asyncJob.ExtendedStatus)
                            ? 'The Async Apex job completed with errors.'
                            : asyncJob.ExtendedStatus;
                    }
                }
            } else if ('Processing'.equalsIgnoreCase(asyncJob.Status)) {
                effectiveStatus = 'Running';
            } else if (
                'Queued'.equalsIgnoreCase(asyncJob.Status) ||
                'Preparing'.equalsIgnoreCase(asyncJob.Status) ||
                'Holding'.equalsIgnoreCase(asyncJob.Status)
            ) {
                effectiveStatus = 'Queued';
            } else if ('Aborted'.equalsIgnoreCase(asyncJob.Status)) {
                effectiveStatus = 'Canceled';
            } else if ('Failed'.equalsIgnoreCase(asyncJob.Status)) {
                effectiveStatus = 'Failed';
                if (String.isBlank(status.errorMessage)) {
                    status.errorMessage = String.isBlank(asyncJob.ExtendedStatus)
                        ? 'The Async Apex job failed.'
                        : asyncJob.ExtendedStatus;
                }
            }
        }

        status.status = String.isBlank(effectiveStatus) ? 'Queued' : effectiveStatus;

        if (FINAL_JOB_STATUSES.contains(status.status)) {
            status.progressPercent = 'Completed'.equalsIgnoreCase(status.status) ? 100 : 0;
        } else if (status.cancelRequested) {
            status.progressPercent = 50;
        } else if ('Running'.equalsIgnoreCase(status.status)) {
            status.progressPercent = 50;
        } else {
            status.progressPercent = jobRecord.ProgressPercent__c == null
                ? 10
                : Integer.valueOf(String.valueOf(jobRecord.ProgressPercent__c));
        }

        return status;
    }

    @TestVisible
    static List<String> splitLog(String rawLog) {
        if (String.isBlank(rawLog)) {
            return new List<String>();
        }

        List<String> lines = new List<String>();
        for (String line : rawLog.split('\\n')) {
            if (String.isNotBlank(line)) {
                lines.add(line);
            }
        }
        return lines;
    }

    @TestVisible
    static String appendLogLine(String rawLog, String nextLine) {
        if (String.isBlank(nextLine)) {
            return rawLog;
        }
        return String.isBlank(rawLog) ? nextLine : rawLog + '\n' + nextLine;
    }

    private static AuraHandledException buildHandledException(Exception ex) {
        return new AuraHandledException(ex.getMessage());
    }
}
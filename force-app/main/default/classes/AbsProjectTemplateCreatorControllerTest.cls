@IsTest
private class AbsProjectTemplateCreatorControllerTest {
    private class DummyQueueable implements Queueable {
        public void execute(QueueableContext context) {
        }
    }

    @IsTest
    static void validateCreateRequest_returnsIssuesForBlankPayload() {
        AbsProjectTemplateCreatorTypes.ValidationResult result =
            AbsProjectTemplateCreatorController.validateCreateRequest(null);

        System.assertEquals(false, result.canDeploy);
        System.assertEquals(
            new Set<String>{ 'MISSING_TEMPLATE_NAME', 'NO_ACTIVITY_ROWS' },
            collectCodes(result.issues)
        );
    }

    @IsTest
    static void startCreation_rejectsInvalidPayload() {
        try {
            AbsProjectTemplateCreatorController.startCreation(
                '{"templateName":"","activityRows":[]}'
            );
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }

    @IsTest
    static void finalizeCreatedTemplate_returnsFailureWhenTemplateMissing() {
        AbsProjectTemplateCreatorTypes.TemplateFinalizeResult result =
            AbsProjectTemplateCreatorController.finalizeCreatedTemplate(null);

        System.assertEquals(false, result.success);
        System.assert(String.isNotBlank(result.message));
    }

    @IsTest
    static void getProjectUserLookupFields_returnsOptions() {
        List<AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption> result =
            AbsProjectTemplateCreatorController.getProjectUserLookupFields();

        System.assertNotEquals(null, result);
        for (AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption option : result) {
            System.assert(String.isNotBlank(option.label));
            System.assert(String.isNotBlank(option.apiName));
        }
    }

    @IsTest
    static void getCreationJobStatus_andCancelCreation_useJobRecordFields() {
        Abs_Project_Template_Creator_Job__c jobRecord =
            new Abs_Project_Template_Creator_Job__c(
                TemplateName__c = 'ABS Fiber Template',
                Status__c = 'Completed',
                ProgressPercent__c = 100,
                Log__c = 'Line 1\nLine 2',
                CreatedTemplateId__c = 'a1y000000000001AAA'
            );
        insert jobRecord;

        AbsProjectTemplateCreatorTypes.JobStatus status =
            AbsProjectTemplateCreatorController.getCreationJobStatus(jobRecord.Id);

        System.assertEquals('Completed', status.status);
        System.assertEquals(100, status.progressPercent);
        System.assertEquals('ABS Fiber Template', status.templateName);
        System.assertEquals(2, status.logLines.size());
        System.assert(status.createdTemplateUrl.contains('/lightning/r/'));

        update new Abs_Project_Template_Creator_Job__c(
            Id = jobRecord.Id,
            Status__c = 'Running',
            Log__c = 'Running',
            CancelRequested__c = false
        );

        AbsProjectTemplateCreatorController.cancelCreation(jobRecord.Id);
        Abs_Project_Template_Creator_Job__c canceledRecord = [
            SELECT CancelRequested__c, Log__c
            FROM Abs_Project_Template_Creator_Job__c
            WHERE Id = :jobRecord.Id
        ];
        System.assertEquals(true, canceledRecord.CancelRequested__c);
        System.assert(canceledRecord.Log__c.contains('Cancellation requested.'));
    }

    @IsTest
    static void helperMethods_coverQueuedAndNullBranches() {
        System.assertEquals(
            null,
            AbsProjectTemplateCreatorController.getCreationJobStatus(null)
        );
        AbsProjectTemplateCreatorController.cancelCreation(null);

        AbsProjectTemplateCreatorTypes.CreateRequest blankRequest =
            AbsProjectTemplateCreatorController.parseRequest(null);
        System.assertNotEquals(null, blankRequest);
        System.assertEquals(0, blankRequest.activityRows.size());

        Abs_Project_Template_Creator_Job__c queuedJob =
            new Abs_Project_Template_Creator_Job__c(
                TemplateName__c = 'Queued Template',
                Status__c = 'Queued',
                ProgressPercent__c = 35,
                Log__c = 'Line 1\n\nLine 2',
                AsyncApexJobId__c = '707000000000001AAA'
            );

        AbsProjectTemplateCreatorTypes.JobStatus queuedStatus =
            AbsProjectTemplateCreatorController.toJobStatus(queuedJob, null);
        System.assertEquals('Queued', queuedStatus.status);
        System.assertEquals(35, queuedStatus.progressPercent);
        System.assertEquals(2, queuedStatus.logLines.size());

        queuedJob.Status__c = 'Running';
        queuedJob.CancelRequested__c = true;
        AbsProjectTemplateCreatorTypes.JobStatus canceledStatus =
            AbsProjectTemplateCreatorController.toJobStatus(queuedJob, null);
        System.assertEquals(50, canceledStatus.progressPercent);

        System.assertEquals(
            'Existing log\nAnother line',
            AbsProjectTemplateCreatorController.appendLogLine(
                'Existing log',
                'Another line'
            )
        );
        System.assertEquals(
            'Existing log',
            AbsProjectTemplateCreatorController.appendLogLine('Existing log', '')
        );
        System.assertEquals(0, AbsProjectTemplateCreatorController.splitLog(null).size());
    }

    @IsTest
    static void helperMethods_coverAsyncLookupAndStatusTransitions() {
        Abs_Project_Template_Creator_Job__c completedJob =
            new Abs_Project_Template_Creator_Job__c(
                TemplateName__c = 'Already Done',
                Status__c = 'Completed',
                Log__c = 'Done'
            );
        insert completedJob;
        AbsProjectTemplateCreatorController.cancelCreation(completedJob.Id);

        Test.startTest();
        Id asyncJobId = System.enqueueJob(new DummyQueueable());
        Test.stopTest();

        Abs_Project_Template_Creator_Job__c asyncLinkedJob =
            new Abs_Project_Template_Creator_Job__c(
                TemplateName__c = 'Async Lookup',
                Status__c = 'Queued',
                ProgressPercent__c = 10,
                Log__c = 'Queued',
                AsyncApexJobId__c = String.valueOf(asyncJobId)
            );
        insert asyncLinkedJob;

        AbsProjectTemplateCreatorTypes.JobStatus lookedUpStatus =
            AbsProjectTemplateCreatorController.getCreationJobStatus(asyncLinkedJob.Id);
        System.assertNotEquals(null, lookedUpStatus);
        System.assertEquals(asyncJobId, lookedUpStatus.asyncApexJobId);

        Abs_Project_Template_Creator_Job__c transientJob =
            new Abs_Project_Template_Creator_Job__c(
                TemplateName__c = 'Transient',
                Status__c = null,
                ProgressPercent__c = 15
            );

        AbsProjectTemplateCreatorTypes.JobStatus processingStatus =
            AbsProjectTemplateCreatorController.toJobStatus(
                transientJob,
                buildAsyncJobWithStatus('Processing')
            );
        System.assertEquals('Running', processingStatus.status);

        AbsProjectTemplateCreatorTypes.JobStatus preparingStatus =
            AbsProjectTemplateCreatorController.toJobStatus(
                transientJob,
                buildAsyncJobWithStatus('Preparing')
            );
        System.assertEquals('Queued', preparingStatus.status);

        AbsProjectTemplateCreatorTypes.JobStatus completedAsyncStatus =
            AbsProjectTemplateCreatorController.toJobStatus(
                transientJob,
                buildAsyncJobWithStatus('Completed')
            );
        System.assertEquals('Completed', completedAsyncStatus.status);
        System.assertEquals(100, completedAsyncStatus.progressPercent);

        AbsProjectTemplateCreatorTypes.JobStatus completedWithErrorsStatus =
            AbsProjectTemplateCreatorController.toJobStatus(
                transientJob,
                buildAsyncJobWithStatusAndErrors('Completed', 1, 'Boom')
            );
        System.assertEquals('Failed', completedWithErrorsStatus.status);
        System.assertEquals(0, completedWithErrorsStatus.progressPercent);
        System.assertEquals('Boom', completedWithErrorsStatus.errorMessage);

        AbsProjectTemplateCreatorTypes.JobStatus failedAsyncStatus =
            AbsProjectTemplateCreatorController.toJobStatus(
                transientJob,
                buildAsyncJobWithStatusAndErrors('Failed', 1, 'Unhandled')
            );
        System.assertEquals('Failed', failedAsyncStatus.status);
        System.assertEquals('Unhandled', failedAsyncStatus.errorMessage);
    }

    private static AsyncApexJob buildAsyncJobWithStatus(String status) {
        return buildAsyncJobWithStatusAndErrors(status, 0, null);
    }

    private static AsyncApexJob buildAsyncJobWithStatusAndErrors(
        String status,
        Integer numberOfErrors,
        String extendedStatus
    ) {
        return (AsyncApexJob) JSON.deserialize(
            JSON.serialize(
                new Map<String, Object>{
                    'Status' => status,
                    'NumberOfErrors' => numberOfErrors,
                    'ExtendedStatus' => extendedStatus
                }
            ),
            AsyncApexJob.class
        );
    }

    private static Set<String> collectCodes(
        List<AbsProjectTemplateCreatorTypes.ValidationIssue> issues
    ) {
        Set<String> codes = new Set<String>();
        for (AbsProjectTemplateCreatorTypes.ValidationIssue issue : issues) {
            codes.add(issue.code);
        }
        return codes;
    }
}
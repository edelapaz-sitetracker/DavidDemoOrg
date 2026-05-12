public with sharing class AbsProjectTemplateCreatorAsyncJob implements Queueable {
    private Id jobRecordId;
    private String requestJson;

    public AbsProjectTemplateCreatorAsyncJob(Id jobRecordId, String requestJson) {
        this.jobRecordId = jobRecordId;
        this.requestJson = requestJson;
    }

    public void execute(QueueableContext context) {
        List<String> logLines = new List<String>{
            'Deployment started.',
            'Async Apex Job Id: ' + context.getJobId()
        };

        try {
            AbsProjectTemplateCreatorTypes.CreateRequest request =
                AbsProjectTemplateCreatorController.parseRequest(requestJson);
            QueueableCallbacks callbacks = new QueueableCallbacks(jobRecordId, logLines);
            AbsProjectTemplateCreatorService service = new AbsProjectTemplateCreatorService();
            Id createdTemplateId = service.createProjectTemplate(
                request,
                callbacks
            );
            finalizeJob('Completed', createdTemplateId, null, logLines, context.getJobId(), 100);
        } catch (AbsProjectTemplateCreatorService.CanceledException ex) {
            logLines.add('Deployment canceled.');
            finalizeJob('Canceled', null, ex.getMessage(), logLines, context.getJobId(), 0);
        } catch (Exception ex) {
            logLines.add('Deployment failed: ' + ex.getMessage());
            finalizeJob('Failed', null, ex.getMessage(), logLines, context.getJobId(), 0);
        }
    }

    private void finalizeJob(
        String status,
        Id createdTemplateId,
        String errorMessage,
        List<String> logLines,
        Id asyncApexJobId,
        Integer progressPercent
    ) {
        update new Abs_Project_Template_Creator_Job__c(
            Id = jobRecordId,
            AsyncApexJobId__c = String.valueOf(asyncApexJobId),
            CompletedAt__c = System.now(),
            CreatedTemplateId__c = createdTemplateId == null ? null : String.valueOf(createdTemplateId),
            ErrorMessage__c = errorMessage,
            Log__c = String.join(logLines, '\n'),
            ProgressPercent__c = progressPercent,
            Status__c = status
        );
    }

    private class QueueableCallbacks implements AbsProjectTemplateCreatorService.ExecutionCallbacks {
        private Id jobRecordId;
        private List<String> logLines;
        private Integer cancelCheckCount = 0;

        QueueableCallbacks(Id jobRecordId, List<String> logLines) {
            this.jobRecordId = jobRecordId;
            this.logLines = logLines == null ? new List<String>() : logLines;
        }

        public void appendLog(String line) {
            if (String.isNotBlank(line)) {
                logLines.add(line);
            }
        }

        public Boolean isCancelRequested() {
            cancelCheckCount++;
            if (cancelCheckCount > 1 && Math.mod(cancelCheckCount, 3) != 0) {
                return false;
            }

            Abs_Project_Template_Creator_Job__c jobRecord = [
                SELECT CancelRequested__c
                FROM Abs_Project_Template_Creator_Job__c
                WHERE Id = :jobRecordId
                LIMIT 1
            ];
            return jobRecord.CancelRequested__c;
        }
    }
}
@IsTest
private class AbsProjectTemplateCreatorAsyncJobTest {
    private class FakeQueueableContext implements QueueableContext {
        private Id jobId;

        FakeQueueableContext(Id jobId) {
            this.jobId = jobId;
        }

        public Id getJobId() {
            return jobId;
        }
    }

    @IsTest
    static void execute_marksJobFailedForInvalidRequest() {
        Abs_Project_Template_Creator_Job__c jobRecord =
            new Abs_Project_Template_Creator_Job__c(
                TemplateName__c = 'Bad Template',
                Status__c = 'Queued',
                ProgressPercent__c = 10,
                Log__c = 'Queued for validation'
            );
        insert jobRecord;

        Test.startTest();
        new AbsProjectTemplateCreatorAsyncJob(
            jobRecord.Id,
            '{"templateName":"","activityRows":[]}'
        ).execute(new FakeQueueableContext(Id.valueOf('707000000000001AAA')));
        Test.stopTest();

        Abs_Project_Template_Creator_Job__c failedRecord = [
            SELECT AsyncApexJobId__c,
                CompletedAt__c,
                ErrorMessage__c,
                Log__c,
                ProgressPercent__c,
                Status__c
            FROM Abs_Project_Template_Creator_Job__c
            WHERE Id = :jobRecord.Id
        ];
        System.assertEquals('Failed', failedRecord.Status__c);
        System.assertEquals('707000000000001AAA', failedRecord.AsyncApexJobId__c);
        System.assertEquals(0, failedRecord.ProgressPercent__c);
        System.assertNotEquals(null, failedRecord.CompletedAt__c);
        System.assert(String.isNotBlank(failedRecord.ErrorMessage__c));
        System.assert(failedRecord.Log__c.contains('Deployment failed:'));
    }

    @IsTest
    static void execute_marksJobCanceledWhenCancelWasRequested() {
        Abs_Project_Template_Creator_Job__c jobRecord =
            new Abs_Project_Template_Creator_Job__c(
                TemplateName__c = 'Canceled Template',
                Status__c = 'Running',
                ProgressPercent__c = 25,
                CancelRequested__c = true
            );
        insert jobRecord;

        Test.startTest();
        new AbsProjectTemplateCreatorAsyncJob(jobRecord.Id, buildValidRequestJson())
            .execute(new FakeQueueableContext(Id.valueOf('707000000000002AAA')));
        Test.stopTest();

        Abs_Project_Template_Creator_Job__c canceledRecord = [
            SELECT AsyncApexJobId__c,
                CompletedAt__c,
                ErrorMessage__c,
                Log__c,
                ProgressPercent__c,
                Status__c
            FROM Abs_Project_Template_Creator_Job__c
            WHERE Id = :jobRecord.Id
        ];
        System.assertEquals('Canceled', canceledRecord.Status__c);
        System.assertEquals('707000000000002AAA', canceledRecord.AsyncApexJobId__c);
        System.assertEquals(0, canceledRecord.ProgressPercent__c);
        System.assertNotEquals(null, canceledRecord.CompletedAt__c);
        System.assertEquals('Deployment canceled.', canceledRecord.ErrorMessage__c);
        System.assert(canceledRecord.Log__c.contains('Deployment canceled.'));
    }

    private static String buildValidRequestJson() {
        return '{"templateName":"ABS Fiber Template","activityRows":[{"rowOrder":1,"wbsCode":"1","name":"Kickoff","daysType":"Business","duration":"","predecessor":"","enableScheduling":false,"isMilestone":false,"optionalActivity":false,"critical":false,"description":"","renderedLogic":"","section":"","owner":"","activityOwnerField":""}]}';
    }
}
@IsTest
private class AbsTemplateConverterAsyncJobTest {
    private static Boolean cachedAbsTemplateSupport;

    @IsTest
    static void execute_createsTargetTemplateWhenConversionSucceeds() {
        Id sourceTemplateId = createProjectTemplate('Async Success Source', false);
        Boolean absTemplateSupport = orgSupportsAbsEnabledProjectTemplates();
        Exception executionFailure;

        Test.startTest();
        try {
            new AbsTemplateConverterAsyncJob(
                sourceTemplateId,
                'Async Success Target',
                '{"activityDrafts":[]}'
            ).execute(null);
        } catch (Exception ex) {
            executionFailure = ex;
        }
        Test.stopTest();

        List<sitetracker__Project_Template__c> createdTemplates = [
            SELECT Id, Name
            FROM sitetracker__Project_Template__c
            WHERE Name = 'Async Success Target'
        ];

        if (!absTemplateSupport) {
            System.assertNotEquals(null, executionFailure);
            System.assert(executionFailure.getMessage().contains('disabled'));
            System.assertEquals(0, createdTemplates.size());
            return;
        }

        System.assertEquals(null, executionFailure);
        System.assertEquals(1, createdTemplates.size());
    }

    @IsTest
    static void execute_throwsWhenConversionIsBlocked() {
        try {
            new AbsTemplateConverterAsyncJob(
                null,
                'Async Failure Target',
                '{"activityDrafts":[]}'
            ).execute(null);
            System.assert(false, 'Expected ConversionAsyncException');
        } catch (AbsTemplateConverterAsyncJob.ConversionAsyncException ex) {
            System.assert(ex.getMessage().contains('Conversion blocked by preflight.'));
        }
    }

    private static Id createProjectTemplate(String name, Boolean absEnabled) {
        sitetracker__Project_Template__c sourceTemplate = buildProjectTemplate(name, absEnabled);
        insert sourceTemplate;
        return sourceTemplate.Id;
    }

    private static Boolean orgSupportsAbsEnabledProjectTemplates() {
        if (cachedAbsTemplateSupport != null) {
            return cachedAbsTemplateSupport;
        }

        Savepoint savepoint = Database.setSavepoint();
        try {
            insert buildProjectTemplate('ABS Async Probe', true);
            cachedAbsTemplateSupport = true;
        } catch (DmlException ex) {
            if (ex.getMessage().contains('Activity-Based Scheduling cannot be enabled')) {
                cachedAbsTemplateSupport = false;
            } else {
                throw ex;
            }
        }
        Database.rollback(savepoint);
        return cachedAbsTemplateSupport;
    }

    private static sitetracker__Project_Template__c buildProjectTemplate(
        String name,
        Boolean absEnabled
    ) {
        return new sitetracker__Project_Template__c(
            Name = name,
            sitetracker__Active__c = true,
            sitetracker__Allow_Updates_to_Rendered_Items_Only__c = false,
            sitetracker__Category__c = 'Deployment',
            sitetracker__Complete_Status__c = 'Complete',
            sitetracker__Manual_Forecast_Change_Behavior__c = 'Update the Activity Duration',
            sitetracker__Schedule_Show_Duration__c = true,
            sitetracker__Schedule_Show_WBS__c = true,
            sitetracker__Schedule_Use_Layouts__c = false,
            sitetracker__st_Allow_Custom_Predecessors__c = false,
            sitetracker__st_Enable_Enhanced_Scheduling__c = absEnabled
        );
    }
}
@IsTest
private class AbsTemplateConverterControllerTest {
    private static Boolean cachedAbsTemplateSupport;

    @IsTest
    static void getHelpUrl_returnsStringValue() {
        String helpUrl = AbsTemplateConverterController.getHelpUrl();

        System.assertNotEquals(null, helpUrl);
    }

    @IsTest
    static void parseRemediationDraft_returnsEmptyDraftWhenBlank() {
        AbsTemplateConverterTypes.RemediationDraft draft =
            AbsTemplateConverterController.parseRemediationDraft(null);

        System.assertNotEquals(null, draft);
        System.assertNotEquals(null, draft.activityDrafts);
        System.assertEquals(0, draft.activityDrafts.size());
    }

    @IsTest
    static void parseRemediationDraft_deserializesActivityDrafts() {
        String jsonInput =
            '{"activityDrafts":[' +
            '{"activityId":"a01000000000001AAA","applyWbs":true,"wbsCode":"4","applyPredecessor":false,"predecessorValue":"","applyRenderedLogic":false,"renderedLogic":""},' +
            '{"activityId":"a01000000000002AAA","applyWbs":false,"wbsCode":"","applyPredecessor":true,"predecessorValue":"4FS0","applyRenderedLogic":false,"renderedLogic":""},' +
            '{"activityId":"a01000000000003AAA","applyWbs":false,"wbsCode":"","applyPredecessor":false,"predecessorValue":"","applyRenderedLogic":true,"renderedLogic":"Apply_Render_Logic__c == TRUE"}' +
            ']}';

        AbsTemplateConverterTypes.RemediationDraft draft =
            AbsTemplateConverterController.parseRemediationDraft(jsonInput);

        System.assertEquals(3, draft.activityDrafts.size());

        AbsTemplateConverterTypes.ActivityDraft wbsDraft = draft.activityDrafts[0];
        System.assertEquals('a01000000000001AAA', String.valueOf(wbsDraft.activityId));
        System.assertEquals(true, wbsDraft.applyWbs);
        System.assertEquals('4', wbsDraft.wbsCode);

        AbsTemplateConverterTypes.ActivityDraft predecessorDraft = draft.activityDrafts[1];
        System.assertEquals('a01000000000002AAA', String.valueOf(predecessorDraft.activityId));
        System.assertEquals(true, predecessorDraft.applyPredecessor);
        System.assertEquals('4FS0', predecessorDraft.predecessorValue);

        AbsTemplateConverterTypes.ActivityDraft renderedLogicDraft = draft.activityDrafts[2];
        System.assertEquals('a01000000000003AAA', String.valueOf(renderedLogicDraft.activityId));
        System.assertEquals(true, renderedLogicDraft.applyRenderedLogic);
        System.assertEquals('Apply_Render_Logic__c == TRUE', renderedLogicDraft.renderedLogic);
    }

    @IsTest
    static void getConversionJobStatus_returnsNullWhenJobIdMissing() {
        System.assertEquals(null, AbsTemplateConverterController.getConversionJobStatus(null));
    }

    @IsTest
    static void getProjectTemplateOptions_returnsOnlyLegacyTemplates() {
        Id legacyTemplateId = createProjectTemplate('Fiber Deployment', false);
        if (orgSupportsAbsEnabledProjectTemplates()) {
            createProjectTemplate('Fiber Deployment ABS', true);
        }

        List<AbsTemplateConverterTypes.TemplateOption> options =
            AbsTemplateConverterController.getProjectTemplateOptions('Fiber');

        System.assertEquals(1, options.size());
        System.assertEquals(legacyTemplateId, options[0].id);
        System.assertEquals('Fiber Deployment', options[0].name);
        System.assertEquals('Fiber Deployment_ABS Enabled', options[0].defaultTargetName);
        System.assertEquals(0, options[0].activityTemplateCount);
    }

    @IsTest
    static void finalizeConvertedTemplate_returnsFailureWhenTemplateMissing() {
        AbsTemplateConverterTypes.TemplateFinalizeResult result =
            AbsTemplateConverterController.finalizeConvertedTemplate(null);

        System.assertEquals(false, result.success);
        System.assert(result.message.contains('did not identify a converted template'));
    }

    @IsTest
    static void controllerWrappers_returnPreflightPreviewAndPromptDetails() {
        Id sourceTemplateId = createProjectTemplate('Prompt Source', false);
        AbsTemplateConverterTypes.PreflightResult preflightWithoutSource = AbsTemplateConverterController.preflight(
            null,
            '',
            '{"activityDrafts":[]}'
        );
        AbsTemplateConverterTypes.PreflightResult preflightWithoutDraft = AbsTemplateConverterController.preflight(
            sourceTemplateId,
            '',
            '{"activityDrafts":[]}'
        );

        System.assertEquals(false, preflightWithoutSource.canRun);
        System.assert(findIssue(preflightWithoutSource.blockers, 'MISSING_SOURCE_TEMPLATE') != null);
        System.assertEquals(true, preflightWithoutDraft.canRun);

        String remediationDraftJson = '{"activityDrafts":[]}';

        AbsTemplateConverterTypes.ActivityPreviewResult preview =
            AbsTemplateConverterController.getActivityPreview(
                sourceTemplateId,
                remediationDraftJson,
                1,
                null
            );
        String assistPrompt =
            AbsTemplateConverterController.buildWbsPredecessorAssistPrompt(sourceTemplateId, remediationDraftJson);
        String auditPrompt = AbsTemplateConverterController.buildMigrationAuditPrompt(
            sourceTemplateId,
            'Prompt Source_ABS Enabled',
            remediationDraftJson
        );

        System.assertEquals(0, preview.rows.size());
        System.assert(assistPrompt.contains('"updates"'));
        System.assert(assistPrompt.contains('sourceTemplateId: ' + String.valueOf(sourceTemplateId)));
        System.assert(auditPrompt.contains('Actual ABS converter behavior'));
        System.assert(
            auditPrompt.contains(
                'The converter can create a new ABS template even if another Project Template already uses the same Name value.'
            )
        );
    }

    @IsTest
    static void runConversion_and_finalizeConvertedTemplate_returnSuccessPayloads() {
        Id sourceTemplateId = createProjectTemplate('Controller Convert Source', false);
        Boolean absTemplateSupport = orgSupportsAbsEnabledProjectTemplates();

        String jsonResult = AbsTemplateConverterController.runConversion(
            sourceTemplateId,
            'Controller Convert Target',
            '{"activityDrafts":[]}'
        );

        AbsTemplateConverterTypes.ConversionRunResult conversionResult =
            (AbsTemplateConverterTypes.ConversionRunResult) System.JSON.deserialize(
                jsonResult,
                AbsTemplateConverterTypes.ConversionRunResult.class
            );

        if (!absTemplateSupport) {
            System.assertEquals(false, conversionResult.success);
            System.assertEquals(null, conversionResult.createdProjectTemplateId);
            System.assert(conversionResult.message.contains('Activity-Based Scheduling'));
            System.assert(conversionResult.message.contains('disabled'));
            return;
        }

        System.assertEquals(true, conversionResult.success);
        System.assertNotEquals(null, conversionResult.createdProjectTemplateId);

        AbsTemplateConverterTypes.TargetTemplateStatus status =
            AbsTemplateConverterController.getTargetTemplateStatus('Controller Convert Target');
        System.assertEquals(1, status.matchingTemplateCount);
        System.assertEquals(conversionResult.createdProjectTemplateId, status.latestTemplateId);
        System.assertEquals(0, status.latestActivityTemplateCount);

        AbsTemplateConverterTypes.TemplateFinalizeResult finalizeResult =
            AbsTemplateConverterController.finalizeConvertedTemplate(
                conversionResult.createdProjectTemplateId
            );
        System.assertEquals(true, finalizeResult.success);
        System.assert(String.isNotBlank(finalizeResult.message));
    }

    @IsTest
    static void controllerMethods_wrapMalformedDraftErrors() {
        Id sourceTemplateId = createProjectTemplate('Malformed Draft Source', false);

        try {
            AbsTemplateConverterController.getActivityPreview(sourceTemplateId, '{', 1, null);
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }

    @IsTest
    static void controllerMethods_wrapMalformedDraftErrorsAcrossEntryPoints() {
        Id sourceTemplateId = createProjectTemplate('Malformed Draft Everywhere', false);

        try {
            AbsTemplateConverterController.preflight(sourceTemplateId, 'Target', '{');
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }

        try {
            AbsTemplateConverterController.runConversion(sourceTemplateId, 'Target', '{');
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }

        try {
            AbsTemplateConverterController.buildWbsPredecessorAssistPrompt(sourceTemplateId, '{');
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }

        try {
            AbsTemplateConverterController.buildMigrationAuditPrompt(sourceTemplateId, 'Target', '{');
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }

    @IsTest
    static void getConversionJobStatus_wrapsMissingJobErrors() {
        try {
            AbsTemplateConverterController.getConversionJobStatus(
                Id.valueOf('707000000000001AAA')
            );
            System.assert(false, 'Expected AuraHandledException');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }

    @IsTest
    static void startConversion_returnsQueuedJobStatus() {
        Id sourceTemplateId = createSourceProjectTemplateWithActivity();
        Boolean absTemplateSupport = orgSupportsAbsEnabledProjectTemplates();
        Id queuedJobId;
        Exception asyncFailure;

        Test.startTest();
        queuedJobId = AbsTemplateConverterController.startConversion(
            sourceTemplateId,
            'Queued Template',
            '{"activityDrafts":[]}'
        );
        try {
            Test.stopTest();
        } catch (Exception ex) {
            asyncFailure = ex;
        }

        System.assertNotEquals(null, queuedJobId);

        AbsTemplateConverterTypes.ConversionJobStatus status =
            AbsTemplateConverterController.getConversionJobStatus(queuedJobId);

        System.assertNotEquals(null, status);
        System.assertEquals(queuedJobId, status.jobId);

        List<sitetracker__Project_Template__c> createdTemplates = [
            SELECT Id, Name
            FROM sitetracker__Project_Template__c
            WHERE Name = 'Queued Template'
        ];

        if (!absTemplateSupport) {
            System.assertNotEquals(null, asyncFailure);
            System.assert(asyncFailure.getMessage().contains('disabled'));
            System.assertNotEquals('Completed', status.status);
            System.assertEquals(0, createdTemplates.size());
            return;
        }

        System.assertEquals(null, asyncFailure);
        System.assertEquals('Completed', status.status);
        System.assertEquals(1, createdTemplates.size());
    }

    private static Id createSourceProjectTemplateWithActivity() {
        return createProjectTemplate('Source Template', false);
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
            insert buildProjectTemplate('ABS Support Probe', true);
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

    private static AbsTemplateConverterTypes.PreflightIssue findIssue(
        List<AbsTemplateConverterTypes.PreflightIssue> issues,
        String code
    ) {
        for (AbsTemplateConverterTypes.PreflightIssue issue : issues) {
            if (issue.code == code) {
                return issue;
            }
        }
        return null;
    }

}
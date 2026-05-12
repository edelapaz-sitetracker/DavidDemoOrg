@IsTest
private class AbsProjectTemplateCreatorServiceTest {
    private class FakeRepository implements AbsProjectTemplateCreatorService.Repository {
        private Map<String, AbsProjectTemplateCreatorService.ProjectFieldMetadata> projectFieldsByKey =
            new Map<String, AbsProjectTemplateCreatorService.ProjectFieldMetadata>();
        private Map<String, Schema.SObjectType> objectTypeByApiName =
            new Map<String, Schema.SObjectType>();
        private Map<Id, Integer> activeVersionCountsByTemplateId = new Map<Id, Integer>();
        private Integer nextIdValue = 1;
        private Boolean failActivityInsert = false;
        private Boolean clearInsertedStateOnActivityInsertFailure = false;
        private String restoreFailureMessage;
        private Map<String, String> restoreErrors = new Map<String, String>();
        private Boolean restoreCreatesActiveVersion = true;
        private String activeVersionLookupFailureMessage;

        @TestVisible
        private List<SObject> insertedProjectTemplates = new List<SObject>();
        @TestVisible
        private List<SObject> insertedActivityTemplates = new List<SObject>();

        FakeRepository() {
            addProjectField('Project_Manager__c', 'Project Manager', 'REFERENCE', new Set<String>{ 'User' });
            addProjectField(
                'Construction_Manager__c',
                'Construction Manager',
                'REFERENCE',
                new Set<String>{ 'User' }
            );
            addProjectField('OwnerId', 'Owner', 'REFERENCE', new Set<String>{ 'User' });
            addProjectField('Region__c', 'Region', 'STRING', new Set<String>());
            addProjectField('Region_Manager__c', 'Region Manager', 'REFERENCE', new Set<String>{ 'Group' });
        }

        public Map<String, AbsProjectTemplateCreatorService.ProjectFieldMetadata> getProjectFieldMetadataByApiName() {
            Map<String, AbsProjectTemplateCreatorService.ProjectFieldMetadata> out =
                new Map<String, AbsProjectTemplateCreatorService.ProjectFieldMetadata>();
            for (String key : projectFieldsByKey.keySet()) {
                AbsProjectTemplateCreatorService.ProjectFieldMetadata source =
                    projectFieldsByKey.get(key);
                AbsProjectTemplateCreatorService.ProjectFieldMetadata copy =
                    new AbsProjectTemplateCreatorService.ProjectFieldMetadata();
                copy.apiName = source.apiName;
                copy.label = source.label;
                copy.dataType = source.dataType;
                copy.referenceTo = new Set<String>(source.referenceTo);
                out.put(key, copy);
            }
            return out;
        }

        public SObject newRecord(String objectApiName) {
            return getObjectType(objectApiName).newSObject();
        }

        public void insertRecords(List<SObject> records) {
            if (records == null || records.isEmpty()) {
                return;
            }

            String objectApiName = records[0].getSObjectType().getDescribe().getName();
            if (
                failActivityInsert &&
                objectApiName == AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT
            ) {
                if (clearInsertedStateOnActivityInsertFailure) {
                    insertedProjectTemplates.clear();
                    insertedActivityTemplates.clear();
                }
                throw new AbsProjectTemplateCreatorService.CreatorException(
                    'Activity insert failed on purpose.'
                );
            }

            for (SObject record : records) {
                if (record.get('Id') == null) {
                    record.put('Id', fakeId(objectApiName));
                }

                if (objectApiName == AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT) {
                    insertedProjectTemplates.add(record.clone(true, true, false, false));
                } else if (objectApiName == AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT) {
                    insertedActivityTemplates.add(record.clone(true, true, false, false));
                }
            }
        }

        public Map<String, String> restoreVersionReturnErrors(Id templateId) {
            if (String.isNotBlank(restoreFailureMessage)) {
                throw new AbsProjectTemplateCreatorService.CreatorException(restoreFailureMessage);
            }
            if (
                (restoreErrors == null || restoreErrors.isEmpty()) &&
                restoreCreatesActiveVersion == true &&
                templateId != null
            ) {
                activeVersionCountsByTemplateId.put(templateId, 1);
            }
            return restoreErrors == null
                ? new Map<String, String>()
                : new Map<String, String>(restoreErrors);
        }

        public Integer getActiveProjectTemplateVersionCount(Id templateId) {
            if (String.isNotBlank(activeVersionLookupFailureMessage)) {
                throw new AbsProjectTemplateCreatorService.CreatorException(
                    activeVersionLookupFailureMessage
                );
            }
            if (templateId == null) {
                return 0;
            }
            return activeVersionCountsByTemplateId.containsKey(templateId)
                ? activeVersionCountsByTemplateId.get(templateId)
                : 0;
        }

        private void addProjectField(
            String apiName,
            String label,
            String dataType,
            Set<String> referenceTo
        ) {
            AbsProjectTemplateCreatorService.ProjectFieldMetadata metadata =
                new AbsProjectTemplateCreatorService.ProjectFieldMetadata();
            metadata.apiName = apiName;
            metadata.label = label;
            metadata.dataType = dataType;
            metadata.referenceTo = referenceTo == null ? new Set<String>() : new Set<String>(referenceTo);
            projectFieldsByKey.put(apiName.toLowerCase(), metadata);
        }

        @TestVisible
        void addProjectFieldForTest(
            String apiName,
            String label,
            String dataType,
            Set<String> referenceTo
        ) {
            addProjectField(apiName, label, dataType, referenceTo);
        }

        private Schema.SObjectType getObjectType(String objectApiName) {
            if (!objectTypeByApiName.containsKey(objectApiName)) {
                Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
                System.assertNotEquals(null, objectType, 'Missing required object: ' + objectApiName);
                objectTypeByApiName.put(objectApiName, objectType);
            }
            return objectTypeByApiName.get(objectApiName);
        }

        private Id fakeId(String objectApiName) {
            String prefix = getObjectType(objectApiName).getDescribe().getKeyPrefix();
            if (String.isBlank(prefix)) {
                prefix = 'a00';
            }
            String numericValue = String.valueOf(nextIdValue++);
            String padded = numericValue.leftPad(15 - prefix.length(), '0');
            return (Id) (prefix + padded);
        }
    }

    private class RecordingCallbacks implements AbsProjectTemplateCreatorService.ExecutionCallbacks {
        Integer cancelOnCheckNumber;
        Integer cancelCheckCount = 0;
        List<String> logLines = new List<String>();

        RecordingCallbacks(Integer cancelOnCheckNumber) {
            this.cancelOnCheckNumber = cancelOnCheckNumber;
        }

        public void appendLog(String line) {
            logLines.add(line);
        }

        public Boolean isCancelRequested() {
            cancelCheckCount++;
            return cancelOnCheckNumber != null && cancelCheckCount >= cancelOnCheckNumber;
        }
    }

    @IsTest
    static void validateCreateRequest_requiresTemplateNameAndRows() {
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(new FakeRepository());

        AbsProjectTemplateCreatorTypes.ValidationResult result =
            service.validateCreateRequest(new AbsProjectTemplateCreatorTypes.CreateRequest());

        System.assertEquals(false, result.canDeploy);
        System.assertEquals(
            new Set<String>{ 'MISSING_TEMPLATE_NAME', 'NO_ACTIVITY_ROWS' },
            collectCodes(result.issues)
        );
    }

    @IsTest
    static void validateCreateRequest_flagsAbsAndProjectContextIssues() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Template';
        request.activityRows.add(buildRow(1, '1.0', 'Kickoff'));
        request.activityRows.add(buildRow(2, '1.0', 'Duplicate WBS'));
        request.activityRows[1].enableScheduling = true;
        request.activityRows[1].predecessor = '2.0FS';
        request.activityRows[1].activityOwnerField = 'Owner';
        request.activityRows[1].renderedLogic = 'Account__r.Region__c == "West"';

        AbsProjectTemplateCreatorTypes.ValidationResult result =
            service.validateCreateRequest(request);

        System.assertEquals(false, result.canDeploy);
        Set<String> codes = collectCodes(result.issues);
        System.assert(codes.contains('DUPLICATE_WBS'));
        System.assert(codes.contains('PREDECESSOR_NOT_FOUND') || codes.contains('PREDECESSOR_FORWARD_REFERENCE'));
        System.assert(codes.contains('INVALID_OWNER_FIELD_REFERENCE'));
        System.assert(codes.contains('UNSUPPORTED_RENDERED_LOGIC_REFERENCE'));
    }

    @IsTest
    static void validateCreateRequest_checksOwnerAndRenderedLogicProjectFields() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Template';
        request.activityRows.add(buildRow(1, '1.0', 'Kickoff'));
        request.activityRows[0].enableScheduling = true;
        request.activityRows[0].activityOwnerField = 'Region_Manager__c';
        request.activityRows[0].renderedLogic =
            'sitetracker__Project__r.Missing_Field__c == "West"';

        AbsProjectTemplateCreatorTypes.ValidationResult result =
            service.validateCreateRequest(request);

        Set<String> codes = collectCodes(result.issues);
        System.assert(codes.contains('INCOMPATIBLE_OWNER_PROJECT_FIELD'));
        System.assert(codes.contains('MISSING_RENDERED_LOGIC_PROJECT_FIELD'));
    }

    @IsTest
    static void validateCreateRequest_rejectsInvalidActivityType() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Template';
        request.activityRows.add(buildRow(1, '1.0', 'Kickoff'));
        request.activityRows[0].activityType = 'Field';

        AbsProjectTemplateCreatorTypes.ValidationResult result =
            service.validateCreateRequest(request);

        System.assert(collectCodes(result.issues).contains('INVALID_ACTIVITY_TYPE'));
    }

    @IsTest
    static void validateCreateRequest_allowsMilestoneRowsToKeepNonActivityTypes() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Template';
        request.activityRows.add(buildRow(1, '1.0', 'Kickoff'));
        request.activityRows[0].isMilestone = true;
        request.activityRows[0].activityType = 'Approval';

        AbsProjectTemplateCreatorTypes.ValidationResult result =
            service.validateCreateRequest(request);

        System.assertEquals(false, collectCodes(result.issues).contains('INVALID_ACTIVITY_TYPE'));
    }

    @IsTest
    static void validateCreateRequest_allowsFormActivityType() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Template';
        request.activityRows.add(buildRow(1, '1.0', 'Kickoff'));
        request.activityRows[0].activityType = 'Form';

        AbsProjectTemplateCreatorTypes.ValidationResult result =
            service.validateCreateRequest(request);

        System.assertEquals(false, collectCodes(result.issues).contains('INVALID_ACTIVITY_TYPE'));
    }

    @IsTest
    static void getCompatibleProjectUserLookupFields_returnsSortedLookupUsers() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        List<AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption> result =
            service.getCompatibleProjectUserLookupFields();

        System.assertEquals(2, result.size());
        System.assertEquals('Construction Manager', result[0].label);
        System.assertEquals('Construction_Manager__c', result[0].apiName);
        System.assertEquals('Project Manager', result[1].label);
        System.assertEquals('Project_Manager__c', result[1].apiName);
    }

    @IsTest
    static void getCompatibleProjectUserLookupFields_derivesLabelsForBlankCustomLabels() {
        FakeRepository repo = new FakeRepository();
        repo.addProjectFieldForTest(
            'field_without_label__c',
            null,
            'REFERENCE',
            new Set<String>{ 'User' }
        );
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        List<AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption> result =
            service.getCompatibleProjectUserLookupFields();

        Boolean foundDerivedLabel = false;
        for (AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption option : result) {
            if (option.apiName == 'field_without_label__c') {
                foundDerivedLabel = true;
                System.assertEquals('Field Without Label', option.label);
            }
        }
        System.assertEquals(true, foundDerivedLabel);
    }

    @IsTest
    static void createProjectTemplate_insertsAbsRecordsOnly() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Fiber Template';
        AbsProjectTemplateCreatorTypes.ActivityRow kickoff = buildRow(1, '1', 'Kickoff');
        kickoff.isMilestone = true;
        kickoff.activityType = 'Document';
        kickoff.enableScheduling = false;
        kickoff.duration = '3';
        kickoff.predecessor = '9.0FS';
        kickoff.description = 'Start milestone';
        request.activityRows.add(kickoff);

        AbsProjectTemplateCreatorTypes.ActivityRow design = buildRow(2, '2.1', 'Design');
        design.activityType = 'Approval';
        design.enableScheduling = true;
        design.predecessor = '1FS';
        design.duration = '5';
        design.owner = 'Project Manager';
        design.activityOwnerField = 'sitetracker__Project__r.Project_Manager__c';
        design.renderedLogic = 'sitetracker__Project__r.Region__c == "West"';
        request.activityRows.add(design);

        Id createdTemplateId = service.createProjectTemplate(request);

        System.assertNotEquals(null, createdTemplateId);
        System.assertEquals(1, repo.insertedProjectTemplates.size());
        System.assertEquals(2, repo.insertedActivityTemplates.size());

        SObject insertedTemplate = repo.insertedProjectTemplates[0];
        System.assertEquals('ABS Fiber Template', insertedTemplate.get('Name'));
        System.assertEquals(true, insertedTemplate.get(AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD));
        System.assertEquals(
            null,
            insertedTemplate.get('sitetracker__Project_Extension_Objects__c')
        );

        SObject kickoffRecord = repo.insertedActivityTemplates[0];
        System.assertEquals('Document', kickoffRecord.get('sitetracker__Activity_Type__c'));
        System.assertEquals(true, kickoffRecord.get('sitetracker__st_Milestone__c'));
        System.assertEquals('1.0', kickoffRecord.get('sitetracker__WBS_Code__c'));
        System.assertEquals(null, kickoffRecord.get('sitetracker__Duration__c'));
        System.assertEquals(null, kickoffRecord.get('sitetracker__Predecessor__c'));
        System.assertEquals(null, kickoffRecord.get('sitetracker__Project_Milestone__c'));
        System.assertEquals(null, kickoffRecord.get('sitetracker__Predecessor_Type__c'));

        SObject designRecord = repo.insertedActivityTemplates[1];
        System.assertEquals('Approval', designRecord.get('sitetracker__Activity_Type__c'));
        System.assertEquals('2.1', designRecord.get('sitetracker__WBS_Code__c'));
        System.assertEquals('1.0FS', designRecord.get('sitetracker__Predecessor__c'));
        System.assertEquals('Project_Manager__c', designRecord.get('sitetracker__Activity_Owner_Field__c'));
        System.assertEquals('Region__c == "West"', designRecord.get('sitetracker__Rendered_Logic__c'));
    }

    @IsTest
    static void finalizeCreatedTemplate_restoresActiveVersion() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Fiber Template';
        request.activityRows.add(buildRow(1, '1', 'Kickoff'));

        Id createdTemplateId = service.createProjectTemplate(request);
        AbsProjectTemplateCreatorTypes.TemplateFinalizeResult finalizeResult =
            service.finalizeCreatedTemplate(createdTemplateId);

        System.assertEquals(true, finalizeResult.success);
        System.assertEquals(false, finalizeResult.hasWarnings);
        System.assertEquals(1, finalizeResult.activeVersionCount);
        System.assertEquals('Deployment completed successfully.', finalizeResult.message);
    }

    @IsTest
    static void finalizeCreatedTemplate_warnsWhenRestoreDoesNotActivateVersion() {
        FakeRepository repo = new FakeRepository();
        repo.restoreCreatesActiveVersion = false;
        repo.restoreErrors.put('Restore Active Version', 'No version was restored.');
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Fiber Template';
        request.activityRows.add(buildRow(1, '1', 'Kickoff'));

        Id createdTemplateId = service.createProjectTemplate(request);
        AbsProjectTemplateCreatorTypes.TemplateFinalizeResult finalizeResult =
            service.finalizeCreatedTemplate(createdTemplateId);

        System.assertEquals(true, finalizeResult.success);
        System.assertEquals(true, finalizeResult.hasWarnings);
        System.assertEquals(0, finalizeResult.activeVersionCount);
        System.assert(finalizeResult.message.contains('Restore Active Version did not finish cleanly'));
        System.assert(finalizeResult.message.contains('No linked active Project Template Version'));
        System.assert(finalizeResult.message.contains('No version was restored.'));
    }

    @IsTest
    static void createProjectTemplate_rollsBackInsertedStateWhenActivityInsertFails() {
        FakeRepository repo = new FakeRepository();
        repo.failActivityInsert = true;
        repo.clearInsertedStateOnActivityInsertFailure = true;
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Fiber Template';
        AbsProjectTemplateCreatorTypes.ActivityRow kickoff = buildRow(1, '1.0', 'Kickoff');
        request.activityRows.add(kickoff);

        try {
            service.createProjectTemplate(request);
            System.assert(false, 'Expected activity insert failure.');
        } catch (Exception ex) {
            System.assert(ex.getMessage().contains('Activity insert failed on purpose'));
        }

        System.assertEquals(0, repo.insertedProjectTemplates.size());
        System.assertEquals(0, repo.insertedActivityTemplates.size());
    }

    @IsTest
    static void createProjectTemplate_throwsHelpfulValidationSummary() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = ' ';
        request.activityRows.add(null);

        AbsProjectTemplateCreatorTypes.ActivityRow invalidRow =
            new AbsProjectTemplateCreatorTypes.ActivityRow();
        invalidRow.rowOrder = 2;
        invalidRow.wbsCode = '2';
        invalidRow.name = 'Later Step';
        invalidRow.activityType = 'Field';
        invalidRow.activityOwnerField = 'Owner';
        invalidRow.predecessor = '1FS';
        invalidRow.duration = '3';
        invalidRow.enableScheduling = false;
        request.activityRows.add(invalidRow);

        try {
            service.createProjectTemplate(request);
            System.assert(false, 'Expected validation failure.');
        } catch (AbsProjectTemplateCreatorService.CreatorException ex) {
            System.assert(ex.getMessage().contains('Enter a Project Template name.'));
            System.assert(ex.getMessage().contains('Row 1 needs an activity name.'));
            System.assert(ex.getMessage().contains('Row 1 needs a WBS value.'));
            System.assert(ex.getMessage().contains('+2 more issue(s)'));
        }
    }

    @IsTest
    static void validateCreateRequest_flagsSchedulingAndOwnerEdgeCases() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Template';

        AbsProjectTemplateCreatorTypes.ActivityRow kickoff = buildRow(1, '1', 'Kickoff');
        kickoff.enableScheduling = false;
        kickoff.predecessor = '2FS';
        kickoff.duration = '5';
        request.activityRows.add(kickoff);

        AbsProjectTemplateCreatorTypes.ActivityRow survey = buildRow(2, '2', 'Survey');
        survey.enableScheduling = true;
        survey.daysType = 'Weekly';
        survey.duration = '-1';
        survey.predecessor = '3FS';
        survey.activityOwnerField = 'Missing_User__c';
        survey.renderedLogic = 'Project__r.Region__c == "West"';
        request.activityRows.add(survey);

        request.activityRows.add(buildRow(3, '3', 'Closeout'));

        AbsProjectTemplateCreatorTypes.ActivityRow invalidDependency = buildRow(4, '4', 'Wrap');
        invalidDependency.enableScheduling = true;
        invalidDependency.predecessor = 'not-a-predecessor';
        request.activityRows.add(invalidDependency);

        AbsProjectTemplateCreatorTypes.ValidationResult result =
            service.validateCreateRequest(request);

        Set<String> codes = collectCodes(result.issues);
        System.assertEquals(false, result.canDeploy);
        System.assert(codes.contains('INVALID_DAYS_TYPE'));
        System.assert(codes.contains('INVALID_DURATION'));
        System.assert(codes.contains('MISSING_OWNER_PROJECT_FIELD'));
        System.assert(codes.contains('PREDECESSOR_FORWARD_REFERENCE'));
        System.assert(codes.contains('INVALID_PREDECESSOR_FORMAT'));
        System.assertEquals(false, codes.contains('UNSCHEDULED_HAS_PREDECESSOR'));
        System.assertEquals(false, codes.contains('UNSCHEDULED_HAS_DURATION'));
        System.assertEquals(false, codes.contains('MISSING_RENDERED_LOGIC_PROJECT_FIELD'));
    }

    @IsTest
    static void helperNormalizers_transformAbsValues() {
        System.assertEquals(
            '7.0',
            AbsProjectTemplateCreatorService.normalizeAbsReferenceWbs('7')
        );
        System.assertEquals(
            '7.1',
            AbsProjectTemplateCreatorService.normalizeAbsReferenceWbs('7.1')
        );
        System.assertEquals(
            '1.0FS, 2.0SS, 3.0FF+2',
            AbsProjectTemplateCreatorService.normalizeAbsPredecessorValue(
                '1FS+0, 2SS-0, 3FF+2'
            )
        );
        System.assertEquals(
            '',
            AbsProjectTemplateCreatorService.normalizeAbsPredecessorValue('')
        );
        System.assertEquals(
            'Region__c == "West" && Custom_Field__c != null && Account__r.Name != null',
            AbsProjectTemplateCreatorService.normalizeRenderedLogicForAbs(
                'sitetracker__Project__r.Region__c == "West" && Project__r.Custom_Field__c != null && Account__r.Name != null'
            )
        );
        System.assertEquals(
            'Project_Manager__c',
            AbsProjectTemplateCreatorService.normalizeProjectFieldApiName('Project_Manager__r')
        );
        System.assertEquals(
            'Project_Manager__c',
            AbsProjectTemplateCreatorService.normalizeProjectFieldApiName('project manager')
        );
        System.assertEquals(
            'Project_Manager__c',
            AbsProjectTemplateCreatorService.extractOwnerProjectFieldApiName(
                'sitetracker__Project__r.Project_Manager__r'
            )
        );
        System.assertEquals(
            'Project_Manager__c',
            AbsProjectTemplateCreatorService.stripObjectReference(
                'sitetracker__Project__r.Project_Manager__c'
            )
        );
        System.assertEquals(
            '',
            AbsProjectTemplateCreatorService.extractOwnerProjectFieldApiName('Owner')
        );
    }

    @IsTest
    static void helperNormalizers_rejectTooManyOrTooLongPredecessors() {
        List<String> excessiveTokens = new List<String>();
        for (Integer index = 1; index <= 11; index++) {
            excessiveTokens.add(String.valueOf(index) + 'FS');
        }

        try {
            AbsProjectTemplateCreatorService.normalizeAbsPredecessorValue(
                String.join(excessiveTokens, ', ')
            );
            System.assert(false, 'Expected predecessor count failure.');
        } catch (AbsProjectTemplateCreatorService.CreatorException ex) {
            System.assert(ex.getMessage().contains('at most 10 predecessors'));
        }

        List<String> longTokens = new List<String>();
        for (Integer index = 0; index < 10; index++) {
            longTokens.add('123456789012345678901234567890' + String.valueOf(index) + 'FS');
        }

        try {
            AbsProjectTemplateCreatorService.normalizeAbsPredecessorValue(
                String.join(longTokens, ', ')
            );
            System.assert(false, 'Expected predecessor length failure.');
        } catch (AbsProjectTemplateCreatorService.CreatorException ex) {
            System.assert(ex.getMessage().contains('longer than'));
        }
    }

    @IsTest
    static void createProjectTemplate_stopsImmediatelyWhenCanceled() {
        FakeRepository repo = new FakeRepository();
        AbsProjectTemplateCreatorService service =
            new AbsProjectTemplateCreatorService(repo);
        RecordingCallbacks callbacks = new RecordingCallbacks(1);

        AbsProjectTemplateCreatorTypes.CreateRequest request =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        request.templateName = 'ABS Fiber Template';
        request.activityRows.add(buildRow(1, '1.0', 'Kickoff'));

        try {
            service.createProjectTemplate(request, callbacks);
            System.assert(false, 'Expected cancelation before insert.');
        } catch (AbsProjectTemplateCreatorService.CanceledException ex) {
            System.assertEquals('Deployment canceled.', ex.getMessage());
        }

        System.assertEquals(0, repo.insertedProjectTemplates.size());
        System.assertEquals(0, repo.insertedActivityTemplates.size());
        System.assertEquals(0, callbacks.logLines.size());
    }

    private static AbsProjectTemplateCreatorTypes.ActivityRow buildRow(
        Integer rowOrder,
        String wbsCode,
        String name
    ) {
        AbsProjectTemplateCreatorTypes.ActivityRow row =
            new AbsProjectTemplateCreatorTypes.ActivityRow();
        row.rowOrder = rowOrder;
        row.wbsCode = wbsCode;
        row.name = name;
        row.activityType = 'Activity';
        row.daysType = 'Business';
        row.duration = '';
        row.predecessor = '';
        row.enableScheduling = false;
        row.isMilestone = false;
        row.optionalActivity = false;
        row.critical = false;
        return row;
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
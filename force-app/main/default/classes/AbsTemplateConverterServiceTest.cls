@IsTest
private class AbsTemplateConverterServiceTest {
    private static Boolean cachedRealAbsTemplateSupport;

    private class LargeChunkConversionAssertionJob implements Queueable {
        public void execute(QueueableContext context) {
            FakeRepository repo = new FakeRepository();
            Id sourceId = repo.addProjectTemplate('Chunk Source', false);
            addSequentialActivities(repo, sourceId, 1000);

            AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
            AbsTemplateConverterTypes.ConversionRunResult result = service.runConversion(
                sourceId,
                'Chunk Target',
                new AbsTemplateConverterTypes.RemediationDraft()
            );

            System.assertEquals(true, result.success);
            System.assertEquals(1000, repo.insertedActivityTemplates.size());
            System.assertEquals(5, repo.activityInsertCallCount);
            System.assertEquals(
                new List<Integer>{ 200, 200, 200, 200, 200 },
                repo.activityInsertBatchSizes
            );
        }
    }

    private class FakeRepository implements AbsTemplateConverterService.Repository {
        private Map<Id, SObject> templatesById = new Map<Id, SObject>();
        private Map<Id, List<SObject>> activitiesByTemplateId = new Map<Id, List<SObject>>();
        private Map<String, AbsTemplateConverterService.ProjectFieldMetadata> projectFieldsByKey =
            new Map<String, AbsTemplateConverterService.ProjectFieldMetadata>();
        private Integer nextId = 1;
        private String restoreFailureMessage;
        private Map<String, String> restoreErrors = new Map<String, String>();
        private Map<Id, Integer> activeVersionCountsByTemplateId = new Map<Id, Integer>();
        private Boolean restoreCreatesActiveVersion = true;
        private String projectInsertFailureMessage;
        private String activityInsertFailureMessage;
        private String activeVersionLookupFailureMessage;
        private Integer failActivityInsertOnCallNumber;
        private Boolean clearInsertedStateOnActivityInsertFailure = false;
        private Set<Id> insertedProjectTemplateIds = new Set<Id>();
        private Map<String, Schema.SObjectType> objectTypeByApiName =
            new Map<String, Schema.SObjectType>();
        private Map<String, String> keyPrefixByObjectApiName = new Map<String, String>();

        @TestVisible
        private List<SObject> insertedProjectTemplates = new List<SObject>();
        @TestVisible
        private List<SObject> insertedActivityTemplates = new List<SObject>();
        @TestVisible
        private Integer activityInsertCallCount = 0;
        @TestVisible
        private List<Integer> activityInsertBatchSizes = new List<Integer>();

        FakeRepository() {
            addProjectField('Project_Manager__c', 'REFERENCE', new Set<String>{ 'User' });
            addProjectField('Development_Manager__c', 'REFERENCE', new Set<String>{ 'User' });
            addProjectField('Region__c', 'String', new Set<String>());
        }

        public List<SObject> findProjectTemplates(String searchText, Integer limitSize) {
            List<SObject> rows = new List<SObject>();
            for (SObject row : templatesById.values()) {
                String name = String.valueOf(row.get('Name'));
                Boolean absEnabled = (Boolean) row.get(AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD);
                if (
                    !absEnabled &&
                    (String.isBlank(searchText) || name.toLowerCase().contains(searchText.toLowerCase()))
                ) {
                    rows.add(row.clone(true, true, false, false));
                }
            }
            if (limitSize == null || rows.size() <= limitSize) {
                return rows;
            }

            List<SObject> limitedRows = new List<SObject>();
            for (Integer index = 0; index < limitSize; index++) {
                limitedRows.add(rows[index]);
            }
            return limitedRows;
        }

        public SObject getProjectTemplateById(Id templateId, List<String> fields) {
            SObject row = templatesById.get(templateId);
            return row == null ? null : row.clone(true, true, false, false);
        }

        public List<SObject> getProjectTemplatesByExactName(String targetName, Integer limitSize) {
            Map<String, SObject> rowsById = new Map<String, SObject>();
            String normalizedTargetName = String.isBlank(targetName) ? '' : targetName.trim();
            for (SObject row : templatesById.values()) {
                if (String.valueOf(row.get('Name')) == normalizedTargetName) {
                    SObject rowClone = row.clone(true, true, false, false);
                    rowsById.put(String.valueOf(rowClone.get('Id')), rowClone);
                }
            }

            List<String> orderedIds = new List<String>(rowsById.keySet());
            orderedIds.sort();
            List<SObject> rows = new List<SObject>();
            for (Integer index = orderedIds.size() - 1; index >= 0; index--) {
                rows.add(rowsById.get(orderedIds[index]));
            }

            if (limitSize == null || rows.size() <= limitSize) {
                return rows;
            }

            List<SObject> limitedRows = new List<SObject>();
            for (Integer index = 0; index < limitSize; index++) {
                limitedRows.add(rows[index]);
            }
            return limitedRows;
        }

        public List<SObject> getActivityTemplates(Id projectTemplateId, List<String> fields) {
            List<SObject> rows = activitiesByTemplateId.containsKey(projectTemplateId)
                ? activitiesByTemplateId.get(projectTemplateId)
                : new List<SObject>();
            List<SObject> clones = new List<SObject>();
            for (SObject row : rows) {
                clones.add(row.clone(true, true, false, false));
            }
            return clones;
        }

        public Map<Id, Integer> getActivityTemplateCounts(Set<Id> projectTemplateIds) {
            Map<Id, Integer> countsByTemplateId = new Map<Id, Integer>();
            if (projectTemplateIds == null) {
                return countsByTemplateId;
            }

            for (Id projectTemplateId : projectTemplateIds) {
                countsByTemplateId.put(
                    projectTemplateId,
                    activitiesByTemplateId.containsKey(projectTemplateId)
                        ? activitiesByTemplateId.get(projectTemplateId).size()
                        : 0
                );
            }

            return countsByTemplateId;
        }

        public Boolean projectTemplateNameExists(String targetName) {
            for (SObject row : templatesById.values()) {
                if (String.valueOf(row.get('Name')) == targetName) {
                    return true;
                }
            }
            for (SObject row : insertedProjectTemplates) {
                if (String.valueOf(row.get('Name')) == targetName) {
                    return true;
                }
            }
            return false;
        }

        public Map<String, AbsTemplateConverterService.ProjectFieldMetadata> getProjectFieldMetadataByApiName() {
            Map<String, AbsTemplateConverterService.ProjectFieldMetadata> out =
                new Map<String, AbsTemplateConverterService.ProjectFieldMetadata>();
            for (String key : projectFieldsByKey.keySet()) {
                AbsTemplateConverterService.ProjectFieldMetadata source = projectFieldsByKey.get(key);
                AbsTemplateConverterService.ProjectFieldMetadata clone =
                    new AbsTemplateConverterService.ProjectFieldMetadata();
                clone.apiName = source.apiName;
                clone.dataType = source.dataType;
                clone.referenceTo = new Set<String>(source.referenceTo);
                out.put(key, clone);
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

            String firstObjectApiName = records[0].getSObjectType().getDescribe().getName();
            if (records != null && !records.isEmpty()) {
                if (firstObjectApiName == AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT) {
                    activityInsertCallCount++;
                    activityInsertBatchSizes.add(records.size());
                    if (
                        failActivityInsertOnCallNumber != null &&
                        activityInsertCallCount == failActivityInsertOnCallNumber
                    ) {
                        if (clearInsertedStateOnActivityInsertFailure) {
                            rollbackInsertedState();
                        }
                        throw new AbsTemplateConverterService.ConverterException(
                            String.isNotBlank(activityInsertFailureMessage)
                                ? activityInsertFailureMessage
                                : 'Activity insert failed on purpose.'
                        );
                    }
                }
            }

            for (SObject record : records) {
                String objectApiName = firstObjectApiName;
                if (objectApiName == AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT) {
                    if (String.isNotBlank(projectInsertFailureMessage)) {
                        throw new AbsTemplateConverterService.ConverterException(projectInsertFailureMessage);
                    }
                    if (record.get('Id') == null) {
                        record.put('Id', fakeId(objectApiName));
                    }
                    SObject storedProjectTemplate = record.clone(true, true, false, false);
                    insertedProjectTemplates.add(storedProjectTemplate);
                    templatesById.put((Id) record.get('Id'), storedProjectTemplate);
                    activeVersionCountsByTemplateId.put((Id) record.get('Id'), 0);
                    insertedProjectTemplateIds.add((Id) record.get('Id'));
                    continue;
                }

                if (objectApiName == AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT) {
                    if (
                        failActivityInsertOnCallNumber == null &&
                        String.isNotBlank(activityInsertFailureMessage)
                    ) {
                        throw new AbsTemplateConverterService.ConverterException(activityInsertFailureMessage);
                    }
                    if (record.get('Id') == null) {
                        record.put('Id', fakeId(objectApiName));
                    }
                    SObject storedActivityTemplate = record.clone(true, true, false, false);
                    insertedActivityTemplates.add(storedActivityTemplate);
                    Id templateId = (Id) record.get('sitetracker__Project_Template__c');
                    if (!activitiesByTemplateId.containsKey(templateId)) {
                        activitiesByTemplateId.put(templateId, new List<SObject>());
                    }
                    activitiesByTemplateId.get(templateId).add(storedActivityTemplate);
                }
            }
        }

        public Map<String, String> restoreVersionReturnErrors(Id templateId) {
            if (String.isNotBlank(restoreFailureMessage)) {
                throw new AbsTemplateConverterService.ConverterException(restoreFailureMessage);
            }
            if ((restoreErrors == null || restoreErrors.isEmpty()) && restoreCreatesActiveVersion == true && templateId != null) {
                activeVersionCountsByTemplateId.put(templateId, 1);
            }
            return new Map<String, String>(restoreErrors);
        }

        public Integer getActiveProjectTemplateVersionCount(Id templateId) {
            if (String.isNotBlank(activeVersionLookupFailureMessage)) {
                throw new AbsTemplateConverterService.ConverterException(activeVersionLookupFailureMessage);
            }
            if (templateId == null) {
                return 0;
            }
            return activeVersionCountsByTemplateId.containsKey(templateId)
                ? activeVersionCountsByTemplateId.get(templateId)
                : 0;
        }

        @TestVisible
        private void addProjectField(String apiName, String dataType, Set<String> referenceTo) {
            AbsTemplateConverterService.ProjectFieldMetadata metadata =
                new AbsTemplateConverterService.ProjectFieldMetadata();
            metadata.apiName = apiName;
            metadata.dataType = dataType;
            metadata.referenceTo = referenceTo == null ? new Set<String>() : new Set<String>(referenceTo);
            projectFieldsByKey.put(apiName.toLowerCase(), metadata);
        }

        @TestVisible
        private void clearProjectField(String apiName) {
            projectFieldsByKey.remove(apiName.toLowerCase());
        }

        @TestVisible
        private Id addProjectTemplate(String name, Boolean absEnabled) {
            SObject row = newRecord(AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT);
            Id rowId = fakeId(AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT);
            row.put('Id', rowId);
            row.put('Name', name);
            row.put('sitetracker__Active__c', true);
            row.put('sitetracker__Allow_Updates_to_Rendered_Items_Only__c', false);
            row.put('sitetracker__Category__c', 'Deployment');
            row.put('sitetracker__Complete_Status__c', 'Complete');
            row.put('sitetracker__Manual_Forecast_Change_Behavior__c', 'Update the Activity Duration');
            row.put('sitetracker__Schedule_Show_Duration__c', true);
            row.put('sitetracker__Schedule_Show_WBS__c', true);
            row.put('sitetracker__Schedule_Use_Layouts__c', false);
            row.put('sitetracker__st_Allow_Custom_Predecessors__c', true);
            row.put(AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD, absEnabled);
            templatesById.put(rowId, row);
            return rowId;
        }

        @TestVisible
        private Id addActivityTemplate(Id projectTemplateId, String name, Map<String, Object> overrides) {
            SObject row = newRecord(AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT);
            row.put('Id', fakeId(AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT));
            row.put('Name', name);
            row.put('sitetracker__Project_Template__c', projectTemplateId);
            row.put('sitetracker__Activity_Type__c', 'Activity');
            row.put('sitetracker__st_Milestone__c', false);
            row.put('sitetracker__WBS_Code__c', '1');
            row.put('sitetracker__Days_Type__c', 'Business');
            row.put('sitetracker__Duration__c', 5);
            row.put('sitetracker__Order__c', 0);
            row.put('sitetracker__Predecessor_Type__c', 'FS');
            row.put('sitetracker__Predecessor__c', '');
            row.put('sitetracker__Rendered_Logic__c', '');
            row.put('sitetracker__Activity_Owner_Field__c', 'Project_Manager__c');
            row.put('sitetracker__Enable_Scheduling__c', true);
            row.put('sitetracker__st_Dependency_Type__c', 'FS');

            if (overrides != null) {
                for (String fieldApi : overrides.keySet()) {
                    row.put(fieldApi, overrides.get(fieldApi));
                }
            }

            if (!activitiesByTemplateId.containsKey(projectTemplateId)) {
                activitiesByTemplateId.put(projectTemplateId, new List<SObject>());
            }
            activitiesByTemplateId.get(projectTemplateId).add(row);
            return (Id) row.get('Id');
        }

        @TestVisible
        private void rollbackInsertedState() {
            for (Id insertedProjectTemplateId : insertedProjectTemplateIds) {
                templatesById.remove(insertedProjectTemplateId);
                activitiesByTemplateId.remove(insertedProjectTemplateId);
                activeVersionCountsByTemplateId.remove(insertedProjectTemplateId);
            }
            insertedProjectTemplateIds.clear();
            insertedProjectTemplates.clear();
            insertedActivityTemplates.clear();
        }

        private Id fakeId(String objectApiName) {
            String keyPrefix = keyPrefixByObjectApiName.get(objectApiName);
            if (String.isBlank(keyPrefix)) {
                keyPrefix = getObjectType(objectApiName).getDescribe().getKeyPrefix();
                keyPrefixByObjectApiName.put(objectApiName, keyPrefix);
            }
            String suffix = String.valueOf(nextId).leftPad(12, '0');
            nextId++;
            return Id.valueOf(keyPrefix + suffix);
        }

        private Schema.SObjectType getObjectType(String objectApiName) {
            if (!objectTypeByApiName.containsKey(objectApiName)) {
                Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
                if (objectType == null) {
                    throw new AbsTemplateConverterService.ConverterException(
                        'Required object not found: ' + objectApiName
                    );
                }
                objectTypeByApiName.put(objectApiName, objectType);
            }
            return objectTypeByApiName.get(objectApiName);
        }
    }

    @IsTest
    static void getProjectTemplateOptions_filtersAbsTemplatesAndReturnsDefaultTargetName() {
        FakeRepository repo = new FakeRepository();
        Id legacyTemplateId = repo.addProjectTemplate('Fiber Deployment', false);
        repo.addProjectTemplate('Fiber Deployment ABS', true);
        repo.addActivityTemplate(legacyTemplateId, 'Kickoff', new Map<String, Object>{ 'sitetracker__WBS_Code__c' => '10' });
        repo.addActivityTemplate(legacyTemplateId, 'Closeout', new Map<String, Object>{ 'sitetracker__WBS_Code__c' => '20' });

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        List<AbsTemplateConverterTypes.TemplateOption> options = service.getProjectTemplateOptions('Fiber');

        System.assertEquals(1, options.size());
        System.assertEquals('Fiber Deployment', options[0].name);
        System.assertEquals('Fiber Deployment_ABS Enabled', options[0].defaultTargetName);
        System.assertEquals(2, options[0].activityTemplateCount);
    }

    @IsTest
    static void getProjectTemplateOptions_keepsBaseDefaultTargetNameWhenDuplicatesExist() {
        FakeRepository repo = new FakeRepository();
        Id legacyTemplateId = repo.addProjectTemplate('Fiber Deployment', false);
        repo.addProjectTemplate('Fiber Deployment_ABS Enabled', true);
        repo.addProjectTemplate('Fiber Deployment_ABS Enabled 2', true);
        repo.addActivityTemplate(legacyTemplateId, 'Kickoff', new Map<String, Object>{ 'sitetracker__WBS_Code__c' => '10' });

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        List<AbsTemplateConverterTypes.TemplateOption> options = service.getProjectTemplateOptions('Fiber');

        System.assertEquals(1, options.size());
        System.assertEquals('Fiber Deployment_ABS Enabled', options[0].defaultTargetName);
    }

    @IsTest
    static void getTargetTemplateStatus_returnsLatestMatchingTemplateDetails() {
        FakeRepository repo = new FakeRepository();
        Id earlierTemplateId = repo.addProjectTemplate('Fiber Deployment_ABS Enabled', true);
        repo.addActivityTemplate(earlierTemplateId, 'Kickoff', null);

        Id latestTemplateId = repo.addProjectTemplate('Fiber Deployment_ABS Enabled', true);
        repo.addActivityTemplate(latestTemplateId, 'Start', null);
        repo.addActivityTemplate(latestTemplateId, 'Finish', null);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.TargetTemplateStatus status = service.getTargetTemplateStatus(
            'Fiber Deployment_ABS Enabled'
        );

        System.assertEquals('Fiber Deployment_ABS Enabled', status.targetName);
        System.assertEquals(2, status.matchingTemplateCount);
        System.assertEquals(latestTemplateId, status.latestTemplateId);
        System.assertEquals(2, status.latestActivityTemplateCount);
        System.assertEquals(true, status.latestTemplateAbsEnabled);
    }

    @IsTest
    static void preflight_returnsRemediationMetadataForWbsAndPredecessorBlockers() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Bad WBS',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__WBS_Code__c' => 'WBS4'
            }
        );
        repo.addActivityTemplate(
            sourceId,
            'Bad Predecessor',
            new Map<String, Object>{
                'sitetracker__Order__c' => 20,
                'sitetracker__WBS_Code__c' => '2',
                'sitetracker__Predecessor__c' => 'WBS4',
                'sitetracker__Predecessor_Type__c' => 'FS'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        AbsTemplateConverterTypes.PreflightIssue invalidWbsIssue = findIssue(result.blockers, 'INVALID_WBS');
        AbsTemplateConverterTypes.PreflightIssue predecessorIssue = findIssue(result.blockers, 'INVALID_PREDECESSOR_FORMAT');

        System.assertEquals('Bad WBS', invalidWbsIssue.recordName);
        System.assertEquals('wbs', invalidWbsIssue.remediation.fixKind);
        System.assertEquals('1', invalidWbsIssue.remediation.recommendedValue);

        System.assertEquals('Bad Predecessor', predecessorIssue.recordName);
        System.assertEquals('predecessor', predecessorIssue.remediation.fixKind);
        System.assertEquals('1.0FS', predecessorIssue.remediation.recommendedValue);
    }

    @IsTest
    static void preflight_ownerFieldClearsWhenProjectLookupExists() {
        FakeRepository repo = new FakeRepository();
        repo.addProjectField('Architect__c', 'REFERENCE', new Set<String>{ 'User' });
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Fiber Network Design',
            new Map<String, Object>{
                'sitetracker__Order__c' => 30,
                'sitetracker__Activity_Owner_Field__c' => 'sitetracker__Project__c.Architect__c'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(null, findIssue(result.blockers, 'UNSUPPORTED_OWNER_FIELD_REFERENCE'));
    }

    @IsTest
    static void preflight_skipsWbsBlockersForFieldActivities() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Apply Render Logic',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__Activity_Type__c' => 'Field',
                'sitetracker__WBS_Code__c' => ''
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(null, findIssue(result.blockers, 'BLANK_WBS'));
        System.assertEquals(null, findIssue(result.blockers, 'INVALID_WBS'));
        System.assertEquals(null, findIssue(result.blockers, 'DUPLICATE_WBS'));
        System.assertEquals(true, result.canRun);
    }

    @IsTest
    static void preflight_allowsBlankWbsForStandardActivities() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Start',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__Activity_Type__c' => 'Activity',
                'sitetracker__WBS_Code__c' => ''
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(null, findIssue(result.blockers, 'BLANK_WBS'));
        System.assertEquals(null, findIssue(result.blockers, 'INVALID_WBS'));
        System.assertEquals(null, findIssue(result.blockers, 'DUPLICATE_WBS'));
        System.assertEquals(true, result.canRun);
    }

    @IsTest
    static void preflight_ownerFieldBlocksWhenProjectFieldTypeIsWrong() {
        FakeRepository repo = new FakeRepository();
        repo.addProjectField('Architect__c', 'String', new Set<String>());
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Fiber Network Design',
            new Map<String, Object>{
                'sitetracker__Activity_Owner_Field__c' => 'sitetracker__Project__c.Architect__c'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        AbsTemplateConverterTypes.PreflightIssue issue = findIssue(result.blockers, 'UNSUPPORTED_OWNER_FIELD_REFERENCE');
        System.assertNotEquals(null, issue);
        System.assertEquals(true, issue.remediation.projectFieldExists);
        System.assertEquals(false, issue.remediation.projectFieldCompatible);
        System.assertEquals('String', issue.remediation.actualFieldType);
        System.assert(issue.detail.contains('Lookup(User)'));
    }

    @IsTest
    static void preflight_renderedLogicAcceptsExistingProjectField() {
        FakeRepository repo = new FakeRepository();
        repo.addProjectField('Apply_Render_Logic__c', 'String', new Set<String>());
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Apply Render Logic',
            new Map<String, Object>{
                'sitetracker__Rendered_Logic__c' => 'sitetracker__Project__c.Apply_Render_Logic__c == true'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(null, findIssue(result.blockers, 'UNSUPPORTED_RENDERED_LOGIC_REFERENCE'));
        System.assertEquals(null, findIssue(result.blockers, 'MISSING_RENDERED_LOGIC_PROJECT_FIELD'));
    }

    @IsTest
    static void preflight_rewritesRenderedLogicRecommendationsToBareProjectFields() {
        FakeRepository repo = new FakeRepository();
        repo.addProjectField('Apply_Render_Logic__c', 'String', new Set<String>());
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Start',
            new Map<String, Object>{
                'sitetracker__Rendered_Logic__c' => 'Milestone__r.Apply_Render_Logic__c == true'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        AbsTemplateConverterTypes.PreflightIssue issue = findIssue(
            result.blockers,
            'UNSUPPORTED_RENDERED_LOGIC_REFERENCE'
        );
        System.assertNotEquals(null, issue);
        System.assertEquals(
            'Apply_Render_Logic__c == true',
            issue.remediation.recommendedValue
        );
    }

    @IsTest
    static void preflight_ordersActivityIssuesByOrderThenNameThenId() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Beta',
            new Map<String, Object>{
                'sitetracker__Order__c' => 20,
                'sitetracker__WBS_Code__c' => 'WBS30'
            }
        );
        repo.addActivityTemplate(
            sourceId,
            'Bravo',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__WBS_Code__c' => 'WBS20'
            }
        );
        repo.addActivityTemplate(
            sourceId,
            'Alpha',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__WBS_Code__c' => 'WBS10'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Legacy Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        List<String> orderedNames = new List<String>();
        for (AbsTemplateConverterTypes.PreflightIssue issue : findStep(result.steps, 'activityTemplate').issues) {
            if (issue.code == 'INVALID_WBS') {
                orderedNames.add(issue.recordName);
            }
        }

        System.assertEquals(
            new List<String>{ 'Alpha', 'Bravo', 'Beta' },
            orderedNames
        );
    }

    @IsTest
    static void getActivityPreview_returnsOriginalAndEffectiveValues() {
        FakeRepository repo = new FakeRepository();
        repo.addProjectField('Apply_Render_Logic__c', 'String', new Set<String>());
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        Id activityId = repo.addActivityTemplate(
            sourceId,
            'Permit Application Submitted',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__WBS_Code__c' => 'WBS4',
                'sitetracker__Predecessor__c' => '1',
                'sitetracker__Predecessor_Type__c' => 'FS',
                'sitetracker__Rendered_Logic__c' => 'Milestone__r.Apply_Render_Logic__c == true'
            }
        );

        AbsTemplateConverterTypes.ActivityDraft draft = new AbsTemplateConverterTypes.ActivityDraft();
        draft.activityId = activityId;
        draft.applyWbs = true;
        draft.wbsCode = '7';
        draft.applyPredecessor = true;
        draft.predecessorValue = '7FS0';
        draft.applyRenderedLogic = true;
        draft.renderedLogic = 'sitetracker__Project__c.Apply_Render_Logic__c == true';

        AbsTemplateConverterTypes.RemediationDraft remediationDraft = new AbsTemplateConverterTypes.RemediationDraft();
        remediationDraft.activityDrafts.add(draft);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ActivityPreviewResult result = service.getActivityPreview(sourceId, remediationDraft);

        System.assertEquals(1, result.rows.size());
        System.assertEquals('Permit Application Submitted', result.rows[0].recordName);
        System.assertEquals('WBS4', findPreviewCell(result.rows[0], 'sitetracker__WBS_Code__c').originalValue);
        System.assertEquals('7.0', findPreviewCell(result.rows[0], 'sitetracker__WBS_Code__c').effectiveValue);
        System.assertEquals('1', findPreviewCell(result.rows[0], 'sitetracker__Predecessor__c').originalValue);
        System.assertEquals('7.0FS', findPreviewCell(result.rows[0], 'sitetracker__Predecessor__c').effectiveValue);
        System.assertEquals(
            'Apply_Render_Logic__c == true',
            findPreviewCell(result.rows[0], 'sitetracker__Rendered_Logic__c').effectiveValue
        );
    }

    @IsTest
    static void getActivityPreview_keepsRawPredecessorWhenLegacyPredecessorCannotConvert() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        repo.addActivityTemplate(
            sourceId,
            'Permit Received',
            new Map<String, Object>{
                'sitetracker__Order__c' => 20,
                'sitetracker__WBS_Code__c' => '2',
                'sitetracker__Predecessor__c' => 'WBS4',
                'sitetracker__Predecessor_Type__c' => 'FS'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ActivityPreviewResult result = service.getActivityPreview(
            sourceId,
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(1, result.rows.size());
        System.assertEquals('WBS4', findPreviewCell(result.rows[0], 'sitetracker__Predecessor__c').originalValue);
        System.assertEquals('WBS4', findPreviewCell(result.rows[0], 'sitetracker__Predecessor__c').effectiveValue);
    }

    @IsTest
    static void preflight_reportsLargeTemplateModeAtSupportedLimit() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Large Template', false);
        addSequentialActivities(repo, sourceId, 1000);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Large Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(true, result.canRun);
        System.assertEquals(1000, result.activityTemplateCount);
        System.assertEquals(true, result.isLargeTemplateMode);
        System.assertEquals(1000, result.maxSupportedActivityTemplateCount);
        System.assertEquals(250, result.largeTemplateThreshold);
        System.assertEquals(50, result.issuePageSize);
        System.assertEquals(null, findIssue(result.blockers, 'TOO_MANY_ACTIVITY_TEMPLATES'));
    }

    @IsTest
    static void preflight_blocksTemplatesAboveSupportedLimit() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Oversized Template', false);
        addSequentialActivities(repo, sourceId, 1001);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.PreflightResult result = service.preflight(
            sourceId,
            'Oversized Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        AbsTemplateConverterTypes.PreflightIssue limitIssue = findIssue(
            result.blockers,
            'TOO_MANY_ACTIVITY_TEMPLATES'
        );

        System.assertEquals(false, result.canRun);
        System.assertNotEquals(null, limitIssue);
        System.assert(limitIssue.detail.contains('1001 Activity Templates'));
    }

    @IsTest
    static void getActivityPreview_pagesLargeTemplatesAndUsesCuratedFields() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Preview Large Template', false);
        addSequentialActivities(repo, sourceId, 260);

        repo.activitiesByTemplateId.get(sourceId)[249].put('Name', 'Late Blocker');
        repo.activitiesByTemplateId.get(sourceId)[249].put('sitetracker__WBS_Code__c', 'BAD250');
        repo.activitiesByTemplateId.get(sourceId)[239].put('Name', 'Late Staged');

        AbsTemplateConverterTypes.ActivityDraft draft = new AbsTemplateConverterTypes.ActivityDraft();
        draft.activityId = (Id) repo.activitiesByTemplateId.get(sourceId)[239].get('Id');
        draft.applyWbs = true;
        draft.wbsCode = '240';

        AbsTemplateConverterTypes.RemediationDraft remediationDraft = new AbsTemplateConverterTypes.RemediationDraft();
        remediationDraft.activityDrafts.add(draft);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ActivityPreviewResult result = service.getActivityPreview(
            sourceId,
            remediationDraft,
            1,
            500
        );

        System.assertEquals(true, result.isLargeTemplateMode);
        System.assertEquals(260, result.totalRowCount);
        System.assertEquals(100, result.pageSize);
        System.assertEquals(1, result.pageNumber);
        System.assertEquals(100, result.returnedRowCount);
        System.assertEquals(true, result.truncated);
        System.assertEquals('Late Blocker', result.rows[0].recordName);
        System.assertEquals('Late Staged', result.rows[1].recordName);
        System.assertEquals(
            new List<String>{
                'sitetracker__Order__c',
                'sitetracker__Activity_Type__c',
                'sitetracker__WBS_Code__c',
                'sitetracker__Predecessor__c',
                'sitetracker__Rendered_Logic__c',
                'sitetracker__Activity_Owner_Field__c',
                'sitetracker__Condition__c'
            },
            new List<String>{
                result.columns[0].apiName,
                result.columns[1].apiName,
                result.columns[2].apiName,
                result.columns[3].apiName,
                result.columns[4].apiName,
                result.columns[5].apiName,
                result.columns[6].apiName
            }
        );
    }

    @IsTest
    static void buildWbsPredecessorAssistPrompt_returnsStrictJsonInstructionsAndOrderedRows() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Legacy Template', false);
        Id activityId = repo.addActivityTemplate(
            sourceId,
            'Alpha',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__WBS_Code__c' => '',
                'sitetracker__Predecessor__c' => 'WBS4'
            }
        );
        repo.addActivityTemplate(
            sourceId,
            'Beta',
            new Map<String, Object>{
                'sitetracker__Order__c' => 20,
                'sitetracker__WBS_Code__c' => '2',
                'sitetracker__Activity_Type__c' => 'Field'
            }
        );

        AbsTemplateConverterTypes.ActivityDraft draft = new AbsTemplateConverterTypes.ActivityDraft();
        draft.activityId = activityId;
        draft.applyWbs = true;
        draft.wbsCode = '1';

        AbsTemplateConverterTypes.RemediationDraft remediationDraft = new AbsTemplateConverterTypes.RemediationDraft();
        remediationDraft.activityDrafts.add(draft);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        String prompt = service.buildWbsPredecessorAssistPrompt(sourceId, remediationDraft);

        System.assert(prompt.contains('"updates"'));
        System.assert(prompt.contains('"activityId"'));
        System.assert(prompt.contains('stagedWbs=1'));
        System.assert(prompt.contains('activityType=Field'));
        System.assert(prompt.contains('Do not include wbsCode for activities where activityType is Field.'));
        System.assert(prompt.contains('Zero-lag predecessors should omit the trailing 0, such as 1.0FS.'));
        System.assert(prompt.indexOf('name=Alpha') < prompt.indexOf('name=Beta'));
    }

    @IsTest
    static void runConversion_usesStagedOverridesDuringInsert() {
        FakeRepository repo = new FakeRepository();
        repo.addProjectField('Apply_Render_Logic__c', 'String', new Set<String>());
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        Id activityId = repo.addActivityTemplate(
            sourceId,
            'Permit Application Submitted',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__WBS_Code__c' => 'WBS4',
                'sitetracker__Predecessor__c' => 'WBS4',
                'sitetracker__Predecessor_Type__c' => 'FS',
                'sitetracker__Rendered_Logic__c' => 'Milestone__r.Apply_Render_Logic__c == true'
            }
        );

        AbsTemplateConverterTypes.ActivityDraft draft = new AbsTemplateConverterTypes.ActivityDraft();
        draft.activityId = activityId;
        draft.applyWbs = true;
        draft.wbsCode = '1';
        draft.applyPredecessor = true;
        draft.predecessorValue = '1FS0';
        draft.applyRenderedLogic = true;
        draft.renderedLogic = 'sitetracker__Project__c.Apply_Render_Logic__c == true';

        AbsTemplateConverterTypes.RemediationDraft remediationDraft = new AbsTemplateConverterTypes.RemediationDraft();
        remediationDraft.activityDrafts.add(draft);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult result = service.runConversion(
            sourceId,
            'Fiber Deployment_ABS Enabled',
            remediationDraft
        );

        System.assertEquals(true, result.success);
        System.assertEquals(1, repo.insertedProjectTemplates.size());
        System.assertEquals(1, repo.insertedActivityTemplates.size());
        System.assertEquals('1.0', repo.insertedActivityTemplates[0].get('sitetracker__WBS_Code__c'));
        System.assertEquals('1.0FS', repo.insertedActivityTemplates[0].get('sitetracker__Predecessor__c'));
        System.assertEquals(
            'Apply_Render_Logic__c == true',
            repo.insertedActivityTemplates[0].get('sitetracker__Rendered_Logic__c')
        );
    }

    @IsTest
    static void runConversion_normalizesMilestoneWbsAlongsidePredecessors() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        repo.addActivityTemplate(
            sourceId,
            'Neighborhood Selection',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__Activity_Type__c' => 'Milestone',
                'sitetracker__WBS_Code__c' => '1'
            }
        );
        repo.addActivityTemplate(
            sourceId,
            'Fiber Network Design',
            new Map<String, Object>{
                'sitetracker__Order__c' => 20,
                'sitetracker__Activity_Type__c' => 'Milestone',
                'sitetracker__WBS_Code__c' => '2',
                'sitetracker__Predecessor__c' => '1',
                'sitetracker__Predecessor_Type__c' => 'FS'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult result = service.runConversion(
            sourceId,
            'Fiber Deployment_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(true, result.success);
        System.assertEquals(2, repo.insertedActivityTemplates.size());
        System.assertEquals('1.0', repo.insertedActivityTemplates[0].get('sitetracker__WBS_Code__c'));
        System.assertEquals('2.0', repo.insertedActivityTemplates[1].get('sitetracker__WBS_Code__c'));
        System.assertEquals('1.0FS', repo.insertedActivityTemplates[1].get('sitetracker__Predecessor__c'));
    }

    @IsTest
    static void runConversion_doesNotInsertWhenMissingProjectFieldBlockerRemains() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        repo.addActivityTemplate(
            sourceId,
            'Owner Ref',
            new Map<String, Object>{
                'sitetracker__Activity_Owner_Field__c' => 'DevProject__c.Architect__c'
            }
        );

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult result = service.runConversion(
            sourceId,
            'Fiber Deployment_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(false, result.success);
        System.assert(result.message.startsWith('Conversion blocked by preflight.'));
        System.assert(result.message.contains('"Owner Ref" needs a Project field before conversion can run.'));
        System.assertEquals(0, repo.insertedProjectTemplates.size());
        System.assertEquals(0, repo.insertedActivityTemplates.size());
    }

    @IsTest
    static void runConversion_includesCheckedValuesWhenPreflightStillBlocks() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        Id activityId = repo.addActivityTemplate(
            sourceId,
            'Permit Application Submitted',
            new Map<String, Object>{
                'sitetracker__WBS_Code__c' => 'WBS4'
            }
        );

        AbsTemplateConverterTypes.ActivityDraft draft = new AbsTemplateConverterTypes.ActivityDraft();
        draft.activityId = activityId;
        draft.applyWbs = true;
        draft.wbsCode = 'BAD4';

        AbsTemplateConverterTypes.RemediationDraft remediationDraft = new AbsTemplateConverterTypes.RemediationDraft();
        remediationDraft.activityDrafts.add(draft);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult result = service.runConversion(
            sourceId,
            'Fiber Deployment_ABS Enabled',
            remediationDraft
        );

        System.assertEquals(false, result.success);
        System.assert(result.message.contains('Checked value: "BAD4".'));
        System.assertEquals(0, repo.insertedProjectTemplates.size());
        System.assertEquals(0, repo.insertedActivityTemplates.size());
    }

    @IsTest
    static void runConversion_insertsLargeTemplatesInChunks() {
        Test.startTest();
        System.enqueueJob(new LargeChunkConversionAssertionJob());
        Test.stopTest();
    }

    @IsTest
    static void runConversion_clearsInsertedStateWhenLaterChunkFails() {
        FakeRepository repo = new FakeRepository();
        repo.activityInsertFailureMessage = 'Chunk 2 failed on purpose.';
        repo.failActivityInsertOnCallNumber = 2;
        repo.clearInsertedStateOnActivityInsertFailure = true;
        Id sourceId = repo.addProjectTemplate('Chunk Rollback Source', false);
        addSequentialActivities(repo, sourceId, 401);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult result = service.runConversion(
            sourceId,
            'Chunk Rollback Target',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(false, result.success);
        System.assert(result.message.contains('rolled back'));
        System.assertEquals(0, repo.insertedProjectTemplates.size());
        System.assertEquals(0, repo.insertedActivityTemplates.size());
    }

    @IsTest
    static void finalizeConvertedTemplate_returnsSuccessWhenActiveVersionLinked() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        repo.addActivityTemplate(sourceId, 'Kickoff', null);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult conversionResult = service.runConversion(
            sourceId,
            'Fiber Deployment_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        AbsTemplateConverterTypes.TemplateFinalizeResult finalizeResult =
            service.finalizeConvertedTemplate(conversionResult.createdProjectTemplateId);

        System.assertEquals(true, finalizeResult.success);
        System.assertEquals(false, finalizeResult.hasWarnings);
        System.assertEquals(1, finalizeResult.activeVersionCount);
        System.assertEquals('Conversion completed successfully.', finalizeResult.message);
    }

    @IsTest
    static void finalizeConvertedTemplate_warnsWhenNoActiveVersionLinked() {
        FakeRepository repo = new FakeRepository();
        repo.restoreCreatesActiveVersion = false;
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        repo.addActivityTemplate(sourceId, 'Kickoff', null);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult conversionResult = service.runConversion(
            sourceId,
            'Fiber Deployment_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        AbsTemplateConverterTypes.TemplateFinalizeResult finalizeResult =
            service.finalizeConvertedTemplate(conversionResult.createdProjectTemplateId);

        System.assertEquals(true, finalizeResult.success);
        System.assertEquals(true, finalizeResult.hasWarnings);
        System.assertEquals(0, finalizeResult.activeVersionCount);
        System.assert(finalizeResult.message.contains('No linked active Project Template Version was found afterward'));
    }

    @IsTest
    static void buildMigrationAuditPrompt_includesUpdatedConverterBehaviorNotes() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Fiber Deployment', false);
        Id activityId = repo.addActivityTemplate(
            sourceId,
            'Permit Application Submitted',
            new Map<String, Object>{
                'sitetracker__Order__c' => 10,
                'sitetracker__WBS_Code__c' => 'WBS4',
                'sitetracker__Predecessor__c' => 'WBS4',
                'sitetracker__Predecessor_Type__c' => 'FS'
            }
        );

        AbsTemplateConverterTypes.ActivityDraft draft = new AbsTemplateConverterTypes.ActivityDraft();
        draft.activityId = activityId;
        draft.applyWbs = true;
        draft.wbsCode = '4';
        draft.applyPredecessor = true;
        draft.predecessorValue = '4FS';

        AbsTemplateConverterTypes.RemediationDraft remediationDraft =
            new AbsTemplateConverterTypes.RemediationDraft();
        remediationDraft.activityDrafts.add(draft);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        String prompt = service.buildMigrationAuditPrompt(
            sourceId,
            'Fiber Deployment_ABS Enabled',
            remediationDraft
        );

        System.assert(prompt.contains('## Migration guide summary'));
        System.assert(
            prompt.contains(
                'The converter can create a new ABS template even if another Project Template already uses the same Name value.'
            )
        );
        System.assert(
            prompt.contains(
                'Zero-lag ABS predecessors should follow the org-standard syntax without a trailing 0, such as 1.0FS instead of 1.0FS0.'
            )
        );
        System.assert(prompt.contains('stagedWbsCode: 4.0'));
        System.assert(prompt.contains('stagedPredecessor: 4.0FS'));
    }

    @IsTest
    static void buildMigrationAuditPrompt_omitsActivitySnapshotsInLargeTemplateMode() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Large Audit Template', false);
        addSequentialActivities(repo, sourceId, 260);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        String prompt = service.buildMigrationAuditPrompt(
            sourceId,
            'Large Audit Template_ABS Enabled',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assert(prompt.contains('large-template mode'));
        System.assert(prompt.contains('activityTemplateCount: 260'));
        System.assert(prompt.contains('Omitted in large-template mode'));
        System.assert(!prompt.contains('### Activity 1:'));
    }

    @IsTest
    static void buildWbsPredecessorAssistPrompt_throwsForLargeTemplates() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Large Assist Template', false);
        addSequentialActivities(repo, sourceId, 260);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);

        try {
            service.buildWbsPredecessorAssistPrompt(
                sourceId,
                new AbsTemplateConverterTypes.RemediationDraft()
            );
            System.assert(false, 'Expected ConverterException');
        } catch (AbsTemplateConverterService.ConverterException ex) {
            System.assert(ex.getMessage().contains('unavailable'));
            System.assert(ex.getMessage().contains('250'));
        }
    }

    @IsTest
    static void helperMethods_normalizeConverterValues() {
        Map<String, Id> uniqueSourceWbsToActivityId = new Map<String, Id>();
        Map<Id, String> recommendedWbsByActivityId = new Map<Id, String>();
        Id mappedActivityId = Id.valueOf('a01000000000001AAA');
        uniqueSourceWbsToActivityId.put('WBS4', mappedActivityId);
        recommendedWbsByActivityId.put(mappedActivityId, '7');

        System.assertEquals(
            '1.0FS, 2.1FS',
            AbsTemplateConverterService.formatLegacyPredecessors('1, 2.1', 'fs')
        );
        System.assertEquals(
            '1.0FS, 2.1SS-3',
            AbsTemplateConverterService.normalizeAbsPredecessorValue('1FS0, 2.1SS-3')
        );
        System.assertEquals(
            '1.0FS+1, 2.1SS-3',
            AbsTemplateConverterService.normalizeAbsPredecessorValue('1FS+1, 2.1SS-3')
        );
        System.assertEquals(
            '7.0FF, 2.0FF',
            AbsTemplateConverterService.recommendConvertedPredecessors(
                'WBS4, 2',
                'ff',
                uniqueSourceWbsToActivityId,
                recommendedWbsByActivityId
            )
        );
        System.assertEquals('3.0', AbsTemplateConverterService.normalizeAbsReferenceWbs('3'));
        System.assertEquals('3.1', AbsTemplateConverterService.normalizeAbsReferenceWbs('3.1'));
        System.assertEquals(
            '4.0FS',
            AbsTemplateConverterService.formatAbsPredecessorToken('4', 'FS', '0')
        );
        System.assertEquals('4.0FS+1', AbsTemplateConverterService.formatAbsPredecessorToken('4', 'FS', '+1'));
        System.assertEquals('', AbsTemplateConverterService.normalizeAbsLagSuffix('000'));
        System.assertEquals('', AbsTemplateConverterService.normalizeAbsLagSuffix('+000'));
        System.assertEquals('-3', AbsTemplateConverterService.normalizeAbsLagSuffix('-3'));
        System.assertEquals(
            'Owner__c',
            AbsTemplateConverterService.stripObjectReference(
                'sitetracker__Project__c.Owner__c'
            )
        );
        System.assertEquals(
            'Fiber Deployment_ABS Enabled',
            AbsTemplateConverterService.suggestTargetName('Fiber Deployment')
        );
        System.assertEquals(
            'Apply_Render_Logic__c',
            AbsTemplateConverterService.normalizeProjectFieldApiName('Apply Render Logic')
        );
        System.assertEquals(
            'Architect__c',
            AbsTemplateConverterService.normalizeProjectFieldApiName('Architect__r')
        );
        System.assertEquals(
            'Apply_Render_Logic__c == TRUE && Other__c == FALSE',
            AbsTemplateConverterService.normalizeRenderedLogicForAbs(
                'sitetracker__Project__c.Apply_Render_Logic__c == TRUE && Other__c == FALSE'
            )
        );
    }

    @IsTest
    static void helperMethods_throwHelpfulErrorsForInvalidValues() {
        try {
            AbsTemplateConverterService.normalizeAbsPredecessorValue('BAD');
            System.assert(false, 'Expected invalid ABS predecessor exception');
        } catch (AbsTemplateConverterService.ConverterException ex) {
            System.assert(ex.getMessage().contains('Enter an ABS predecessor value'));
        }

        try {
            AbsTemplateConverterService.formatLegacyPredecessors('WBS4', 'FS');
            System.assert(false, 'Expected invalid legacy predecessor exception');
        } catch (AbsTemplateConverterService.ConverterException ex) {
            System.assert(ex.getMessage().contains('is not a numeric WBS reference'));
        }

        try {
            AbsTemplateConverterService.recommendConvertedPredecessors(
                'WBS4',
                'FS',
                new Map<String, Id>(),
                new Map<Id, String>()
            );
            System.assert(false, 'Expected unmapped predecessor exception');
        } catch (AbsTemplateConverterService.ConverterException ex) {
            System.assert(ex.getMessage().contains('does not match one unique activity WBS'));
        }
    }

    @IsTest
    static void orgRepository_coversQueryAndShortCircuitHelpers() {
        AbsTemplateConverterService.OrgRepository repo = new AbsTemplateConverterService.OrgRepository();
        Id legacyTemplateId = createRealProjectTemplate('Repo Coverage Legacy', false);
        Id absTemplateId = orgSupportsRealAbsEnabledProjectTemplates()
            ? createRealProjectTemplate('Repo Coverage ABS', true)
            : null;

        List<SObject> searchResults = repo.findProjectTemplates('Repo Coverage', 25);
        Set<Id> returnedIds = new Set<Id>();
        for (SObject row : searchResults) {
            returnedIds.add((Id) row.get('Id'));
        }

        System.assert(returnedIds.contains(legacyTemplateId));
        if (absTemplateId != null) {
            System.assert(!returnedIds.contains(absTemplateId));
        }
        System.assertEquals(
            legacyTemplateId,
            (Id) repo.getProjectTemplateById(
                legacyTemplateId,
                AbsTemplateConverterConfig.getProjectTemplateQueryFields()
            ).get('Id')
        );
        System.assertEquals(
            null,
            repo.getProjectTemplateById(null, AbsTemplateConverterConfig.getProjectTemplateQueryFields())
        );
        System.assertEquals(1, repo.getProjectTemplatesByExactName('Repo Coverage Legacy', 10).size());
        System.assertEquals(0, repo.getProjectTemplatesByExactName('', 10).size());
        System.assertEquals(0, repo.getActivityTemplates(null, AbsTemplateConverterConfig.getActivityTemplateQueryFields()).size());
        System.assertEquals(
            0,
            repo.getActivityTemplates(legacyTemplateId, AbsTemplateConverterConfig.getActivityTemplateQueryFields()).size()
        );
        System.assertEquals(0, repo.getActivityTemplateCounts(new Set<Id>()).size());
        System.assertEquals(0, repo.getActivityTemplateCounts(new Set<Id>{ legacyTemplateId }).size());
        System.assertEquals(false, repo.projectTemplateNameExists(''));
        System.assertEquals(true, repo.projectTemplateNameExists('Repo Coverage Legacy'));
        System.assert(repo.getProjectFieldMetadataByApiName().size() > 0);
        System.assertNotEquals(null, repo.newRecord(AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT));
        SObject insertedTemplate = repo.newRecord(AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT);
        insertedTemplate.put('Name', 'Repo Coverage Inserted');
        insertedTemplate.put('sitetracker__Active__c', true);
        insertedTemplate.put('sitetracker__Allow_Updates_to_Rendered_Items_Only__c', false);
        insertedTemplate.put('sitetracker__Category__c', 'Deployment');
        insertedTemplate.put('sitetracker__Complete_Status__c', 'Complete');
        insertedTemplate.put('sitetracker__Manual_Forecast_Change_Behavior__c', 'Update the Activity Duration');
        insertedTemplate.put('sitetracker__Schedule_Show_Duration__c', true);
        insertedTemplate.put('sitetracker__Schedule_Show_WBS__c', true);
        insertedTemplate.put('sitetracker__Schedule_Use_Layouts__c', false);
        insertedTemplate.put('sitetracker__st_Allow_Custom_Predecessors__c', false);
        insertedTemplate.put(AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD, false);
        repo.insertRecords(new List<SObject>{ insertedTemplate });
        System.assertNotEquals(null, insertedTemplate.get('Id'));
        System.assertEquals(1, repo.getProjectTemplatesByExactName('Repo Coverage Inserted', 10).size());
        repo.insertRecords(null);
        repo.insertRecords(new List<SObject>());
        System.assertEquals(0, repo.restoreVersionReturnErrors(null).size());
        System.assertEquals(0, repo.getActiveProjectTemplateVersionCount(null));
        System.assertEquals(0, repo.getActiveProjectTemplateVersionCount(legacyTemplateId));

        try {
            repo.newRecord('Bogus__c');
            System.assert(false, 'Expected missing object exception');
        } catch (AbsTemplateConverterService.ConverterException ex) {
            System.assert(ex.getMessage().contains('Required object not found'));
        }
    }

    @IsTest
    static void runConversion_returnsRollbackIssueWhenInsertFails() {
        FakeRepository repo = new FakeRepository();
        repo.activityInsertFailureMessage = 'Activity insert failed on purpose.';
        Id sourceId = repo.addProjectTemplate('Rollback Source', false);
        repo.addActivityTemplate(sourceId, 'Kickoff', null);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult result = service.runConversion(
            sourceId,
            'Rollback Target',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assertEquals(false, result.success);
        System.assertEquals(null, result.createdProjectTemplateId);
        System.assert(result.message.contains('rolled back'));
        System.assertEquals('error', findStep(result.steps, AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE).status);
        System.assertEquals('error', findStep(result.steps, AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE).status);
        System.assertEquals(
            'RUN_FAILED',
            findStep(result.steps, AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE).issues[0].code
        );
    }

    @IsTest
    static void finalizeConvertedTemplate_collectsRestoreAndVerificationFailures() {
        FakeRepository repo = new FakeRepository();
        Id sourceId = repo.addProjectTemplate('Finalize Warning Source', false);
        repo.addActivityTemplate(sourceId, 'Kickoff', null);

        AbsTemplateConverterService service = new AbsTemplateConverterService(repo);
        AbsTemplateConverterTypes.ConversionRunResult conversionResult = service.runConversion(
            sourceId,
            'Finalize Warning Target',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        repo.restoreFailureMessage = 'Restore failed on purpose.';
        repo.activeVersionLookupFailureMessage = 'Active version lookup failed on purpose.';

        AbsTemplateConverterTypes.TemplateFinalizeResult finalizeResult =
            service.finalizeConvertedTemplate(conversionResult.createdProjectTemplateId);

        System.assertEquals(true, finalizeResult.success);
        System.assertEquals(true, finalizeResult.hasWarnings);
        System.assertEquals(0, finalizeResult.activeVersionCount);
        System.assert(finalizeResult.message.contains('Restore failed on purpose.'));
        System.assert(finalizeResult.message.contains('Active version lookup failed on purpose.'));
    }

    @IsTest
    static void buildMigrationAuditPrompt_handlesMissingSourceTemplate() {
        AbsTemplateConverterService service = new AbsTemplateConverterService(new FakeRepository());
        String prompt = service.buildMigrationAuditPrompt(
            null,
            'Missing Source Target',
            new AbsTemplateConverterTypes.RemediationDraft()
        );

        System.assert(prompt.contains('sourceTemplateId: (blank)'));
        System.assert(prompt.contains('conversionCanRunNow: false'));
        System.assert(prompt.contains('MISSING_SOURCE_TEMPLATE'));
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

    private static AbsTemplateConverterTypes.StepResult findStep(
        List<AbsTemplateConverterTypes.StepResult> steps,
        String key
    ) {
        for (AbsTemplateConverterTypes.StepResult step : steps) {
            if (step.key == key) {
                return step;
            }
        }
        return null;
    }

    private static AbsTemplateConverterTypes.ActivityPreviewCell findPreviewCell(
        AbsTemplateConverterTypes.ActivityPreviewRow row,
        String apiName
    ) {
        for (AbsTemplateConverterTypes.ActivityPreviewCell cell : row.cells) {
            if (cell.apiName == apiName) {
                return cell;
            }
        }
        return null;
    }

    private static void addSequentialActivities(
        FakeRepository repo,
        Id projectTemplateId,
        Integer count
    ) {
        for (Integer index = 1; index <= count; index++) {
            repo.addActivityTemplate(
                projectTemplateId,
                'Activity ' + String.valueOf(index),
                new Map<String, Object>{
                    'sitetracker__Order__c' => index,
                    'sitetracker__WBS_Code__c' => String.valueOf(index)
                }
            );
        }
    }

    private static Id createRealProjectTemplate(String name, Boolean absEnabled) {
        sitetracker__Project_Template__c templateRecord = buildRealProjectTemplate(name, absEnabled);
        insert templateRecord;
        return templateRecord.Id;
    }

    private static Boolean orgSupportsRealAbsEnabledProjectTemplates() {
        if (cachedRealAbsTemplateSupport != null) {
            return cachedRealAbsTemplateSupport;
        }

        Savepoint savepoint = Database.setSavepoint();
        try {
            insert buildRealProjectTemplate('ABS Repo Probe', true);
            cachedRealAbsTemplateSupport = true;
        } catch (DmlException ex) {
            if (ex.getMessage().contains('Activity-Based Scheduling cannot be enabled')) {
                cachedRealAbsTemplateSupport = false;
            } else {
                throw ex;
            }
        }
        Database.rollback(savepoint);
        return cachedRealAbsTemplateSupport;
    }

    private static sitetracker__Project_Template__c buildRealProjectTemplate(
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
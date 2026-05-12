public with sharing class AbsTemplateConverterService {
    public interface Repository {
        List<SObject> findProjectTemplates(String searchText, Integer limitSize);
        List<SObject> getProjectTemplatesByExactName(String targetName, Integer limitSize);
        SObject getProjectTemplateById(Id templateId, List<String> fields);
        List<SObject> getActivityTemplates(Id projectTemplateId, List<String> fields);
        Map<Id, Integer> getActivityTemplateCounts(Set<Id> projectTemplateIds);
        Boolean projectTemplateNameExists(String targetName);
        Map<String, ProjectFieldMetadata> getProjectFieldMetadataByApiName();
        SObject newRecord(String objectApiName);
        void insertRecords(List<SObject> records);
        Map<String, String> restoreVersionReturnErrors(Id templateId);
        Integer getActiveProjectTemplateVersionCount(Id templateId);
    }

    public class ConverterException extends Exception {
    }

    public class ProjectFieldMetadata {
        public String apiName;
        public String dataType;
        public Set<String> referenceTo = new Set<String>();
    }

    private class WorkingSet {
        public SObject sourceTemplate;
        public List<SObject> sourceActivityTemplates = new List<SObject>();
        public List<SObject> activityTemplates = new List<SObject>();
        public Map<Id, SObject> sourceActivityById = new Map<Id, SObject>();
        public Map<Id, SObject> activityById = new Map<Id, SObject>();
        public Map<Id, AbsTemplateConverterTypes.ActivityDraft> activityDraftsById = new Map<Id, AbsTemplateConverterTypes.ActivityDraft>();
        public AbsTemplateConverterTypes.RemediationDraft remediationDraft;
        public Map<String, ProjectFieldMetadata> projectFieldsByKey = new Map<String, ProjectFieldMetadata>();
        public Map<Id, String> recommendedWbsByActivityId = new Map<Id, String>();
        public Map<String, Id> uniqueSourceWbsToActivityId = new Map<String, Id>();
        public Map<Id, Integer> activitySortRankById = new Map<Id, Integer>();
    }

    public class OrgRepository implements Repository {
        private List<String> filterExistingFields(String objectApiName, List<String> fields) {
            if (fields == null || fields.isEmpty()) {
                return new List<String>();
            }

            Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
            if (objectType == null) {
                return new List<String>(fields);
            }

            Map<String, Schema.SObjectField> fieldMap = objectType.getDescribe().fields.getMap();
            List<String> safeFields = new List<String>();
            for (String fieldApi : fields) {
                if (String.isBlank(fieldApi)) {
                    continue;
                }
                if (fieldApi.contains('.') || fieldMap.containsKey(fieldApi)) {
                    safeFields.add(fieldApi);
                }
            }
            return safeFields;
        }

        public List<SObject> findProjectTemplates(String searchText, Integer limitSize) {
            Integer safeLimit = Math.max(1, Math.min(limitSize, 100));
            String soql =
                'SELECT ' +
                String.join(AbsTemplateConverterConfig.getProjectTemplateSearchFields(), ', ') +
                ' FROM ' +
                AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT +
                ' WHERE ' +
                AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD +
                ' = false';

            if (String.isNotBlank(searchText)) {
                String escaped = '%' + String.escapeSingleQuotes(searchText.trim()) + '%';
                soql += ' AND Name LIKE \'' + escaped + '\'';
            }

            soql += ' ORDER BY Name, LastModifiedDate DESC, Id LIMIT ' + safeLimit;
            return Database.query(soql);
        }

        public SObject getProjectTemplateById(Id templateId, List<String> fields) {
            if (templateId == null) {
                return null;
            }
            List<SObject> rows = Database.query(
                'SELECT ' +
                String.join(fields, ', ') +
                ' FROM ' +
                AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT +
                ' WHERE Id = \'' +
                String.escapeSingleQuotes(String.valueOf(templateId)) +
                '\' LIMIT 1'
            );
            return rows.isEmpty() ? null : rows[0];
        }

        public List<SObject> getProjectTemplatesByExactName(String targetName, Integer limitSize) {
            if (String.isBlank(targetName)) {
                return new List<SObject>();
            }

            Integer safeLimit = Math.max(1, Math.min(limitSize, 200));
            return Database.query(
                'SELECT Id, Name, ' +
                AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD +
                ' FROM ' +
                AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT +
                ' WHERE Name = \'' +
                String.escapeSingleQuotes(targetName.trim()) +
                '\' ORDER BY CreatedDate DESC, LastModifiedDate DESC, Id DESC LIMIT ' +
                safeLimit
            );
        }

        public List<SObject> getActivityTemplates(Id projectTemplateId, List<String> fields) {
            if (projectTemplateId == null) {
                return new List<SObject>();
            }
            List<String> safeFields = filterExistingFields(
                AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT,
                fields
            );
            return Database.query(
                'SELECT ' +
                String.join(safeFields, ', ') +
                ' FROM ' +
                AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT +
                ' WHERE ' +
                AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PROJECT_TEMPLATE_FIELD +
                ' = \'' +
                String.escapeSingleQuotes(String.valueOf(projectTemplateId)) +
                '\' ORDER BY sitetracker__Order__c NULLS LAST, Name, Id'
            );
        }

        public Map<Id, Integer> getActivityTemplateCounts(Set<Id> projectTemplateIds) {
            Map<Id, Integer> countsByTemplateId = new Map<Id, Integer>();
            if (projectTemplateIds == null || projectTemplateIds.isEmpty()) {
                return countsByTemplateId;
            }

            for (AggregateResult row : [
                SELECT sitetracker__Project_Template__c templateId, COUNT(Id) activityCount
                FROM sitetracker__Activity_Template__c
                WHERE sitetracker__Project_Template__c IN :projectTemplateIds
                GROUP BY sitetracker__Project_Template__c
            ]) {
                countsByTemplateId.put(
                    (Id) row.get('templateId'),
                    Integer.valueOf(String.valueOf(row.get('activityCount')))
                );
            }

            return countsByTemplateId;
        }

        public Boolean projectTemplateNameExists(String targetName) {
            if (String.isBlank(targetName)) {
                return false;
            }
            List<SObject> rows = Database.query(
                'SELECT Id FROM ' +
                AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT +
                ' WHERE Name = \'' +
                String.escapeSingleQuotes(targetName.trim()) +
                '\' LIMIT 1'
            );
            return !rows.isEmpty();
        }

        public Map<String, ProjectFieldMetadata> getProjectFieldMetadataByApiName() {
            Schema.SObjectType sObjectType = requireSObjectType(AbsTemplateConverterConfig.PROJECT_OBJECT);
            Map<String, ProjectFieldMetadata> out = new Map<String, ProjectFieldMetadata>();
            Map<String, Schema.SObjectField> fieldsByApiName = sObjectType.getDescribe().fields.getMap();

            for (String apiName : fieldsByApiName.keySet()) {
                Schema.DescribeFieldResult describe = fieldsByApiName.get(apiName).getDescribe();
                ProjectFieldMetadata metadata = new ProjectFieldMetadata();
                metadata.apiName = apiName;
                metadata.dataType = String.valueOf(describe.getType());
                if (describe.getType() == Schema.DisplayType.Reference) {
                    for (Schema.SObjectType referenceType : describe.getReferenceTo()) {
                        metadata.referenceTo.add(referenceType.getDescribe().getName());
                    }
                }
                out.put(buildProjectFieldLookupKey(apiName), metadata);
            }

            return out;
        }

        public SObject newRecord(String objectApiName) {
            return requireSObjectType(objectApiName).newSObject();
        }

        public void insertRecords(List<SObject> records) {
            if (records == null || records.isEmpty()) {
                return;
            }
            insert records;
        }

        public Map<String, String> restoreVersionReturnErrors(Id templateId) {
            if (templateId == null) {
                return new Map<String, String>();
            }

            Map<String, Object> rawRestoreErrors = sitetracker.StScheduleManagerController.restoreVersionReturnErrors(templateId);
            if (rawRestoreErrors == null) {
                return new Map<String, String>();
            }

            Map<String, String> restoreErrors = new Map<String, String>();
            for (String errorKey : rawRestoreErrors.keySet()) {
                Object errorValue = rawRestoreErrors.get(errorKey);
                restoreErrors.put(errorKey, errorValue == null ? '' : String.valueOf(errorValue));
            }
            return restoreErrors;
        }

        public Integer getActiveProjectTemplateVersionCount(Id templateId) {
            if (templateId == null) {
                return 0;
            }

            return [
                SELECT COUNT()
                FROM sitetracker__Project_Template_Version__c
                WHERE sitetracker__Project_Template__c = :templateId
                AND sitetracker__Status__c = 'Active'
            ];
        }

        private Schema.SObjectType requireSObjectType(String objectApiName) {
            Schema.SObjectType sObjectType = Schema.getGlobalDescribe().get(objectApiName);
            if (sObjectType == null) {
                throw new ConverterException('Required object not found: ' + objectApiName);
            }
            return sObjectType;
        }
    }

    private Repository repo;

    public AbsTemplateConverterService() {
        this(new OrgRepository());
    }

    @TestVisible
    private AbsTemplateConverterService(Repository repo) {
        this.repo = repo;
    }

    public List<AbsTemplateConverterTypes.TemplateOption> getProjectTemplateOptions(String searchText) {
        List<AbsTemplateConverterTypes.TemplateOption> out = new List<AbsTemplateConverterTypes.TemplateOption>();
        List<SObject> rows = repo.findProjectTemplates(searchText, AbsTemplateConverterConfig.TEMPLATE_SEARCH_LIMIT);
        Set<Id> templateIds = new Set<Id>();
        for (SObject row : rows) {
            Id templateId = (Id) getValue(row, 'Id');
            if (templateId != null) {
                templateIds.add(templateId);
            }
        }

        Map<Id, Integer> activityTemplateCounts = repo.getActivityTemplateCounts(templateIds);

        for (SObject row : rows) {
            AbsTemplateConverterTypes.TemplateOption option = new AbsTemplateConverterTypes.TemplateOption();
            option.id = (Id) getValue(row, 'Id');
            option.name = asString(getValue(row, 'Name'));
            option.lastModifiedDate = (Datetime) getValue(row, 'LastModifiedDate');
            option.lastModifiedByName = asString(getValue(row, 'LastModifiedBy.Name'));
            option.absEnabled = asBoolean(getValue(row, AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD));
            option.defaultTargetName = suggestTargetName(option.name);
            option.activityTemplateCount = activityTemplateCounts.containsKey(option.id)
                ? activityTemplateCounts.get(option.id)
                : 0;
            out.add(option);
        }
        return out;
    }

    public AbsTemplateConverterTypes.TargetTemplateStatus getTargetTemplateStatus(String targetName) {
        AbsTemplateConverterTypes.TargetTemplateStatus status = new AbsTemplateConverterTypes.TargetTemplateStatus();
        status.targetName = String.isBlank(targetName) ? '' : targetName.trim();
        status.matchingTemplateCount = 0;
        status.latestActivityTemplateCount = 0;
        status.latestTemplateAbsEnabled = false;

        if (String.isBlank(status.targetName)) {
            return status;
        }

        List<SObject> matchingTemplates = repo.getProjectTemplatesByExactName(status.targetName, 200);
        status.matchingTemplateCount = matchingTemplates.size();
        if (matchingTemplates.isEmpty()) {
            return status;
        }

        SObject latestTemplate = matchingTemplates[0];
        status.latestTemplateId = (Id) getValue(latestTemplate, 'Id');
        status.latestTemplateAbsEnabled = asBoolean(
            getValue(latestTemplate, AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD)
        );

        if (status.latestTemplateId != null) {
            Map<Id, Integer> activityCounts = repo.getActivityTemplateCounts(
                new Set<Id>{ status.latestTemplateId }
            );
            status.latestActivityTemplateCount = activityCounts.containsKey(status.latestTemplateId)
                ? activityCounts.get(status.latestTemplateId)
                : 0;
        }

        return status;
    }

    public AbsTemplateConverterTypes.PreflightResult preflight(
        Id sourceTemplateId,
        String targetName,
        AbsTemplateConverterTypes.RemediationDraft remediationDraft
    ) {
        WorkingSet workingSet = loadWorkingSet(sourceTemplateId, remediationDraft);
        return buildPreflight(workingSet, sourceTemplateId, normalizeTargetName(targetName, workingSet.sourceTemplate));
    }

    public AbsTemplateConverterTypes.ActivityPreviewResult getActivityPreview(
        Id sourceTemplateId,
        AbsTemplateConverterTypes.RemediationDraft remediationDraft
    ) {
        return getActivityPreview(sourceTemplateId, remediationDraft, 1, null);
    }

    public AbsTemplateConverterTypes.ActivityPreviewResult getActivityPreview(
        Id sourceTemplateId,
        AbsTemplateConverterTypes.RemediationDraft remediationDraft,
        Integer pageNumber,
        Integer pageSize
    ) {
        WorkingSet workingSet = loadWorkingSet(sourceTemplateId, remediationDraft);
        return buildActivityPreview(workingSet, sourceTemplateId, pageNumber, pageSize);
    }

    public AbsTemplateConverterTypes.ConversionRunResult runConversion(
        Id sourceTemplateId,
        String targetName,
        AbsTemplateConverterTypes.RemediationDraft remediationDraft
    ) {
        WorkingSet workingSet = loadWorkingSet(sourceTemplateId, remediationDraft);
        String normalizedTargetName = normalizeTargetName(targetName, workingSet.sourceTemplate);
        AbsTemplateConverterTypes.PreflightResult preflight = buildPreflight(workingSet, sourceTemplateId, normalizedTargetName);

        AbsTemplateConverterTypes.ConversionRunResult result = new AbsTemplateConverterTypes.ConversionRunResult();
        result.preflight = preflight;
        result.sourceTemplateId = preflight.sourceTemplateId;
        result.sourceTemplateName = preflight.sourceTemplateName;
        result.targetName = preflight.targetName;
        result.steps = cloneSteps(preflight.steps);

        if (!preflight.canRun) {
            result.success = false;
            result.message = buildBlockedByPreflightMessage(preflight);
            return result;
        }

        Savepoint sp = Database.setSavepoint();
        String activeStepKey = AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE;
        List<String> projectTemplateCopyFields = AbsTemplateConverterConfig.getProjectTemplateCopyFields();
        List<String> activityTemplateCopyFields = AbsTemplateConverterConfig.getActivityTemplateCopyFields();

        try {
            AbsTemplateConverterTypes.StepResult projectStep = findStep(result.steps, AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE);
            AbsTemplateConverterTypes.StepResult activityStep = findStep(result.steps, AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE);

            projectStep.status = 'running';
            appendLog(result, projectStep.key, 'info', 'Cloning project template.');

            SObject targetProjectTemplate = buildProjectTemplateClone(
                workingSet.sourceTemplate,
                result.targetName,
                projectTemplateCopyFields
            );
            repo.insertRecords(new List<SObject>{ targetProjectTemplate });

            Id targetProjectTemplateId = (Id) getValue(targetProjectTemplate, 'Id');
            result.createdProjectTemplateId = targetProjectTemplateId;

            projectStep.recordsInserted = 1;
            projectStep.status = 'done';
            appendLog(result, projectStep.key, 'success', 'Inserted target project template ' + result.targetName + '.');

            activeStepKey = AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE;
            activityStep.status = 'running';
            appendLog(result, activityStep.key, 'info', 'Cloning activity templates.');

            Integer insertedActivityCount = 0;
            List<SObject> targetActivities = new List<SObject>();
            for (Integer activityIndex = 0; activityIndex < workingSet.activityTemplates.size(); activityIndex++) {
                SObject sourceActivity = workingSet.activityTemplates[activityIndex];
                Id activityId = (Id) getValue(sourceActivity, 'Id');
                targetActivities.add(
                    buildActivityTemplateClone(
                        sourceActivity,
                        targetProjectTemplateId,
                        workingSet.activityDraftsById.get(activityId),
                        activityTemplateCopyFields
                    )
                );

                Boolean shouldInsertChunk = targetActivities.size() >= AbsTemplateConverterConfig.CONVERSION_CHUNK_SIZE ||
                    activityIndex == workingSet.activityTemplates.size() - 1;
                if (!shouldInsertChunk) {
                    continue;
                }

                repo.insertRecords(targetActivities);
                insertedActivityCount += targetActivities.size();
                activityStep.recordsInserted = insertedActivityCount;
                appendLog(
                    result,
                    activityStep.key,
                    'info',
                    'Inserted activity template chunk. ' + insertedActivityCount + ' of ' + workingSet.activityTemplates.size() + ' activity template(s) inserted.'
                );
                targetActivities.clear();
            }

            activityStep.recordsInserted = insertedActivityCount;
            activityStep.status = 'done';
            appendLog(result, activityStep.key, 'success', 'Inserted ' + insertedActivityCount + ' activity template(s).');

            result.success = true;
            result.message = 'Conversion completed successfully.';
            return result;
        } catch (Exception ex) {
            Database.rollback(sp);
            result.success = false;
            result.message = 'Conversion failed and was rolled back. ' + ex.getMessage();
            result.createdProjectTemplateId = null;

            for (AbsTemplateConverterTypes.StepResult step : result.steps) {
                step.recordsInserted = 0;
                if (step.status == 'done' || step.status == 'running') {
                    step.status = 'error';
                }
            }

            AbsTemplateConverterTypes.PreflightIssue failureIssue = issue(
                'blocker',
                'RUN_FAILED',
                'Conversion failed and all inserts were rolled back.',
                ex.getMessage(),
                activeStepKey,
                null,
                null,
                null,
                null
            );
            addIssueToStep(findStep(result.steps, activeStepKey), failureIssue);
            appendLog(result, activeStepKey, 'error', 'Rollback completed: ' + ex.getMessage());
            return result;
        }
    }

    public AbsTemplateConverterTypes.TemplateFinalizeResult finalizeConvertedTemplate(Id targetProjectTemplateId) {
        AbsTemplateConverterTypes.TemplateFinalizeResult result =
            new AbsTemplateConverterTypes.TemplateFinalizeResult();
        result.templateId = targetProjectTemplateId;

        if (targetProjectTemplateId == null) {
            result.success = false;
            result.message = 'Salesforce did not identify a converted template to finalize.';
            return result;
        }

        Map<String, String> restoreErrors = collectRestoreErrors(targetProjectTemplateId);
        Integer activeVersionCount = 0;
        try {
            activeVersionCount = repo.getActiveProjectTemplateVersionCount(targetProjectTemplateId);
        } catch (Exception ex) {
            restoreErrors.put('Active Version Verification', ex.getMessage());
        }

        result.activeVersionCount = activeVersionCount;
        result.success = true;
        result.hasWarnings = !restoreErrors.isEmpty() || activeVersionCount <= 0;

        if (!result.hasWarnings) {
            result.message = 'Conversion completed successfully.';
            return result;
        }

        String warningReason = buildRestoreFinalizeWarningReason(restoreErrors, activeVersionCount);
        result.message =
            'Conversion completed with warnings. The new template was created, but Restore Active Version did not finish cleanly. ' +
            warningReason;
        return result;
    }

    public String buildMigrationAuditPrompt(
        Id sourceTemplateId,
        String targetName,
        AbsTemplateConverterTypes.RemediationDraft remediationDraft
    ) {
        WorkingSet workingSet = loadWorkingSet(sourceTemplateId, remediationDraft);
        String normalizedTargetName = normalizeTargetName(targetName, workingSet.sourceTemplate);
        AbsTemplateConverterTypes.PreflightResult preflight = buildPreflight(workingSet, sourceTemplateId, normalizedTargetName);

        if (preflight.isLargeTemplateMode) {
            return buildLargeTemplateMigrationAuditPrompt(workingSet, preflight);
        }

        List<String> lines = new List<String>();
        lines.add('You are reviewing a Sitetracker migration from Milestone-Based Scheduling to Activity-Based Scheduling (ABS).');
        lines.add('Compare the migration guide summary, the actual ABS converter behavior, and the selected template payload below.');
        lines.add('Explain exactly what will happen if this ABS Template Converter is used for the selected legacy template.');
        lines.add('');
        lines.add('Return the following sections in order:');

        Integer sectionIndex = 1;
        for (String section : AbsTemplateConverterConfig.getMigrationAuditResponseSections()) {
            lines.add(String.valueOf(sectionIndex) + '. ' + section);
            sectionIndex++;
        }

        lines.add('');
        lines.add('Interpretation rules:');
        lines.add('- Treat the "Migration guide summary" section as the broader migration expectation.');
        lines.add('- Treat the "Actual ABS converter behavior" and payload sections as the implemented behavior of this tool.');
        lines.add('- Do not assume metadata migration, historical activity migration, or related-record relinking are performed unless the payload explicitly says so.');
        lines.add('');
        lines.add('## Migration guide summary');
        appendBullets(lines, AbsTemplateConverterConfig.getMigrationGuideSummaryNotes());
        lines.add('');
        lines.add('## Actual ABS converter behavior');
        appendBullets(lines, getConverterBehaviorNotes());
        lines.add('');
        lines.add('## Selected template context');
        lines.add('- sourceTemplateId: ' + formatPromptValue(preflight.sourceTemplateId));
        lines.add('- sourceTemplateName: ' + formatPromptValue(preflight.sourceTemplateName));
        lines.add('- targetName: ' + formatPromptValue(preflight.targetName));
        lines.add('- stagedActivityFixCount: ' + String.valueOf(workingSet.activityDraftsById.size()));
        lines.add('');
        lines.add('## Current preflight outcome');
        lines.add('- conversionCanRunNow: ' + formatPromptValue(preflight.canRun));
        lines.add('- blockerCount: ' + String.valueOf(preflight.blockers.size()));
        lines.add('- warningCount: ' + String.valueOf(preflight.warnings.size()));
        appendIssues(lines, '### Blockers', preflight.blockers);
        appendIssues(lines, '### Warnings', preflight.warnings);
        lines.add('');
        lines.add('## Staged remediation context');
        if (workingSet.activityDraftsById.isEmpty()) {
            lines.add('- None.');
        } else {
            for (AbsTemplateConverterTypes.ActivityDraft draft : workingSet.activityDraftsById.values()) {
                lines.add('- activityId=' + formatPromptValue(draft.activityId));
                lines.add('  applyWbs=' + formatPromptValue(draft.applyWbs) + ' wbsCode=' + formatPromptValue(draft.wbsCode));
                lines.add(
                    '  applyPredecessor=' +
                    formatPromptValue(draft.applyPredecessor) +
                    ' predecessorValue=' +
                    formatPromptValue(draft.predecessorValue)
                );
                lines.add(
                    '  applyRenderedLogic=' +
                    formatPromptValue(draft.applyRenderedLogic) +
                    ' renderedLogic=' +
                    formatPromptValue(draft.renderedLogic)
                );
            }
        }

        lines.add('');
        lines.add('## Converter step details');
        for (AbsTemplateConverterTypes.StepResult step : preflight.steps) {
            lines.add('### ' + formatPromptValue(step.label));
            lines.add('- key: ' + formatPromptValue(step.key));
            lines.add('- status: ' + formatPromptValue(step.status));
            lines.add('- recordsRead: ' + formatPromptValue(step.recordsRead));
            lines.add('- recordsInserted: ' + formatPromptValue(step.recordsInserted));
            lines.add('- mappedFieldCount: ' + formatPromptValue(step.mappedFieldCount));
            lines.add('- transformRuleCount: ' + formatPromptValue(step.transformRuleCount));
            lines.add('- issueCount: ' + String.valueOf(step.issues.size()));
            for (String mappingNote : step.mappingNotes) {
                lines.add('- mappingNote: ' + formatPromptValue(mappingNote));
            }
        }

        lines.add('');
        lines.add('## Source Project Template snapshot');
        if (workingSet.sourceTemplate == null) {
            lines.add('- No source Project Template record was loaded.');
        } else {
            appendFieldSnapshot(lines, AbsTemplateConverterConfig.getProjectTemplateQueryFields(), workingSet.sourceTemplate);
        }

        lines.add('');
        lines.add('## Source Activity Template snapshot');
        if (workingSet.sourceActivityTemplates.isEmpty()) {
            lines.add('- No source Activity Templates were loaded.');
        } else {
            Integer activityIndex = 1;
            for (SObject sourceActivity : workingSet.sourceActivityTemplates) {
                Id activityId = (Id) getValue(sourceActivity, 'Id');
                SObject workingActivity = workingSet.activityById.get(activityId);
                lines.add(
                    '### Activity ' +
                    String.valueOf(activityIndex) +
                    ': ' +
                    formatPromptValue(getValue(sourceActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_NAME_FIELD))
                );
                appendFieldSnapshot(lines, AbsTemplateConverterConfig.getActivityTemplatePromptFields(), sourceActivity);
                if (workingActivity != null && workingSet.activityDraftsById.containsKey(activityId)) {
                    lines.add('  stagedWbsCode: ' + formatPromptValue(getValue(workingActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD)));
                    lines.add(
                        '  stagedPredecessor: ' +
                        formatPromptValue(
                            workingSet.activityDraftsById.get(activityId).applyPredecessor
                                ? getValue(workingActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD)
                                : null
                        )
                    );
                    lines.add(
                        '  stagedRenderedLogic: ' +
                        formatPromptValue(getValue(workingActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD))
                    );
                }
                activityIndex++;
            }
        }

        return String.join(lines, '\n');
    }

    public String buildWbsPredecessorAssistPrompt(
        Id sourceTemplateId,
        AbsTemplateConverterTypes.RemediationDraft remediationDraft
    ) {
        WorkingSet workingSet = loadWorkingSet(sourceTemplateId, remediationDraft);
        if (isLargeTemplateMode(workingSet.activityTemplates.size())) {
            throw new ConverterException(
                'WBS/Predecessor assist is unavailable for templates with more than ' +
                    AbsTemplateConverterConfig.LARGE_TEMPLATE_THRESHOLD +
                    ' activity templates. Use large-template mode preview and manual staged fixes instead.'
            );
        }
        AbsTemplateConverterTypes.PreflightResult preflight = buildPreflight(
            workingSet,
            sourceTemplateId,
            normalizeTargetName(null, workingSet.sourceTemplate)
        );

        Map<Id, Set<String>> blockerCodesByActivityId = new Map<Id, Set<String>>();
        for (AbsTemplateConverterTypes.PreflightIssue issue : preflight.blockers) {
            if (issue.recordId == null || !isWbsPredecessorBlocker(issue.code)) {
                continue;
            }
            if (!blockerCodesByActivityId.containsKey(issue.recordId)) {
                blockerCodesByActivityId.put(issue.recordId, new Set<String>());
            }
            blockerCodesByActivityId.get(issue.recordId).add(issue.code);
        }

        List<String> lines = new List<String>();
        lines.add('You are helping fix Sitetracker Activity Template WBS and predecessor values for an ABS conversion.');
        lines.add('Return only strict JSON in this exact shape:');
        lines.add('{');
        lines.add('  "updates": [');
        lines.add('    {');
        lines.add('      "activityId": "a01...",');
        lines.add('      "wbsCode": "7",');
        lines.add('      "predecessorValue": "5.0FS"');
        lines.add('    }');
        lines.add('  ]');
        lines.add('}');
        lines.add('');
        lines.add('Rules:');
        lines.add('- Use activityId values exactly as provided.');
        lines.add('- Each update must include activityId and at least one of wbsCode or predecessorValue.');
        lines.add('- WBS codes must be numeric ABS-compatible values such as 1, 1.1, or 2.1.1.');
        lines.add('- WBS codes must be unique within the template.');
        lines.add('- Do not include wbsCode for activities where activityType is Field. Field activities do not need WBS codes.');
        lines.add('- Predecessor values must use ABS format such as 1.0FS, 1.1SS, or 2.0FF-3.');
        lines.add('- Zero-lag predecessors should omit the trailing 0, such as 1.0FS.');
        lines.add('- If a lag is present, include it after the dependency type, such as 2.0FF-3.');
        lines.add('- If a field should stay unchanged, omit it from that activity update.');
        lines.add('- If you are unsure about a field, omit it instead of guessing.');
        lines.add('');
        lines.add('Template context:');
        lines.add('- sourceTemplateId: ' + formatPromptValue(sourceTemplateId));
        lines.add('- sourceTemplateName: ' + formatPromptValue(getValue(workingSet.sourceTemplate, 'Name')));
        lines.add('');
        lines.add('Ordered activity rows:');

        Integer rowIndex = 1;
        for (SObject activity : workingSet.sourceActivityTemplates) {
            Id activityId = (Id) getValue(activity, 'Id');
            AbsTemplateConverterTypes.ActivityDraft draft = workingSet.activityDraftsById.get(activityId);
            Set<String> blockerCodes = blockerCodesByActivityId.containsKey(activityId)
                ? blockerCodesByActivityId.get(activityId)
                : new Set<String>();
            List<String> blockerCodeList = new List<String>(blockerCodes);
            blockerCodeList.sort();

            lines.add(
                rowIndex +
                    '. activityId=' +
                    formatPromptValue(activityId) +
                    ' | order=' +
                    formatPromptValue(getValue(activity, 'sitetracker__Order__c')) +
                    ' | name=' +
                    formatPromptValue(getValue(activity, 'Name'))
            );
            lines.add('   currentWbs=' + formatPromptValue(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD)));
            lines.add(
                '   activityType=' +
                    formatPromptValue(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD))
            );
            lines.add(
                '   currentPredecessor=' +
                    formatPromptValue(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD)) +
                    ' | predecessorType=' +
                    formatPromptValue(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_TYPE_FIELD))
            );
            lines.add('   currentBlockers=' + formatPromptValue(String.join(blockerCodeList, ', ')));
            lines.add(
                '   stagedWbs=' +
                    formatPromptValue(draft != null && draft.applyWbs == true ? draft.wbsCode : null) +
                    ' | stagedPredecessor=' +
                    formatPromptValue(draft != null && draft.applyPredecessor == true ? draft.predecessorValue : null)
            );
            rowIndex++;
        }

        return String.join(lines, '\n');
    }

    private static String buildBlockedByPreflightMessage(
        AbsTemplateConverterTypes.PreflightResult preflight
    ) {
        List<String> messages = new List<String>();
        List<AbsTemplateConverterTypes.PreflightIssue> blockers = preflight == null || preflight.blockers == null
            ? new List<AbsTemplateConverterTypes.PreflightIssue>()
            : preflight.blockers;
        for (AbsTemplateConverterTypes.PreflightIssue issue : blockers) {
            String describedIssue = describeBlockedPreflightIssue(issue);
            if (String.isNotBlank(describedIssue)) {
                messages.add(describedIssue);
            }
        }

        if (messages.isEmpty()) {
            return 'Conversion blocked by preflight.';
        }

        Integer limitSize = Math.min(3, messages.size());
        List<String> visibleMessages = new List<String>();
        for (Integer messageIndex = 0; messageIndex < limitSize; messageIndex++) {
            visibleMessages.add(messages[messageIndex]);
        }
        String message = 'Conversion blocked by preflight. ' + String.join(visibleMessages, ' ');
        Integer remainingCount = messages.size() - limitSize;
        if (remainingCount > 0) {
            message += ' ' + remainingCount + ' more blocker' + (remainingCount == 1 ? '' : 's') + ' remain.';
        }
        return message;
    }

    private static String describeBlockedPreflightIssue(
        AbsTemplateConverterTypes.PreflightIssue issue
    ) {
        String message = asString(issue == null ? null : issue.message);
        if (String.isBlank(message)) {
            return '';
        }

        String checkedValue = getCheckedValueForIssue(issue);
        if (String.isBlank(checkedValue)) {
            return message;
        }

        return message + ' Checked value: "' + checkedValue + '".';
    }

    private static String getCheckedValueForIssue(
        AbsTemplateConverterTypes.PreflightIssue issue
    ) {
        AbsTemplateConverterTypes.IssueRemediation remediation = issue == null
            ? null
            : issue.remediation;
        if (remediation == null) {
            return '';
        }

        String checkedValue = remediation.hasStagedValue == true
            ? remediation.stagedValue
            : remediation.stagedValue != null
                ? remediation.stagedValue
                : remediation.currentValue;
        return asString(checkedValue);
    }

    private Map<String, String> collectRestoreErrors(Id targetProjectTemplateId) {
        Map<String, String> restoreErrors = new Map<String, String>();

        try {
            restoreErrors = repo.restoreVersionReturnErrors(targetProjectTemplateId);
        } catch (Exception ex) {
            restoreErrors.put('Restore Active Version', ex.getMessage());
        }

        if (restoreErrors == null) {
            restoreErrors = new Map<String, String>();
        }
        return restoreErrors;
    }

    private WorkingSet loadWorkingSet(Id sourceTemplateId, AbsTemplateConverterTypes.RemediationDraft remediationDraft) {
        WorkingSet workingSet = new WorkingSet();
        workingSet.remediationDraft = normalizeRemediationDraft(remediationDraft);
        workingSet.activityDraftsById = indexActivityDrafts(workingSet.remediationDraft.activityDrafts);

        if (sourceTemplateId == null) {
            return workingSet;
        }

        workingSet.sourceTemplate = repo.getProjectTemplateById(sourceTemplateId, AbsTemplateConverterConfig.getProjectTemplateQueryFields());
        workingSet.projectFieldsByKey = repo.getProjectFieldMetadataByApiName();

        if (workingSet.sourceTemplate != null) {
            workingSet.sourceActivityTemplates = sortActivities(
                repo.getActivityTemplates(
                sourceTemplateId,
                AbsTemplateConverterConfig.getActivityTemplateQueryFields()
                )
            );
        }

        Integer activitySortRank = 0;
        for (SObject sourceActivity : workingSet.sourceActivityTemplates) {
            Id activityId = (Id) getValue(sourceActivity, 'Id');
            workingSet.sourceActivityById.put(activityId, sourceActivity);
            workingSet.activitySortRankById.put(activityId, activitySortRank);
            activitySortRank++;

            SObject workingActivity = sourceActivity.clone(true, true, false, false);
            workingActivity.put(
                AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD,
                normalizeRenderedLogicForAbs(
                    asString(
                        getValue(
                            workingActivity,
                            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD
                        )
                    )
                )
            );
            AbsTemplateConverterTypes.ActivityDraft draft = workingSet.activityDraftsById.get(activityId);
            if (draft != null) {
                if (draft.applyWbs == true) {
                    workingActivity.put(AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD, draft.wbsCode);
                }
                if (draft.applyPredecessor == true) {
                    workingActivity.put(
                        AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD,
                        normalizeAbsPredecessorValue(draft.predecessorValue)
                    );
                }
                if (draft.applyRenderedLogic == true) {
                    workingActivity.put(
                        AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD,
                        normalizeRenderedLogicForAbs(draft.renderedLogic)
                    );
                }
            }
            workingActivity.put(
                AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD,
                normalizeAbsReferenceWbs(
                    asString(getValue(workingActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD))
                )
            );

            workingSet.activityTemplates.add(workingActivity);
            workingSet.activityById.put(activityId, workingActivity);
        }

        workingSet.recommendedWbsByActivityId = buildRecommendedWbsMap(workingSet.activityTemplates);
        workingSet.uniqueSourceWbsToActivityId = buildUniqueSourceWbsMap(workingSet.sourceActivityTemplates);
        return workingSet;
    }

    private AbsTemplateConverterTypes.ActivityPreviewResult buildActivityPreview(
        WorkingSet workingSet,
        Id sourceTemplateId,
        Integer pageNumber,
        Integer pageSize
    ) {
        AbsTemplateConverterTypes.ActivityPreviewResult result = new AbsTemplateConverterTypes.ActivityPreviewResult();
        Integer totalRowCount = workingSet.sourceActivityTemplates.size();
        Boolean largeTemplateMode = isLargeTemplateMode(totalRowCount);
        Integer normalizedPageSize = normalizePreviewPageSize(pageSize, largeTemplateMode, totalRowCount);
        Integer normalizedPageNumber = normalizePreviewPageNumber(pageNumber);
        List<String> previewFields = largeTemplateMode
            ? AbsTemplateConverterConfig.getLargeTemplatePreviewFields()
            : AbsTemplateConverterConfig.getActivityTemplatePreviewFields();

        result.totalRowCount = totalRowCount;
        result.pageSize = normalizedPageSize;
        result.pageNumber = largeTemplateMode ? normalizedPageNumber : 1;
        result.isLargeTemplateMode = largeTemplateMode;

        for (String fieldApi : previewFields) {
            AbsTemplateConverterTypes.ActivityPreviewColumn column = new AbsTemplateConverterTypes.ActivityPreviewColumn();
            column.key = fieldApi;
            column.apiName = fieldApi;
            column.label = apiNameToLabel(fieldApi);
            result.columns.add(column);
        }

        List<SObject> previewActivities = workingSet.sourceActivityTemplates;
        if (largeTemplateMode) {
            AbsTemplateConverterTypes.PreflightResult preflight = buildPreflight(
                workingSet,
                sourceTemplateId,
                normalizeTargetName(null, workingSet.sourceTemplate)
            );
            previewActivities = prioritizePreviewActivities(
                workingSet,
                collectIssueRecordIds(preflight.blockers)
            );

            Integer totalPages = totalRowCount <= 0
                ? 1
                : Integer.valueOf((totalRowCount + normalizedPageSize - 1) / normalizedPageSize);
            if (normalizedPageNumber > totalPages) {
                normalizedPageNumber = totalPages;
                result.pageNumber = normalizedPageNumber;
            }

            Integer startIndex = totalRowCount == 0
                ? 0
                : (normalizedPageNumber - 1) * normalizedPageSize;
            Integer endIndex = Math.min(startIndex + normalizedPageSize, totalRowCount);
            previewActivities = totalRowCount == 0
                ? new List<SObject>()
                : slicePreviewActivities(previewActivities, startIndex, endIndex);
            result.truncated = endIndex < totalRowCount;
            result.summaryMessage =
                'Large-template mode: showing page ' +
                normalizedPageNumber +
                ' of ' +
                totalPages +
                ' with up to ' +
                normalizedPageSize +
                ' prioritized rows. Activity Template name is always shown in the first column.';
        } else {
            result.truncated = false;
            result.pageNumber = 1;
            result.summaryMessage = totalRowCount <= 0
                ? 'No preview rows are available for this template.'
                : 'Showing the full preview for all ' + totalRowCount + ' activity template(s).';
        }

        for (SObject sourceActivity : previewActivities) {
            Id activityId = (Id) getValue(sourceActivity, 'Id');
            SObject effectiveActivity = buildPreviewActivity(workingSet, sourceActivity);

            AbsTemplateConverterTypes.ActivityPreviewRow row = new AbsTemplateConverterTypes.ActivityPreviewRow();
            row.recordId = activityId;
            row.recordName = asString(getValue(sourceActivity, 'Name'));

            for (String fieldApi : previewFields) {
                AbsTemplateConverterTypes.ActivityPreviewCell cell = new AbsTemplateConverterTypes.ActivityPreviewCell();
                cell.key = String.valueOf(activityId) + ':' + fieldApi;
                cell.apiName = fieldApi;
                cell.originalValue = formatPreviewValue(fieldApi, getValue(sourceActivity, fieldApi));
                cell.effectiveValue = formatPreviewValue(fieldApi, getPreviewEffectiveValue(fieldApi, effectiveActivity));
                cell.changed = cell.originalValue != cell.effectiveValue;
                row.cells.add(cell);
            }

            result.rows.add(row);
        }

        result.returnedRowCount = result.rows.size();
        return result;
    }

    private static Integer normalizePreviewPageNumber(Integer pageNumber) {
        return pageNumber == null || pageNumber < 1 ? 1 : pageNumber;
    }

    private static Integer normalizePreviewPageSize(
        Integer pageSize,
        Boolean largeTemplateMode,
        Integer totalRowCount
    ) {
        if (largeTemplateMode) {
            Integer requestedPageSize = pageSize == null || pageSize <= 0
                ? AbsTemplateConverterConfig.LARGE_TEMPLATE_PREVIEW_PAGE_SIZE
                : pageSize;
            return Math.min(
                requestedPageSize,
                AbsTemplateConverterConfig.LARGE_TEMPLATE_PREVIEW_PAGE_SIZE
            );
        }

        return totalRowCount <= 0 ? 0 : totalRowCount;
    }

    private static List<SObject> slicePreviewActivities(
        List<SObject> activities,
        Integer startIndex,
        Integer endIndex
    ) {
        List<SObject> page = new List<SObject>();
        if (activities == null || activities.isEmpty()) {
            return page;
        }

        Integer safeStartIndex = Math.max(0, startIndex);
        Integer safeEndIndex = Math.min(endIndex, activities.size());
        for (Integer index = safeStartIndex; index < safeEndIndex; index++) {
            page.add(activities[index]);
        }
        return page;
    }

    private static Set<Id> collectIssueRecordIds(
        List<AbsTemplateConverterTypes.PreflightIssue> issues
    ) {
        Set<Id> recordIds = new Set<Id>();
        if (issues == null) {
            return recordIds;
        }

        for (AbsTemplateConverterTypes.PreflightIssue issue : issues) {
            if (issue.recordId != null) {
                recordIds.add(issue.recordId);
            }
        }
        return recordIds;
    }

    private static List<SObject> prioritizePreviewActivities(
        WorkingSet workingSet,
        Set<Id> blockerActivityIds
    ) {
        List<SObject> prioritized = new List<SObject>();
        Set<Id> addedActivityIds = new Set<Id>();

        for (SObject sourceActivity : workingSet.sourceActivityTemplates) {
            Id activityId = (Id) getValue(sourceActivity, 'Id');
            if (activityId != null && blockerActivityIds.contains(activityId)) {
                prioritized.add(sourceActivity);
                addedActivityIds.add(activityId);
            }
        }

        for (SObject sourceActivity : workingSet.sourceActivityTemplates) {
            Id activityId = (Id) getValue(sourceActivity, 'Id');
            if (
                activityId != null &&
                !addedActivityIds.contains(activityId) &&
                hasStagedActivityChanges(workingSet.activityDraftsById.get(activityId))
            ) {
                prioritized.add(sourceActivity);
                addedActivityIds.add(activityId);
            }
        }

        for (SObject sourceActivity : workingSet.sourceActivityTemplates) {
            Id activityId = (Id) getValue(sourceActivity, 'Id');
            if (activityId == null || !addedActivityIds.contains(activityId)) {
                prioritized.add(sourceActivity);
                if (activityId != null) {
                    addedActivityIds.add(activityId);
                }
            }
        }

        return prioritized;
    }

    private static Boolean hasStagedActivityChanges(
        AbsTemplateConverterTypes.ActivityDraft draft
    ) {
        return draft != null && (
            draft.applyWbs == true ||
            draft.applyPredecessor == true ||
            draft.applyRenderedLogic == true
        );
    }

    private static SObject buildPreviewActivity(WorkingSet workingSet, SObject sourceActivity) {
        if (sourceActivity == null) {
            return null;
        }

        Id activityId = (Id) getValue(sourceActivity, 'Id');
        SObject workingActivity = workingSet.activityById.get(activityId);
        AbsTemplateConverterTypes.ActivityDraft draft = workingSet.activityDraftsById.get(activityId);
        SObject previewActivity = (workingActivity == null ? sourceActivity : workingActivity).clone(true, true, false, false);

        previewActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OWNER_FIELD,
            stripObjectReference(asString(getValue(previewActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OWNER_FIELD)))
        );

        String sourceActivityType = asString(getValue(previewActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD));
        Boolean sourceMilestoneFlag = asBoolean(getValue(previewActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ST_MILESTONE_FIELD));
        previewActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD,
            sourceActivityType == 'Milestone' ? 'Activity' : sourceActivityType
        );
        previewActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ST_MILESTONE_FIELD,
            sourceActivityType == 'Milestone' ? true : sourceMilestoneFlag
        );
        previewActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD,
            resolvePreviewPredecessorValue(previewActivity, draft)
        );

        return previewActivity;
    }

    private static Object getPreviewEffectiveValue(String fieldApi, SObject effectiveActivity) {
        if (fieldApi == 'Id') {
            return '(new record)';
        }
        if (fieldApi == AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PROJECT_TEMPLATE_FIELD) {
            return '(new ABS template)';
        }
        return getValue(effectiveActivity, fieldApi);
    }

    private static String resolvePreviewPredecessorValue(
        SObject activity,
        AbsTemplateConverterTypes.ActivityDraft draft
    ) {
        String predecessorValue = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD));
        if (draft != null && draft.applyPredecessor == true) {
            return predecessorValue;
        }

        try {
            return formatLegacyPredecessors(
                predecessorValue,
                asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_TYPE_FIELD))
            );
        } catch (Exception ex) {
            return predecessorValue;
        }
    }

    private AbsTemplateConverterTypes.PreflightResult buildPreflight(
        WorkingSet workingSet,
        Id sourceTemplateId,
        String targetName
    ) {
        AbsTemplateConverterTypes.PreflightResult result = new AbsTemplateConverterTypes.PreflightResult();
        result.sourceTemplateId = sourceTemplateId;
        result.sourceTemplateName = workingSet.sourceTemplate == null ? null : asString(getValue(workingSet.sourceTemplate, 'Name'));
        result.targetName = targetName;
        result.activityTemplateCount = workingSet.activityTemplates.size();
        result.isLargeTemplateMode = isLargeTemplateMode(result.activityTemplateCount);
        result.maxSupportedActivityTemplateCount = AbsTemplateConverterConfig.MAX_SUPPORTED_ACTIVITY_TEMPLATE_COUNT;
        result.largeTemplateThreshold = AbsTemplateConverterConfig.LARGE_TEMPLATE_THRESHOLD;
        result.issuePageSize = AbsTemplateConverterConfig.LARGE_TEMPLATE_ISSUE_PAGE_SIZE;
        result.steps = defaultSteps(workingSet.sourceTemplate == null ? 0 : 1, workingSet.activityTemplates.size());

        if (sourceTemplateId == null) {
            addPreflightIssue(
                result,
                issue(
                    'blocker',
                    'MISSING_SOURCE_TEMPLATE',
                    'Select a source Project Template.',
                    'A source template is required before this conversion can run.',
                    AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE,
                    null,
                    null,
                    null,
                    null
                )
            );
            sortPreflightIssues(result, workingSet);
            finalizePreflight(result);
            return result;
        }

        if (workingSet.sourceTemplate == null) {
            addPreflightIssue(
                result,
                issue(
                    'blocker',
                    'SOURCE_TEMPLATE_NOT_FOUND',
                    'The selected source Project Template was not found.',
                    'Refresh the page and select the template again.',
                    AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE,
                    sourceTemplateId,
                    null,
                    null,
                    null
                )
            );
            sortPreflightIssues(result, workingSet);
            finalizePreflight(result);
            return result;
        }

        if (String.isBlank(targetName)) {
            addPreflightIssue(
                result,
                issue(
                    'blocker',
                    'MISSING_TARGET_NAME',
                    'Enter a target Project Template name.',
                    'The target name becomes the new ABS template Name value.',
                    AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE,
                    sourceTemplateId,
                    result.sourceTemplateName,
                    AbsTemplateConverterConfig.PROJECT_TEMPLATE_NAME_FIELD,
                    null
                )
            );
        }

        if (asBoolean(getValue(workingSet.sourceTemplate, AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD))) {
            addPreflightIssue(
                result,
                issue(
                    'blocker',
                    'SOURCE_ALREADY_ABS',
                    'The source Project Template is already ABS-enabled.',
                    'V1 only converts legacy milestone-based templates into a new ABS template.',
                    AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE,
                    sourceTemplateId,
                    result.sourceTemplateName,
                    AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD,
                    null
                )
            );
        }

        if (result.activityTemplateCount > AbsTemplateConverterConfig.MAX_SUPPORTED_ACTIVITY_TEMPLATE_COUNT) {
            addPreflightIssue(
                result,
                issue(
                    'blocker',
                    'TOO_MANY_ACTIVITY_TEMPLATES',
                    'This template has more Activity Templates than the converter currently supports.',
                    'The selected template has ' +
                        result.activityTemplateCount +
                        ' Activity Templates. This hardening pass supports up to ' +
                        AbsTemplateConverterConfig.MAX_SUPPORTED_ACTIVITY_TEMPLATE_COUNT +
                        ' Activity Templates in one conversion run.',
                    AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                    null,
                    null,
                    null,
                    null
                )
            );
        }

        Map<String, List<SObject>> activitiesByWbs = new Map<String, List<SObject>>();
        for (SObject activity : workingSet.activityTemplates) {
            Id activityId = (Id) getValue(activity, 'Id');
            String activityName = asString(getValue(activity, 'Name'));
            String wbs = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD));
            AbsTemplateConverterTypes.ActivityDraft draft = workingSet.activityDraftsById.get(activityId);
            Boolean requiresWbs = !isFieldActivity(activity);

            if (requiresWbs && String.isNotBlank(wbs)) {
                if (!Pattern.matches(AbsTemplateConverterConfig.WBS_REGEX, wbs)) {
                    addPreflightIssue(
                        result,
                        issue(
                            'blocker',
                            'INVALID_WBS',
                            '"' + activityName + '" needs a compatible WBS code.',
                            'The current WBS value does not work in ABS. Use numbers and dots only, such as 1, 1.1, or 2.1.1.',
                            AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                            activityId,
                            activityName,
                            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD,
                            buildWbsRemediation(workingSet, activityId, wbs)
                        )
                    );
                }
                if (!activitiesByWbs.containsKey(wbs)) {
                    activitiesByWbs.put(wbs, new List<SObject>());
                }
                activitiesByWbs.get(wbs).add(activity);
            }

            if (hasValue(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_CONDITION_FIELD))) {
                addPreflightIssue(
                    result,
                    issue(
                        'blocker',
                        'UNSUPPORTED_CONDITION_LOOKUP',
                        'Activity Template conditions are out of scope for v1.',
                        'sitetracker__Condition__c must be blank because v1 does not clone Project Template Conditions.',
                        AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                        activityId,
                        activityName,
                        AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_CONDITION_FIELD,
                        null
                    )
                );
            }

            String ownerField = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OWNER_FIELD));
            String recommendedOwnerFieldApi = extractOwnerProjectFieldApiName(ownerField);
            if (String.isNotBlank(recommendedOwnerFieldApi)) {
                ProjectFieldMetadata ownerFieldMetadata = findProjectFieldMetadata(workingSet, recommendedOwnerFieldApi);
                Boolean ownerFieldExists = ownerFieldMetadata != null;
                Boolean ownerFieldCompatible = isCompatibleOwnerField(ownerFieldMetadata);
                if (!ownerFieldExists || !ownerFieldCompatible) {
                    addPreflightIssue(
                        result,
                        issue(
                            'blocker',
                            'UNSUPPORTED_OWNER_FIELD_REFERENCE',
                            '"' + activityName + '" needs a Project field before conversion can run.',
                            ownerFieldExists
                                ? recommendedOwnerFieldApi +
                                    ' exists on sitetracker__Project__c, but it is not a compatible Lookup(User) field.'
                                : 'ABS reads Activity Owner Field from sitetracker__Project__c. Create ' +
                                    recommendedOwnerFieldApi +
                                    ' on sitetracker__Project__c as a Lookup(User) field, then run the conversion again.',
                            AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                            activityId,
                            activityName,
                            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OWNER_FIELD,
                            buildOwnerFieldRemediation(workingSet, ownerField, recommendedOwnerFieldApi, ownerFieldMetadata)
                        )
                    );
                }
            }

            validateRenderedLogic(result, workingSet, activity);

            String predecessor = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD));
            String predecessorType = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_TYPE_FIELD));
            try {
                if (draft != null && draft.applyPredecessor == true) {
                    normalizeAbsPredecessorValue(predecessor);
                } else {
                    formatLegacyPredecessors(predecessor, predecessorType);
                }
            } catch (Exception ex) {
                addPreflightIssue(
                    result,
                    issue(
                        'blocker',
                        'INVALID_PREDECESSOR_FORMAT',
                        '"' + activityName + '" needs a compatible predecessor value.',
                        ex.getMessage(),
                        AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                        activityId,
                        activityName,
                        AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD,
                        buildPredecessorRemediation(workingSet, activity, predecessor, predecessorType)
                    )
                );
            }
        }

        for (String wbs : activitiesByWbs.keySet()) {
            List<SObject> rows = activitiesByWbs.get(wbs);
            if (rows.size() <= 1) {
                continue;
            }
            for (Integer rowIndex = 1; rowIndex < rows.size(); rowIndex++) {
                SObject activity = rows[rowIndex];
                Id activityId = (Id) getValue(activity, 'Id');
                addPreflightIssue(
                    result,
                    issue(
                        'blocker',
                        'DUPLICATE_WBS',
                        '"' + asString(getValue(activity, 'Name')) + '" shares a WBS code with another activity.',
                        'Each Activity Template in this Project Template needs its own unique numeric WBS code.',
                        AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                        activityId,
                        asString(getValue(activity, 'Name')),
                        AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD,
                        buildWbsRemediation(workingSet, activityId, wbs)
                    )
                );
            }
        }

        for (String fieldApi : AbsTemplateConverterConfig.getActivityLookupWarningFields().keySet()) {
            Integer referenceCount = 0;
            for (SObject activity : workingSet.activityTemplates) {
                if (hasValue(getValue(activity, fieldApi))) {
                    referenceCount++;
                }
            }
            if (referenceCount > 0) {
                addPreflightIssue(
                    result,
                    issue(
                        'warning',
                        'LOOKUP_REUSED_' + fieldApi,
                        AbsTemplateConverterConfig.getActivityLookupWarningFields().get(fieldApi) + ' references will be reused as-is.',
                        'V1 does not clone related records for ' +
                            AbsTemplateConverterConfig.getActivityLookupWarningFields().get(fieldApi) +
                            '. ' +
                            referenceCount +
                            ' source activity template(s) already point to an existing record.',
                        AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                        null,
                        null,
                        fieldApi,
                        null
                    )
                );
            }
        }

        sortPreflightIssues(result, workingSet);
        finalizePreflight(result);
        return result;
    }

    private void validateRenderedLogic(
        AbsTemplateConverterTypes.PreflightResult result,
        WorkingSet workingSet,
        SObject activity
    ) {
        String renderedLogic = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD));
        if (String.isBlank(renderedLogic)) {
            return;
        }

        Id activityId = (Id) getValue(activity, 'Id');
        String activityName = asString(getValue(activity, 'Name'));

        for (String reference : extractDottedReferences(renderedLogic)) {
            List<String> parts = reference.split('\\.');
            if (parts.isEmpty()) {
                continue;
            }

            String prefix = parts[0];
            String terminalField = parts[parts.size() - 1];
            String recommendedFieldApiName = normalizeProjectFieldApiName(terminalField);
            ProjectFieldMetadata projectFieldMetadata = findProjectFieldMetadata(workingSet, recommendedFieldApiName);
            Boolean projectFieldExists = projectFieldMetadata != null;
            AbsTemplateConverterTypes.IssueRemediation remediation = buildRenderedLogicRemediation(
                workingSet,
                activityId,
                renderedLogic,
                reference,
                recommendedFieldApiName,
                projectFieldMetadata
            );

            if (!AbsTemplateConverterConfig.ALLOWED_RENDERED_LOGIC_PREFIXES.contains(prefix)) {
                addPreflightIssue(
                    result,
                    issue(
                        'blocker',
                        'UNSUPPORTED_RENDERED_LOGIC_REFERENCE',
                        '"' + activityName + '" needs Project-based rendered logic.',
                        'The current logic points to "' +
                            reference +
                            '". Rewrite it to use a field on sitetracker__Project__c.',
                        AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                        activityId,
                        activityName,
                        AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD,
                        remediation
                    )
                );
                continue;
            }

            if (!projectFieldExists) {
                addPreflightIssue(
                    result,
                    issue(
                        'blocker',
                        'MISSING_RENDERED_LOGIC_PROJECT_FIELD',
                        '"' + activityName + '" needs a Project field for rendered logic.',
                        'Create ' +
                            recommendedFieldApiName +
                            ' on sitetracker__Project__c so this rendered logic can run in ABS.',
                        AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE,
                        activityId,
                        activityName,
                        AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD,
                        remediation
                    )
                );
            }
        }
    }

    private SObject buildProjectTemplateClone(
        SObject sourceTemplate,
        String targetName,
        List<String> copyFieldApis
    ) {
        SObject targetTemplate = repo.newRecord(AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT);
        copyFields(sourceTemplate, targetTemplate, copyFieldApis);
        targetTemplate.put(AbsTemplateConverterConfig.PROJECT_TEMPLATE_NAME_FIELD, targetName);
        targetTemplate.put(AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD, true);
        return targetTemplate;
    }

    private SObject buildActivityTemplateClone(
        SObject sourceActivity,
        Id targetProjectTemplateId,
        AbsTemplateConverterTypes.ActivityDraft draft,
        List<String> copyFieldApis
    ) {
        SObject targetActivity = repo.newRecord(AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT);
        copyFields(sourceActivity, targetActivity, copyFieldApis);

        targetActivity.put(AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PROJECT_TEMPLATE_FIELD, targetProjectTemplateId);
        targetActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OWNER_FIELD,
            stripObjectReference(asString(getValue(sourceActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OWNER_FIELD)))
        );

        String sourceActivityType = asString(getValue(sourceActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD));
        Boolean sourceMilestoneFlag = asBoolean(getValue(sourceActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ST_MILESTONE_FIELD));
        targetActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD,
            sourceActivityType == 'Milestone' ? 'Activity' : sourceActivityType
        );
        targetActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ST_MILESTONE_FIELD,
            sourceActivityType == 'Milestone' ? true : sourceMilestoneFlag
        );
        targetActivity.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD,
            normalizeAbsReferenceWbs(
                asString(getValue(sourceActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD))
            )
        );

        if (draft != null && draft.applyPredecessor == true) {
            targetActivity.put(
                AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD,
                normalizeAbsPredecessorValue(draft.predecessorValue)
            );
        } else {
            targetActivity.put(
                AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD,
                formatLegacyPredecessors(
                    asString(getValue(sourceActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD)),
                    asString(getValue(sourceActivity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_TYPE_FIELD))
                )
            );
        }

        return targetActivity;
    }

    private static List<String> buildProjectFieldManualSteps(
        String fieldApiName,
        String fieldLabel,
        String fieldType
    ) {
        List<String> steps = new List<String>{
            'Open Setup > Object Manager > sitetracker__Project__c > Fields & Relationships.',
            'Create a new field with Label "' + fieldLabel + '" and API Name "' + fieldApiName + '".',
            'Use field type "' + fieldType + '".'
        };
        return steps;
    }

    @TestVisible
    private static String formatLegacyPredecessors(String predecessorValue, String dependencyTypeValue) {
        String raw = predecessorValue == null ? '' : predecessorValue.trim();
        if (String.isBlank(raw)) {
            return '';
        }

        String dependencyType = normalizeDependencyType(dependencyTypeValue);
        List<String> output = new List<String>();
        for (String part : raw.split(',')) {
            String token = part == null ? '' : part.trim();
            if (String.isBlank(token)) {
                throw new ConverterException('The predecessor list has an empty value. Remove blank entries before converting.');
            }
            if (!Pattern.matches(AbsTemplateConverterConfig.WBS_REGEX, token)) {
                throw new ConverterException(
                    'The current predecessor value "' +
                        token +
                        '" is not a numeric WBS reference, so the converter cannot translate it safely.'
                );
            }
            output.add(formatAbsPredecessorToken(normalizeAbsReferenceWbs(token), dependencyType, null));
        }

        return finalizeAbsPredecessors(output);
    }

    @TestVisible
    private static String normalizeAbsPredecessorValue(String predecessorValue) {
        String raw = predecessorValue == null ? '' : predecessorValue.trim();
        if (String.isBlank(raw)) {
            return '';
        }
        if (!Pattern.matches(AbsTemplateConverterConfig.ABS_PREDECESSOR_REGEX, raw)) {
            throw new ConverterException(
                'Enter an ABS predecessor value such as 1.0FS, 1.1SS, or 2.0FF-3.'
            );
        }

        Pattern tokenPattern = Pattern.compile('^([0-9]+(?:\\.[0-9]+)*)(FS|FF|SS|SF)([+-]?[0-9]+)?$');
        List<String> tokens = new List<String>();
        for (String part : raw.split(',')) {
            if (String.isNotBlank(part)) {
                String token = part.trim().toUpperCase();
                Matcher matcher = tokenPattern.matcher(token);
                if (!matcher.matches()) {
                    throw new ConverterException(
                        'Enter an ABS predecessor value such as 1.0FS, 1.1SS, or 2.0FF-3.'
                    );
                }
                tokens.add(
                    formatAbsPredecessorToken(
                        normalizeAbsReferenceWbs(matcher.group(1)),
                        matcher.group(2),
                        matcher.group(3)
                    )
                );
            }
        }
        if (tokens.size() > AbsTemplateConverterConfig.MAX_PREDECESSOR_COUNT) {
            throw new ConverterException(
                'ABS supports at most ' + AbsTemplateConverterConfig.MAX_PREDECESSOR_COUNT + ' predecessors on one activity.'
            );
        }
        String normalizedValue = finalizeAbsPredecessors(tokens);
        if (normalizedValue.length() > AbsTemplateConverterConfig.MAX_PREDECESSOR_FIELD_LENGTH) {
            throw new ConverterException(
                'The predecessor value is longer than ' +
                    AbsTemplateConverterConfig.MAX_PREDECESSOR_FIELD_LENGTH +
                    ' characters, which ABS cannot store.'
            );
        }
        return normalizedValue;
    }

    @TestVisible
    private static String recommendConvertedPredecessors(
        String predecessorValue,
        String dependencyTypeValue,
        Map<String, Id> uniqueSourceWbsToActivityId,
        Map<Id, String> recommendedWbsByActivityId
    ) {
        String raw = predecessorValue == null ? '' : predecessorValue.trim();
        if (String.isBlank(raw)) {
            return '';
        }

        String dependencyType = normalizeDependencyType(dependencyTypeValue);
        List<String> output = new List<String>();
        for (String part : raw.split(',')) {
            String token = part == null ? '' : part.trim();
            if (String.isBlank(token)) {
                throw new ConverterException('The predecessor list has an empty value. Remove blank entries before converting.');
            }

            if (Pattern.matches(AbsTemplateConverterConfig.WBS_REGEX, token)) {
                output.add(formatAbsPredecessorToken(normalizeAbsReferenceWbs(token), dependencyType, null));
                continue;
            }

            Id matchedActivityId = uniqueSourceWbsToActivityId.get(token);
            String mappedWbs = matchedActivityId == null ? null : recommendedWbsByActivityId.get(matchedActivityId);
            if (String.isBlank(mappedWbs)) {
                throw new ConverterException(
                    'The predecessor value "' +
                        token +
                        '" does not match one unique activity WBS, so the converter cannot map it automatically.'
                );
            }
            output.add(formatAbsPredecessorToken(normalizeAbsReferenceWbs(mappedWbs), dependencyType, null));
        }

        return finalizeAbsPredecessors(output);
    }

    @TestVisible
    private static String normalizeAbsReferenceWbs(String rawWbs) {
        String normalized = rawWbs == null ? '' : rawWbs.trim();
        if (String.isBlank(normalized) || normalized.contains('.')) {
            return normalized;
        }
        return normalized + '.0';
    }

    @TestVisible
    private static String formatAbsPredecessorToken(String wbsToken, String dependencyType, String lagValue) {
        return normalizeAbsReferenceWbs(wbsToken) + dependencyType + normalizeAbsLagSuffix(lagValue);
    }

    @TestVisible
    private static String normalizeAbsLagSuffix(String lagValue) {
        String normalized = lagValue == null ? '' : lagValue.trim();
        if (String.isBlank(normalized) || Pattern.matches('^[+-]?0+$', normalized)) {
            return '';
        }
        return normalized;
    }

    @TestVisible
    private static String stripObjectReference(String rawValue) {
        String normalized = rawValue == null ? '' : rawValue.trim();
        Integer lastDot = normalized.lastIndexOf('.');
        return lastDot < 0 ? normalized : normalized.substring(lastDot + 1);
    }

    @TestVisible
    private static String suggestTargetName(String sourceName) {
        String normalized = sourceName == null ? '' : sourceName.trim();
        return String.isBlank(normalized) ? '' : normalized + '_ABS Enabled';
    }

    @TestVisible
    private static String normalizeProjectFieldApiName(String rawValue) {
        String normalized = rawValue == null ? '' : rawValue.trim();
        if (String.isBlank(normalized)) {
            return '';
        }

        if (normalized.endsWith('__r')) {
            normalized = normalized.substring(0, normalized.length() - 3) + '__c';
        }

        if (Pattern.matches(AbsTemplateConverterConfig.PROJECT_FIELD_API_REGEX, normalized)) {
            return normalized;
        }

        return labelToCustomFieldApiName(apiNameToLabel(normalized));
    }

    private static String buildProjectFieldLookupKey(String rawValue) {
        String normalized = rawValue == null ? '' : rawValue.trim();
        if (normalized.contains('.')) {
            normalized = stripObjectReference(normalized);
        }
        normalized = normalizeProjectFieldApiName(normalized);
        return String.isBlank(normalized) ? '' : normalized.toLowerCase();
    }

    private static String extractOwnerProjectFieldApiName(String ownerField) {
        String normalized = ownerField == null ? '' : ownerField.trim();
        if (String.isBlank(normalized)) {
            return '';
        }

        if (normalized.contains('.')) {
            return normalizeProjectFieldApiName(stripObjectReference(normalized));
        }

        if (normalized.endsWith('__c') || normalized.endsWith('__r')) {
            return normalizeProjectFieldApiName(normalized);
        }

        return '';
    }

    private static ProjectFieldMetadata findProjectFieldMetadata(WorkingSet workingSet, String rawValue) {
        String lookupKey = buildProjectFieldLookupKey(rawValue);
        return String.isBlank(lookupKey) ? null : workingSet.projectFieldsByKey.get(lookupKey);
    }

    private static Boolean isCompatibleOwnerField(ProjectFieldMetadata metadata) {
        if (metadata == null) {
            return false;
        }
        return 'reference'.equalsIgnoreCase(metadata.dataType) && containsIgnoreCase(metadata.referenceTo, 'User');
    }

    private static Boolean containsIgnoreCase(Set<String> values, String expectedValue) {
        if (values == null || String.isBlank(expectedValue)) {
            return false;
        }
        for (String value : values) {
            if (expectedValue.equalsIgnoreCase(value)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean isWbsPredecessorBlocker(String code) {
        return code == 'BLANK_WBS' ||
            code == 'INVALID_WBS' ||
            code == 'DUPLICATE_WBS' ||
            code == 'INVALID_PREDECESSOR_FORMAT';
    }

    private static String normalizeTargetName(String targetName, SObject sourceTemplate) {
        String normalized = targetName == null ? '' : targetName.trim();
        if (String.isNotBlank(normalized)) {
            return normalized;
        }
        return sourceTemplate == null ? '' : suggestTargetName(asString(getValue(sourceTemplate, 'Name')));
    }

    private static AbsTemplateConverterTypes.RemediationDraft normalizeRemediationDraft(
        AbsTemplateConverterTypes.RemediationDraft draft
    ) {
        AbsTemplateConverterTypes.RemediationDraft normalized = draft == null
            ? new AbsTemplateConverterTypes.RemediationDraft()
            : draft;
        if (normalized.activityDrafts == null) {
            normalized.activityDrafts = new List<AbsTemplateConverterTypes.ActivityDraft>();
        }
        return normalized;
    }

    private static Map<Id, AbsTemplateConverterTypes.ActivityDraft> indexActivityDrafts(
        List<AbsTemplateConverterTypes.ActivityDraft> drafts
    ) {
        Map<Id, AbsTemplateConverterTypes.ActivityDraft> out = new Map<Id, AbsTemplateConverterTypes.ActivityDraft>();
        if (drafts == null) {
            return out;
        }

        for (AbsTemplateConverterTypes.ActivityDraft draft : drafts) {
            if (draft == null || draft.activityId == null) {
                continue;
            }
            out.put(draft.activityId, draft);
        }
        return out;
    }

    private static Map<Id, String> buildRecommendedWbsMap(List<SObject> activities) {
        Map<Id, String> recommendations = new Map<Id, String>();
        Map<String, Id> keptActivityIdByRawWbs = new Map<String, Id>();
        Set<String> reservedWbs = new Set<String>();

        for (SObject activity : activities) {
            String rawWbs = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD));
            if (String.isBlank(rawWbs) || !Pattern.matches(AbsTemplateConverterConfig.WBS_REGEX, rawWbs)) {
                continue;
            }
            if (!keptActivityIdByRawWbs.containsKey(rawWbs)) {
                keptActivityIdByRawWbs.put(rawWbs, (Id) getValue(activity, 'Id'));
                reservedWbs.add(rawWbs);
            }
        }

        Set<String> usedWbs = new Set<String>();
        for (SObject activity : activities) {
            Id activityId = (Id) getValue(activity, 'Id');
            String rawWbs = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD));

            if (
                String.isNotBlank(rawWbs) &&
                Pattern.matches(AbsTemplateConverterConfig.WBS_REGEX, rawWbs) &&
                keptActivityIdByRawWbs.get(rawWbs) == activityId
            ) {
                recommendations.put(activityId, rawWbs);
                usedWbs.add(rawWbs);
                continue;
            }

            String suggestedWbs = nextUnusedTopLevelWbs(usedWbs, reservedWbs);
            recommendations.put(activityId, suggestedWbs);
            usedWbs.add(suggestedWbs);
        }

        return recommendations;
    }

    private static Map<String, Id> buildUniqueSourceWbsMap(List<SObject> sourceActivities) {
        Map<String, Integer> counts = new Map<String, Integer>();
        Map<String, Id> activityIdByWbs = new Map<String, Id>();

        for (SObject activity : sourceActivities) {
            String rawWbs = asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD));
            if (String.isBlank(rawWbs)) {
                continue;
            }
            counts.put(rawWbs, counts.containsKey(rawWbs) ? counts.get(rawWbs) + 1 : 1);
            activityIdByWbs.put(rawWbs, (Id) getValue(activity, 'Id'));
        }

        Map<String, Id> uniqueMap = new Map<String, Id>();
        for (String rawWbs : counts.keySet()) {
            if (counts.get(rawWbs) == 1) {
                uniqueMap.put(rawWbs, activityIdByWbs.get(rawWbs));
            }
        }
        return uniqueMap;
    }

    private static String nextUnusedTopLevelWbs(Set<String> usedWbs, Set<String> reservedWbs) {
        Integer candidate = 1;
        while (true) {
            String candidateWbs = String.valueOf(candidate);
            if (!usedWbs.contains(candidateWbs) && !reservedWbs.contains(candidateWbs)) {
                return candidateWbs;
            }
            candidate++;
        }
        return null;
    }

    private static AbsTemplateConverterTypes.IssueRemediation buildWbsRemediation(
        WorkingSet workingSet,
        Id activityId,
        String currentValue
    ) {
        AbsTemplateConverterTypes.IssueRemediation remediation = new AbsTemplateConverterTypes.IssueRemediation();
        remediation.fixKind = 'wbs';
        remediation.currentValue = currentValue;
        remediation.recommendedValue = workingSet.recommendedWbsByActivityId.get(activityId);

        AbsTemplateConverterTypes.ActivityDraft draft = workingSet.activityDraftsById.get(activityId);
        remediation.hasStagedValue = draft != null && draft.applyWbs == true;
        remediation.stagedValue = remediation.hasStagedValue ? draft.wbsCode : null;
        return remediation;
    }

    private static AbsTemplateConverterTypes.IssueRemediation buildPredecessorRemediation(
        WorkingSet workingSet,
        SObject activity,
        String currentValue,
        String dependencyType
    ) {
        Id activityId = (Id) getValue(activity, 'Id');
        AbsTemplateConverterTypes.IssueRemediation remediation = new AbsTemplateConverterTypes.IssueRemediation();
        remediation.fixKind = 'predecessor';
        remediation.currentValue = currentValue;
        try {
            remediation.recommendedValue = recommendConvertedPredecessors(
                currentValue,
                dependencyType,
                workingSet.uniqueSourceWbsToActivityId,
                workingSet.recommendedWbsByActivityId
            );
        } catch (Exception ex) {
            remediation.recommendedValue = null;
        }

        AbsTemplateConverterTypes.ActivityDraft draft = workingSet.activityDraftsById.get(activityId);
        remediation.hasStagedValue = draft != null && draft.applyPredecessor == true;
        remediation.stagedValue = remediation.hasStagedValue ? draft.predecessorValue : null;
        return remediation;
    }

    private static AbsTemplateConverterTypes.IssueRemediation buildOwnerFieldRemediation(
        WorkingSet workingSet,
        String ownerField,
        String recommendedFieldApiName,
        ProjectFieldMetadata projectFieldMetadata
    ) {
        AbsTemplateConverterTypes.IssueRemediation remediation = new AbsTemplateConverterTypes.IssueRemediation();
        remediation.fixKind = 'ownerField';
        remediation.currentValue = ownerField;
        remediation.reference = ownerField;
        remediation.recommendedFieldApiName = recommendedFieldApiName;
        remediation.recommendedFieldLabel = apiNameToLabel(recommendedFieldApiName);
        remediation.recommendedFieldType = 'Lookup(User)';
        remediation.projectFieldExists = projectFieldMetadata != null;
        remediation.projectFieldCompatible = isCompatibleOwnerField(projectFieldMetadata);
        remediation.actualFieldType = projectFieldMetadata == null ? null : projectFieldMetadata.dataType;
        remediation.supportedFieldTypes = new List<String>(AbsTemplateConverterConfig.getSupportedProjectFieldTypes());
        remediation.guidanceMessage =
            'ABS reads Activity Owner Field from sitetracker__Project__c. Create this Project field, then rerun preflight.';
        remediation.manualSteps = buildProjectFieldManualSteps(
            remediation.recommendedFieldApiName,
            remediation.recommendedFieldLabel,
            remediation.recommendedFieldType
        );
        return remediation;
    }

    private static AbsTemplateConverterTypes.IssueRemediation buildRenderedLogicRemediation(
        WorkingSet workingSet,
        Id activityId,
        String renderedLogic,
        String reference,
        String recommendedFieldApiName,
        ProjectFieldMetadata projectFieldMetadata
    ) {
        AbsTemplateConverterTypes.IssueRemediation remediation = new AbsTemplateConverterTypes.IssueRemediation();
        remediation.fixKind = 'renderedLogic';
        remediation.currentValue = renderedLogic;
        remediation.reference = reference;
        remediation.recommendedFieldApiName = recommendedFieldApiName;
        remediation.recommendedFieldLabel = apiNameToLabel(recommendedFieldApiName);
        remediation.recommendedFieldType = 'Text';
        remediation.projectFieldExists = projectFieldMetadata != null;
        remediation.projectFieldCompatible = projectFieldMetadata != null;
        remediation.actualFieldType = projectFieldMetadata == null ? null : projectFieldMetadata.dataType;
        remediation.rewrittenRenderedLogic = rewriteRenderedLogicReference(renderedLogic, reference, recommendedFieldApiName);
        remediation.recommendedValue = remediation.rewrittenRenderedLogic;
        remediation.supportedFieldTypes = new List<String>(AbsTemplateConverterConfig.getSupportedProjectFieldTypes());
        remediation.guidanceMessage =
            'ABS rendered logic runs in the Project context. Create this Project field if it does not already exist.';
        remediation.manualSteps = buildProjectFieldManualSteps(
            remediation.recommendedFieldApiName,
            remediation.recommendedFieldLabel,
            remediation.recommendedFieldType
        );

        AbsTemplateConverterTypes.ActivityDraft draft = workingSet.activityDraftsById.get(activityId);
        remediation.hasStagedValue = draft != null && draft.applyRenderedLogic == true;
        remediation.stagedValue = remediation.hasStagedValue ? draft.renderedLogic : null;
        return remediation;
    }

    private static String rewriteRenderedLogicReference(
        String renderedLogic,
        String reference,
        String projectFieldApiName
    ) {
        String normalizedLogic = renderedLogic == null ? '' : renderedLogic;
        if (String.isBlank(normalizedLogic) || String.isBlank(reference) || String.isBlank(projectFieldApiName)) {
            return normalizedLogic;
        }
        return normalizeRenderedLogicForAbs(
            normalizedLogic.replace(reference, projectFieldApiName)
        );
    }

    @TestVisible
    private static String normalizeRenderedLogicForAbs(String renderedLogic) {
        String normalizedLogic = renderedLogic == null ? '' : renderedLogic.trim();
        if (String.isBlank(normalizedLogic)) {
            return '';
        }

        for (String reference : extractDottedReferences(normalizedLogic)) {
            List<String> parts = reference.split('\\.');
            if (parts.size() < 2) {
                continue;
            }

            String prefix = parts[0];
            String terminalField = parts[parts.size() - 1];
            if (AbsTemplateConverterConfig.ALLOWED_RENDERED_LOGIC_PREFIXES.contains(prefix)) {
                normalizedLogic = normalizedLogic.replace(reference, terminalField);
            }
        }

        return normalizedLogic;
    }

    private static Boolean isFieldActivity(SObject activity) {
        return 'field'.equalsIgnoreCase(
            asString(getValue(activity, AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD))
        );
    }

    private static String normalizeDependencyType(String dependencyTypeValue) {
        String dependencyType = String.isBlank(dependencyTypeValue) ? 'FS' : dependencyTypeValue.trim().toUpperCase();
        if (!AbsTemplateConverterConfig.ALLOWED_DEPENDENCY_TYPES.contains(dependencyType)) {
            throw new ConverterException(
                'The dependency type "' + dependencyTypeValue + '" is not supported. Use FS, FF, SS, or SF.'
            );
        }
        return dependencyType;
    }

    private static String finalizeAbsPredecessors(List<String> output) {
        if (output.size() > AbsTemplateConverterConfig.MAX_PREDECESSOR_COUNT) {
            throw new ConverterException(
                'ABS supports at most ' + AbsTemplateConverterConfig.MAX_PREDECESSOR_COUNT + ' predecessors on one activity.'
            );
        }

        String formatted = String.join(output, ', ');
        if (formatted.length() > AbsTemplateConverterConfig.MAX_PREDECESSOR_FIELD_LENGTH) {
            throw new ConverterException(
                'The predecessor value is longer than ' +
                    AbsTemplateConverterConfig.MAX_PREDECESSOR_FIELD_LENGTH +
                    ' characters, which ABS cannot store.'
            );
        }
        return formatted;
    }

    private static Set<String> extractDottedReferences(String expression) {
        Set<String> out = new Set<String>();
        if (String.isBlank(expression)) {
            return out;
        }

        Pattern pattern = Pattern.compile('([A-Za-z][A-Za-z0-9_]*(?:\\.[A-Za-z][A-Za-z0-9_]*)+)');
        Matcher matcher = pattern.matcher(expression);
        while (matcher.find()) {
            out.add(matcher.group(1));
        }
        return out;
    }

    private static String labelToCustomFieldApiName(String label) {
        if (String.isBlank(label)) {
            return 'Migrated_Field__c';
        }

        List<String> tokens = new List<String>();
        String currentToken = '';
        for (Integer index = 0; index < label.length(); index++) {
            String character = label.substring(index, index + 1);
            if (Pattern.matches('[A-Za-z0-9]', character)) {
                currentToken += character;
            } else if (String.isNotBlank(currentToken)) {
                tokens.add(capitalize(currentToken.toLowerCase()));
                currentToken = '';
            }
        }
        if (String.isNotBlank(currentToken)) {
            tokens.add(capitalize(currentToken.toLowerCase()));
        }

        String joined = String.join(tokens, '_');
        return String.isBlank(joined) ? 'Migrated_Field__c' : joined + '__c';
    }

    private static String apiNameToLabel(String apiName) {
        String normalized = apiName == null ? '' : apiName.trim();
        if (String.isBlank(normalized)) {
            return 'Migrated Field';
        }

        if (normalized.endsWith('__c') || normalized.endsWith('__r')) {
            normalized = normalized.substring(0, normalized.length() - 3);
        }
        normalized = normalized.replace('_', ' ');

        String label = '';
        for (Integer index = 0; index < normalized.length(); index++) {
            String character = normalized.substring(index, index + 1);
            if (
                index > 0 &&
                Pattern.matches('[A-Z]', character) &&
                Pattern.matches('[a-z0-9]', normalized.substring(index - 1, index))
            ) {
                label += ' ';
            }
            label += character;
        }
        return label.trim();
    }

    private static String capitalize(String value) {
        if (String.isBlank(value)) {
            return '';
        }
        return value.substring(0, 1).toUpperCase() + value.substring(1);
    }

    private static Object getValue(SObject row, String fieldPath) {
        if (row == null || String.isBlank(fieldPath)) {
            return null;
        }
        if (!fieldPath.contains('.')) {
            Map<String, Schema.SObjectField> fieldMap = row.getSObjectType().getDescribe().fields.getMap();
            if (!fieldMap.containsKey(fieldPath)) {
                return null;
            }
            return row.get(fieldPath);
        }
        List<String> parts = fieldPath.split('\\.');
        SObject current = row;
        for (Integer idx = 0; idx < parts.size() - 1; idx++) {
            current = current == null ? null : current.getSObject(parts[idx]);
        }
        return current == null ? null : current.get(parts[parts.size() - 1]);
    }

    private static String asString(Object value) {
        return value == null ? '' : String.valueOf(value).trim();
    }

    private static Boolean asBoolean(Object value) {
        if (value == null) {
            return false;
        }
        if (value instanceof Boolean) {
            return (Boolean) value;
        }
        return 'true'.equalsIgnoreCase(String.valueOf(value).trim());
    }

    private static Boolean hasValue(Object value) {
        if (value == null) {
            return false;
        }
        if (value instanceof String) {
            return String.isNotBlank((String) value);
        }
        return String.isNotBlank(String.valueOf(value));
    }

    private class ActivitySortEntry implements Comparable {
        public SObject activity;

        public Integer compareTo(Object otherObject) {
            ActivitySortEntry other = (ActivitySortEntry) otherObject;
            Decimal thisOrder = asDecimal(getValue(activity, 'sitetracker__Order__c'));
            Decimal otherOrder = asDecimal(getValue(other.activity, 'sitetracker__Order__c'));

            if (thisOrder == null && otherOrder != null) {
                return 1;
            }
            if (thisOrder != null && otherOrder == null) {
                return -1;
            }
            if (thisOrder != null && otherOrder != null) {
                if (thisOrder < otherOrder) {
                    return -1;
                }
                if (thisOrder > otherOrder) {
                    return 1;
                }
            }

            String thisName = asString(getValue(activity, 'Name')).toLowerCase();
            String otherName = asString(getValue(other.activity, 'Name')).toLowerCase();
            Integer nameCompare = thisName.compareTo(otherName);
            if (nameCompare != 0) {
                return nameCompare;
            }

            return asString(getValue(activity, 'Id')).compareTo(asString(getValue(other.activity, 'Id')));
        }
    }

    private class IssueSortEntry implements Comparable {
        public AbsTemplateConverterTypes.PreflightIssue issue;
        public Integer stepPriority;
        public Integer activityRank;

        public Integer compareTo(Object otherObject) {
            IssueSortEntry other = (IssueSortEntry) otherObject;

            if (stepPriority != other.stepPriority) {
                return stepPriority < other.stepPriority ? -1 : 1;
            }
            if (activityRank != other.activityRank) {
                return activityRank < other.activityRank ? -1 : 1;
            }

            String thisName = asString(issue.recordName).toLowerCase();
            String otherName = asString(other.issue.recordName).toLowerCase();
            Integer nameCompare = thisName.compareTo(otherName);
            if (nameCompare != 0) {
                return nameCompare;
            }

            String thisId = asString(issue.recordId);
            String otherId = asString(other.issue.recordId);
            Integer idCompare = thisId.compareTo(otherId);
            if (idCompare != 0) {
                return idCompare;
            }

            return asString(issue.code).compareTo(asString(other.issue.code));
        }
    }

    private static Decimal asDecimal(Object value) {
        if (value == null) {
            return null;
        }
        if (value instanceof Decimal) {
            return (Decimal) value;
        }
        if (value instanceof Integer) {
            return Decimal.valueOf(String.valueOf(value));
        }
        if (value instanceof Long) {
            return Decimal.valueOf(String.valueOf(value));
        }
        if (value instanceof Double) {
            return Decimal.valueOf(String.valueOf(value));
        }
        String raw = String.valueOf(value).trim();
        return String.isBlank(raw) ? null : Decimal.valueOf(raw);
    }

    private static void copyFields(SObject sourceRecord, SObject targetRecord, List<String> fieldApis) {
        for (String fieldApi : fieldApis) {
            targetRecord.put(fieldApi, getValue(sourceRecord, fieldApi));
        }
    }

    private static List<SObject> sortActivities(List<SObject> activities) {
        if (activities == null || activities.isEmpty()) {
            return activities == null ? new List<SObject>() : activities;
        }

        List<ActivitySortEntry> entries = new List<ActivitySortEntry>();
        for (SObject activity : activities) {
            ActivitySortEntry entry = new ActivitySortEntry();
            entry.activity = activity;
            entries.add(entry);
        }
        entries.sort();

        List<SObject> sorted = new List<SObject>();
        for (ActivitySortEntry entry : entries) {
            sorted.add(entry.activity);
        }
        return sorted;
    }

    private static Integer issueStepPriority(String stepKey) {
        return stepKey == AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE ? 0 : 1;
    }

    private static Integer issueActivityRank(WorkingSet workingSet, Id activityId) {
        if (activityId == null || !workingSet.activitySortRankById.containsKey(activityId)) {
            return 999999;
        }
        return workingSet.activitySortRankById.get(activityId);
    }

    private static void sortIssues(List<AbsTemplateConverterTypes.PreflightIssue> issues, WorkingSet workingSet) {
        if (issues == null || issues.size() <= 1) {
            return;
        }

        List<IssueSortEntry> entries = new List<IssueSortEntry>();
        for (AbsTemplateConverterTypes.PreflightIssue issue : issues) {
            IssueSortEntry entry = new IssueSortEntry();
            entry.issue = issue;
            entry.stepPriority = issueStepPriority(issue.stepKey);
            entry.activityRank = issueActivityRank(workingSet, issue.recordId);
            entries.add(entry);
        }
        entries.sort();

        issues.clear();
        for (IssueSortEntry entry : entries) {
            issues.add(entry.issue);
        }
    }

    private static void sortPreflightIssues(
        AbsTemplateConverterTypes.PreflightResult result,
        WorkingSet workingSet
    ) {
        sortIssues(result.blockers, workingSet);
        sortIssues(result.warnings, workingSet);
        for (AbsTemplateConverterTypes.StepResult step : result.steps) {
            sortIssues(step.issues, workingSet);
        }
    }

    private static List<AbsTemplateConverterTypes.StepResult> defaultSteps(Integer projectReadCount, Integer activityReadCount) {
        List<AbsTemplateConverterTypes.StepResult> steps = new List<AbsTemplateConverterTypes.StepResult>();

        AbsTemplateConverterTypes.StepResult projectStep = new AbsTemplateConverterTypes.StepResult();
        projectStep.key = AbsTemplateConverterConfig.STEP_PROJECT_TEMPLATE;
        projectStep.label = AbsTemplateConverterConfig.PROJECT_TEMPLATE_LABEL;
        projectStep.status = 'pending';
        projectStep.recordsRead = projectReadCount;
        projectStep.recordsInserted = 0;
        projectStep.mappedFieldCount = AbsTemplateConverterConfig.getProjectTemplateMappedFieldCount();
        projectStep.transformRuleCount = AbsTemplateConverterConfig.getProjectTemplateTransformRuleCount();
        projectStep.mappingNotes = new List<String>(AbsTemplateConverterConfig.getProjectTemplateMappingNotes());
        steps.add(projectStep);

        AbsTemplateConverterTypes.StepResult activityStep = new AbsTemplateConverterTypes.StepResult();
        activityStep.key = AbsTemplateConverterConfig.STEP_ACTIVITY_TEMPLATE;
        activityStep.label = AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_LABEL;
        activityStep.status = 'pending';
        activityStep.recordsRead = activityReadCount;
        activityStep.recordsInserted = 0;
        activityStep.mappedFieldCount = AbsTemplateConverterConfig.getActivityTemplateMappedFieldCount();
        activityStep.transformRuleCount = AbsTemplateConverterConfig.getActivityTemplateTransformRuleCount();
        activityStep.mappingNotes = new List<String>(AbsTemplateConverterConfig.getActivityTemplateMappingNotes());
        steps.add(activityStep);

        return steps;
    }

    private static void finalizePreflight(AbsTemplateConverterTypes.PreflightResult result) {
        for (AbsTemplateConverterTypes.StepResult step : result.steps) {
            Boolean hasBlockers = false;
            Boolean hasWarnings = false;
            for (AbsTemplateConverterTypes.PreflightIssue issue : step.issues) {
                if (issue.severity == 'blocker') {
                    hasBlockers = true;
                } else if (issue.severity == 'warning') {
                    hasWarnings = true;
                }
            }

            if (hasBlockers) {
                step.status = 'blocked';
            } else if (hasWarnings) {
                step.status = 'warning';
            } else {
                step.status = 'ready';
            }
        }
        result.canRun = result.blockers.isEmpty();
    }

    private static AbsTemplateConverterTypes.PreflightIssue issue(
        String severity,
        String code,
        String message,
        String detail,
        String stepKey,
        Id recordId,
        String recordName,
        String fieldApiName,
        AbsTemplateConverterTypes.IssueRemediation remediation
    ) {
        AbsTemplateConverterTypes.PreflightIssue issue = new AbsTemplateConverterTypes.PreflightIssue();
        issue.severity = severity;
        issue.code = code;
        issue.message = message;
        issue.detail = detail;
        issue.stepKey = stepKey;
        issue.recordId = recordId;
        issue.recordName = recordName;
        issue.fieldApiName = fieldApiName;
        issue.remediation = remediation;
        return issue;
    }

    private static void addPreflightIssue(
        AbsTemplateConverterTypes.PreflightResult result,
        AbsTemplateConverterTypes.PreflightIssue issue
    ) {
        if (issue.severity == 'warning') {
            result.warnings.add(issue);
        } else {
            result.blockers.add(issue);
        }
        addIssueToStep(findStep(result.steps, issue.stepKey), issue);
    }

    private static void addIssueToStep(
        AbsTemplateConverterTypes.StepResult step,
        AbsTemplateConverterTypes.PreflightIssue issue
    ) {
        if (step != null) {
            step.issues.add(issue);
        }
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

    private static List<AbsTemplateConverterTypes.StepResult> cloneSteps(List<AbsTemplateConverterTypes.StepResult> sourceSteps) {
        List<AbsTemplateConverterTypes.StepResult> clones = new List<AbsTemplateConverterTypes.StepResult>();
        for (AbsTemplateConverterTypes.StepResult sourceStep : sourceSteps) {
            AbsTemplateConverterTypes.StepResult clone = new AbsTemplateConverterTypes.StepResult();
            clone.key = sourceStep.key;
            clone.label = sourceStep.label;
            clone.status = sourceStep.status;
            clone.mappedFieldCount = sourceStep.mappedFieldCount;
            clone.transformRuleCount = sourceStep.transformRuleCount;
            clone.recordsRead = sourceStep.recordsRead;
            clone.recordsInserted = sourceStep.recordsInserted;
            clone.mappingNotes = new List<String>(sourceStep.mappingNotes);
            for (AbsTemplateConverterTypes.PreflightIssue sourceIssue : sourceStep.issues) {
                clone.issues.add(sourceIssue);
            }
            clones.add(clone);
        }
        return clones;
    }

    private static void appendLog(
        AbsTemplateConverterTypes.ConversionRunResult result,
        String stepKey,
        String level,
        String message
    ) {
        AbsTemplateConverterTypes.LogEntry entry = new AbsTemplateConverterTypes.LogEntry();
        entry.timestamp = System.now();
        entry.level = level;
        entry.stepKey = stepKey;
        entry.message = message;
        result.logs.add(entry);

        AbsTemplateConverterTypes.StepResult step = findStep(result.steps, stepKey);
        if (step != null) {
            step.logs.add(entry);
        }
    }

    private static String buildRestoreWarningLogMessage(String errorKey, String errorValue) {
        String normalizedKey = asString(errorKey);
        String normalizedValue = asString(errorValue);

        if (String.isBlank(normalizedKey) && String.isBlank(normalizedValue)) {
            return 'Background restore warning: Restore Active Version returned an unknown error.';
        }
        if (String.isBlank(normalizedKey)) {
            return 'Background restore warning: ' + normalizedValue;
        }
        if (String.isBlank(normalizedValue) || normalizedKey == normalizedValue) {
            return 'Background restore warning: ' + normalizedKey;
        }
        return 'Background restore warning [' + normalizedKey + ']: ' + normalizedValue;
    }

    private static String buildRestoreFinalizeWarningReason(
        Map<String, String> restoreErrors,
        Integer activeVersionCount
    ) {
        List<String> details = new List<String>();
        if (activeVersionCount == null || activeVersionCount <= 0) {
            details.add(
                'No linked active Project Template Version was found afterward, so project creation from this template may fail until the template is manually activated.'
            );
        }

        if (restoreErrors != null && !restoreErrors.isEmpty()) {
            List<String> errorKeys = new List<String>(restoreErrors.keySet());
            errorKeys.sort();
            for (String errorKey : errorKeys) {
                details.add(buildRestoreWarningLogMessage(errorKey, restoreErrors.get(errorKey)));
            }
        }

        return details.isEmpty()
            ? 'Restore Active Version returned an unknown result.'
            : String.join(details, ' ');
    }

    private static Boolean isLargeTemplateMode(Integer activityTemplateCount) {
        return activityTemplateCount != null &&
            activityTemplateCount > AbsTemplateConverterConfig.LARGE_TEMPLATE_THRESHOLD;
    }

    private static String buildLargeTemplateMigrationAuditPrompt(
        WorkingSet workingSet,
        AbsTemplateConverterTypes.PreflightResult preflight
    ) {
        List<String> lines = new List<String>();
        Integer stagedWbsCount = 0;
        Integer stagedPredecessorCount = 0;
        Integer stagedRenderedLogicCount = 0;

        for (AbsTemplateConverterTypes.ActivityDraft draft : workingSet.activityDraftsById.values()) {
            if (draft.applyWbs == true) {
                stagedWbsCount++;
            }
            if (draft.applyPredecessor == true) {
                stagedPredecessorCount++;
            }
            if (draft.applyRenderedLogic == true) {
                stagedRenderedLogicCount++;
            }
        }

        lines.add('You are reviewing a Sitetracker migration from Milestone-Based Scheduling to Activity-Based Scheduling (ABS).');
        lines.add('This template is in large-template mode, so activity-by-activity payload snapshots are intentionally omitted.');
        lines.add('');
        lines.add('Return the following sections in order:');

        Integer sectionIndex = 1;
        for (String section : AbsTemplateConverterConfig.getMigrationAuditResponseSections()) {
            lines.add(String.valueOf(sectionIndex) + '. ' + section);
            sectionIndex++;
        }

        lines.add('');
        lines.add('## Selected template context');
        lines.add('- sourceTemplateId: ' + formatPromptValue(preflight.sourceTemplateId));
        lines.add('- sourceTemplateName: ' + formatPromptValue(preflight.sourceTemplateName));
        lines.add('- targetName: ' + formatPromptValue(preflight.targetName));
        lines.add('- activityTemplateCount: ' + formatPromptValue(preflight.activityTemplateCount));
        lines.add('- largeTemplateMode: true');
        lines.add('- largeTemplateThreshold: ' + formatPromptValue(preflight.largeTemplateThreshold));
        lines.add('- maxSupportedActivityTemplateCount: ' + formatPromptValue(preflight.maxSupportedActivityTemplateCount));
        lines.add('');
        lines.add('## Current preflight outcome');
        lines.add('- conversionCanRunNow: ' + formatPromptValue(preflight.canRun));
        lines.add('- blockerCount: ' + String.valueOf(preflight.blockers.size()));
        lines.add('- warningCount: ' + String.valueOf(preflight.warnings.size()));
        appendIssues(
            lines,
            '### Blockers (first ' + AbsTemplateConverterConfig.LARGE_TEMPLATE_PROMPT_ISSUE_LIMIT + ')',
            preflight.blockers,
            AbsTemplateConverterConfig.LARGE_TEMPLATE_PROMPT_ISSUE_LIMIT
        );
        appendIssues(
            lines,
            '### Warnings (first ' + AbsTemplateConverterConfig.LARGE_TEMPLATE_PROMPT_ISSUE_LIMIT + ')',
            preflight.warnings,
            AbsTemplateConverterConfig.LARGE_TEMPLATE_PROMPT_ISSUE_LIMIT
        );
        lines.add('');
        lines.add('## Staged remediation counts');
        lines.add('- stagedActivityFixCount: ' + String.valueOf(workingSet.activityDraftsById.size()));
        lines.add('- stagedWbsFixCount: ' + String.valueOf(stagedWbsCount));
        lines.add('- stagedPredecessorFixCount: ' + String.valueOf(stagedPredecessorCount));
        lines.add('- stagedRenderedLogicFixCount: ' + String.valueOf(stagedRenderedLogicCount));
        lines.add('');
        lines.add('## Converter step details');
        for (AbsTemplateConverterTypes.StepResult step : preflight.steps) {
            lines.add('### ' + formatPromptValue(step.label));
            lines.add('- key: ' + formatPromptValue(step.key));
            lines.add('- status: ' + formatPromptValue(step.status));
            lines.add('- recordsRead: ' + formatPromptValue(step.recordsRead));
            lines.add('- recordsInserted: ' + formatPromptValue(step.recordsInserted));
            lines.add('- mappedFieldCount: ' + formatPromptValue(step.mappedFieldCount));
            lines.add('- transformRuleCount: ' + formatPromptValue(step.transformRuleCount));
            lines.add('- issueCount: ' + String.valueOf(step.issues.size()));
        }
        lines.add('');
        lines.add('## Source Project Template snapshot');
        if (workingSet.sourceTemplate == null) {
            lines.add('- No source Project Template record was loaded.');
        } else {
            appendFieldSnapshot(lines, AbsTemplateConverterConfig.getProjectTemplateQueryFields(), workingSet.sourceTemplate);
        }
        lines.add('');
        lines.add('## Source Activity Template snapshot');
        lines.add(
            '- Omitted in large-template mode because this template has ' +
            preflight.activityTemplateCount +
            ' Activity Templates.'
        );

        return String.join(lines, '\n');
    }

    private static List<String> getConverterBehaviorNotes() {
        return new List<String>{
            'The selected legacy Project Template and its existing Activity Templates are not modified in place by this converter.',
            'If conversion runs, the tool inserts one new Project Template using the target name and forces sitetracker__st_Enable_Enhanced_Scheduling__c = true.',
            'Existing Project Template records with the same target name do not block conversion. The tool can create another ABS-enabled template with that same Name value.',
            'The new Project Template copies the configured direct-map fields from the source template and does not copy sitetracker__Project_Extension_Objects__c or sitetracker__Project_Template_Key__c.',
            'The converter creates one new Activity Template for each source Activity Template linked to the selected source template.',
            'Activity Template conversion converts Activity Type "Milestone" into Activity plus sitetracker__st_Milestone__c = true.',
            'Staged WBS, predecessor, and rendered-logic fixes are session-only and are used for preflight plus conversion without editing the legacy source template.',
            'Standard activities may keep a blank WBS value, but any populated WBS value must still be numeric and unique within the template.',
            'Zero-lag predecessors are normalized to the org-standard ABS syntax such as 1.0FS. Non-zero lags stay explicit, such as 2.0FF-3.',
            'Required sitetracker__Project__c fields must already exist in the org before conversion can run. This tool only reports the missing fields and does not create them.',
            'The converter reuses existing Job Template, Checklist Template, and Page Layout lookups as-is. It does not clone those related lookup records.',
            'The converter blocks on unsupported conditions, invalid or duplicate WBS values, unsafe predecessor formats, or owner/rendered-logic references that are not compatible with sitetracker__Project__c.',
            'The converter does not copy legacy-only template key, project milestone link, render-object, or predecessor-type helper fields into the new ABS activity templates.',
            'If a conversion run fails, inserted records are rolled back.',
            'After the background conversion job finishes, the page runs Restore Active Version on the new template in a follow-up request and warns if no linked active version is found.'
        };
    }

    private static void appendBullets(List<String> lines, List<String> items) {
        for (String item : items) {
            lines.add('- ' + formatPromptValue(item));
        }
    }

    private static void appendIssues(
        List<String> lines,
        String heading,
        List<AbsTemplateConverterTypes.PreflightIssue> issues
    ) {
        appendIssues(lines, heading, issues, null);
    }

    private static void appendIssues(
        List<String> lines,
        String heading,
        List<AbsTemplateConverterTypes.PreflightIssue> issues,
        Integer limitSize
    ) {
        lines.add(heading);
        if (issues == null || issues.isEmpty()) {
            lines.add('- None.');
            return;
        }

        Integer safeLimit = limitSize == null || limitSize <= 0
            ? issues.size()
            : Math.min(limitSize, issues.size());

        for (Integer issueIndex = 0; issueIndex < safeLimit; issueIndex++) {
            AbsTemplateConverterTypes.PreflightIssue issue = issues[issueIndex];
            List<String> parts = new List<String>{
                '[' + formatPromptValue(issue.stepKey) + ']',
                formatPromptValue(issue.code),
                'message=' + formatPromptValue(issue.message)
            };

            if (String.isNotBlank(issue.recordName)) {
                parts.add('record=' + formatPromptValue(issue.recordName));
            }
            if (issue.recordId != null) {
                parts.add('recordId=' + formatPromptValue(issue.recordId));
            }
            if (String.isNotBlank(issue.fieldApiName)) {
                parts.add('field=' + formatPromptValue(issue.fieldApiName));
            }

            lines.add('- ' + String.join(parts, ' | '));
            if (String.isNotBlank(issue.detail)) {
                lines.add('  detail: ' + formatPromptValue(issue.detail));
            }
            if (issue.remediation != null) {
                if (String.isNotBlank(issue.remediation.recommendedValue)) {
                    lines.add('  recommendedValue: ' + formatPromptValue(issue.remediation.recommendedValue));
                }
                if (String.isNotBlank(issue.remediation.recommendedFieldApiName)) {
                    lines.add('  recommendedFieldApiName: ' + formatPromptValue(issue.remediation.recommendedFieldApiName));
                }
            }
        }

        Integer remainingCount = issues.size() - safeLimit;
        if (remainingCount > 0) {
            lines.add('- ' + remainingCount + ' additional issue(s) omitted in large-template mode.');
        }
    }

    private static void appendFieldSnapshot(List<String> lines, List<String> fieldApis, SObject row) {
        for (String fieldApi : fieldApis) {
            lines.add('- ' + fieldApi + ': ' + formatPromptValue(getValue(row, fieldApi)));
        }
    }

    private static String formatPreviewValue(String fieldApi, Object value) {
        if (fieldApi == 'Id' || fieldApi == AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PROJECT_TEMPLATE_FIELD) {
            return value == null ? '' : String.valueOf(value);
        }
        if (value == null) {
            return '(blank)';
        }
        if (value instanceof Boolean) {
            return ((Boolean) value) ? 'true' : 'false';
        }
        return String.valueOf(value);
    }

    private static String formatPromptValue(Object value) {
        if (value == null || String.valueOf(value) == '') {
            return '(blank)';
        }
        return String.valueOf(value).replace('\r\n', '\\n').replace('\n', '\\n').replace('\r', '\\n');
    }
}
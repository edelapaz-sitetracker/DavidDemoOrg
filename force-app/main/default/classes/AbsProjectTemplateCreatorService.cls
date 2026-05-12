public with sharing class AbsProjectTemplateCreatorService {
    public interface Repository {
        Map<String, ProjectFieldMetadata> getProjectFieldMetadataByApiName();
        SObject newRecord(String objectApiName);
        void insertRecords(List<SObject> records);
        Map<String, String> restoreVersionReturnErrors(Id templateId);
        Integer getActiveProjectTemplateVersionCount(Id templateId);
    }

    public interface ExecutionCallbacks {
        void appendLog(String line);
        Boolean isCancelRequested();
    }

    public class CreatorException extends Exception {
    }

    public class CanceledException extends Exception {
    }

    public class ProjectFieldMetadata {
        public String apiName;
        public String label;
        public String dataType;
        public Set<String> referenceTo = new Set<String>();
    }

    public class OrgRepository implements Repository {
        public Map<String, ProjectFieldMetadata> getProjectFieldMetadataByApiName() {
            Schema.SObjectType sObjectType = requireSObjectType(
                AbsTemplateConverterConfig.PROJECT_OBJECT
            );
            Map<String, ProjectFieldMetadata> out = new Map<String, ProjectFieldMetadata>();
            Map<String, Schema.SObjectField> fieldsByApiName =
                sObjectType.getDescribe().fields.getMap();

            for (String apiName : fieldsByApiName.keySet()) {
                Schema.DescribeFieldResult describe =
                    fieldsByApiName.get(apiName).getDescribe();
                ProjectFieldMetadata metadata = new ProjectFieldMetadata();
                metadata.apiName = apiName;
                metadata.label = describe.getLabel();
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

            Map<String, Object> rawRestoreErrors =
                sitetracker.StScheduleManagerController.restoreVersionReturnErrors(templateId);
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
                throw new CreatorException('Required object not found: ' + objectApiName);
            }
            return sObjectType;
        }
    }

    private class NoopExecutionCallbacks implements ExecutionCallbacks {
        public void appendLog(String line) {
        }

        public Boolean isCancelRequested() {
            return false;
        }
    }

    private static final Pattern ABS_ACTIVITY_WBS_PATTERN = Pattern.compile(
        '^\\d+(?:\\.\\d+)*$'
    );
    private static final Pattern ABS_PREDECESSOR_TOKEN_PATTERN = Pattern.compile(
        '^([0-9]+(?:\\.[0-9]+)*)(FS|FF|SS|SF)([+-]?[0-9]+)?$'
    );
    private static final Set<String> ALLOWED_DAYS_TYPES = new Set<String>{
        'Business',
        'Calendar'
    };
    private static final Set<String> ALLOWED_ACTIVITY_TYPES = new Set<String>{
        'Activity',
        'Approval',
        'Document',
        'Form'
    };
    private static final Integer ROW_PREP_LOG_INTERVAL = 25;

    private Repository repo;

    public AbsProjectTemplateCreatorService() {
        this(new OrgRepository());
    }

    @TestVisible
    private AbsProjectTemplateCreatorService(Repository repo) {
        this.repo = repo;
    }

    public AbsProjectTemplateCreatorTypes.ValidationResult validateCreateRequest(
        AbsProjectTemplateCreatorTypes.CreateRequest request
    ) {
        AbsProjectTemplateCreatorTypes.CreateRequest normalizedRequest = normalizeRequest(request);
        AbsProjectTemplateCreatorTypes.ValidationResult result =
            new AbsProjectTemplateCreatorTypes.ValidationResult();
        result.rowCount = normalizedRequest.activityRows.size();

        if (String.isBlank(normalizedRequest.templateName)) {
            addIssue(
                result,
                'MISSING_TEMPLATE_NAME',
                'Enter a Project Template name.',
                'The new ABS Project Template needs a Name value before deployment can start.',
                null,
                'templateName'
            );
        }

        if (normalizedRequest.activityRows.isEmpty()) {
            addIssue(
                result,
                'NO_ACTIVITY_ROWS',
                'Add at least one activity row.',
                'The ABS Project Template Creator only deploys a template when the sheet contains one or more Activity Template rows.',
                null,
                'activityRows'
            );
        }

        Map<String, ProjectFieldMetadata> projectFieldsByKey =
            repo.getProjectFieldMetadataByApiName();
        Map<String, Integer> rowNumberByNormalizedWbs = new Map<String, Integer>();
        Map<Integer, String> normalizedPredecessorByRowNumber = new Map<Integer, String>();

        Integer rowNumber = 0;
        for (AbsProjectTemplateCreatorTypes.ActivityRow row : normalizedRequest.activityRows) {
            rowNumber++;
            validateRowBasics(
                result,
                row,
                rowNumber,
                rowNumberByNormalizedWbs,
                normalizedPredecessorByRowNumber,
                projectFieldsByKey
            );
        }

        for (Integer predecessorRowNumber : normalizedPredecessorByRowNumber.keySet()) {
            validatePredecessorReferences(
                result,
                predecessorRowNumber,
                normalizedPredecessorByRowNumber.get(predecessorRowNumber),
                rowNumberByNormalizedWbs
            );
        }

        result.canDeploy = result.issues.isEmpty();
        return result;
    }

    public List<AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption> getCompatibleProjectUserLookupFields() {
        List<String> sortKeys = new List<String>();
        Map<String, AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption> optionBySortKey =
            new Map<String, AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption>();

        for (ProjectFieldMetadata metadata : repo.getProjectFieldMetadataByApiName().values()) {
            if (!isCompatibleOwnerField(metadata)) {
                continue;
            }

            AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption option =
                new AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption();
            option.apiName = metadata.apiName;
            option.label = String.isBlank(metadata.label)
                ? apiNameToLabel(metadata.apiName)
                : metadata.label;

            String sortKey = option.label.toLowerCase() + '|' + option.apiName.toLowerCase();
            sortKeys.add(sortKey);
            optionBySortKey.put(sortKey, option);
        }

        sortKeys.sort();

        List<AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption> out =
            new List<AbsProjectTemplateCreatorTypes.ProjectUserLookupFieldOption>();
        for (String sortKey : sortKeys) {
            out.add(optionBySortKey.get(sortKey));
        }
        return out;
    }

    public Id createProjectTemplate(AbsProjectTemplateCreatorTypes.CreateRequest request) {
        return createProjectTemplate(request, new NoopExecutionCallbacks());
    }

    @TestVisible
    public Id createProjectTemplate(
        AbsProjectTemplateCreatorTypes.CreateRequest request,
        ExecutionCallbacks callbacks
    ) {
        AbsProjectTemplateCreatorTypes.CreateRequest normalizedRequest = normalizeRequest(request);
        AbsProjectTemplateCreatorTypes.ValidationResult validationResult =
            validateCreateRequest(normalizedRequest);
        if (!validationResult.canDeploy) {
            throw new CreatorException(buildValidationSummary(validationResult.issues));
        }

        Savepoint savepoint = Database.setSavepoint();
        try {
            ensureNotCanceled(callbacks);
            callbacks.appendLog(
                'Creating ABS Project Template "' + normalizedRequest.templateName.trim() + '".'
            );

            SObject projectTemplate = buildProjectTemplateRecord(normalizedRequest.templateName);
            repo.insertRecords(new List<SObject>{ projectTemplate });
            Id projectTemplateId = (Id) projectTemplate.get('Id');
            callbacks.appendLog(
                'Created Project Template "' + normalizedRequest.templateName.trim() + '".'
            );

            List<SObject> activityTemplates = new List<SObject>();
            Integer preparedCount = 0;
            Integer totalRowCount = normalizedRequest.activityRows.size();
            for (AbsProjectTemplateCreatorTypes.ActivityRow row : normalizedRequest.activityRows) {
                preparedCount++;
                if (shouldCheckForCancellation(preparedCount, totalRowCount)) {
                    ensureNotCanceled(callbacks);
                }

                activityTemplates.add(
                    buildActivityTemplateRecord(row, projectTemplateId, preparedCount)
                );

                if (Math.mod(preparedCount, ROW_PREP_LOG_INTERVAL) == 0 ||
                    preparedCount == totalRowCount) {
                    callbacks.appendLog(
                        'Prepared ' +
                            preparedCount +
                            ' of ' +
                            totalRowCount +
                            ' Activity Template rows.'
                    );
                }
            }

            ensureNotCanceled(callbacks);
            repo.insertRecords(activityTemplates);
            callbacks.appendLog(
                'Created ' + activityTemplates.size() + ' Activity Template records.'
            );
            return projectTemplateId;
        } catch (Exception ex) {
            Database.rollback(savepoint);
            throw ex;
        }
    }

    public AbsProjectTemplateCreatorTypes.TemplateFinalizeResult finalizeCreatedTemplate(
        Id projectTemplateId
    ) {
        AbsProjectTemplateCreatorTypes.TemplateFinalizeResult result =
            new AbsProjectTemplateCreatorTypes.TemplateFinalizeResult();
        result.templateId = projectTemplateId;

        if (projectTemplateId == null) {
            result.success = false;
            result.message = 'Salesforce did not identify a created template to finalize.';
            return result;
        }

        Map<String, String> restoreErrors = collectRestoreErrors(projectTemplateId);
        Integer activeVersionCount = 0;
        try {
            activeVersionCount = repo.getActiveProjectTemplateVersionCount(projectTemplateId);
        } catch (Exception ex) {
            restoreErrors.put('Active Version Verification', ex.getMessage());
        }

        result.activeVersionCount = activeVersionCount;
        result.success = true;
        result.hasWarnings = !restoreErrors.isEmpty() || activeVersionCount <= 0;

        if (!result.hasWarnings) {
            result.message = 'Deployment completed successfully.';
            return result;
        }

        result.message =
            'Deployment completed with warnings. The new template was created, but Restore Active Version did not finish cleanly. ' +
            buildRestoreFinalizeWarningReason(restoreErrors, activeVersionCount);
        return result;
    }

    private void validateRowBasics(
        AbsProjectTemplateCreatorTypes.ValidationResult result,
        AbsProjectTemplateCreatorTypes.ActivityRow row,
        Integer rowNumber,
        Map<String, Integer> rowNumberByNormalizedWbs,
        Map<Integer, String> normalizedPredecessorByRowNumber,
        Map<String, ProjectFieldMetadata> projectFieldsByKey
    ) {
        if (String.isBlank(row.name)) {
            addIssue(
                result,
                'MISSING_ROW_NAME',
                'Row ' + rowNumber + ' needs an activity name.',
                'Each Activity Template row must include a Name value.',
                rowNumber,
                'name'
            );
        }

        String normalizedWbs = '';
        if (String.isBlank(row.wbsCode)) {
            addIssue(
                result,
                'BLANK_WBS',
                'Row ' + rowNumber + ' needs a WBS value.',
                'Each Activity Template row must include a numeric WBS code such as 1, 1.1, or 2.1.1.',
                rowNumber,
                'wbsCode'
            );
        } else if (!ABS_ACTIVITY_WBS_PATTERN.matcher(row.wbsCode.trim()).matches()) {
            addIssue(
                result,
                'INVALID_WBS',
                'Row ' + rowNumber + ' has an invalid WBS value.',
                'Use numbers and dots only, such as 1, 1.1, or 2.1.1.',
                rowNumber,
                'wbsCode'
            );
        } else {
            normalizedWbs = normalizeAbsReferenceWbs(row.wbsCode);
            if (rowNumberByNormalizedWbs.containsKey(normalizedWbs)) {
                addIssue(
                    result,
                    'DUPLICATE_WBS',
                    'Row ' + rowNumber + ' duplicates an earlier WBS value.',
                    'Each Activity Template row needs a unique numeric WBS code.',
                    rowNumber,
                    'wbsCode'
                );
            } else {
                rowNumberByNormalizedWbs.put(normalizedWbs, rowNumber);
            }
        }

        String normalizedDaysType = normalizeDaysType(row.daysType);
        if (!String.isBlank(row.daysType) && !ALLOWED_DAYS_TYPES.contains(normalizedDaysType)) {
            addIssue(
                result,
                'INVALID_DAYS_TYPE',
                'Row ' + rowNumber + ' has an invalid Days Type value.',
                'Use "Business" or "Calendar".',
                rowNumber,
                'daysType'
            );
        }

        String normalizedActivityType = normalizeActivityType(row.activityType);
        if (!String.isBlank(row.activityType) &&
            !ALLOWED_ACTIVITY_TYPES.contains(normalizedActivityType)) {
            addIssue(
                result,
                'INVALID_ACTIVITY_TYPE',
                'Row ' + rowNumber + ' has an invalid Activity Type value.',
                'Use "Activity", "Approval", "Document", or "Form".',
                rowNumber,
                'activityType'
            );
        }

        if (row.enableScheduling == true) {
            if (!String.isBlank(row.duration) && !isNonNegativeDecimal(row.duration)) {
                addIssue(
                    result,
                    'INVALID_DURATION',
                    'Row ' + rowNumber + ' has an invalid Duration value.',
                    'Use a non-negative number when scheduling is enabled.',
                    rowNumber,
                    'duration'
                );
            }

            if (!String.isBlank(row.predecessor)) {
                try {
                    String normalizedPredecessor = normalizeAbsPredecessorValue(row.predecessor);
                    normalizedPredecessorByRowNumber.put(rowNumber, normalizedPredecessor);
                } catch (Exception ex) {
                    addIssue(
                        result,
                        'INVALID_PREDECESSOR_FORMAT',
                        'Row ' + rowNumber + ' has an invalid predecessor value.',
                        ex.getMessage(),
                        rowNumber,
                        'predecessor'
                    );
                }
            }
        } else {
            if (!String.isBlank(row.predecessor)) {
                addIssue(
                    result,
                    'UNSCHEDULED_HAS_PREDECESSOR',
                    'Row ' + rowNumber + ' cannot have a predecessor when scheduling is off.',
                    'Clear the predecessor value or turn scheduling on for this row.',
                    rowNumber,
                    'predecessor'
                );
            }
            if (!String.isBlank(row.duration)) {
                addIssue(
                    result,
                    'UNSCHEDULED_HAS_DURATION',
                    'Row ' + rowNumber + ' cannot have a duration when scheduling is off.',
                    'Clear the duration value or turn scheduling on for this row.',
                    rowNumber,
                    'duration'
                );
            }
        }

        validateOwnerField(result, row, rowNumber, projectFieldsByKey);
        validateRenderedLogic(result, row, rowNumber, projectFieldsByKey);
    }

    private void validateOwnerField(
        AbsProjectTemplateCreatorTypes.ValidationResult result,
        AbsProjectTemplateCreatorTypes.ActivityRow row,
        Integer rowNumber,
        Map<String, ProjectFieldMetadata> projectFieldsByKey
    ) {
        if (String.isBlank(row.activityOwnerField)) {
            return;
        }

        String recommendedFieldApiName = extractOwnerProjectFieldApiName(
            row.activityOwnerField
        );
        if (String.isBlank(recommendedFieldApiName)) {
            addIssue(
                result,
                'INVALID_OWNER_FIELD_REFERENCE',
                'Row ' + rowNumber + ' has an invalid Activity Owner Field value.',
                'Use a Project field API name such as Project_Manager__c.',
                rowNumber,
                'activityOwnerField'
            );
            return;
        }

        ProjectFieldMetadata metadata = projectFieldsByKey.get(
            buildProjectFieldLookupKey(recommendedFieldApiName)
        );
        if (metadata == null) {
            addIssue(
                result,
                'MISSING_OWNER_PROJECT_FIELD',
                'Row ' + rowNumber + ' references a Project owner field that does not exist.',
                'Create ' +
                    recommendedFieldApiName +
                    ' on sitetracker__Project__c as a Lookup(User) field before deploying.',
                rowNumber,
                'activityOwnerField'
            );
            return;
        }

        if (!isCompatibleOwnerField(metadata)) {
            addIssue(
                result,
                'INCOMPATIBLE_OWNER_PROJECT_FIELD',
                'Row ' + rowNumber + ' references a Project field that is not a Lookup(User).',
                recommendedFieldApiName +
                    ' exists on sitetracker__Project__c, but it is not a compatible Lookup(User) field.',
                rowNumber,
                'activityOwnerField'
            );
        }
    }

    private void validateRenderedLogic(
        AbsProjectTemplateCreatorTypes.ValidationResult result,
        AbsProjectTemplateCreatorTypes.ActivityRow row,
        Integer rowNumber,
        Map<String, ProjectFieldMetadata> projectFieldsByKey
    ) {
        if (String.isBlank(row.renderedLogic)) {
            return;
        }

        for (String reference : extractDottedReferences(row.renderedLogic)) {
            List<String> parts = reference.split('\\.');
            if (parts.isEmpty()) {
                continue;
            }

            String prefix = parts[0];
            String terminalField = parts[parts.size() - 1];
            String recommendedFieldApiName = normalizeProjectFieldApiName(terminalField);
            if (!AbsTemplateConverterConfig.ALLOWED_RENDERED_LOGIC_PREFIXES.contains(prefix)) {
                addIssue(
                    result,
                    'UNSUPPORTED_RENDERED_LOGIC_REFERENCE',
                    'Row ' + rowNumber + ' has rendered logic that does not run in the Project context.',
                    'Rewrite "' +
                        reference +
                        '" to use a field on sitetracker__Project__c.',
                    rowNumber,
                    'renderedLogic'
                );
                continue;
            }

            if (!projectFieldsByKey.containsKey(buildProjectFieldLookupKey(recommendedFieldApiName))) {
                addIssue(
                    result,
                    'MISSING_RENDERED_LOGIC_PROJECT_FIELD',
                    'Row ' + rowNumber + ' references a missing Project field in rendered logic.',
                    'Create ' +
                        recommendedFieldApiName +
                        ' on sitetracker__Project__c so this rendered logic can run in ABS.',
                    rowNumber,
                    'renderedLogic'
                );
            }
        }
    }

    private void validatePredecessorReferences(
        AbsProjectTemplateCreatorTypes.ValidationResult result,
        Integer rowNumber,
        String predecessorValue,
        Map<String, Integer> rowNumberByNormalizedWbs
    ) {
        if (String.isBlank(predecessorValue)) {
            return;
        }

        for (String part : predecessorValue.split(',')) {
            String token = part == null ? '' : part.trim().toUpperCase();
            if (String.isBlank(token)) {
                continue;
            }

            Matcher matcher = ABS_PREDECESSOR_TOKEN_PATTERN.matcher(token);
            if (!matcher.matches()) {
                continue;
            }

            String normalizedReferenceWbs = normalizeAbsReferenceWbs(matcher.group(1));
            Integer predecessorRowNumber = rowNumberByNormalizedWbs.get(normalizedReferenceWbs);
            if (predecessorRowNumber == null) {
                addIssue(
                    result,
                    'PREDECESSOR_NOT_FOUND',
                    'Row ' + rowNumber + ' references a predecessor WBS that is not in the sheet.',
                    'Add an activity row with WBS ' +
                        normalizedReferenceWbs +
                        ' or remove it from the predecessor list.',
                    rowNumber,
                    'predecessor'
                );
                continue;
            }

            if (predecessorRowNumber >= rowNumber) {
                addIssue(
                    result,
                    'PREDECESSOR_FORWARD_REFERENCE',
                    'Row ' + rowNumber + ' references a predecessor that appears later in the sheet.',
                    'Reorder the rows so predecessor WBS ' +
                        normalizedReferenceWbs +
                        ' appears above this row.',
                    rowNumber,
                    'predecessor'
                );
            }
        }
    }

    private SObject buildProjectTemplateRecord(String templateName) {
        SObject projectTemplate = repo.newRecord(AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT);
        projectTemplate.put('Name', templateName.trim());
        projectTemplate.put('sitetracker__Active__c', true);
        projectTemplate.put('sitetracker__Allow_Updates_to_Rendered_Items_Only__c', false);
        projectTemplate.put('sitetracker__Category__c', 'Deployment');
        projectTemplate.put('sitetracker__Complete_Status__c', 'Complete');
        projectTemplate.put(
            'sitetracker__Manual_Forecast_Change_Behavior__c',
            'Update the Activity Duration'
        );
        projectTemplate.put('sitetracker__Schedule_Show_Duration__c', true);
        projectTemplate.put('sitetracker__Schedule_Show_WBS__c', true);
        projectTemplate.put('sitetracker__Schedule_Use_Layouts__c', false);
        projectTemplate.put('sitetracker__st_Allow_Custom_Predecessors__c', false);
        projectTemplate.put(AbsTemplateConverterConfig.PROJECT_TEMPLATE_ABS_FIELD, true);
        return projectTemplate;
    }

    private SObject buildActivityTemplateRecord(
        AbsProjectTemplateCreatorTypes.ActivityRow row,
        Id projectTemplateId,
        Integer rowOrder
    ) {
        SObject activityTemplate = repo.newRecord(AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OBJECT);
        activityTemplate.put('Name', (row.name == null ? '' : row.name.trim()));
        activityTemplate.put('sitetracker__Activity_Owner__c', sanitizeString(row.owner));
        activityTemplate.put('sitetracker__Activity_Section__c', sanitizeString(row.section));
        activityTemplate.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_OWNER_FIELD,
            String.isBlank(row.activityOwnerField)
                ? null
                : extractOwnerProjectFieldApiName(row.activityOwnerField)
        );
        activityTemplate.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD,
            normalizeActivityType(row.activityType)
        );
        activityTemplate.put('sitetracker__Critical__c', row.critical == true);
        activityTemplate.put(
            'sitetracker__Days_Type__c',
            normalizeDaysType(row.daysType)
        );
        activityTemplate.put('sitetracker__Description__c', sanitizeString(row.description));
        activityTemplate.put('sitetracker__Enable_Scheduling__c', row.enableScheduling == true);
        activityTemplate.put('sitetracker__Optional_Activity__c', row.optionalActivity == true);
        activityTemplate.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD,
            String.isBlank(row.renderedLogic)
                ? null
                : normalizeRenderedLogicForAbs(row.renderedLogic)
        );
        activityTemplate.put('sitetracker__Order__c', rowOrder);
        activityTemplate.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_ST_MILESTONE_FIELD,
            row.isMilestone == true
        );
        activityTemplate.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_WBS_FIELD,
            normalizeAbsReferenceWbs(row.wbsCode)
        );
        activityTemplate.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PREDECESSOR_FIELD,
            row.enableScheduling == true && !String.isBlank(row.predecessor)
                ? normalizeAbsPredecessorValue(row.predecessor)
                : null
        );
        activityTemplate.put(
            AbsTemplateConverterConfig.ACTIVITY_TEMPLATE_PROJECT_TEMPLATE_FIELD,
            projectTemplateId
        );

        if (row.enableScheduling == true && !String.isBlank(row.duration)) {
            activityTemplate.put('sitetracker__Duration__c', Decimal.valueOf(row.duration.trim()));
        }

        return activityTemplate;
    }

    private static AbsProjectTemplateCreatorTypes.CreateRequest normalizeRequest(
        AbsProjectTemplateCreatorTypes.CreateRequest request
    ) {
        AbsProjectTemplateCreatorTypes.CreateRequest normalizedRequest =
            new AbsProjectTemplateCreatorTypes.CreateRequest();
        normalizedRequest.templateName = request == null ? null : request.templateName;

        List<AbsProjectTemplateCreatorTypes.ActivityRow> sourceRows =
            request == null || request.activityRows == null
                ? new List<AbsProjectTemplateCreatorTypes.ActivityRow>()
                : request.activityRows;
        Integer rowOrder = 0;
        for (AbsProjectTemplateCreatorTypes.ActivityRow sourceRow : sourceRows) {
            rowOrder++;
            AbsProjectTemplateCreatorTypes.ActivityRow targetRow =
                new AbsProjectTemplateCreatorTypes.ActivityRow();
            targetRow.rowOrder = sourceRow == null || sourceRow.rowOrder == null
                ? rowOrder
                : sourceRow.rowOrder;
            targetRow.wbsCode = sourceRow == null ? null : trimToNull(sourceRow.wbsCode);
            targetRow.name = sourceRow == null ? null : trimToNull(sourceRow.name);
            targetRow.section = sourceRow == null ? null : trimToNull(sourceRow.section);
            targetRow.owner = sourceRow == null ? null : trimToNull(sourceRow.owner);
            targetRow.activityOwnerField = sourceRow == null
                ? null
                : trimToNull(sourceRow.activityOwnerField);
            targetRow.enableScheduling = sourceRow != null && sourceRow.enableScheduling == true;
            targetRow.isMilestone = sourceRow != null && sourceRow.isMilestone == true;
            targetRow.activityType = normalizeActivityType(
                sourceRow == null ? null : sourceRow.activityType
            );
            targetRow.daysType = sourceRow == null ? null : trimToNull(sourceRow.daysType);
            targetRow.duration = targetRow.enableScheduling
                ? (sourceRow == null ? null : trimToNull(sourceRow.duration))
                : null;
            targetRow.predecessor = targetRow.enableScheduling
                ? (sourceRow == null ? null : trimToNull(sourceRow.predecessor))
                : null;
            targetRow.optionalActivity = sourceRow != null && sourceRow.optionalActivity == true;
            targetRow.critical = sourceRow != null && sourceRow.critical == true;
            targetRow.description = sourceRow == null ? null : trimToNull(sourceRow.description);
            targetRow.renderedLogic = sourceRow == null
                ? null
                : trimToNull(sourceRow.renderedLogic);
            normalizedRequest.activityRows.add(targetRow);
        }

        return normalizedRequest;
    }

    private static void ensureNotCanceled(ExecutionCallbacks callbacks) {
        if (callbacks != null && callbacks.isCancelRequested() == true) {
            throw new CanceledException('Deployment canceled.');
        }
    }

    private static Boolean shouldCheckForCancellation(Integer preparedCount, Integer totalCount) {
        if (preparedCount == null || totalCount == null) {
            return false;
        }
        return preparedCount == 1 ||
            preparedCount == totalCount ||
            Math.mod(preparedCount, 10) == 0;
    }

    private static void addIssue(
        AbsProjectTemplateCreatorTypes.ValidationResult result,
        String code,
        String message,
        String detail,
        Integer rowNumber,
        String fieldName
    ) {
        AbsProjectTemplateCreatorTypes.ValidationIssue issue =
            new AbsProjectTemplateCreatorTypes.ValidationIssue();
        issue.severity = 'error';
        issue.code = code;
        issue.message = message;
        issue.detail = detail;
        issue.rowNumber = rowNumber;
        issue.fieldName = fieldName;
        result.issues.add(issue);
    }

    private static String buildValidationSummary(
        List<AbsProjectTemplateCreatorTypes.ValidationIssue> issues
    ) {
        if (issues == null || issues.isEmpty()) {
            return 'Validation failed.';
        }

        List<String> summaryLines = new List<String>();
        Integer count = Math.min(issues.size(), 3);
        for (Integer index = 0; index < count; index++) {
            summaryLines.add(issues[index].message);
        }
        if (issues.size() > count) {
            summaryLines.add('+' + (issues.size() - count) + ' more issue(s)');
        }
        return String.join(summaryLines, ' | ');
    }

    private static Boolean isNonNegativeDecimal(String rawValue) {
        try {
            Decimal parsed = Decimal.valueOf(rawValue.trim());
            return parsed >= 0;
        } catch (Exception ex) {
            return false;
        }
    }

    private static String normalizeDaysType(String rawValue) {
        String normalized = String.isBlank(rawValue) ? 'Business' : rawValue.trim();
        if ('business'.equalsIgnoreCase(normalized)) {
            return 'Business';
        }
        if ('calendar'.equalsIgnoreCase(normalized)) {
            return 'Calendar';
        }
        return normalized;
    }

    private static String normalizeActivityType(String rawValue) {
        String normalized = String.isBlank(rawValue) ? 'Activity' : rawValue.trim();
        for (String allowedValue : ALLOWED_ACTIVITY_TYPES) {
            if (allowedValue.equalsIgnoreCase(normalized)) {
                return allowedValue;
            }
        }
        return normalized;
    }

    private static String sanitizeString(String rawValue) {
        return String.isBlank(rawValue) ? null : rawValue.trim();
    }

    private static String trimToNull(String rawValue) {
        return String.isBlank(rawValue) ? null : rawValue.trim();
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
    private static String normalizeAbsPredecessorValue(String predecessorValue) {
        String raw = predecessorValue == null ? '' : predecessorValue.trim();
        if (String.isBlank(raw)) {
            return '';
        }
        if (!Pattern.matches(AbsTemplateConverterConfig.ABS_PREDECESSOR_REGEX, raw)) {
            throw new CreatorException(
                'Enter an ABS predecessor value such as 1.0FS, 1.1SS, or 2.0FF-3. Separate multiple predecessors with commas, for example 5.0FS, 6.0SS.'
            );
        }

        List<String> tokens = new List<String>();
        for (String part : raw.split(',')) {
            String token = part == null ? '' : part.trim().toUpperCase();
            if (String.isBlank(token)) {
                continue;
            }
            Matcher matcher = ABS_PREDECESSOR_TOKEN_PATTERN.matcher(token);
            if (!matcher.matches()) {
                throw new CreatorException(
                    'Enter an ABS predecessor value such as 1.0FS, 1.1SS, or 2.0FF-3. Separate multiple predecessors with commas, for example 5.0FS, 6.0SS.'
                );
            }

            tokens.add(
                formatAbsPredecessorToken(
                    matcher.group(1),
                    matcher.group(2),
                    matcher.group(3)
                )
            );
        }
        return finalizeAbsPredecessors(tokens);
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

    @TestVisible
    private static String stripObjectReference(String rawValue) {
        String normalized = rawValue == null ? '' : rawValue.trim();
        Integer lastDot = normalized.lastIndexOf('.');
        return lastDot < 0 ? normalized : normalized.substring(lastDot + 1);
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

    @TestVisible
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

    private static Boolean isCompatibleOwnerField(ProjectFieldMetadata metadata) {
        if (metadata == null) {
            return false;
        }
        return isCustomProjectFieldApiName(metadata.apiName) &&
            'reference'.equalsIgnoreCase(metadata.dataType) &&
            containsIgnoreCase(metadata.referenceTo, 'User');
    }

    private static Boolean isCustomProjectFieldApiName(String apiName) {
        return !String.isBlank(apiName) && apiName.trim().toLowerCase().endsWith('__c');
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

    private static String buildProjectFieldLookupKey(String rawValue) {
        String normalized = rawValue == null ? '' : rawValue.trim();
        if (normalized.contains('.')) {
            normalized = stripObjectReference(normalized);
        }
        normalized = normalizeProjectFieldApiName(normalized);
        return String.isBlank(normalized) ? '' : normalized.toLowerCase();
    }

    private static String formatAbsPredecessorToken(
        String wbsToken,
        String dependencyType,
        String lagValue
    ) {
        return normalizeAbsReferenceWbs(wbsToken) +
            dependencyType +
            normalizeAbsLagSuffix(lagValue);
    }

    private static String normalizeAbsLagSuffix(String lagValue) {
        String normalized = lagValue == null ? '' : lagValue.trim();
        if (String.isBlank(normalized) || Pattern.matches('^[+-]?0+$', normalized)) {
            return '';
        }
        return normalized;
    }

    private static String finalizeAbsPredecessors(List<String> tokens) {
        if (tokens.size() > AbsTemplateConverterConfig.MAX_PREDECESSOR_COUNT) {
            throw new CreatorException(
                'ABS supports at most ' +
                    AbsTemplateConverterConfig.MAX_PREDECESSOR_COUNT +
                    ' predecessors on one activity.'
            );
        }

        String formatted = String.join(tokens, ', ');
        if (formatted.length() > AbsTemplateConverterConfig.MAX_PREDECESSOR_FIELD_LENGTH) {
            throw new CreatorException(
                'The predecessor value is longer than ' +
                    AbsTemplateConverterConfig.MAX_PREDECESSOR_FIELD_LENGTH +
                    ' characters, which ABS cannot store.'
            );
        }
        return formatted;
    }

    private Map<String, String> collectRestoreErrors(Id projectTemplateId) {
        Map<String, String> restoreErrors = new Map<String, String>();

        try {
            restoreErrors = repo.restoreVersionReturnErrors(projectTemplateId);
        } catch (Exception ex) {
            restoreErrors.put('Restore Active Version', ex.getMessage());
        }

        if (restoreErrors == null) {
            restoreErrors = new Map<String, String>();
        }
        return restoreErrors;
    }

    private static String buildRestoreWarningLogMessage(String errorKey, String errorValue) {
        String normalizedKey = String.isBlank(errorKey) ? '' : errorKey.trim();
        String normalizedValue = String.isBlank(errorValue) ? '' : errorValue.trim();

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

    private static Set<String> extractDottedReferences(String expression) {
        Set<String> out = new Set<String>();
        if (String.isBlank(expression)) {
            return out;
        }

        Pattern pattern = Pattern.compile(
            '([A-Za-z][A-Za-z0-9_]*(?:\\.[A-Za-z][A-Za-z0-9_]*)+)'
        );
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
            String currentCharacter = normalized.substring(index, index + 1);
            String previousCharacter = index == 0
                ? ''
                : normalized.substring(index - 1, index);
            if (index > 0 &&
                Pattern.matches('[A-Z]', currentCharacter) &&
                Pattern.matches('[a-z0-9]', previousCharacter)) {
                label += ' ';
            }
            label += currentCharacter;
        }

        return capitalizeWords(label.trim());
    }

    private static String capitalize(String value) {
        if (String.isBlank(value)) {
            return value;
        }
        return value.substring(0, 1).toUpperCase() +
            (value.length() > 1 ? value.substring(1) : '');
    }

    private static String capitalizeWords(String value) {
        if (String.isBlank(value)) {
            return value;
        }

        List<String> words = new List<String>();
        for (String token : value.split('\\s+')) {
            words.add(capitalize(token.toLowerCase()));
        }
        return String.join(words, ' ');
    }
}
public class AbsTemplateConverterTypes {
    public class TemplateOption {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Datetime lastModifiedDate;
        @AuraEnabled public String lastModifiedByName;
        @AuraEnabled public Boolean absEnabled;
        @AuraEnabled public String defaultTargetName;
        @AuraEnabled public Integer activityTemplateCount;
    }

    public class ActivityDraft {
        @AuraEnabled public Id activityId;
        @AuraEnabled public Boolean applyWbs;
        @AuraEnabled public String wbsCode;
        @AuraEnabled public Boolean applyPredecessor;
        @AuraEnabled public String predecessorValue;
        @AuraEnabled public Boolean applyRenderedLogic;
        @AuraEnabled public String renderedLogic;
    }

    public class RemediationDraft {
        @AuraEnabled public List<ActivityDraft> activityDrafts = new List<ActivityDraft>();
    }

    public class IssueRemediation {
        @AuraEnabled public String fixKind;
        @AuraEnabled public Boolean hasStagedValue;
        @AuraEnabled public String currentValue;
        @AuraEnabled public String stagedValue;
        @AuraEnabled public String recommendedValue;
        @AuraEnabled public String reference;
        @AuraEnabled public String recommendedFieldApiName;
        @AuraEnabled public String recommendedFieldLabel;
        @AuraEnabled public String recommendedFieldType;
        @AuraEnabled public String rewrittenRenderedLogic;
        @AuraEnabled public Boolean projectFieldExists;
        @AuraEnabled public Boolean projectFieldCompatible;
        @AuraEnabled public String actualFieldType;
        @AuraEnabled public List<String> supportedFieldTypes = new List<String>();
        @AuraEnabled public String guidanceMessage;
        @AuraEnabled public List<String> manualSteps = new List<String>();
    }

    public class PreflightIssue {
        @AuraEnabled public String severity;
        @AuraEnabled public String code;
        @AuraEnabled public String message;
        @AuraEnabled public String detail;
        @AuraEnabled public String stepKey;
        @AuraEnabled public Id recordId;
        @AuraEnabled public String recordName;
        @AuraEnabled public String fieldApiName;
        @AuraEnabled public IssueRemediation remediation;
    }

    public class LogEntry {
        @AuraEnabled public Datetime timestamp;
        @AuraEnabled public String level;
        @AuraEnabled public String stepKey;
        @AuraEnabled public String message;
    }

    public class StepResult {
        @AuraEnabled public String key;
        @AuraEnabled public String label;
        @AuraEnabled public String status;
        @AuraEnabled public Integer mappedFieldCount;
        @AuraEnabled public Integer transformRuleCount;
        @AuraEnabled public Integer recordsRead;
        @AuraEnabled public Integer recordsInserted;
        @AuraEnabled public List<PreflightIssue> issues = new List<PreflightIssue>();
        @AuraEnabled public List<LogEntry> logs = new List<LogEntry>();
        @AuraEnabled public List<String> mappingNotes = new List<String>();
    }

    public class PreflightResult {
        @AuraEnabled public Boolean canRun;
        @AuraEnabled public Id sourceTemplateId;
        @AuraEnabled public String sourceTemplateName;
        @AuraEnabled public String targetName;
        @AuraEnabled public Integer activityTemplateCount = 0;
        @AuraEnabled public Boolean isLargeTemplateMode = false;
        @AuraEnabled public Integer maxSupportedActivityTemplateCount = 0;
        @AuraEnabled public Integer largeTemplateThreshold = 0;
        @AuraEnabled public Integer issuePageSize = 0;
        @AuraEnabled public List<PreflightIssue> blockers = new List<PreflightIssue>();
        @AuraEnabled public List<PreflightIssue> warnings = new List<PreflightIssue>();
        @AuraEnabled public List<StepResult> steps = new List<StepResult>();
    }

    public class ActivityPreviewColumn {
        @AuraEnabled public String key;
        @AuraEnabled public String label;
        @AuraEnabled public String apiName;
    }

    public class ActivityPreviewCell {
        @AuraEnabled public String key;
        @AuraEnabled public String apiName;
        @AuraEnabled public String originalValue;
        @AuraEnabled public String effectiveValue;
        @AuraEnabled public Boolean changed;
    }

    public class ActivityPreviewRow {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String recordName;
        @AuraEnabled public List<ActivityPreviewCell> cells = new List<ActivityPreviewCell>();
    }

    public class ActivityPreviewResult {
        @AuraEnabled public Integer totalRowCount = 0;
        @AuraEnabled public Integer returnedRowCount = 0;
        @AuraEnabled public Integer pageNumber = 1;
        @AuraEnabled public Integer pageSize = 0;
        @AuraEnabled public Boolean isLargeTemplateMode = false;
        @AuraEnabled public Boolean truncated = false;
        @AuraEnabled public String summaryMessage;
        @AuraEnabled public List<ActivityPreviewColumn> columns = new List<ActivityPreviewColumn>();
        @AuraEnabled public List<ActivityPreviewRow> rows = new List<ActivityPreviewRow>();
    }

    public class TargetTemplateStatus {
        @AuraEnabled public String targetName;
        @AuraEnabled public Integer matchingTemplateCount;
        @AuraEnabled public Id latestTemplateId;
        @AuraEnabled public Integer latestActivityTemplateCount;
        @AuraEnabled public Boolean latestTemplateAbsEnabled;
    }

    public class ConversionRunResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public Boolean hasWarnings = false;
        @AuraEnabled public String message;
        @AuraEnabled public Id sourceTemplateId;
        @AuraEnabled public String sourceTemplateName;
        @AuraEnabled public String targetName;
        @AuraEnabled public Id createdProjectTemplateId;
        @AuraEnabled public PreflightResult preflight;
        @AuraEnabled public List<StepResult> steps = new List<StepResult>();
        @AuraEnabled public List<LogEntry> logs = new List<LogEntry>();
    }

    public class TemplateFinalizeResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public Boolean hasWarnings = false;
        @AuraEnabled public String message;
        @AuraEnabled public Id templateId;
        @AuraEnabled public Integer activeVersionCount = 0;
    }

    public class ConversionJobStatus {
        @AuraEnabled public Id jobId;
        @AuraEnabled public String status;
        @AuraEnabled public Integer numberOfErrors;
        @AuraEnabled public String extendedStatus;
        @AuraEnabled public Datetime completedDate;
    }
}
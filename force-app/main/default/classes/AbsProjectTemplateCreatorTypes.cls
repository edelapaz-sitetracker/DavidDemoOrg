public class AbsProjectTemplateCreatorTypes {
    public class ActivityRow {
        @AuraEnabled public Integer rowOrder;
        @AuraEnabled public String wbsCode;
        @AuraEnabled public String name;
        @AuraEnabled public String section;
        @AuraEnabled public String owner;
        @AuraEnabled public String activityOwnerField;
        @AuraEnabled public String activityType;
        @AuraEnabled public Boolean enableScheduling;
        @AuraEnabled public String daysType;
        @AuraEnabled public String duration;
        @AuraEnabled public String predecessor;
        @AuraEnabled public Boolean isMilestone;
        @AuraEnabled public Boolean optionalActivity;
        @AuraEnabled public Boolean critical;
        @AuraEnabled public String description;
        @AuraEnabled public String renderedLogic;
    }

    public class CreateRequest {
        @AuraEnabled public String templateName;
        @AuraEnabled public List<ActivityRow> activityRows = new List<ActivityRow>();
    }

    public class ProjectUserLookupFieldOption {
        @AuraEnabled public String label;
        @AuraEnabled public String apiName;
    }

    public class ValidationIssue {
        @AuraEnabled public String severity;
        @AuraEnabled public String code;
        @AuraEnabled public String message;
        @AuraEnabled public String detail;
        @AuraEnabled public Integer rowNumber;
        @AuraEnabled public String fieldName;
    }

    public class ValidationResult {
        @AuraEnabled public Boolean canDeploy = false;
        @AuraEnabled public Integer rowCount = 0;
        @AuraEnabled public List<ValidationIssue> issues = new List<ValidationIssue>();
    }

    public class StartResult {
        @AuraEnabled public Id jobRecordId;
        @AuraEnabled public Id asyncApexJobId;
        @AuraEnabled public String status;
    }

    public class JobStatus {
        @AuraEnabled public Id jobRecordId;
        @AuraEnabled public Id asyncApexJobId;
        @AuraEnabled public String status;
        @AuraEnabled public Integer progressPercent = 0;
        @AuraEnabled public Boolean cancelRequested = false;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public Id createdTemplateId;
        @AuraEnabled public String createdTemplateUrl;
        @AuraEnabled public Datetime completedDate;
        @AuraEnabled public String templateName;
        @AuraEnabled public List<String> logLines = new List<String>();
    }

    public class TemplateFinalizeResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public Boolean hasWarnings = false;
        @AuraEnabled public String message;
        @AuraEnabled public Id templateId;
        @AuraEnabled public Integer activeVersionCount = 0;
    }

    public class ScoutFileRequest {
        @AuraEnabled public String name;
        @AuraEnabled public String contentType;
        @AuraEnabled public Integer sizeBytes;
        @AuraEnabled public String base64Data;
    }

    public class ScoutUploadedFile {
        @AuraEnabled public String filename;
        @AuraEnabled public String contentType;
        @AuraEnabled public Integer fileSize;
        @AuraEnabled public String url;
        @AuraEnabled public String tempKey;
        @AuraEnabled public String jobId;
        @AuraEnabled public String expiresAt;
    }

    public class ScoutResponse {
        @AuraEnabled public String text;
        @AuraEnabled public String conversationId;
        @AuraEnabled public String traceId;
        @AuraEnabled public List<ScoutUploadedFile> attachments = new List<ScoutUploadedFile>();
    }
}
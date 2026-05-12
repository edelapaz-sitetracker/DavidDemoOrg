public class AbsFileMigratorTypes {
    public class JobStats {
        @AuraEnabled public Decimal discovered = 0;
        @AuraEnabled public Decimal completed = 0;
        @AuraEnabled public Decimal ok = 0;
        @AuraEnabled public Decimal fail = 0;
        @AuraEnabled public Decimal skipped = 0;
        @AuraEnabled public Decimal bytesOk = 0;
        @AuraEnabled public String lastFile;
        @AuraEnabled public String lastMsg;
    }

    public class CheckpointItem {
        @AuraEnabled public String fingerprint;
        @AuraEnabled public String fileName;
        @AuraEnabled public String relativePath;
        @AuraEnabled public Decimal sizeBytes;
        @AuraEnabled public Decimal lastModified;
        @AuraEnabled public String status;
        @AuraEnabled public String contentVersionId;
        @AuraEnabled public String contentDocumentId;
        @AuraEnabled public String linkedEntityId;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public String resultJson;
    }

    public class SaveCheckpointRequest {
        @AuraEnabled public Id jobId;
        @AuraEnabled public String folderName;
        @AuraEnabled public String status;
        @AuraEnabled public String settingsJson;
        @AuraEnabled public String checkpointJson;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public JobStats stats;
        @AuraEnabled public List<CheckpointItem> items = new List<CheckpointItem>();
    }

    public class SaveCheckpointResult {
        @AuraEnabled public Id jobId;
        @AuraEnabled public String status;
        @AuraEnabled public Integer itemCount = 0;
        @AuraEnabled public List<String> errors = new List<String>();
    }

    public class ResolveTargetsRequest {
        @AuraEnabled public String matchBy;
        @AuraEnabled public String objectApiName;
        @AuraEnabled public String fieldApiName;
        @AuraEnabled public List<String> values = new List<String>();
    }

    public class ResolveTargetsResult {
        @AuraEnabled public Map<String, String> resolvedIds = new Map<String, String>();
        @AuraEnabled public List<String> warnings = new List<String>();
    }
}
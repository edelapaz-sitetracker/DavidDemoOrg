public inherited sharing class AbsFileMigratorService {
    private static final Integer MAX_RESOLVE_VALUES = 1000;
    private static final Integer MAX_TEXT_255 = 255;
    private static final Set<String> VALID_ID_PREFIXES = new Set<String>{
        '001',
        '003',
        '005',
        '006',
        '00G',
        '00Q',
        '500',
        '701',
        '069'
    };

    public class FileMigratorException extends Exception {
    }

    public AbsFileMigratorTypes.SaveCheckpointResult saveCheckpoint(
        AbsFileMigratorTypes.SaveCheckpointRequest request
    ) {
        if (request == null) {
            request = new AbsFileMigratorTypes.SaveCheckpointRequest();
        }

        Abs_File_Migrator_Job__c job = buildJob(request);
        upsert job;

        List<Abs_File_Migrator_Item__c> itemRows = buildItems(job.Id, request.items);
        List<Database.UpsertResult> itemResults = new List<Database.UpsertResult>();
        if (!itemRows.isEmpty()) {
            itemResults = Database.upsert(
                itemRows,
                Abs_File_Migrator_Item__c.JobFingerprint__c,
                false
            );
        }

        AbsFileMigratorTypes.SaveCheckpointResult result =
            new AbsFileMigratorTypes.SaveCheckpointResult();
        result.jobId = job.Id;
        result.status = job.Status__c;
        result.itemCount = itemRows.size();
        for (Database.UpsertResult rowResult : itemResults) {
            if (rowResult.isSuccess()) {
                continue;
            }
            for (Database.Error error : rowResult.getErrors()) {
                result.errors.add(error.getMessage());
            }
        }
        return result;
    }

    public AbsFileMigratorTypes.ResolveTargetsResult resolveTargets(
        AbsFileMigratorTypes.ResolveTargetsRequest request
    ) {
        if (request == null) {
            request = new AbsFileMigratorTypes.ResolveTargetsRequest();
        }

        AbsFileMigratorTypes.ResolveTargetsResult result =
            new AbsFileMigratorTypes.ResolveTargetsResult();
        List<String> values = normalizeValues(request.values);
        if (values.isEmpty()) {
            return result;
        }

        String matchBy = String.isBlank(request.matchBy)
            ? 'Record Id'
            : request.matchBy.trim();
        if (matchBy == 'Record Id') {
            for (String value : values) {
                if (looksLikeSalesforceId(value)) {
                    result.resolvedIds.put(value, value);
                } else {
                    result.warnings.add('Invalid Salesforce Id: ' + value);
                }
            }
            return result;
        }

        String objectApiName = normalizeRequired(
            request.objectApiName,
            'Target Object API Name is required.'
        );
        Schema.DescribeSObjectResult objectDescribe = describeObject(objectApiName);
        if (!objectDescribe.isQueryable()) {
            throw new FileMigratorException(
                'Target object is not queryable: ' + objectDescribe.getName()
            );
        }

        String requestedField = matchBy == 'Record Name'
            ? 'Name'
            : normalizeRequired(
                  request.fieldApiName,
                  'Unique Identifier Field API Name is required.'
              );
        Schema.DescribeFieldResult fieldDescribe = describeField(
            objectDescribe,
            requestedField
        );
        if (!fieldDescribe.isAccessible()) {
            throw new FileMigratorException(
                'Field is not accessible: ' + fieldDescribe.getName()
            );
        }

        Set<String> valueSet = new Set<String>(values);
        Map<String, Object> binds = new Map<String, Object>{ 'values' => valueSet };
        String query =
            'SELECT Id, ' +
            fieldDescribe.getName() +
            ' FROM ' +
            objectDescribe.getName() +
            ' WHERE ' +
            fieldDescribe.getName() +
            ' IN :values LIMIT 50000';

        for (
            SObject row : Database.queryWithBinds(
                query,
                binds,
                AccessLevel.USER_MODE
            )
        ) {
            String key = String.valueOf(row.get(fieldDescribe.getName()));
            if (String.isBlank(key) || result.resolvedIds.containsKey(key)) {
                if (!String.isBlank(key)) {
                    result.warnings.add('Duplicate match ignored: ' + key);
                }
                continue;
            }
            result.resolvedIds.put(key, String.valueOf(row.get('Id')));
        }

        for (String value : values) {
            if (!result.resolvedIds.containsKey(value)) {
                result.warnings.add('No match found: ' + value);
            }
        }
        return result;
    }

    private static Abs_File_Migrator_Job__c buildJob(
        AbsFileMigratorTypes.SaveCheckpointRequest request
    ) {
        Abs_File_Migrator_Job__c job = request.jobId == null
            ? new Abs_File_Migrator_Job__c()
            : new Abs_File_Migrator_Job__c(Id = request.jobId);
        job.Status__c = firstNonBlank(request.status, 'Running');
        job.FolderName__c = left(request.folderName, MAX_TEXT_255);
        job.SettingsJson__c = request.settingsJson;
        job.LastCheckpointJson__c = request.checkpointJson;
        job.ErrorMessage__c = request.errorMessage;
        job.LastCheckpointAt__c = System.now();
        if (job.Status__c == 'Running' && request.jobId == null) {
            job.StartedAt__c = System.now();
        }
        if (job.Status__c == 'Completed' || job.Status__c == 'Failed') {
            job.CompletedAt__c = System.now();
        }

        AbsFileMigratorTypes.JobStats stats = request.stats;
        if (stats != null) {
            job.DiscoveredCount__c = stats.discovered;
            job.CompletedCount__c = stats.completed;
            job.SuccessCount__c = stats.ok;
            job.FailedCount__c = stats.fail;
            job.SkippedCount__c = stats.skipped;
            job.UploadedBytes__c = stats.bytesOk;
        }
        return job;
    }

    private static List<Abs_File_Migrator_Item__c> buildItems(
        Id jobId,
        List<AbsFileMigratorTypes.CheckpointItem> items
    ) {
        List<Abs_File_Migrator_Item__c> rows =
            new List<Abs_File_Migrator_Item__c>();
        if (jobId == null || items == null || items.isEmpty()) {
            return rows;
        }

        for (AbsFileMigratorTypes.CheckpointItem item : items) {
            if (item == null || String.isBlank(item.fingerprint)) {
                continue;
            }
            Abs_File_Migrator_Item__c row = new Abs_File_Migrator_Item__c();
            row.Job__c = jobId;
            row.JobFingerprint__c = hashJobFingerprint(jobId, item.fingerprint);
            row.Fingerprint__c = left(item.fingerprint, MAX_TEXT_255);
            row.FileName__c = left(item.fileName, MAX_TEXT_255);
            row.RelativePath__c = item.relativePath;
            row.SizeBytes__c = item.sizeBytes;
            row.LastModified__c = item.lastModified;
            row.Status__c = left(firstNonBlank(item.status, 'Pending'), 40);
            row.ContentVersionId__c = left(item.contentVersionId, 18);
            row.ContentDocumentId__c = left(item.contentDocumentId, 18);
            row.LinkedEntityId__c = left(item.linkedEntityId, 18);
            row.ErrorMessage__c = item.errorMessage;
            row.ResultJson__c = item.resultJson;
            if (row.Status__c == 'Uploading' || row.Status__c == 'Pending') {
                row.StartedAt__c = System.now();
            }
            if (
                row.Status__c == 'Uploaded' ||
                row.Status__c == 'Failed' ||
                row.Status__c == 'Skipped'
            ) {
                row.CompletedAt__c = System.now();
            }
            rows.add(row);
        }
        return rows;
    }

    private static List<String> normalizeValues(List<String> rawValues) {
        List<String> values = new List<String>();
        Set<String> seen = new Set<String>();
        if (rawValues == null) {
            return values;
        }
        for (String rawValue : rawValues) {
            String value = String.isBlank(rawValue) ? '' : rawValue.trim();
            if (String.isBlank(value) || seen.contains(value)) {
                continue;
            }
            values.add(value);
            seen.add(value);
            if (values.size() >= MAX_RESOLVE_VALUES) {
                break;
            }
        }
        return values;
    }

    private static Schema.DescribeSObjectResult describeObject(String objectApiName) {
        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();
        Schema.SObjectType objectType = globalDescribe.get(objectApiName);
        if (objectType == null) {
            for (String key : globalDescribe.keySet()) {
                if (key.equalsIgnoreCase(objectApiName)) {
                    objectType = globalDescribe.get(key);
                    break;
                }
            }
        }
        if (objectType == null) {
            throw new FileMigratorException('Object not found: ' + objectApiName);
        }
        return objectType.getDescribe();
    }

    private static Schema.DescribeFieldResult describeField(
        Schema.DescribeSObjectResult objectDescribe,
        String fieldApiName
    ) {
        Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();
        Schema.SObjectField field = fields.get(fieldApiName);
        if (field == null) {
            for (String key : fields.keySet()) {
                if (key.equalsIgnoreCase(fieldApiName)) {
                    field = fields.get(key);
                    break;
                }
            }
        }
        if (field == null) {
            throw new FileMigratorException(
                'Field not found: ' + objectDescribe.getName() + '.' + fieldApiName
            );
        }
        return field.getDescribe();
    }

    private static String normalizeRequired(String value, String message) {
        if (String.isBlank(value)) {
            throw new FileMigratorException(message);
        }
        return value.trim();
    }

    private static Boolean looksLikeSalesforceId(String value) {
        if (String.isBlank(value)) {
            return false;
        }
        String trimmed = value.trim();
        if (trimmed.length() != 15 && trimmed.length() != 18) {
            return false;
        }
        if (!Pattern.matches('[A-Za-z0-9]+', trimmed)) {
            return false;
        }
        if (VALID_ID_PREFIXES.contains(trimmed.substring(0, 3))) {
            return true;
        }
        return trimmed.endsWith('__c') == false;
    }

    private static String hashJobFingerprint(Id jobId, String fingerprint) {
        Blob digest = Crypto.generateDigest(
            'SHA-256',
            Blob.valueOf(String.valueOf(jobId) + ':' + String.valueOf(fingerprint))
        );
        return EncodingUtil.convertToHex(digest);
    }

    private static String firstNonBlank(String leftValue, String fallback) {
        return String.isBlank(leftValue) ? fallback : leftValue.trim();
    }

    private static String left(String value, Integer length) {
        if (String.isBlank(value)) {
            return null;
        }
        String normalized = value.trim();
        return normalized.length() <= length
            ? normalized
            : normalized.substring(0, length);
    }
}
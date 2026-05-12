public with sharing class SalesforceReadOnlyTools {
    private static final Integer METADATA_SEARCH_MAX_OBJECT_CANDIDATES = 20;
    private static final Integer METADATA_SEARCH_MAX_FIELD_OBJECTS = 6;
    private static final Integer METADATA_SEARCH_LABEL_SCAN_LIMIT = 120;
    private static final Integer METADATA_SEARCH_CPU_STOP_MS = 8500;
    private static final Set<String> METADATA_SEARCH_STOP_WORDS = new Set<String>{
        'about',
        'after',
        'and',
        'appears',
        'before',
        'complete',
        'for',
        'from',
        'into',
        'look',
        'not',
        'record',
        'records',
        'related',
        'salesforce',
        'status',
        'that',
        'the',
        'this',
        'troubleshoot',
        'with'
    };
    private static final List<String> SITETRACKER_CONTEXT_OBJECTS = new List<String>{
        'sitetracker__Project__c',
        'sitetracker__Activity__c',
        'sitetracker__Site__c',
        'sitetracker__Job__c',
        'sitetracker__Milestone__c'
    };

    public static ToolResult execute(String callId, String toolName, Map<String, Object> args) {
        if (toolName == 'salesforce_soql_query') {
            return ToolResult.ok(callId, toolName, runSoql(getRequiredString(args, 'query')));
        }
        if (toolName == 'salesforce_describe_object') {
            return ToolResult.ok(callId, toolName, describeObject(getRequiredString(args, 'objectApiName')));
        }
        if (toolName == 'salesforce_record_lookup') {
            return ToolResult.ok(callId, toolName, recordLookup(
                getRequiredString(args, 'objectApiName'),
                getRequiredString(args, 'recordId'),
                getStringList(args.get('fields'))
            ));
        }
        if (toolName == 'salesforce_permission_inspect') {
            return ToolResult.ok(callId, toolName, inspectPermissions(
                getRequiredString(args, 'objectApiName'),
                getStringList(args.get('fields'))
            ));
        }
        if (toolName == 'salesforce_debug_log_lookup') {
            return ToolResult.ok(callId, toolName, debugLogLookup(args));
        }
        if (toolName == 'salesforce_metadata_search') {
            return ToolResult.ok(callId, toolName, metadataSearch(
                getRequiredString(args, 'searchTerm'),
                getInteger(args.get('limitSize'), 25)
            ));
        }
        return ToolResult.error(callId, toolName, 'Unknown read-only tool: ' + toolName);
    }

    private static Map<String, Object> runSoql(String query) {
        String normalized = query == null ? '' : query.trim();
        String lower = normalized.toLowerCase();
        if (!lower.startsWith('select ')) {
            throw new AgentToolException('Only SOQL SELECT queries are allowed.');
        }
        if (normalized.contains(';')) {
            throw new AgentToolException('SOQL query must not contain semicolons.');
        }
        if (!Pattern.compile('(?i)\\blimit\\s+\\d+').matcher(normalized).find()) {
            normalized += ' LIMIT 20';
        }

        List<SObject> records = Database.query(normalized);
        SObjectAccessDecision readable = Security.stripInaccessible(AccessType.READABLE, records);
        List<Object> rows = new List<Object>();
        for (SObject record : readable.getRecords()) {
            rows.add(record.getPopulatedFieldsAsMap());
        }
        return new Map<String, Object>{
            'query' => normalized,
            'rowCount' => rows.size(),
            'rows' => rows
        };
    }

    private static Map<String, Object> describeObject(String objectApiName) {
        Schema.DescribeSObjectResult describe = requireObject(objectApiName).getDescribe();
        Map<String, Schema.SObjectField> fieldsByName = describe.fields.getMap();
        List<Object> fields = new List<Object>();
        for (String fieldName : fieldsByName.keySet()) {
            Schema.DescribeFieldResult fieldDescribe = fieldsByName.get(fieldName).getDescribe();
            fields.add(new Map<String, Object>{
                'apiName' => fieldDescribe.getName(),
                'label' => fieldDescribe.getLabel(),
                'type' => String.valueOf(fieldDescribe.getType()),
                'accessible' => fieldDescribe.isAccessible(),
                'createable' => fieldDescribe.isCreateable(),
                'updateable' => fieldDescribe.isUpdateable(),
                'nillable' => fieldDescribe.isNillable()
            });
        }
        return new Map<String, Object>{
            'apiName' => describe.getName(),
            'label' => describe.getLabel(),
            'keyPrefix' => describe.getKeyPrefix(),
            'accessible' => describe.isAccessible(),
            'createable' => describe.isCreateable(),
            'updateable' => describe.isUpdateable(),
            'deletable' => describe.isDeletable(),
            'fields' => fields
        };
    }

    private static Map<String, Object> recordLookup(String objectApiName, String recordId, List<String> requestedFields) {
        Schema.SObjectType objectType = requireObject(objectApiName);
        Schema.DescribeSObjectResult describe = objectType.getDescribe();
        Map<String, Schema.SObjectField> fieldsByName = describe.fields.getMap();
        List<String> fields = new List<String>{ 'Id' };
        if (requestedFields == null || requestedFields.isEmpty()) {
            if (fieldsByName.containsKey('Name')) {
                fields.add('Name');
            }
        } else {
            for (String fieldName : requestedFields) {
                if (fieldsByName.containsKey(fieldName) && !fields.contains(fieldName)) {
                    fields.add(fieldName);
                }
            }
        }
        Id typedRecordId = (Id)recordId;
        String soql = 'SELECT ' + String.join(fields, ',') + ' FROM ' + describe.getName() + ' WHERE Id = :typedRecordId LIMIT 1';
        List<SObject> records = Database.query(soql);
        SObjectAccessDecision readable = Security.stripInaccessible(AccessType.READABLE, records);
        return new Map<String, Object>{
            'objectApiName' => describe.getName(),
            'recordId' => recordId,
            'record' => readable.getRecords().isEmpty() ? null : readable.getRecords()[0].getPopulatedFieldsAsMap()
        };
    }

    private static Map<String, Object> inspectPermissions(String objectApiName, List<String> requestedFields) {
        Schema.DescribeSObjectResult describe = requireObject(objectApiName).getDescribe();
        Map<String, Schema.SObjectField> fieldsByName = describe.fields.getMap();
        List<String> fieldsToInspect = requestedFields == null || requestedFields.isEmpty()
            ? new List<String>(fieldsByName.keySet())
            : requestedFields;
        List<Object> fieldPermissions = new List<Object>();
        for (String fieldName : fieldsToInspect) {
            if (!fieldsByName.containsKey(fieldName)) {
                continue;
            }
            Schema.DescribeFieldResult fieldDescribe = fieldsByName.get(fieldName).getDescribe();
            fieldPermissions.add(new Map<String, Object>{
                'fieldApiName' => fieldDescribe.getName(),
                'label' => fieldDescribe.getLabel(),
                'readable' => fieldDescribe.isAccessible(),
                'createable' => fieldDescribe.isCreateable(),
                'updateable' => fieldDescribe.isUpdateable()
            });
        }
        return new Map<String, Object>{
            'objectApiName' => describe.getName(),
            'readable' => describe.isAccessible(),
            'createable' => describe.isCreateable(),
            'updateable' => describe.isUpdateable(),
            'deletable' => describe.isDeletable(),
            'fields' => fieldPermissions
        };
    }

    private static Map<String, Object> debugLogLookup(Map<String, Object> args) {
        return new Map<String, Object>{
            'available' => false,
            'message' => 'Debug log lookup is registered as a read-only tool, but this in-org Apex slice does not query Tooling API logs yet. Add a Salesforce self-callout Named Credential before enabling ApexLog inspection.',
            'requestedUserId' => args == null ? null : args.get('userId')
        };
    }

    private static Map<String, Object> metadataSearch(String searchTerm, Integer limitSize) {
        String needle = searchTerm == null ? '' : searchTerm.trim().toLowerCase();
        Integer maxRows = Math.max(1, Math.min(limitSize == null ? 25 : limitSize, 100));
        if (String.isBlank(needle)) {
            return new Map<String, Object>{
                'searchTerm' => searchTerm,
                'matches' => new List<Object>(),
                'matchCount' => 0,
                'truncated' => false,
                'message' => 'Enter an object, field, or label search term.'
            };
        }

        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();
        List<String> searchTerms = tokenizeMetadataSearch(searchTerm);
        List<String> candidateObjectNames = findMetadataSearchCandidates(globalDescribe, needle, searchTerms);
        List<Object> matches = new List<Object>();
        Boolean truncated = candidateObjectNames.size() >= METADATA_SEARCH_MAX_OBJECT_CANDIDATES;
        Integer fieldObjectCount = 0;

        for (String objectName : candidateObjectNames) {
            if (matches.size() >= maxRows) {
                break;
            }
            if (cpuBudgetNearlySpent()) {
                truncated = true;
                break;
            }
            Schema.DescribeSObjectResult describe = globalDescribe.get(objectName).getDescribe();
            if (matchesMetadataSearch(describe.getName(), needle, searchTerms) || matchesMetadataSearch(describe.getLabel(), needle, searchTerms)) {
                matches.add(new Map<String, Object>{
                    'kind' => 'object',
                    'objectApiName' => describe.getName(),
                    'label' => describe.getLabel()
                });
            }
            if (matches.size() >= maxRows || fieldObjectCount >= METADATA_SEARCH_MAX_FIELD_OBJECTS) {
                continue;
            }
            fieldObjectCount++;
            Map<String, Schema.SObjectField> fieldsByName = describe.fields.getMap();
            for (String fieldName : fieldsByName.keySet()) {
                if (matches.size() >= maxRows) {
                    break;
                }
                if (cpuBudgetNearlySpent()) {
                    truncated = true;
                    break;
                }
                Schema.DescribeFieldResult fieldDescribe = fieldsByName.get(fieldName).getDescribe();
                if (matchesMetadataSearch(fieldDescribe.getName(), needle, searchTerms) || matchesMetadataSearch(fieldDescribe.getLabel(), needle, searchTerms)) {
                    matches.add(new Map<String, Object>{
                        'kind' => 'field',
                        'objectApiName' => describe.getName(),
                        'fieldApiName' => fieldDescribe.getName(),
                        'label' => fieldDescribe.getLabel()
                    });
                }
            }
        }
        return new Map<String, Object>{
            'searchTerm' => searchTerm,
            'matches' => matches,
            'matchCount' => matches.size(),
            'candidateObjectCount' => candidateObjectNames.size(),
            'termsUsed' => searchTerms,
            'truncated' => truncated,
            'message' => matches.isEmpty()
                ? 'No narrowed metadata matches were found. Ask for an object, record identifier, visible error, or business process name before scanning deeper.'
                : truncated
                ? 'Search was narrowed to protect Apex CPU. Use describe_object with a specific object API name for deeper field inspection.'
                : null
        };
    }

    private static List<String> findMetadataSearchCandidates(Map<String, Schema.SObjectType> globalDescribe, String needle, List<String> searchTerms) {
        List<String> exactMatches = new List<String>();
        List<String> prefixMatches = new List<String>();
        List<String> containsMatches = new List<String>();

        for (String objectName : globalDescribe.keySet()) {
            String objectLower = objectName == null ? '' : objectName.toLowerCase();
            if (objectLower == needle || searchTerms.contains(objectLower)) {
                exactMatches.add(objectName);
                continue;
            }
            if (startsWithAnyTerm(objectLower, searchTerms) || endsWithNamespaceTerm(objectLower, searchTerms)) {
                prefixMatches.add(objectName);
                continue;
            }
            if (matchesMetadataSearch(objectLower, needle, searchTerms)) {
                containsMatches.add(objectName);
            }
        }

        List<String> candidates = new List<String>();
        addCandidateNames(candidates, exactMatches);
        addCandidateNames(candidates, prefixMatches);
        addCandidateNames(candidates, containsMatches);
        addLabelCandidateNames(candidates, globalDescribe, needle, searchTerms);
        addSitetrackerContextCandidateNames(candidates, globalDescribe, searchTerms);
        return candidates;
    }

    private static void addCandidateNames(List<String> candidates, List<String> names) {
        names.sort();
        for (String name : names) {
            if (candidates.size() >= METADATA_SEARCH_MAX_OBJECT_CANDIDATES) {
                return;
            }
            if (!candidates.contains(name)) {
                candidates.add(name);
            }
        }
    }

    private static void addLabelCandidateNames(List<String> candidates, Map<String, Schema.SObjectType> globalDescribe, String needle, List<String> searchTerms) {
        if (candidates.size() >= METADATA_SEARCH_MAX_OBJECT_CANDIDATES || searchTerms.isEmpty()) {
            return;
        }

        Integer scanned = 0;
        List<String> objectNames = new List<String>(globalDescribe.keySet());
        objectNames.sort();
        for (String objectName : objectNames) {
            if (candidates.size() >= METADATA_SEARCH_MAX_OBJECT_CANDIDATES || scanned >= METADATA_SEARCH_LABEL_SCAN_LIMIT || cpuBudgetNearlySpent()) {
                return;
            }
            if (candidates.contains(objectName)) {
                continue;
            }
            scanned++;
            Schema.DescribeSObjectResult describe = globalDescribe.get(objectName).getDescribe();
            if (matchesMetadataSearch(describe.getLabel(), needle, searchTerms)) {
                candidates.add(objectName);
            }
        }
    }

    private static void addSitetrackerContextCandidateNames(List<String> candidates, Map<String, Schema.SObjectType> globalDescribe, List<String> searchTerms) {
        if (candidates.size() >= METADATA_SEARCH_MAX_OBJECT_CANDIDATES || !hasSitetrackerContextTerms(searchTerms)) {
            return;
        }
        for (String objectName : SITETRACKER_CONTEXT_OBJECTS) {
            if (candidates.size() >= METADATA_SEARCH_MAX_OBJECT_CANDIDATES) {
                return;
            }
            if (globalDescribe.containsKey(objectName) && !candidates.contains(objectName)) {
                candidates.add(objectName);
            }
        }
    }

    private static Schema.SObjectType requireObject(String objectApiName) {
        if (String.isBlank(objectApiName) || !Schema.getGlobalDescribe().containsKey(objectApiName)) {
            throw new AgentToolException('Unknown object API name: ' + objectApiName);
        }
        return Schema.getGlobalDescribe().get(objectApiName);
    }

    private static String getRequiredString(Map<String, Object> args, String key) {
        if (args == null || args.get(key) == null || String.isBlank(String.valueOf(args.get(key)))) {
            throw new AgentToolException('Missing required argument: ' + key);
        }
        return String.valueOf(args.get(key));
    }

    private static List<String> getStringList(Object value) {
        List<String> results = new List<String>();
        if (value == null) {
            return results;
        }
        for (Object item : (List<Object>)value) {
            if (item != null && String.isNotBlank(String.valueOf(item))) {
                results.add(String.valueOf(item));
            }
        }
        return results;
    }

    private static Integer getInteger(Object value, Integer defaultValue) {
        if (value == null) {
            return defaultValue;
        }
        try {
            return Integer.valueOf(String.valueOf(value));
        } catch (Exception ex) {
            return defaultValue;
        }
    }

    private static Boolean containsIgnoreCase(String haystack, String needle) {
        return String.isNotBlank(needle) && haystack != null && haystack.toLowerCase().contains(needle);
    }

    private static Boolean matchesMetadataSearch(String haystack, String needle, List<String> searchTerms) {
        if (String.isBlank(haystack)) {
            return false;
        }
        String haystackLower = haystack.toLowerCase();
        if (String.isNotBlank(needle) && haystackLower.contains(needle)) {
            return true;
        }
        for (String term : searchTerms) {
            if (haystackLower.contains(term)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean startsWithAnyTerm(String value, List<String> searchTerms) {
        for (String term : searchTerms) {
            if (value.startsWith(term)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean endsWithNamespaceTerm(String value, List<String> searchTerms) {
        for (String term : searchTerms) {
            if (value.endsWith('__' + term) || value.endsWith('__' + term + '__c')) {
                return true;
            }
        }
        return false;
    }

    private static Boolean hasSitetrackerContextTerms(List<String> searchTerms) {
        Set<String> contextTerms = new Set<String>{
            'activity',
            'actualized',
            'job',
            'milestone',
            'mobilization',
            'permit',
            'permitting',
            'project',
            'site',
            'sitetracker'
        };
        for (String term : searchTerms) {
            if (contextTerms.contains(term)) {
                return true;
            }
        }
        return false;
    }

    private static List<String> tokenizeMetadataSearch(String searchTerm) {
        List<String> terms = new List<String>();
        String cleaned = String.valueOf(searchTerm == null ? '' : searchTerm)
            .toLowerCase()
            .replaceAll('[^a-z0-9_]+', ' ');
        for (String rawTerm : cleaned.split('\\s+')) {
            String term = rawTerm == null ? '' : rawTerm.trim();
            if (term.length() < 3 || METADATA_SEARCH_STOP_WORDS.contains(term) || terms.contains(term)) {
                continue;
            }
            terms.add(term);
            if (terms.size() >= 12) {
                break;
            }
        }
        return terms;
    }

    private static Boolean cpuBudgetNearlySpent() {
        return Limits.getCpuTime() >= METADATA_SEARCH_CPU_STOP_MS;
    }

    public class AgentToolException extends Exception {}
}
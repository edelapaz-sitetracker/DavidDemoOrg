public with sharing class SalesforceMutationTools {
    public static ToolResult execute(String callId, String toolName, Map<String, Object> args) {
        if (toolName == 'salesforce_update_record') {
            return ToolResult.ok(callId, toolName, updateRecord(args));
        }
        if (toolName == 'salesforce_run_apex') {
            return ToolResult.error(callId, toolName, 'Approved Apex execution is intentionally not implemented in this first slice.');
        }
        if (toolName == 'salesforce_deploy_metadata') {
            return ToolResult.error(callId, toolName, 'Approved metadata deployment is intentionally not implemented in this first slice.');
        }
        if (toolName == 'salesforce_change_permissions') {
            return ToolResult.error(callId, toolName, 'Approved permission/configuration changes are intentionally not implemented in this first slice.');
        }
        return ToolResult.error(callId, toolName, 'Unknown mutating tool: ' + toolName);
    }

    private static Map<String, Object> updateRecord(Map<String, Object> args) {
        String objectApiName = getRequiredString(args, 'objectApiName');
        String recordId = getRequiredString(args, 'recordId');
        Object fieldsRaw = args.get('fields');
        if (fieldsRaw == null) {
            throw new AgentMutationException('Missing required argument: fields');
        }
        Map<String, Object> fieldValues = (Map<String, Object>)fieldsRaw;
        if (!Schema.getGlobalDescribe().containsKey(objectApiName)) {
            throw new AgentMutationException('Unknown object API name: ' + objectApiName);
        }
        Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
        Schema.DescribeSObjectResult describe = objectType.getDescribe();
        if (!describe.isUpdateable()) {
            throw new AgentMutationException('Current user cannot update object: ' + objectApiName);
        }
        Map<String, Schema.SObjectField> fieldsByName = describe.fields.getMap();
        SObject record = objectType.newSObject((Id)recordId);
        for (String fieldName : fieldValues.keySet()) {
            if (!fieldsByName.containsKey(fieldName)) {
                throw new AgentMutationException('Unknown field: ' + fieldName);
            }
            if (!fieldsByName.get(fieldName).getDescribe().isUpdateable()) {
                throw new AgentMutationException('Current user cannot update field: ' + fieldName);
            }
            record.put(fieldName, fieldValues.get(fieldName));
        }
        Database.SaveResult saveResult = Database.update(record, false);
        if (!saveResult.isSuccess()) {
            List<String> errors = new List<String>();
            for (Database.Error error : saveResult.getErrors()) {
                errors.add(error.getMessage());
            }
            throw new AgentMutationException(String.join(errors, '; '));
        }
        return new Map<String, Object>{
            'updated' => true,
            'objectApiName' => describe.getName(),
            'recordId' => recordId,
            'fieldsChanged' => new List<String>(fieldValues.keySet())
        };
    }

    private static String getRequiredString(Map<String, Object> args, String key) {
        if (args == null || args.get(key) == null || String.isBlank(String.valueOf(args.get(key)))) {
            throw new AgentMutationException('Missing required argument: ' + key);
        }
        return String.valueOf(args.get(key));
    }

    public class AgentMutationException extends Exception {}
}
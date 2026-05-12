public with sharing class AgentToolRegistry {
    private Map<String, AgentToolDefinition> definitionsByName = new Map<String, AgentToolDefinition>();

    public AgentToolRegistry() {
        registerReadOnlyTools();
        registerMutatingTools();
    }

    public List<AgentToolDefinition> getDefinitions() {
        return definitionsByName.values();
    }

    public List<Map<String, Object>> toOpenAITools() {
        List<Map<String, Object>> tools = new List<Map<String, Object>>();
        for (AgentToolDefinition definition : getDefinitions()) {
            tools.add(definition.toOpenAITool());
        }
        return tools;
    }

    public Boolean isMutating(String toolName) {
        AgentToolDefinition definition = definitionsByName.get(toolName);
        return definition != null && definition.isMutating == true;
    }

    public ToolCallRequest hydrateRequest(String callId, String toolName, String argumentsJson) {
        ToolCallRequest request = new ToolCallRequest(callId, toolName, argumentsJson, isMutating(toolName));
        if (request.isMutating == true) {
            request.approvalReason = 'Approval required before running mutating Salesforce tool "' + toolName + '".';
        }
        return request;
    }

    public ToolResult dispatch(ToolCallRequest request, Boolean writeApproved) {
        if (request == null || String.isBlank(request.toolName)) {
            return ToolResult.error(null, null, 'Tool request was empty.');
        }
        AgentToolDefinition definition = definitionsByName.get(request.toolName);
        if (definition == null) {
            return ToolResult.error(request.callId, request.toolName, 'Unknown tool: ' + request.toolName);
        }
        request.isMutating = definition.isMutating == true;
        if (request.isMutating == true && writeApproved != true) {
            if (String.isBlank(request.approvalReason)) {
                request.approvalReason = 'Approval required before running mutating Salesforce tool "' + request.toolName + '".';
            }
            return ToolResult.approvalRequired(request);
        }

        try {
            Map<String, Object> args = parseArgs(request.argumentsJson);
            if (definition.isMutating == true) {
                return SalesforceMutationTools.execute(request.callId, request.toolName, args);
            }
            return SalesforceReadOnlyTools.execute(request.callId, request.toolName, args);
        } catch (Exception ex) {
            return ToolResult.error(request.callId, request.toolName, ex.getMessage());
        }
    }

    private static Map<String, Object> parseArgs(String argumentsJson) {
        if (String.isBlank(argumentsJson)) {
            return new Map<String, Object>();
        }
        Object raw = JSON.deserializeUntyped(argumentsJson);
        if (raw == null) {
            return new Map<String, Object>();
        }
        return (Map<String, Object>)raw;
    }

    private void registerReadOnlyTools() {
        register(new AgentToolDefinition(
            'salesforce_soql_query',
            'Run a read-only Salesforce SOQL SELECT query in the current user context. Use this for focused evidence gathering. Never use it for mutations.',
            '{"type":"object","properties":{"query":{"type":"string","description":"A SOQL SELECT query. The tool enforces SELECT-only behavior and limits unbounded queries."}},"required":["query"],"additionalProperties":false}',
            false
        ));
        register(new AgentToolDefinition(
            'salesforce_describe_object',
            'Inspect an object and its fields, including labels, data types, and current-user create/update/read permissions.',
            '{"type":"object","properties":{"objectApiName":{"type":"string","description":"Object API name, for example Account or strk__Site__c."}},"required":["objectApiName"],"additionalProperties":false}',
            false
        ));
        register(new AgentToolDefinition(
            'salesforce_record_lookup',
            'Read a single record by object API name, record Id, and optional field list.',
            '{"type":"object","properties":{"objectApiName":{"type":"string"},"recordId":{"type":"string"},"fields":{"type":"array","items":{"type":"string"},"description":"Optional field API names to retrieve."}},"required":["objectApiName","recordId"],"additionalProperties":false}',
            false
        ));
        register(new AgentToolDefinition(
            'salesforce_permission_inspect',
            'Inspect current-user object and field permissions for a Salesforce object.',
            '{"type":"object","properties":{"objectApiName":{"type":"string"},"fields":{"type":"array","items":{"type":"string"},"description":"Optional field API names."}},"required":["objectApiName"],"additionalProperties":false}',
            false
        ));
        register(new AgentToolDefinition(
            'salesforce_debug_log_lookup',
            'Inspect recent debug-log availability. The first implementation reports current in-org limits and points to Tooling API setup when logs are needed.',
            '{"type":"object","properties":{"userId":{"type":"string"},"limitSize":{"type":"integer"}},"required":[],"additionalProperties":false}',
            false
        ));
        register(new AgentToolDefinition(
            'salesforce_metadata_search',
            'Search accessible object and field metadata names/labels for troubleshooting clues.',
            '{"type":"object","properties":{"searchTerm":{"type":"string"},"limitSize":{"type":"integer"}},"required":["searchTerm"],"additionalProperties":false}',
            false
        ));
    }

    private void registerMutatingTools() {
        register(new AgentToolDefinition(
            'salesforce_update_record',
            'Update a Salesforce record. This is mutating and always requires explicit approval before execution.',
            '{"type":"object","properties":{"objectApiName":{"type":"string"},"recordId":{"type":"string"},"fields":{"type":"object","description":"Field API names mapped to replacement values."}},"required":["objectApiName","recordId","fields"],"additionalProperties":false}',
            true
        ));
        register(new AgentToolDefinition(
            'salesforce_run_apex',
            'Run Apex or execute-anonymous style diagnostics. This is mutating or operationally risky and requires explicit approval.',
            '{"type":"object","properties":{"apexBody":{"type":"string"}},"required":["apexBody"],"additionalProperties":false}',
            true
        ));
        register(new AgentToolDefinition(
            'salesforce_deploy_metadata',
            'Deploy Salesforce metadata. This is mutating and always requires explicit approval.',
            '{"type":"object","properties":{"componentName":{"type":"string"},"metadataBody":{"type":"string"}},"required":["componentName","metadataBody"],"additionalProperties":false}',
            true
        ));
        register(new AgentToolDefinition(
            'salesforce_change_permissions',
            'Change Salesforce permissions or configuration. This is mutating and always requires explicit approval.',
            '{"type":"object","properties":{"target":{"type":"string"},"changeDescription":{"type":"string"}},"required":["target","changeDescription"],"additionalProperties":false}',
            true
        ));
    }

    private void register(AgentToolDefinition definition) {
        definitionsByName.put(definition.name, definition);
    }
}
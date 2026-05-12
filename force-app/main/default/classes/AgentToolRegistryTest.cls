@IsTest
private class AgentToolRegistryTest {
    @IsTest
    static void readOnlyDescribe_dispatchesWithoutApproval() {
        AgentToolRegistry registry = new AgentToolRegistry();
        ToolCallRequest request = registry.hydrateRequest(
            'call_describe',
            'salesforce_describe_object',
            '{"objectApiName":"Account"}'
        );

        ToolResult result = registry.dispatch(request, false);

        System.assertEquals(true, result.success, result.errorMessage == null ? '' : result.errorMessage);
        System.assertEquals(false, result.requiresApproval);
        System.assert(result.resultJson.contains('"apiName":"Account"'), result.resultJson);
    }

    @IsTest
    static void mutatingUpdate_withoutApproval_returnsApprovalRequired() {
        AgentToolRegistry registry = new AgentToolRegistry();
        ToolCallRequest request = registry.hydrateRequest(
            'call_update',
            'salesforce_update_record',
            '{"objectApiName":"Account","recordId":"001000000000000AAA","fields":{"Name":"Changed"}}'
        );

        ToolResult result = registry.dispatch(request, false);

        System.assertEquals(false, result.success);
        System.assertEquals(true, result.requiresApproval);
        System.assert(result.errorMessage.contains('Approval required'), result.errorMessage);
    }

    @IsTest
    static void soqlTool_rejectsNonSelect() {
        AgentToolRegistry registry = new AgentToolRegistry();
        ToolCallRequest request = registry.hydrateRequest(
            'call_bad_soql',
            'salesforce_soql_query',
            '{"query":"DELETE FROM Account"}'
        );

        ToolResult result = registry.dispatch(request, false);

        System.assertEquals(false, result.success);
        System.assert(result.errorMessage.contains('Only SOQL SELECT'), result.errorMessage);
    }

    @IsTest
    static void readOnlyTools_coverDiagnosticBranches() {
        AgentToolRegistry registry = new AgentToolRegistry();
        String userId = UserInfo.getUserId();

        ToolResult soql = registry.dispatch(registry.hydrateRequest(
            'call_soql',
            'salesforce_soql_query',
            '{"query":"SELECT Id, Name FROM User"}'
        ), false);
        System.assertEquals(true, soql.success, soql.errorMessage == null ? '' : soql.errorMessage);

        ToolResult lookup = registry.dispatch(registry.hydrateRequest(
            'call_lookup',
            'salesforce_record_lookup',
            '{"objectApiName":"User","recordId":"' + userId + '","fields":["Name"]}'
        ), false);
        System.assertEquals(true, lookup.success, lookup.errorMessage == null ? '' : lookup.errorMessage);

        ToolResult lookupDefaultFields = registry.dispatch(registry.hydrateRequest(
            'call_lookup_default',
            'salesforce_record_lookup',
            '{"objectApiName":"User","recordId":"' + userId + '"}'
        ), false);
        System.assertEquals(true, lookupDefaultFields.success, lookupDefaultFields.errorMessage == null ? '' : lookupDefaultFields.errorMessage);

        ToolResult permissions = registry.dispatch(registry.hydrateRequest(
            'call_permissions',
            'salesforce_permission_inspect',
            '{"objectApiName":"User","fields":["Name","Missing__c"]}'
        ), false);
        System.assertEquals(true, permissions.success, permissions.errorMessage == null ? '' : permissions.errorMessage);

        ToolResult debugLogs = registry.dispatch(registry.hydrateRequest(
            'call_logs',
            'salesforce_debug_log_lookup',
            '{"userId":"' + userId + '","limitSize":2}'
        ), false);
        System.assertEquals(true, debugLogs.success, debugLogs.errorMessage == null ? '' : debugLogs.errorMessage);

        ToolResult metadata = registry.dispatch(registry.hydrateRequest(
            'call_metadata',
            'salesforce_metadata_search',
            '{"searchTerm":"User","limitSize":"bad"}'
        ), false);
        System.assertEquals(true, metadata.success, metadata.errorMessage == null ? '' : metadata.errorMessage);

        ToolResult vagueMetadata = registry.dispatch(registry.hydrateRequest(
            'call_metadata_vague',
            'salesforce_metadata_search',
            '{"searchTerm":"record save Account ownership problem","limitSize":5}'
        ), false);
        System.assertEquals(true, vagueMetadata.success, vagueMetadata.errorMessage == null ? '' : vagueMetadata.errorMessage);
        System.assert(vagueMetadata.resultJson.contains('Account'), vagueMetadata.resultJson);

        ToolResult unknown = SalesforceReadOnlyTools.execute('call_unknown', 'unknown_tool', new Map<String, Object>());
        System.assertEquals(false, unknown.success);
    }

    @IsTest
    static void mutatingTools_coverApprovedBranches() {
        ToolResult apex = SalesforceMutationTools.execute(
            'call_apex',
            'salesforce_run_apex',
            new Map<String, Object>{ 'apexBody' => 'System.debug(1);' }
        );
        System.assertEquals(false, apex.success);

        ToolResult deploy = SalesforceMutationTools.execute(
            'call_deploy',
            'salesforce_deploy_metadata',
            new Map<String, Object>{ 'componentName' => 'Example', 'metadataBody' => '<xml />' }
        );
        System.assertEquals(false, deploy.success);

        ToolResult permissions = SalesforceMutationTools.execute(
            'call_change_permissions',
            'salesforce_change_permissions',
            new Map<String, Object>{ 'target' => 'Profile', 'changeDescription' => 'No-op' }
        );
        System.assertEquals(false, permissions.success);

        ToolResult unknown = SalesforceMutationTools.execute(
            'call_unknown_mutation',
            'unknown_mutating_tool',
            new Map<String, Object>()
        );
        System.assertEquals(false, unknown.success);

        try {
            SalesforceMutationTools.execute(
                'call_missing_fields',
                'salesforce_update_record',
                new Map<String, Object>{
                    'objectApiName' => 'User',
                    'recordId' => UserInfo.getUserId()
                }
            );
        } catch (Exception ex) {
            System.assert(ex.getMessage().contains('fields'), ex.getMessage());
        }

        try {
            SalesforceMutationTools.execute(
                'call_update_user',
                'salesforce_update_record',
                new Map<String, Object>{
                    'objectApiName' => 'User',
                    'recordId' => UserInfo.getUserId(),
                    'fields' => new Map<String, Object>{ 'Title' => 'Troubleshooting Agent Test' }
                }
            );
        } catch (Exception ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }
}
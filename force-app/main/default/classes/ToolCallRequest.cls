public with sharing class ToolCallRequest {
    @AuraEnabled public String callId { get; set; }
    @AuraEnabled public String toolName { get; set; }
    @AuraEnabled public String argumentsJson { get; set; }
    @AuraEnabled public Boolean isMutating { get; set; }
    @AuraEnabled public String approvalReason { get; set; }

    public ToolCallRequest() {
        isMutating = false;
    }

    public ToolCallRequest(String callId, String toolName, String argumentsJson, Boolean isMutating) {
        this.callId = callId;
        this.toolName = toolName;
        this.argumentsJson = argumentsJson;
        this.isMutating = isMutating == true;
    }
}
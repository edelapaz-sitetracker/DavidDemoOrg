public with sharing class ToolResult {
    @AuraEnabled public String callId { get; set; }
    @AuraEnabled public String toolName { get; set; }
    @AuraEnabled public Boolean success { get; set; }
    @AuraEnabled public Boolean requiresApproval { get; set; }
    @AuraEnabled public String resultJson { get; set; }
    @AuraEnabled public String errorMessage { get; set; }

    public ToolResult() {
        success = false;
        requiresApproval = false;
    }

    public static ToolResult ok(String callId, String toolName, Object result) {
        ToolResult toolResult = new ToolResult();
        toolResult.callId = callId;
        toolResult.toolName = toolName;
        toolResult.success = true;
        toolResult.resultJson = JSON.serialize(result);
        return toolResult;
    }

    public static ToolResult error(String callId, String toolName, String message) {
        ToolResult toolResult = new ToolResult();
        toolResult.callId = callId;
        toolResult.toolName = toolName;
        toolResult.success = false;
        toolResult.errorMessage = message;
        toolResult.resultJson = JSON.serialize(new Map<String, Object>{ 'error' => message });
        return toolResult;
    }

    public static ToolResult approvalRequired(ToolCallRequest request) {
        ToolResult toolResult = new ToolResult();
        toolResult.callId = request.callId;
        toolResult.toolName = request.toolName;
        toolResult.success = false;
        toolResult.requiresApproval = true;
        toolResult.errorMessage = request.approvalReason;
        toolResult.resultJson = JSON.serialize(new Map<String, Object>{
            'approvalRequired' => true,
            'reason' => request.approvalReason,
            'toolName' => request.toolName
        });
        return toolResult;
    }
}
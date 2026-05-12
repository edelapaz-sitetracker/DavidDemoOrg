public with sharing class AgentEvent {
    @AuraEnabled public String type { get; set; }
    @AuraEnabled public String message { get; set; }
    @AuraEnabled public String delta { get; set; }
    @AuraEnabled public ToolCallRequest toolCall { get; set; }
    @AuraEnabled public ToolResult toolResult { get; set; }
    @AuraEnabled public AgentFinalAnswer finalAnswer { get; set; }
    @AuraEnabled public String jsonData { get; set; }

    public static AgentEvent status(String message) {
        AgentEvent event = base(AgentEventTypes.STATUS);
        event.message = message;
        return event;
    }

    public static AgentEvent assistantDelta(String delta) {
        AgentEvent event = base(AgentEventTypes.ASSISTANT_DELTA);
        event.delta = delta;
        return event;
    }

    public static AgentEvent toolCallRequested(ToolCallRequest request) {
        AgentEvent event = base(AgentEventTypes.TOOL_CALL_REQUESTED);
        event.message = 'Tool requested: ' + request.toolName;
        event.toolCall = request;
        return event;
    }

    public static AgentEvent toolResult(ToolResult result) {
        AgentEvent event = base(AgentEventTypes.TOOL_RESULT);
        event.message = result.success ? 'Tool completed: ' + result.toolName : 'Tool failed: ' + result.toolName;
        event.toolResult = result;
        return event;
    }

    public static AgentEvent approvalRequired(ToolCallRequest request) {
        AgentEvent event = base(AgentEventTypes.APPROVAL_REQUIRED);
        event.message = request.approvalReason;
        event.toolCall = request;
        return event;
    }

    public static AgentEvent finalAnswer(String text) {
        AgentEvent event = base(AgentEventTypes.FINAL_ANSWER);
        event.finalAnswer = AgentFinalAnswer.fromText(text);
        event.message = text;
        return event;
    }

    public static AgentEvent error(String message) {
        AgentEvent event = base(AgentEventTypes.ERROR);
        event.message = message;
        return event;
    }

    private static AgentEvent base(String type) {
        AgentEvent event = new AgentEvent();
        event.type = type;
        return event;
    }
}
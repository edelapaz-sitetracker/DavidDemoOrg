public with sharing class OpenAIResponseNormalizer {
    public class NormalizedResponse {
        public String responseId;
        public String finalText = '';
        public List<ToolCallRequest> toolCalls = new List<ToolCallRequest>();
        public List<AgentEvent> events = new List<AgentEvent>();
    }

    public static NormalizedResponse normalize(String responseBody, AgentToolRegistry registry) {
        NormalizedResponse normalized = new NormalizedResponse();
        if (String.isBlank(responseBody)) {
            normalized.events.add(AgentEvent.error('OpenAI returned an empty response.'));
            return normalized;
        }

        Map<String, Object> response = (Map<String, Object>)JSON.deserializeUntyped(responseBody);
        normalized.responseId = stringValue(response.get('id'));

        if (response.containsKey('error') && response.get('error') != null) {
            Map<String, Object> error = (Map<String, Object>)response.get('error');
            normalized.events.add(AgentEvent.error(stringValue(error.get('message'))));
            return normalized;
        }

        List<String> textParts = new List<String>();
        Object outputRaw = response.get('output');
        if (outputRaw != null) {
            for (Object itemRaw : (List<Object>)outputRaw) {
                Map<String, Object> item = (Map<String, Object>)itemRaw;
                String type = stringValue(item.get('type'));
                if (type == 'function_call') {
                    ToolCallRequest request = registry.hydrateRequest(
                        stringValue(item.get('call_id')),
                        stringValue(item.get('name')),
                        stringValue(item.get('arguments'))
                    );
                    normalized.toolCalls.add(request);
                    normalized.events.add(AgentEvent.toolCallRequested(request));
                } else if (type == 'message') {
                    textParts.addAll(extractMessageText(item));
                }
            }
        }

        normalized.finalText = String.join(textParts, '\n').trim();
        if (String.isNotBlank(normalized.finalText)) {
            normalized.events.add(AgentEvent.assistantDelta(normalized.finalText));
            normalized.events.add(AgentEvent.finalAnswer(normalized.finalText));
        }
        return normalized;
    }

    private static List<String> extractMessageText(Map<String, Object> item) {
        List<String> textParts = new List<String>();
        Object contentRaw = item.get('content');
        if (contentRaw == null) {
            return textParts;
        }
        for (Object contentItemRaw : (List<Object>)contentRaw) {
            Map<String, Object> contentItem = (Map<String, Object>)contentItemRaw;
            String text = stringValue(contentItem.get('text'));
            if (String.isNotBlank(text)) {
                textParts.add(text);
            }
        }
        return textParts;
    }

    private static String stringValue(Object value) {
        return value == null ? null : String.valueOf(value);
    }
}
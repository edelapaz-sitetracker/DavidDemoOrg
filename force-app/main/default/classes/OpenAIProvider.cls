public with sharing class OpenAIProvider implements AgentModelProvider {
    public static final String NAMED_CREDENTIAL = 'OpenAI_API';
    private static final Integer MAX_TOOL_ROUNDS = 4;
    private AgentProviderConfig config;

    public OpenAIProvider(AgentProviderConfig config) {
        this.config = config == null ? AgentProviderConfig.defaultConfig() : config;
        this.config.applyOverrides(this.config.provider, this.config.model);
    }

    public List<AgentEvent> runTurn(AgentTurn turn, AgentToolRegistry registry) {
        List<AgentEvent> events = new List<AgentEvent>();
        if (turn == null || String.isBlank(turn.userMessage)) {
            events.add(AgentEvent.error('Enter a Salesforce problem to troubleshoot.'));
            return events;
        }

        events.add(AgentEvent.status('Preparing OpenAI ' + config.model + ' troubleshooting request.'));
        Map<String, Object> requestBody = buildInitialRequest(turn, registry);

        for (Integer round = 0; round < MAX_TOOL_ROUNDS; round++) {
            HttpResponse response;
            try {
                response = send(requestBody);
            } catch (Exception ex) {
                events.add(AgentEvent.error('OpenAI callout failed. Check the OpenAI_API Named Credential. ' + ex.getMessage()));
                return events;
            }

            if (response.getStatusCode() >= 300) {
                events.add(AgentEvent.error('OpenAI returned HTTP ' + response.getStatusCode() + ': ' + response.getBody()));
                return events;
            }

            OpenAIResponseNormalizer.NormalizedResponse normalized = OpenAIResponseNormalizer.normalize(response.getBody(), registry);
            events.addAll(normalized.events);
            if (normalized.toolCalls.isEmpty()) {
                return events;
            }

            List<Object> toolOutputs = new List<Object>();
            for (ToolCallRequest request : normalized.toolCalls) {
                ToolResult result = registry.dispatch(request, turn.writeApproved);
                if (result.requiresApproval == true) {
                    events.add(AgentEvent.approvalRequired(request));
                    return events;
                }
                events.add(AgentEvent.toolResult(result));
                toolOutputs.add(new Map<String, Object>{
                    'type' => 'function_call_output',
                    'call_id' => request.callId,
                    'output' => result.resultJson
                });
            }

            events.add(AgentEvent.status('Returning Salesforce evidence to ' + config.model + ' for the next reasoning step.'));
            requestBody = buildFollowUpRequest(normalized.responseId, toolOutputs, registry);
        }

        events.add(AgentEvent.error('Stopped after ' + MAX_TOOL_ROUNDS + ' tool rounds. Narrow the request or inspect the gathered evidence.'));
        return events;
    }

    private Map<String, Object> buildInitialRequest(AgentTurn turn, AgentToolRegistry registry) {
        Map<String, Object> body = baseRequest(registry);
        body.put('input', new List<Object>{
            new Map<String, Object>{
                'role' => 'user',
                'content' => turn.userMessage
            }
        });
        return body;
    }

    private Map<String, Object> buildFollowUpRequest(String previousResponseId, List<Object> toolOutputs, AgentToolRegistry registry) {
        Map<String, Object> body = baseRequest(registry);
        if (String.isNotBlank(previousResponseId)) {
            body.put('previous_response_id', previousResponseId);
        }
        body.put('input', toolOutputs);
        return body;
    }

    private Map<String, Object> baseRequest(AgentToolRegistry registry) {
        return new Map<String, Object>{
            'model' => config.model,
            'instructions' => systemInstructions(),
            'tools' => registry.toOpenAITools(),
            'tool_choice' => 'auto',
            'reasoning' => new Map<String, Object>{ 'effort' => config.reasoningEffort },
            'max_output_tokens' => config.maxTokens,
            'store' => false
        };
    }

    private HttpResponse send(Map<String, Object> body) {
        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:' + NAMED_CREDENTIAL + '/v1/responses');
        request.setMethod('POST');
        request.setHeader('Content-Type', 'application/json');
        request.setTimeout(120000);
        request.setBody(JSON.serialize(body));
        return new Http().send(request);
    }

    private static String systemInstructions() {
        return String.join(new List<String>{
            'You are a Salesforce and Sitetracker troubleshooting agent embedded in Salesforce.',
            'Diagnose before fixing. Prefer read-only tools first and explain what evidence you are gathering.',
            'Ask follow-up questions only when blocked by missing context that tools cannot inspect.',
            'Never mutate Salesforce data, metadata, permissions, flows, automations, or Apex unless the tool layer reports explicit approval.',
            'If a fix would require mutation, request the appropriate mutating tool only after summarizing why it is needed.',
            'When you answer finally, use these exact section headings: Likely root cause, Evidence gathered, Proposed fix, Actions taken, Remaining risks or next steps.',
            'Keep the answer concrete and avoid claiming that a write occurred unless a mutating tool result confirms it.'
        }, '\n');
    }
}
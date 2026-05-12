@IsTest
private class OpenAIResponseNormalizerTest {
    @IsTest
    static void normalize_mapsFunctionCallAndFinalText() {
        Map<String, Object> response = new Map<String, Object>{
            'id' => 'resp_123',
            'output' => new List<Object>{
                new Map<String, Object>{
                    'type' => 'function_call',
                    'call_id' => 'call_123',
                    'name' => 'salesforce_describe_object',
                    'arguments' => '{"objectApiName":"Account"}'
                },
                new Map<String, Object>{
                    'type' => 'message',
                    'content' => new List<Object>{
                        new Map<String, Object>{
                            'type' => 'output_text',
                            'text' => 'Likely root cause\nAccount metadata needs inspection.\nEvidence gathered\nRequested Account describe.\nProposed fix\nReview required fields.\nActions taken\nNo writes.\nRemaining risks or next steps\nValidate in sandbox.'
                        }
                    }
                }
            }
        };

        OpenAIResponseNormalizer.NormalizedResponse normalized = OpenAIResponseNormalizer.normalize(
            JSON.serialize(response),
            new AgentToolRegistry()
        );

        System.assertEquals('resp_123', normalized.responseId);
        System.assertEquals(1, normalized.toolCalls.size());
        System.assertEquals('salesforce_describe_object', normalized.toolCalls[0].toolName);
        System.assertEquals(3, normalized.events.size());
        System.assertEquals(AgentEventTypes.TOOL_CALL_REQUESTED, normalized.events[0].type);
        System.assertEquals(AgentEventTypes.FINAL_ANSWER, normalized.events[2].type);
        System.assertEquals('Account metadata needs inspection.', normalized.events[2].finalAnswer.likelyRootCause);
    }
}
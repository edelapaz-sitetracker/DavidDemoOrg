@IsTest
private class OpenAIProviderTest {
    private static Integer callCount = 0;
    private static List<String> requestBodies = new List<String>();
    private static List<String> endpoints = new List<String>();

    private class MockOpenAIResponses implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            callCount++;
            requestBodies.add(request.getBody());
            endpoints.add(request.getEndpoint());

            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setHeader('Content-Type', 'application/json');
            if (callCount == 1) {
                response.setBody(JSON.serialize(new Map<String, Object>{
                    'id' => 'resp_first',
                    'output' => new List<Object>{
                        new Map<String, Object>{
                            'type' => 'function_call',
                            'call_id' => 'call_describe',
                            'name' => 'salesforce_describe_object',
                            'arguments' => '{"objectApiName":"Account"}'
                        }
                    }
                }));
            } else {
                response.setBody(JSON.serialize(new Map<String, Object>{
                    'id' => 'resp_second',
                    'output' => new List<Object>{
                        new Map<String, Object>{
                            'type' => 'message',
                            'content' => new List<Object>{
                                new Map<String, Object>{
                                    'type' => 'output_text',
                                    'text' => 'Likely root cause\nRequired Account field mismatch.\nEvidence gathered\nDescribed Account.\nProposed fix\nUpdate validation/config after approval.\nActions taken\nRead-only describe only.\nRemaining risks or next steps\nConfirm customer-specific automation.'
                                }
                            }
                        }
                    }
                }));
            }
            return response;
        }
    }

    @IsTest
    static void runTurn_executesReadOnlyToolAndNormalizesFinalAnswer() {
        callCount = 0;
        requestBodies.clear();
        endpoints.clear();
        Test.setMock(HttpCalloutMock.class, new MockOpenAIResponses());

        AgentProviderConfig config = AgentProviderConfig.defaultConfig();

        Test.startTest();
        List<AgentEvent> events = new OpenAIProvider(config).runTurn(
            new AgentTurn('Why does Account save fail?', false),
            new AgentToolRegistry()
        );
        Test.stopTest();

        System.assertEquals(2, callCount);
        System.assertEquals('callout:OpenAI_API/v1/responses', endpoints[0]);
        Map<String, Object> firstBody = (Map<String, Object>)JSON.deserializeUntyped(requestBodies[0]);
        System.assertEquals('gpt-5.5', firstBody.get('model'));
        System.assertEquals(false, firstBody.get('store'));
        System.assertEquals('high', ((Map<String, Object>)firstBody.get('reasoning')).get('effort'));

        System.assert(hasEvent(events, AgentEventTypes.TOOL_RESULT), JSON.serialize(events));
        System.assert(hasEvent(events, AgentEventTypes.FINAL_ANSWER), JSON.serialize(events));
    }

    @IsTest
    static void runTurn_mutatingToolStopsForApproval() {
        Test.setMock(HttpCalloutMock.class, new MutatingToolMock());

        Test.startTest();
        List<AgentEvent> events = new OpenAIProvider(AgentProviderConfig.defaultConfig()).runTurn(
            new AgentTurn('Please update this record', false),
            new AgentToolRegistry()
        );
        Test.stopTest();

        System.assert(hasEvent(events, AgentEventTypes.APPROVAL_REQUIRED), JSON.serialize(events));
        System.assert(!hasEvent(events, AgentEventTypes.TOOL_RESULT), JSON.serialize(events));
    }

    private class MutatingToolMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setHeader('Content-Type', 'application/json');
            response.setBody(JSON.serialize(new Map<String, Object>{
                'id' => 'resp_mutating',
                'output' => new List<Object>{
                    new Map<String, Object>{
                        'type' => 'function_call',
                        'call_id' => 'call_update',
                        'name' => 'salesforce_update_record',
                        'arguments' => '{"objectApiName":"Account","recordId":"001000000000000AAA","fields":{"Name":"Changed"}}'
                    }
                }
            }));
            return response;
        }
    }

    private static Boolean hasEvent(List<AgentEvent> events, String type) {
        for (AgentEvent event : events) {
            if (event.type == type) {
                return true;
            }
        }
        return false;
    }
}
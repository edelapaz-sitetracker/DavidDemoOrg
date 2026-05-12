@IsTest
private class TroubleshootingAgentControllerTest {
    private class FinalOnlyOpenAIMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setHeader('Content-Type', 'application/json');
            response.setBody(JSON.serialize(new Map<String, Object>{
                'id' => 'resp_controller',
                'output' => new List<Object>{
                    new Map<String, Object>{
                        'type' => 'message',
                        'content' => new List<Object>{
                            new Map<String, Object>{
                                'type' => 'output_text',
                                'text' => 'Likely root cause\nController test.\nEvidence gathered\nNo tool needed.\nProposed fix\nNone.\nActions taken\nRead-only response.\nRemaining risks or next steps\nConfigure Named Credential for live use.'
                            }
                        }
                    }
                }
            }));
            return response;
        }
    }

    @IsTest
    static void controller_returnsDefaultConfigAndEvents() {
        Test.setMock(HttpCalloutMock.class, new FinalOnlyOpenAIMock());

        AgentProviderConfig config = SalesforceTroubleshootingAgentController.getDefaultConfig();
        System.assertEquals('openai', config.provider);

        Test.startTest();
        List<AgentEvent> events = SalesforceTroubleshootingAgentController.sendMessage(
            'Diagnose a save issue',
            'openai',
            'gpt-5.5',
            false
        );
        Test.stopTest();

        System.assert(hasEvent(events, AgentEventTypes.FINAL_ANSWER), JSON.serialize(events));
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
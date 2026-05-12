@IsTest
private class DeliveryToolkitTroubleshootingRestTest {
    private class FinalAnswerMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setHeader('Content-Type', 'application/json');
            response.setBody(JSON.serialize(new Map<String, Object>{
                'id' => 'resp_delivery_toolkit',
                'output' => new List<Object>{
                    new Map<String, Object>{
                        'type' => 'message',
                        'content' => new List<Object>{
                            new Map<String, Object>{
                                'type' => 'output_text',
                                'text' => 'Likely root cause\nA validation rule is blocking save.\nEvidence gathered\nNo writes were performed.\nProposed fix\nReview the validation condition.\nActions taken\nRead-only diagnosis.\nRemaining risks or next steps\nValidate with a failing record.'
                            }
                        }
                    }
                }
            }));
            return response;
        }
    }

    @IsTest
    static void getConfig_returnsOpenAIDefault() {
        RestRequest request = new RestRequest();
        request.httpMethod = 'GET';
        request.requestURI = '/services/apexrest/delivery-toolkit/v1/troubleshooting/config';
        RestContext.request = request;
        RestContext.response = new RestResponse();

        DeliveryToolkitTroubleshootingRest.doGet();

        System.assertEquals(200, RestContext.response.statusCode);
        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );
        System.assertEquals('openai', payload.get('provider'));
        System.assertEquals('gpt-5.5', payload.get('model'));
    }

    @IsTest
    static void postRun_returnsNormalizedEvents() {
        Test.setMock(HttpCalloutMock.class, new FinalAnswerMock());
        RestRequest request = new RestRequest();
        request.httpMethod = 'POST';
        request.requestURI = '/services/apexrest/delivery-toolkit/v1/troubleshooting/run';
        request.requestBody = Blob.valueOf(JSON.serialize(new Map<String, Object>{
            'message' => 'Why can Accounts not save?',
            'provider' => 'openai',
            'model' => 'gpt-5.5',
            'writeApproved' => false
        }));
        RestContext.request = request;
        RestContext.response = new RestResponse();

        Test.startTest();
        DeliveryToolkitTroubleshootingRest.doPost();
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode);
        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );
        List<Object> events = (List<Object>) payload.get('events');
        System.assert(!events.isEmpty());
    }

    @IsTest
    static void postRun_rejectsBlankMessage() {
        RestRequest request = new RestRequest();
        request.httpMethod = 'POST';
        request.requestURI = '/services/apexrest/delivery-toolkit/v1/troubleshooting/run';
        request.requestBody = Blob.valueOf(JSON.serialize(new Map<String, Object>{
            'message' => '   '
        }));
        RestContext.request = request;
        RestContext.response = new RestResponse();

        DeliveryToolkitTroubleshootingRest.doPost();

        System.assertEquals(400, RestContext.response.statusCode);
        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );
        System.assertEquals('message is required.', payload.get('message'));
    }

    @IsTest
    static void getUnknownRoute_returnsBadRequest() {
        RestRequest request = new RestRequest();
        request.httpMethod = 'GET';
        request.requestURI = '/services/apexrest/delivery-toolkit/v1/troubleshooting/unknown';
        RestContext.request = request;
        RestContext.response = new RestResponse();

        DeliveryToolkitTroubleshootingRest.doGet();

        System.assertEquals(400, RestContext.response.statusCode);
        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );
        System.assert(String.valueOf(payload.get('message')).contains('No troubleshooting route matched'));
    }
}
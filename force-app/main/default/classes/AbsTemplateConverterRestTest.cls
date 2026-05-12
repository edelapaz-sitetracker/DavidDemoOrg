@IsTest
private class AbsTemplateConverterRestTest {
    @IsTest
    static void runConversion_initializesResponseAndRejectsBlankRequest() {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/abs-template-converter/v1/run';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf('');

        RestContext.request = request;
        RestContext.response = null;

        AbsTemplateConverterRest.runConversion();

        System.assertNotEquals(null, RestContext.response);

        Map<String, Object> payload = (Map<String, Object>) System.JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );

        System.assertEquals(400, RestContext.response.statusCode);
        System.assertEquals('sourceTemplateId is required.', (String) payload.get('message'));
    }

    @IsTest
    static void runConversion_returnsBadRequestWhenBodyIsMalformed() {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/abs-template-converter/v1/run';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf('{');

        RestResponse response = new RestResponse();
        RestContext.request = request;
        RestContext.response = response;

        AbsTemplateConverterRest.runConversion();

        Map<String, Object> payload = (Map<String, Object>) System.JSON.deserializeUntyped(
            response.responseBody.toString()
        );

        System.assertEquals(400, response.statusCode);
        System.assertEquals('Malformed conversion request body.', (String) payload.get('message'));
    }

    @IsTest
    static void runConversion_returnsBadRequestWhenSourceTemplateMissing() {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/abs-template-converter/v1/run';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf('{}');

        RestResponse response = new RestResponse();
        RestContext.request = request;
        RestContext.response = response;

        AbsTemplateConverterRest.runConversion();

        Map<String, Object> payload = (Map<String, Object>) System.JSON.deserializeUntyped(
            response.responseBody.toString()
        );

        System.assertEquals(400, response.statusCode);
        System.assertEquals('sourceTemplateId is required.', (String) payload.get('message'));
    }

    @IsTest
    static void runConversion_returnsServerErrorWhenRemediationDraftIsMalformed() {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/abs-template-converter/v1/run';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(
            '{"sourceTemplateId":"a1y000000000001AAA","targetName":"Test ABS Template","remediationDraftJson":"{\\"activityDrafts\\": {"}'
        );

        RestResponse response = new RestResponse();
        RestContext.request = request;
        RestContext.response = response;

        AbsTemplateConverterRest.runConversion();

        Map<String, Object> payload = (Map<String, Object>) System.JSON.deserializeUntyped(
            response.responseBody.toString()
        );

        System.assertEquals(500, response.statusCode);
        System.assert(String.isNotBlank((String) payload.get('message')));
    }

    @IsTest
    static void runConversion_returnsJsonResultForValidRequestShape() {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/abs-template-converter/v1/run';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(
            '{"sourceTemplateId":"a1y000000000001AAA","targetName":"Test ABS Template","remediationDraftJson":"{\\"activityDrafts\\":[]}"}'
        );

        RestResponse response = new RestResponse();
        RestContext.request = request;
        RestContext.response = response;

        AbsTemplateConverterRest.runConversion();

        Map<String, Object> payload = (Map<String, Object>) System.JSON.deserializeUntyped(
            response.responseBody.toString()
        );

        System.assertEquals(200, response.statusCode);
        System.assertEquals(false, payload.get('success'));
        System.assert(payload.containsKey('preflight'));
    }

    @IsTest
    static void parseRemediationDraft_returnsEmptyDraftWhenBlank() {
        AbsTemplateConverterTypes.RemediationDraft draft =
            AbsTemplateConverterRest.parseRemediationDraft(null);

        System.assertNotEquals(null, draft);
        System.assertEquals(0, draft.activityDrafts.size());
    }
}
@RestResource(urlMapping='/abs-template-converter/v1/run')
global with sharing class AbsTemplateConverterRest {
    global class RunConversionRequest {
        public Id sourceTemplateId;
        public String targetName;
        public String remediationDraftJson;
    }

    global class ErrorResponse {
        public String message;

        public ErrorResponse(String message) {
            this.message = message;
        }
    }

    global class ConversionRestException extends Exception {
    }

    @HttpPost
    global static void runConversion() {
        RestResponse response = RestContext.response;
        if (response == null) {
            response = new RestResponse();
            RestContext.response = response;
        }

        response.addHeader('Content-Type', 'application/json');

        try {
            RunConversionRequest requestBody = parseRequest(RestContext.request);
            validateRequest(requestBody);

            AbsTemplateConverterTypes.ConversionRunResult result =
                new AbsTemplateConverterService().runConversion(
                    requestBody.sourceTemplateId,
                    requestBody.targetName,
                    parseRemediationDraft(requestBody.remediationDraftJson)
                );

            response.statusCode = 200;
            response.responseBody = Blob.valueOf(System.JSON.serialize(result));
        } catch (ConversionRestException ex) {
            writeError(response, 400, ex.getMessage());
        } catch (Exception ex) {
            writeError(response, 500, ex.getMessage());
        }
    }

    private static RunConversionRequest parseRequest(RestRequest request) {
        if (request == null || request.requestBody == null) {
            return new RunConversionRequest();
        }

        String requestBody = request.requestBody.toString();
        if (String.isBlank(requestBody)) {
            return new RunConversionRequest();
        }

        try {
            RunConversionRequest parsedRequest =
                (RunConversionRequest) System.JSON.deserialize(
                    requestBody,
                    RunConversionRequest.class
                );
            return parsedRequest == null ? new RunConversionRequest() : parsedRequest;
        } catch (Exception ex) {
            throw new ConversionRestException('Malformed conversion request body.');
        }
    }

    private static void validateRequest(RunConversionRequest requestBody) {
        if (requestBody == null || requestBody.sourceTemplateId == null) {
            throw new ConversionRestException('sourceTemplateId is required.');
        }
    }

    @TestVisible
    private static AbsTemplateConverterTypes.RemediationDraft parseRemediationDraft(
        String remediationDraftJson
    ) {
        if (String.isBlank(remediationDraftJson)) {
            return new AbsTemplateConverterTypes.RemediationDraft();
        }

        AbsTemplateConverterTypes.RemediationDraft draft =
            (AbsTemplateConverterTypes.RemediationDraft) System.JSON.deserialize(
                remediationDraftJson,
                AbsTemplateConverterTypes.RemediationDraft.class
            );

        return draft == null ? new AbsTemplateConverterTypes.RemediationDraft() : draft;
    }

    private static void writeError(RestResponse response, Integer statusCode, String message) {
        response.statusCode = statusCode;
        response.responseBody = Blob.valueOf(System.JSON.serialize(new ErrorResponse(message)));
    }
}
@RestResource(urlMapping='/customer-workbook/save/*')
global without sharing class CustomerWorkbookSiteApi {
    @TestVisible
    private static final String PASSWORD_SALT = 'customer-workbook-v1';
    @TestVisible
    private static final String PASSWORD_HASH = 'ffbe1c4851d4c905278946f9b805f9d795a4ae1f4a6a9be59318f1faac5543aa';
    private static final Integer MAX_LONG_TEXT_LENGTH = 131000;

    // Public site guest users need a narrow system-mode bridge to create/update only
    // the session-scoped intake record after password validation.
    @HttpPost
    global static void handlePost() {
        try {
            String body = RestContext.request.requestBody == null
                ? ''
                : RestContext.request.requestBody.toString();
            if (String.isBlank(body)) {
                respond(400, new Map<String, Object>{
                    'ok' => false,
                    'message' => 'Request body is required.'
                });
                return;
            }

            Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(body);
            if (!isPasswordValid(stringValue(payload.get('password')))) {
                respond(401, new Map<String, Object>{
                    'ok' => false,
                    'message' => 'Invalid workbook password.'
                });
                return;
            }

            respond(200, saveWorkbook(payload));
        } catch (Exception e) {
            respond(500, new Map<String, Object>{
                'ok' => false,
                'message' => 'Workbook save failed.',
                'detail' => e.getMessage()
            });
        }
    }

    @HttpGet
    global static void handleGet() {
        respond(200, new Map<String, Object>{
            'ok' => true,
            'service' => 'customer-workbook',
            'status' => 'ready'
        });
    }

    @TestVisible
    private static Map<String, Object> saveWorkbookForTest(Map<String, Object> payload) {
        return saveWorkbook(payload);
    }

    private static Map<String, Object> saveWorkbook(Map<String, Object> payload) {
        String sessionKey = stringValue(payload.get('sessionKey'));
        if (String.isBlank(sessionKey) || !Pattern.matches('^[A-Za-z0-9_-]{20,80}$', sessionKey)) {
            throw new WorkbookRequestException('A valid session key is required.');
        }

        String answersJson = stringValue(payload.get('answersJson'));
        String questionContextJson = stringValue(payload.get('questionContextJson'));
        if (String.isBlank(answersJson) && payload.containsKey('answers')) {
            answersJson = JSON.serialize(payload.get('answers'));
        }
        if (String.isBlank(questionContextJson) && payload.containsKey('questionContext')) {
            questionContextJson = JSON.serialize(payload.get('questionContext'));
        }
        validateLongText('answersJson', answersJson);
        validateLongText('questionContextJson', questionContextJson);

        String customerName = firstNonBlank(stringValue(payload.get('customerName')), 'Cedar Ridge Renewables');
        String sourcePage = truncate(stringValue(payload.get('sourcePage')), 255);
        String userAgent = RestContext.request == null
            ? null
            : truncate(RestContext.request.headers.get('User-Agent'), 255);

        List<Workbook_Intake__c> existingRecords = [
            SELECT Id
            FROM Workbook_Intake__c
            WHERE Session_Key__c = :sessionKey
            LIMIT 1
        ];

        Workbook_Intake__c intake = existingRecords.isEmpty()
            ? new Workbook_Intake__c(Session_Key__c = sessionKey)
            : existingRecords[0];

        intake.Customer_Name__c = truncate(customerName, 255);
        intake.Status__c = firstNonBlank(stringValue(payload.get('status')), 'Draft');
        intake.Answer_JSON__c = answersJson;
        intake.Question_Context_JSON__c = questionContextJson;
        intake.Last_Auto_Save__c = System.now();
        intake.Source_Page__c = sourcePage;
        intake.User_Agent__c = userAgent;
        intake.Last_Error__c = null;

        if (intake.Id == null) {
            insert intake;
        } else {
            update intake;
        }

        return new Map<String, Object>{
            'ok' => true,
            'recordId' => intake.Id,
            'savedAt' => intake.Last_Auto_Save__c
        };
    }

    @TestVisible
    private static Boolean isPasswordValid(String password) {
        if (String.isBlank(password)) {
            return false;
        }
        Blob digest = Crypto.generateDigest(
            'SHA-256',
            Blob.valueOf(PASSWORD_SALT + ':' + password)
        );
        return EncodingUtil.convertToHex(digest) == PASSWORD_HASH;
    }

    private static void validateLongText(String label, String value) {
        if (value != null && value.length() > MAX_LONG_TEXT_LENGTH) {
            throw new WorkbookRequestException(label + ' is too large to save.');
        }
    }

    private static String stringValue(Object value) {
        return value == null ? null : String.valueOf(value);
    }

    private static String firstNonBlank(String value, String fallback) {
        return String.isBlank(value) ? fallback : value;
    }

    private static String truncate(String value, Integer maxLength) {
        if (value == null || value.length() <= maxLength) {
            return value;
        }
        return value.substring(0, maxLength);
    }

    private static void respond(Integer statusCode, Map<String, Object> payload) {
        RestContext.response.statusCode = statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.addHeader('Access-Control-Allow-Origin', '*');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(payload));
    }

    private class WorkbookRequestException extends Exception {}
}
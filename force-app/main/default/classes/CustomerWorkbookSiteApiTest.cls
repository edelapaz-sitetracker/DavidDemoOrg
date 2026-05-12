@IsTest
private class CustomerWorkbookSiteApiTest {
    @IsTest
    static void saveWorkbookForTest_newSession_createsRecord() {
        RestContext.request = buildRequest();
        RestContext.response = new RestResponse();

        Map<String, Object> result = CustomerWorkbookSiteApi.saveWorkbookForTest(new Map<String, Object>{
            'sessionKey' => 'test-session-key-0000000001',
            'customerName' => 'Cedar Ridge Renewables',
            'answersJson' => '{"section-A::blank-0-0":"Example answer"}',
            'questionContextJson' => '{"section-A::blank-0-0":{"question":"Example question"}}',
            'sourcePage' => '/WestSD/resource/CustomerWorkbookSecure'
        });

        System.assertEquals(true, result.get('ok'), 'Save should return ok.');

        Workbook_Intake__c saved = [
            SELECT Customer_Name__c, Session_Key__c, Answer_JSON__c, Question_Context_JSON__c, Status__c
            FROM Workbook_Intake__c
            WHERE Session_Key__c = 'test-session-key-0000000001'
            LIMIT 1
        ];
        System.assertEquals('Cedar Ridge Renewables', saved.Customer_Name__c);
        System.assertEquals('Draft', saved.Status__c);
        System.assert(saved.Answer_JSON__c.contains('Example answer'));
        System.assert(saved.Question_Context_JSON__c.contains('Example question'));
    }

    @IsTest
    static void saveWorkbookForTest_existingSession_updatesRecord() {
        RestContext.request = buildRequest();
        RestContext.response = new RestResponse();

        Map<String, Object> firstSave = new Map<String, Object>{
            'sessionKey' => 'test-session-key-0000000002',
            'answersJson' => '{"value":"first"}',
            'questionContextJson' => '{}'
        };
        Map<String, Object> secondSave = new Map<String, Object>{
            'sessionKey' => 'test-session-key-0000000002',
            'answersJson' => '{"value":"second"}',
            'questionContextJson' => '{}'
        };

        CustomerWorkbookSiteApi.saveWorkbookForTest(firstSave);
        CustomerWorkbookSiteApi.saveWorkbookForTest(secondSave);

        List<Workbook_Intake__c> records = [
            SELECT Answer_JSON__c
            FROM Workbook_Intake__c
            WHERE Session_Key__c = 'test-session-key-0000000002'
        ];
        System.assertEquals(1, records.size(), 'Existing sessions should update a single intake record.');
        System.assert(records[0].Answer_JSON__c.contains('second'));
    }

    @IsTest
    static void handlePost_invalidPassword_returnsUnauthorized() {
        RestRequest request = buildRequest();
        request.requestBody = Blob.valueOf(JSON.serialize(new Map<String, Object>{
            'password' => 'wrong-password',
            'sessionKey' => 'test-session-key-0000000003',
            'answersJson' => '{}',
            'questionContextJson' => '{}'
        }));
        RestContext.request = request;
        RestContext.response = new RestResponse();

        CustomerWorkbookSiteApi.handlePost();

        System.assertEquals(401, RestContext.response.statusCode);
        System.assert(RestContext.response.responseBody.toString().contains('Invalid workbook password'));
    }

    @IsTest
    static void saveWorkbookForTest_badSessionKey_throws() {
        RestContext.request = buildRequest();
        RestContext.response = new RestResponse();

        try {
            CustomerWorkbookSiteApi.saveWorkbookForTest(new Map<String, Object>{
                'sessionKey' => 'bad',
                'answersJson' => '{}',
                'questionContextJson' => '{}'
            });
            System.assert(false, 'Expected a request exception.');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('session key'));
        }
    }

    private static RestRequest buildRequest() {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/customer-workbook/save';
        request.httpMethod = 'POST';
        request.addHeader('User-Agent', 'Apex test');
        return request;
    }
}
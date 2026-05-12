@isTest
private class AutomatedDocGenAuthServiceTest {

    private class TokenCalloutMock implements HttpCalloutMock {
        private Integer statusCode;
        private String status;
        private String body;
        private Boolean throwException;

        TokenCalloutMock(Integer statusCode, String status, String body) {
            this.statusCode = statusCode;
            this.status = status;
            this.body = body;
            this.throwException = false;
        }

        TokenCalloutMock(Boolean throwException) {
            this.throwException = throwException;
            this.statusCode = 200;
            this.status = 'OK';
            this.body = '{"access_token":"unused"}';
        }

        public HttpResponse respond(HttpRequest req) {
            System.assertEquals('POST', req.getMethod());
            System.assert(req.getEndpoint().endsWith('/services/oauth2/token'));
            System.assertEquals('application/x-www-form-urlencoded', req.getHeader('Content-Type'));
            System.assertEquals('application/json', req.getHeader('Accept'));
            System.assert(req.getBody().contains('grant_type=client_credentials'));

            if (throwException) {
                throw new CalloutException('simulated transport failure');
            }

            HttpResponse res = new HttpResponse();
            res.setStatusCode(statusCode);
            res.setStatus(status);
            res.setBody(body);
            return res;
        }
    }

    private static Automated_DocGen_Setting__mdt buildSetting(String clientId, String clientSecret) {
        Automated_DocGen_Setting__mdt setting = new Automated_DocGen_Setting__mdt();
        setting.Client_Id__c = clientId;
        setting.Client_Secret__c = clientSecret;
        return setting;
    }

    private static String getAnyValidSettingsDeveloperName() {
        List<Automated_DocGen_Setting__mdt> settings = [
            SELECT DeveloperName, Client_Id__c, Client_Secret__c
            FROM Automated_DocGen_Setting__mdt
            WHERE Client_Id__c != null
            AND Client_Secret__c != null
            LIMIT 1
        ];

        System.assert(
            !settings.isEmpty(),
            'Expected at least one Automated_DocGen_Setting__mdt record with Client_Id__c and Client_Secret__c.'
        );

        return settings[0].DeveloperName;
    }

    @isTest
    static void testValidateAuthSettings_success() {
        Automated_DocGen_Setting__mdt setting = buildSetting('client-id', 'client-secret');

        Test.startTest();
        AutomatedDocGenAuthService.validateAuthSettings(setting, 'Settings');
        Test.stopTest();

        System.assert(true, 'No exception should have been thrown.');
    }

    @isTest
    static void testValidateAuthSettings_missingFields() {
        Automated_DocGen_Setting__mdt setting = buildSetting(null, null);

        try {
            AutomatedDocGenAuthService.validateAuthSettings(setting, 'MySettings');
            System.assert(false, 'Expected AuthException.');
        } catch (AutomatedDocGenAuthService.AuthException e) {
            System.assert(e.getMessage().contains('Missing required OAuth fields'));
            System.assert(e.getMessage().contains('Client_Id__c'));
            System.assert(e.getMessage().contains('Client_Secret__c'));
            System.assert(e.getMessage().contains('MySettings'));
        }
    }

    @isTest
    static void testValidateAuthSettings_nullSetting() {
        try {
            AutomatedDocGenAuthService.validateAuthSettings(null, 'MissingSettings');
            System.assert(false, 'Expected AuthException.');
        } catch (AutomatedDocGenAuthService.AuthException e) {
            System.assert(e.getMessage().contains('Automated DocGen Setting not found'));
            System.assert(e.getMessage().contains('MissingSettings'));
        }
    }

    @isTest
    static void testBuildTokenEndpoint() {
        String endpoint = AutomatedDocGenAuthService.buildTokenEndpoint();

        System.assertNotEquals(null, endpoint);
        System.assert(endpoint.startsWith('http'));
        System.assert(endpoint.endsWith('/services/oauth2/token'));
    }

    @isTest
    static void testBuildRequestBody_encodesValues() {
        String clientId = 'client id+123';
        String clientSecret = 'secret&value=abc';
        String body = AutomatedDocGenAuthService.buildRequestBody(clientId, clientSecret);

        String expected =
            'grant_type=' + EncodingUtil.urlEncode('client_credentials', 'UTF-8') +
            '&client_id=' + EncodingUtil.urlEncode(clientId, 'UTF-8') +
            '&client_secret=' + EncodingUtil.urlEncode(clientSecret, 'UTF-8');

        System.assertEquals(expected, body);
    }

    @isTest
    static void testBuildOAuthErrorMessage_jsonBody() {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(400);
        res.setStatus('Bad Request');
        res.setBody('{"error":"invalid_app_access","error_description":"user is not admin approved to access this app","message":"extra detail"}');

        String message = AutomatedDocGenAuthService.buildOAuthErrorMessage(res);

        System.assert(message.contains('Status=400 Bad Request'));
        System.assert(message.contains('invalid_app_access'));
        System.assert(message.contains('user is not admin approved to access this app'));
        System.assert(message.contains('extra detail'));
    }

    @isTest
    static void testBuildOAuthErrorMessage_rawBodyFallback() {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(401);
        res.setStatus('Unauthorized');
        res.setBody('plain text body');

        String message = AutomatedDocGenAuthService.buildOAuthErrorMessage(res);

        System.assert(message.contains('Status=401 Unauthorized'));
        System.assert(message.contains('plain text body'));
    }

    @isTest
    static void testNormalizeSettingsDeveloperName() {
        System.assertEquals(
            'Settings',
            AutomatedDocGenAuthService.normalizeSettingsDeveloperName(null)
        );
        System.assertEquals(
            'Settings',
            AutomatedDocGenAuthService.normalizeSettingsDeveloperName('   ')
        );
        System.assertEquals(
            'My_Record',
            AutomatedDocGenAuthService.normalizeSettingsDeveloperName('  My_Record  ')
        );
    }

    @isTest
    static void testAbbreviate() {
        System.assertEquals(null, AutomatedDocGenAuthService.abbreviate(null, 10));
        System.assertEquals('abc', AutomatedDocGenAuthService.abbreviate('abc', 10));
        System.assertEquals('ab...', AutomatedDocGenAuthService.abbreviate('abcdef', 2));
    }

    @isTest
    static void testGetSettings_missingRecordThrows() {
        try {
            AutomatedDocGenAuthService.getSettings('Definitely_Missing_Test_Record');
            System.assert(false, 'Expected AuthException.');
        } catch (AutomatedDocGenAuthService.AuthException e) {
            System.assert(e.getMessage().contains('Automated DocGen Setting not found'));
            System.assert(e.getMessage().contains('Definitely_Missing_Test_Record'));
        }
    }

    @isTest
    static void testGetApiAccessToken_success() {
        String settingsDeveloperName = getAnyValidSettingsDeveloperName();

        Test.setMock(
            HttpCalloutMock.class,
            new TokenCalloutMock(
                200,
                'OK',
                '{"access_token":"token-123","token_type":"Bearer","instance_url":"https://example.my.salesforce.com"}'
            )
        );

        Test.startTest();
        String token = AutomatedDocGenAuthService.getApiAccessToken(settingsDeveloperName);
        Test.stopTest();

        System.assertEquals('token-123', token);
    }

    @isTest
    static void testGetApiAccessToken_httpError() {
        String settingsDeveloperName = getAnyValidSettingsDeveloperName();

        Test.setMock(
            HttpCalloutMock.class,
            new TokenCalloutMock(
                400,
                'Bad Request',
                '{"error":"invalid_client","error_description":"bad client credentials"}'
            )
        );

        try {
            Test.startTest();
            AutomatedDocGenAuthService.getApiAccessToken(settingsDeveloperName);
            Test.stopTest();
            System.assert(false, 'Expected AuthException.');
        } catch (AutomatedDocGenAuthService.AuthException e) {
            System.assert(e.getMessage().contains('OAuth token request failed'));
            System.assert(e.getMessage().contains('Status=400 Bad Request'));
            System.assert(e.getMessage().contains('invalid_client'));
            System.assert(e.getMessage().contains('bad client credentials'));
        }
    }

    @isTest
    static void testGetApiAccessToken_invalidJson() {
        String settingsDeveloperName = getAnyValidSettingsDeveloperName();

        Test.setMock(
            HttpCalloutMock.class,
            new TokenCalloutMock(200, 'OK', 'not-json')
        );

        try {
            Test.startTest();
            AutomatedDocGenAuthService.getApiAccessToken(settingsDeveloperName);
            Test.stopTest();
            System.assert(false, 'Expected AuthException.');
        } catch (AutomatedDocGenAuthService.AuthException e) {
            System.assert(e.getMessage().contains('Unable to parse OAuth token response'));
            System.assert(e.getMessage().contains('Response body'));
        }
    }

    @isTest
    static void testGetApiAccessToken_missingAccessToken() {
        String settingsDeveloperName = getAnyValidSettingsDeveloperName();

        Test.setMock(
            HttpCalloutMock.class,
            new TokenCalloutMock(200, 'OK', '{"token_type":"Bearer"}')
        );

        try {
            Test.startTest();
            AutomatedDocGenAuthService.getApiAccessToken(settingsDeveloperName);
            Test.stopTest();
            System.assert(false, 'Expected AuthException.');
        } catch (AutomatedDocGenAuthService.AuthException e) {
            System.assert(e.getMessage().contains('did not include an access_token'));
        }
    }

    @isTest
    static void testGetApiAccessToken_transportException() {
        String settingsDeveloperName = getAnyValidSettingsDeveloperName();

        Test.setMock(
            HttpCalloutMock.class,
            new TokenCalloutMock(true)
        );

        try {
            Test.startTest();
            AutomatedDocGenAuthService.getApiAccessToken(settingsDeveloperName);
            Test.stopTest();
            System.assert(false, 'Expected AuthException.');
        } catch (AutomatedDocGenAuthService.AuthException e) {
            System.assert(e.getMessage().contains('Failed to call OAuth token endpoint'));
            System.assert(e.getMessage().contains('simulated transport failure'));
        }
    }
}
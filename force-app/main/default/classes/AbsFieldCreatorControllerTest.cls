@IsTest
private class AbsFieldCreatorControllerTest {
    @IsTest
    static void parsesCreateFieldRequest() {
        AbsFieldCreatorTypes.CreateFieldRequest request =
            AbsFieldCreatorController.parseCreateFieldRequest(
                '{"objectApiName":"Account","field":{"label":"Install Date","api":"Install_Date__c","type":"Date","length":18,"scale":0}}'
            );

        System.assertEquals('Account', request.objectApiName);
        System.assertEquals('Install_Date__c', request.field.api);
        System.assertEquals(18, request.field.length);

        System.assertNotEquals(
            null,
            AbsFieldCreatorController.parseCreateFieldRequest('')
        );
        System.assertNotEquals(
            null,
            AbsFieldCreatorController.parseCreateFieldRequest('null')
        );
    }

    @IsTest
    static void parsesFieldPermissionRequest() {
        AbsFieldCreatorTypes.FieldPermissionRequest request =
            AbsFieldCreatorController.parseFieldPermissionRequest(
                '{"parentIds":["0PS000000000001"],"fields":["Account.Install_Date__c"],"permissionsRead":true,"permissionsEdit":false}'
            );

        System.assertEquals(1, request.parentIds.size());
        System.assertEquals(true, request.permissionsRead);
        System.assertEquals(false, request.permissionsEdit);

        System.assertNotEquals(
            null,
            AbsFieldCreatorController.parseFieldPermissionRequest('')
        );
        System.assertNotEquals(
            null,
            AbsFieldCreatorController.parseFieldPermissionRequest('null')
        );
    }

    @IsTest
    static void exposesCacheableReadMethods() {
        List<AbsFieldCreatorTypes.ObjectOption> objects =
            AbsFieldCreatorController.listObjects();
        AbsFieldCreatorTypes.DescribeResult accountDescribe =
            AbsFieldCreatorController.describeObject('Account');
        AbsFieldCreatorTypes.GrantTargetsResult grantTargets =
            AbsFieldCreatorController.listGrantTargets();

        System.assert(!objects.isEmpty(), 'Expected objects.');
        System.assertEquals('Account', accountDescribe.apiName);
        System.assertNotEquals(null, grantTargets.permissionSets);
        System.assertNotEquals(null, grantTargets.profiles);
    }

    @IsTest
    static void exposesCreateDeleteGrantAndVerifyMethods() {
        AbsFieldCreatorService.sessionIdOverride = 'test-session';
        AbsFieldCreatorService.orgBaseUrlOverride = 'https://example.my.salesforce.com';
        Test.setMock(HttpCalloutMock.class, new FieldCreatorHttpMock());

        String requestJson =
            '{"objectApiName":"Account","field":{"label":"Install Date","api":"Install_Date__c","type":"Date"}}';
        Test.startTest();
        AbsFieldCreatorTypes.CreateFieldResult created =
            AbsFieldCreatorController.createCustomField(requestJson);
        AbsFieldCreatorTypes.CreateFieldResult createdWithSession =
            AbsFieldCreatorController.createCustomFieldWithSession(
                requestJson,
                'bridge-session'
            );
        AbsFieldCreatorTypes.DeleteFieldsResult deleted =
            AbsFieldCreatorController.deleteCustomFields(
                new List<String>{ 'Account.Install_Date__c' }
            );
        AbsFieldCreatorTypes.DeleteFieldsResult deletedWithSession =
            AbsFieldCreatorController.deleteCustomFieldsWithSession(
                new List<String>{ 'Account.Install_Date__c' },
                'bridge-session'
            );
        AbsFieldCreatorTypes.FieldPermissionResult permissionResult =
            AbsFieldCreatorController.upsertFieldPermissions(
                '{"parentIds":[],"fields":["Account.Install_Date__c"],"permissionsRead":true,"permissionsEdit":false}'
            );
        List<AbsFieldCreatorTypes.FieldPermissionStatus> statuses =
            AbsFieldCreatorController.verifyFieldPermissions(
                new List<String>(),
                new List<String>()
            );
        List<AbsFieldCreatorTypes.ExistingFieldResult> existing =
            AbsFieldCreatorController.checkExistingCustomFields(
                new List<String>{ 'Account.Name' }
            );
        Test.stopTest();

        System.assertEquals(true, created.success);
        System.assertEquals(true, createdWithSession.success);
        System.assertEquals(true, deleted.success);
        System.assertEquals(true, deletedWithSession.success);
        System.assertEquals('Missing parentIds.', permissionResult.error);
        System.assertEquals(0, statuses.size());
        System.assertEquals(true, existing[0].exists);
    }

    @IsTest
    static void exposesScoutMethods() {
        AbsProjectTemplateCreatorScoutService.namedCredentialNameOverride = 'Abs_Scout_Test';
        AbsProjectTemplateCreatorScoutService.agentIdOverride = 'sitetracker';
        AbsProjectTemplateCreatorScoutService.modelOverride = null;
        AbsProjectTemplateCreatorScoutService.conversationIdOverride = 'conversation-test';
        AbsProjectTemplateCreatorScoutService.traceIdOverride = 'trace-test';
        ScoutMock mock = new ScoutMock();
        Test.setMock(HttpCalloutMock.class, mock);

        AbsFieldCreatorTypes.ScoutAccessStatus accessStatus =
            AbsFieldCreatorController.getScoutAccessStatus();

        Test.startTest();
        AbsFieldCreatorTypes.ScoutResponse rows =
            AbsFieldCreatorController.generateScoutRows(
                'Create install fields.',
                '{"objects":["Account"]}'
            );
        AbsFieldCreatorTypes.ScoutResponse formula =
            AbsFieldCreatorController.generateScoutFormula(
                'Create a formula.',
                '{"api":"Install_Score__c"}'
            );
        AbsFieldCreatorTypes.ScoutResponse enhanced =
            AbsFieldCreatorController.enhanceScoutPrompt(
                'Create install fields.',
                '{"aiMode":"build-core"}',
                'build-core'
            );
        Test.stopTest();

        System.assertNotEquals(null, accessStatus.namedCredentialName);
        System.assert(rows.text.contains('Install Score'));
        System.assert(formula.text.contains('Install Score'));
        System.assert(enhanced.text.contains('Install Score'));
        System.assert(mock.bodies[0].contains('Return an array of field row objects.'));
        System.assert(mock.bodies[1].contains('Return one object with keys formula'));
        System.assert(mock.bodies[2].contains('Return only the improved request text.'));
    }

    @IsTest
    static void wrapsServiceErrorsAsAuraHandled() {
        try {
            AbsFieldCreatorController.describeObject('Missing_Object__c');
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }

        try {
            AbsFieldCreatorController.createCustomField('');
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }

        try {
            AbsFieldCreatorController.deleteCustomFields(
                new List<String>{ 'Account.Missing_Field__c' }
            );
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }

        try {
            AbsFieldCreatorController.generateScoutRows('', '{}');
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }

        try {
            AbsFieldCreatorController.generateScoutFormula('', '{}');
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }

    private class FieldCreatorHttpMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);

            if (request.getEndpoint().contains('/tooling/query')) {
                response.setHeader('Content-Type', 'application/json');
                response.setBody(
                    '{"records":[{"Id":"00N000000000001AAA","EntityDefinitionId":"01I000000000001AAA"}]}'
                );
                return response;
            }

            response.setHeader('Content-Type', 'text/xml');
            if (request.getEndpoint().contains('/services/Soap/m/')) {
                if (request.getBody().contains('deleteMetadata')) {
                    response.setBody(
                        '<Envelope><Body><deleteMetadataResponse><result><success>true</success><fullName>Account.Install_Date__c</fullName></result></deleteMetadataResponse></Body></Envelope>'
                    );
                    return response;
                }
                response.setBody(
                    '<Envelope><Body><createMetadataResponse><result><success>true</success><fullName>Account.Install_Date__c</fullName><id>00N000000000001AAA</id></result></createMetadataResponse></Body></Envelope>'
                );
                return response;
            }

            response.setBody('{}');
            return response;
        }
    }

    private class ScoutMock implements HttpCalloutMock {
        public List<String> bodies = new List<String>();

        public HttpResponse respond(HttpRequest request) {
            bodies.add(request.getBody());
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setHeader('Content-Type', 'text/event-stream');
            response.setBody(
                'data: {"type":"token","content":"[{\\\"label\\\":\\\"Install Score\\\",\\\"api\\\":\\\"Install_Score__c\\\"}]"}\n' +
                'data: [DONE]\n'
            );
            return response;
        }
    }
}
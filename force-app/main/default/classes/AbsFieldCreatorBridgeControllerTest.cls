@IsTest
private class AbsFieldCreatorBridgeControllerTest {
    @IsTest
    static void delegatesCreateAndDeleteThroughController() {
        AbsFieldCreatorService.sessionIdOverride = null;
        AbsFieldCreatorService.orgBaseUrlOverride = 'https://example.my.salesforce.com';
        Test.setMock(HttpCalloutMock.class, new BridgeHttpMock());

        AbsFieldCreatorTypes.FieldRow field = new AbsFieldCreatorTypes.FieldRow();
        field.label = 'Bridge Date';
        field.api = 'Bridge_Date__c';
        field.type = 'Date';

        AbsFieldCreatorTypes.CreateFieldRequest request =
            new AbsFieldCreatorTypes.CreateFieldRequest();
        request.objectApiName = 'Account';
        request.field = field;

        Test.startTest();
        AbsFieldCreatorTypes.CreateFieldResult created =
            AbsFieldCreatorBridgeController.createCustomFieldWithSession(
                JSON.serialize(request),
                'bridge-session'
            );
        AbsFieldCreatorTypes.DeleteFieldsResult deleted =
            AbsFieldCreatorBridgeController.deleteCustomFieldsWithSession(
                new List<String>{ 'Account.Bridge_Date__c' },
                'bridge-session'
            );
        Test.stopTest();

        System.assertEquals(true, created.success);
        System.assertEquals('Account.Bridge_Date__c', created.fullName);
        System.assertEquals(true, deleted.success);
        System.assertEquals(1, deleted.deleted.size());
    }

    @IsTest
    static void delegatesLegacyRemoteActionsThroughController() {
        AbsFieldCreatorService.sessionIdOverride = 'test-session';
        AbsFieldCreatorService.orgBaseUrlOverride = 'https://example.my.salesforce.com';
        Test.setMock(HttpCalloutMock.class, new BridgeHttpMock());

        AbsFieldCreatorTypes.FieldRow field = new AbsFieldCreatorTypes.FieldRow();
        field.label = 'Bridge Date';
        field.api = 'Bridge_Date__c';
        field.type = 'Date';

        AbsFieldCreatorTypes.CreateFieldRequest request =
            new AbsFieldCreatorTypes.CreateFieldRequest();
        request.objectApiName = 'Account';
        request.field = field;

        Test.startTest();
        AbsFieldCreatorTypes.CreateFieldResult created =
            AbsFieldCreatorBridgeController.createCustomField(JSON.serialize(request));
        AbsFieldCreatorTypes.DeleteFieldsResult deleted =
            AbsFieldCreatorBridgeController.deleteCustomFields(
                new List<String>{ 'Account.Bridge_Date__c' }
            );
        Test.stopTest();

        System.assertEquals(true, created.success);
        System.assertEquals('Account.Bridge_Date__c', created.fullName);
        System.assertEquals(true, deleted.success);
        System.assertEquals(1, deleted.deleted.size());
    }

    private class BridgeHttpMock implements HttpCalloutMock {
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
            if (request.getBody() != null && request.getBody().contains('deleteMetadata')) {
                response.setBody(
                    '<Envelope><Body><deleteMetadataResponse><result><success>true</success><fullName>Account.Bridge_Date__c</fullName></result></deleteMetadataResponse></Body></Envelope>'
                );
            } else {
                response.setBody(
                    '<Envelope><Body><createMetadataResponse><result><success>true</success><fullName>Account.Bridge_Date__c</fullName><id>00N000000000001AAA</id></result></createMetadataResponse></Body></Envelope>'
                );
            }
            return response;
        }
    }
}
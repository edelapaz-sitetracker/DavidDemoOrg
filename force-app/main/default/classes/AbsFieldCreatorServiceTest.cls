@IsTest
private class AbsFieldCreatorServiceTest {
    @IsTest
    static void listsObjectsAndDescribesFields() {
        AbsFieldCreatorService service = new AbsFieldCreatorService();

        List<AbsFieldCreatorTypes.ObjectOption> objects = service.listObjects();
        AbsFieldCreatorTypes.DescribeResult accountDescribe =
            service.describeObject('Account');

        System.assert(!objects.isEmpty(), 'Expected objects.');
        System.assertEquals('Account', accountDescribe.apiName);
        System.assert(!accountDescribe.fields.isEmpty(), 'Expected fields.');
    }

    @IsTest
    static void listObjectsExcludesNonFieldConfigObjects() {
        List<AbsFieldCreatorTypes.ObjectOption> objects =
            new AbsFieldCreatorService().listObjects();
        Set<String> apiNames = new Set<String>();

        for (AbsFieldCreatorTypes.ObjectOption option : objects) {
            String apiLower = option.apiName == null
                ? ''
                : option.apiName.toLowerCase();
            String labelLower = option.label == null
                ? ''
                : option.label.toLowerCase();
            apiNames.add(option.apiName);

            System.assert(
                !apiLower.endsWith('share'),
                'Share objects should not be listed: ' + option.apiName
            );
            System.assert(
                !labelLower.startsWith('share:'),
                'Share label objects should not be listed: ' + option.label
            );
            System.assert(
                !apiLower.endsWith('history') && !apiLower.endsWith('feed'),
                'History and feed objects should not be listed: ' + option.apiName
            );
        }

        System.assertEquals(
            false,
            apiNames.contains('RecordType'),
            'RecordType should not appear as a field creation target.'
        );
        System.assertEquals(
            false,
            apiNames.contains('FeedItem'),
            'FeedItem should not appear as a field creation target.'
        );
    }

    @IsTest
    static void createsCustomFieldWithMetadataSoap() {
        AbsFieldCreatorService.sessionIdOverride = 'test-session';
        AbsFieldCreatorService.orgBaseUrlOverride = 'https://example.my.salesforce.com';
        Test.setMock(HttpCalloutMock.class, new FieldCreatorHttpMock('create'));

        AbsFieldCreatorTypes.CreateFieldRequest request =
            new AbsFieldCreatorTypes.CreateFieldRequest();
        request.objectApiName = 'Account';
        request.field = new AbsFieldCreatorTypes.FieldRow();
        request.field.label = 'Install Date';
        request.field.api = 'Install_Date__c';
        request.field.type = 'Date';

        Test.startTest();
        AbsFieldCreatorTypes.CreateFieldResult result =
            new AbsFieldCreatorService().createCustomField(request);
        Test.stopTest();

        System.assertEquals(true, result.success);
        System.assertEquals(false, result.exists);
        System.assertEquals('Account.Install_Date__c', result.fullName);
        System.assert(result.setupUrl.contains('/lightning/setup/ObjectManager/'));
    }

    @IsTest
    static void treatsDuplicateCustomFieldAsExisting() {
        AbsFieldCreatorService.sessionIdOverride = 'test-session';
        AbsFieldCreatorService.orgBaseUrlOverride = 'https://example.my.salesforce.com';
        Test.setMock(HttpCalloutMock.class, new FieldCreatorHttpMock('duplicate'));

        AbsFieldCreatorTypes.CreateFieldRequest request =
            new AbsFieldCreatorTypes.CreateFieldRequest();
        request.objectApiName = 'Account';
        request.field = new AbsFieldCreatorTypes.FieldRow();
        request.field.label = 'Install Date';
        request.field.api = 'Install_Date__c';
        request.field.type = 'Text';

        Test.startTest();
        AbsFieldCreatorTypes.CreateFieldResult result =
            new AbsFieldCreatorService().createCustomField(request);
        Test.stopTest();

        System.assertEquals(true, result.success);
        System.assertEquals(true, result.exists);
    }

    @IsTest
    static void deletesCustomFieldsWithMetadataSoap() {
        AbsFieldCreatorService.sessionIdOverride = 'test-session';
        AbsFieldCreatorService.orgBaseUrlOverride = 'https://example.my.salesforce.com';
        Test.setMock(HttpCalloutMock.class, new FieldCreatorHttpMock('delete'));

        Test.startTest();
        AbsFieldCreatorTypes.DeleteFieldsResult result =
            new AbsFieldCreatorService().deleteCustomFields(
                new List<String>{ 'Account.Install_Date__c' }
            );
        Test.stopTest();

        System.assertEquals(true, result.success);
        System.assertEquals(1, result.deleted.size());
    }

    @IsTest
    static void checksExistingFieldsFromDescribe() {
        List<AbsFieldCreatorTypes.ExistingFieldResult> result =
            new AbsFieldCreatorService().checkExistingCustomFields(
                new List<String>{ 'Account.Name', 'Account.Not_A_Field__c' }
            );

        Map<String, Boolean> byName = new Map<String, Boolean>();
        for (AbsFieldCreatorTypes.ExistingFieldResult row : result) {
            byName.put(row.fullName, row.exists);
        }

        System.assertEquals(true, byName.get('Account.Name'));
        System.assertEquals(false, byName.get('Account.Not_A_Field__c'));
    }

    @IsTest
    static void upsertsFieldPermissions() {
        PermissionSet permissionSet = new PermissionSet(
            Name = 'AbsFcTest' + String.valueOf(Math.abs(Crypto.getRandomInteger())),
            Label = 'Abs Field Creator Test'
        );
        insert permissionSet;

        AbsFieldCreatorTypes.FieldPermissionRequest request =
            new AbsFieldCreatorTypes.FieldPermissionRequest();
        request.parentIds = new List<String>{ permissionSet.Id };
        request.fields = new List<String>{ 'Account.Description' };
        request.permissionsRead = true;
        request.permissionsEdit = true;

        Test.startTest();
        AbsFieldCreatorTypes.FieldPermissionResult result =
            new AbsFieldCreatorService().upsertFieldPermissions(request);
        Test.stopTest();

        System.assertEquals(true, result.success, String.join(result.errors, '; '));
        System.assertEquals(1, result.created + result.updated + result.skipped);
    }

    @IsTest
    static void verifiesPermissionStatusAndValidationPaths() {
        AbsFieldCreatorService service = new AbsFieldCreatorService();

        System.assertEquals(0, service.verifyFieldPermissions(null, null).size());
        System.assertEquals(
            true,
            service.deleteCustomFields(new List<String>()).success
        );

        System.assertEquals(
            'Missing request.',
            service.upsertFieldPermissions(null).error
        );

        AbsFieldCreatorTypes.FieldPermissionRequest missingParents =
            new AbsFieldCreatorTypes.FieldPermissionRequest();
        missingParents.fields = new List<String>{ 'Account.Description' };
        missingParents.permissionsRead = true;
        System.assertEquals(
            'Missing parentIds.',
            service.upsertFieldPermissions(missingParents).error
        );

        AbsFieldCreatorTypes.FieldPermissionRequest missingFields =
            new AbsFieldCreatorTypes.FieldPermissionRequest();
        missingFields.parentIds = new List<String>{ [SELECT Id FROM PermissionSet LIMIT 1].Id };
        missingFields.permissionsRead = true;
        System.assertEquals(
            'Missing fields.',
            service.upsertFieldPermissions(missingFields).error
        );

        AbsFieldCreatorTypes.FieldPermissionRequest missingAccess =
            new AbsFieldCreatorTypes.FieldPermissionRequest();
        missingAccess.parentIds = missingFields.parentIds;
        missingAccess.fields = new List<String>{ 'Account.Description' };
        System.assertEquals(
            'At least one permission must be selected.',
            service.upsertFieldPermissions(missingAccess).error
        );
        System.assertEquals(
            true,
            AbsFieldCreatorService.isLicenseSObjectTypeErrorMessage(
                'The user license doesn\'t allow the SobjectType: Account'
            )
        );
        System.assertEquals(
            false,
            AbsFieldCreatorService.isLicenseSObjectTypeErrorMessage(
                'Required fields are missing.'
            )
        );
        AbsFieldCreatorTypes.FieldPermissionResult warningResult =
            new AbsFieldCreatorTypes.FieldPermissionResult();
        AbsFieldCreatorService.addLicenseWarning(warningResult, 'Account', 'profile');
        AbsFieldCreatorService.addLicenseWarning(warningResult, 'Account', 'profile');
        System.assertEquals(1, warningResult.warnings.size());
        System.assert(
            warningResult.warnings[0].contains('profile access rows') &&
                warningResult.warnings[0].contains('assigned user license'),
            warningResult.warnings[0]
        );

        try {
            service.describeObject('Missing_Object__c');
            System.assert(false, 'Expected missing object to fail.');
        } catch (AbsFieldCreatorService.FieldCreatorException ex) {
            System.assert(ex.getMessage().contains('Object not found'));
        }

        try {
            service.createCustomField(null);
            System.assert(false, 'Expected null create request to fail.');
        } catch (AbsFieldCreatorService.FieldCreatorException ex) {
            System.assertEquals('Missing request.', ex.getMessage());
        }

        AbsFieldCreatorTypes.CreateFieldRequest invalidRequest =
            buildCreateRequest('Account', field('Bad Api', 'Bad_Api', 'Text'));
        try {
            service.createCustomField(invalidRequest);
            System.assert(false, 'Expected non-custom field API to fail.');
        } catch (AbsFieldCreatorService.FieldCreatorException ex) {
            System.assert(ex.getMessage().contains('__c'));
        }
    }

    @IsTest
    static void createsMetadataForSupportedFieldShapes() {
        setMetadataOverrides();
        FieldCreatorHttpMock mock = new FieldCreatorHttpMock('create');
        Test.setMock(HttpCalloutMock.class, mock);
        AbsFieldCreatorService service = new AbsFieldCreatorService();

        AbsFieldCreatorTypes.FieldRow textField = field('Install Code', 'Install_Code__c', 'Text');
        textField.length = 80;
        textField.required = true;
        textField.unique = true;
        textField.externalId = true;
        textField.helpText = 'Installer visible code';
        textField.description = 'Created by Field Creator';

        AbsFieldCreatorTypes.FieldRow longText =
            field('Install Notes', 'Install_Notes__c', 'Textarea');
        longText.length = 500;

        AbsFieldCreatorTypes.FieldRow numberField =
            field('Install Score', 'Install_Score__c', 'Number');
        numberField.length = 12;
        numberField.scale = 3;

        AbsFieldCreatorTypes.FieldRow percentField =
            field('Install Percent', 'Install_Percent__c', 'Percent');
        percentField.length = 8;

        AbsFieldCreatorTypes.FieldRow currencyField =
            field('Install Cost', 'Install_Cost__c', 'Currency');
        currencyField.length = 14;
        currencyField.scale = 2;

        AbsFieldCreatorTypes.FieldRow checkboxField =
            field('Install Ready', 'Install_Ready__c', 'Checkbox');

        AbsFieldCreatorTypes.FieldRow picklistField =
            field('Install Status', 'Install_Status__c', 'Picklist');
        picklistField.picklistValues = 'New, Active; Active | Closed';

        AbsFieldCreatorTypes.FieldRow multiPicklist =
            field('Install Flags', 'Install_Flags__c', 'Multiselect Picklist');
        multiPicklist.picklistValues = 'Fiber\nPermitting\nCloseout';

        AbsFieldCreatorTypes.FieldRow lookupField =
            field('Install Account', 'Install_Account__c', 'Lookup');
        lookupField.referenceTo = 'Account';

        AbsFieldCreatorTypes.FieldRow masterField =
            field('Install Parent', 'Install_Parent__c', 'MasterDetail');
        masterField.referenceTo = 'Account';

        AbsFieldCreatorTypes.FieldRow formulaField =
            field('Install Formula', 'Install_Formula__c', 'Formula');
        formulaField.formula = 'Install_Score__c * 2';
        formulaField.formulaReturnType = 'Number';
        formulaField.scale = 0;

        Test.startTest();
        service.createCustomField(buildCreateRequest('Account', textField));
        service.createCustomField(buildCreateRequest('Account', longText));
        service.createCustomField(buildCreateRequest('Account', numberField));
        service.createCustomField(buildCreateRequest('Account', percentField));
        service.createCustomField(buildCreateRequest('Account', currencyField));
        service.createCustomField(buildCreateRequest('Account', checkboxField));
        service.createCustomField(buildCreateRequest('Account', picklistField));
        service.createCustomField(buildCreateRequest('Account', multiPicklist));
        service.createCustomField(buildCreateRequest('Account', lookupField));
        service.createCustomField(buildCreateRequest('Widget__c', masterField));
        service.createCustomField(buildCreateRequest('Account', formulaField));
        Test.stopTest();

        String bodies = String.join(mock.bodies, '\n');
        System.assert(bodies.contains('<met:type>Text</met:type>'));
        System.assert(bodies.contains('<met:type>LongTextArea</met:type>'));
        System.assert(bodies.contains('<met:type>Number</met:type>'));
        System.assert(bodies.contains('<met:type>Percent</met:type>'));
        System.assert(bodies.contains('<met:type>Currency</met:type>'));
        System.assert(bodies.contains('<met:type>Checkbox</met:type>'));
        System.assert(bodies.contains('<met:type>Picklist</met:type>'));
        System.assert(bodies.contains('<met:type>MultiselectPicklist</met:type>'));
        System.assert(bodies.contains('<met:referenceTo>Account</met:referenceTo>'));
        System.assert(bodies.contains('<met:relationshipOrder>0</met:relationshipOrder>'));
        System.assert(bodies.contains('<met:formula>Install_Score__c * 2</met:formula>'));
        System.assert(bodies.contains('<met:inlineHelpText>Installer visible code</met:inlineHelpText>'));
        System.assert(!bodies.contains('<met:fullName>null</met:fullName>'));
        assertAppearsBeforeInAnyBody(mock.bodies, '<met:description>', '<met:label>');
        assertAppearsBeforeInAnyBody(mock.bodies, '<met:externalId>', '<met:label>');
        assertAppearsBeforeInAnyBody(
            mock.bodies,
            '<met:type>Text</met:type>',
            '<met:unique>'
        );
        assertAppearsBeforeInAnyBody(
            mock.bodies,
            '<met:type>LongTextArea</met:type>',
            '<met:visibleLines>'
        );
        assertAppearsBeforeInAnyBody(mock.bodies, '<met:defaultValue>', '<met:label>');
        assertAppearsBeforeInAnyBody(
            mock.bodies,
            '<met:type>Picklist</met:type>',
            '<met:valueSet>'
        );
        assertAppearsBeforeInAnyBody(mock.bodies, '<met:deleteConstraint>', '<met:label>');
        assertAppearsBeforeInAnyBody(
            mock.bodies,
            '<met:relationshipLabel>',
            '<met:relationshipName>'
        );
    }

    @IsTest
    static void handlesRelationshipAndMetadataFailures() {
        AbsFieldCreatorService service = new AbsFieldCreatorService();

        AbsFieldCreatorTypes.CreateFieldResult standardMaster =
            service.createCustomField(
                buildCreateRequest(
                    'Account',
                    field('Parent Install', 'Parent_Install__c', 'MasterDetail')
                )
            );
        System.assertEquals(false, standardMaster.success);
        System.assert(standardMaster.error.contains('custom objects'));

        AbsFieldCreatorTypes.CreateFieldResult missingReference =
            service.createCustomField(
                buildCreateRequest(
                    'Account',
                    field('Install Lookup', 'Install_Lookup__c', 'Lookup')
                )
            );
        System.assertEquals(false, missingReference.success);
        System.assert(missingReference.error.contains('referenceTo'));

        setMetadataOverrides();
        Test.setMock(HttpCalloutMock.class, new FieldCreatorHttpMock('deletePartial'));
        AbsFieldCreatorTypes.DeleteFieldsResult deleteResult =
            service.deleteCustomFields(
                new List<String>{ 'Account.Install_A__c', 'Account.Install_B__c' }
            );
        System.assertEquals(false, deleteResult.success);
        System.assertEquals(1, deleteResult.deleted.size());
        System.assertEquals(1, deleteResult.errors.size());

        Test.setMock(HttpCalloutMock.class, new FieldCreatorHttpMock('deleteEmpty'));
        AbsFieldCreatorTypes.DeleteFieldsResult emptyDeleteResult =
            service.deleteCustomFields(new List<String>{ 'Account.Install_A__c' });
        System.assertEquals(false, emptyDeleteResult.success);
        System.assert(
            emptyDeleteResult.errors[0].contains('no delete result'),
            emptyDeleteResult.errors[0]
        );

        Test.setMock(HttpCalloutMock.class, new FieldCreatorHttpMock('soapFault'));
        try {
            service.createCustomField(
                buildCreateRequest('Account', field('Fault Field', 'Fault_Field__c', 'Text'))
            );
            System.assert(false, 'Expected SOAP fault to fail.');
        } catch (AbsFieldCreatorService.FieldCreatorException ex) {
            System.assert(ex.getMessage().contains('Broken metadata request'));
        }
    }

    @IsTest
    static void generatesScoutRowsAndFormulaPrompts() {
        setScoutOverrides();
        ScoutMock mock = new ScoutMock();
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        AbsFieldCreatorTypes.ScoutResponse rows =
            new AbsFieldCreatorService().generateScoutRows(
                'Create install fields.',
                '{"objects":["Account"]}'
            );
        AbsFieldCreatorTypes.ScoutResponse formulaRows =
            new AbsFieldCreatorService().generateScoutRows(
                'Create calculated install fields.',
                '{"aiMode":"build-formula","objects":["Account"]}'
            );
        AbsFieldCreatorTypes.ScoutResponse formula =
            new AbsFieldCreatorService().generateScoutFormula(
                'Create a score formula.',
                '{"api":"Install_Score__c"}'
            );
        Test.stopTest();

        System.assert(rows.text.contains('Install Score'));
        System.assert(formulaRows.text.contains('Install Score'));
        System.assert(formula.text.contains('Install Score'));
        System.assertEquals('conversation-test', rows.conversationId);
        System.assertEquals('trace-test', rows.traceId);
        System.assert(mock.bodies[0].contains('Allowed keys: objectApi'));
        System.assert(mock.bodies[1].contains('Generate only Formula field rows'));
        System.assert(mock.bodies[2].contains('Return one object with keys formula'));
    }

    @IsTest
    static void typeContainersAndComparatorsExposeDefaults() {
        AbsFieldCreatorTypes.ObjectOption objectLeft =
            new AbsFieldCreatorTypes.ObjectOption();
        objectLeft.apiName = 'B__c';
        objectLeft.label = 'Bravo';
        objectLeft.keyPrefix = 'a00';
        objectLeft.custom = true;
        objectLeft.createable = true;
        objectLeft.updateable = true;
        objectLeft.deletable = true;
        AbsFieldCreatorTypes.ObjectOption objectRight =
            new AbsFieldCreatorTypes.ObjectOption();
        objectRight.apiName = 'A__c';
        objectRight.label = 'Alpha';
        System.assert(objectLeft.compareTo(objectRight) > 0);
        System.assert(new AbsFieldCreatorTypes.ObjectOption().compareTo(null) == 0);

        AbsFieldCreatorTypes.FieldInfo fieldLeft =
            new AbsFieldCreatorTypes.FieldInfo();
        fieldLeft.apiName = 'B__c';
        fieldLeft.label = 'Bravo';
        fieldLeft.type = 'Text';
        fieldLeft.custom = true;
        fieldLeft.calculated = true;
        fieldLeft.createable = true;
        fieldLeft.updateable = true;
        fieldLeft.nillable = true;
        fieldLeft.length = 80;
        fieldLeft.precision = 18;
        fieldLeft.scale = 2;
        fieldLeft.inlineHelpText = 'Help';
        fieldLeft.description = 'Description';
        fieldLeft.relationshipName = 'Account';
        fieldLeft.referenceTo.add('Account');
        fieldLeft.picklistValues.add('Active');
        AbsFieldCreatorTypes.FieldInfo fieldRight =
            new AbsFieldCreatorTypes.FieldInfo();
        fieldRight.apiName = 'A__c';
        fieldRight.label = 'Alpha';
        System.assert(fieldLeft.compareTo(fieldRight) > 0);
        System.assert(new AbsFieldCreatorTypes.FieldInfo().compareTo(null) == 0);

        AbsFieldCreatorTypes.DescribeResult describeResult =
            new AbsFieldCreatorTypes.DescribeResult();
        describeResult.apiName = 'Account';
        describeResult.label = 'Account';
        describeResult.fields.add(fieldLeft);

        AbsFieldCreatorTypes.GrantTarget grantLeft =
            new AbsFieldCreatorTypes.GrantTarget();
        grantLeft.id = '0PS000000000001';
        grantLeft.name = 'Bravo';
        grantLeft.label = 'Bravo';
        grantLeft.isOwnedByProfile = true;
        grantLeft.profileId = '00e000000000001';
        grantLeft.profileName = 'System Administrator';
        grantLeft.isCustom = true;
        grantLeft.namespacePrefix = '';
        grantLeft.licenseName = 'Salesforce';
        AbsFieldCreatorTypes.GrantTarget grantRight =
            new AbsFieldCreatorTypes.GrantTarget();
        grantRight.name = 'Alpha';
        grantRight.label = 'Alpha';
        System.assert(grantLeft.compareTo(grantRight) > 0);
        System.assert(new AbsFieldCreatorTypes.GrantTarget().compareTo(null) == 0);

        AbsFieldCreatorTypes.GrantTargetsResult grantTargets =
            new AbsFieldCreatorTypes.GrantTargetsResult();
        grantTargets.permissionSets.add(grantLeft);
        grantTargets.profiles.add(grantRight);

        AbsFieldCreatorTypes.FieldRow row = field('Install Date', 'Install_Date__c', 'Date');
        row.objectApi = 'Account';
        row.objectLabel = 'Account';
        row.length = 18;
        row.scale = 0;
        row.picklistValues = 'New';
        row.referenceTo = 'Account';
        row.childRelationshipName = 'Account_Installs';
        row.helpText = 'Help';
        row.description = 'Description';
        row.formula = 'TODAY()';
        row.formulaReturnType = 'Date';
        row.required = true;
        row.unique = true;
        row.externalId = true;

        AbsFieldCreatorTypes.CreateFieldRequest createRequest =
            buildCreateRequest('Account', row);
        AbsFieldCreatorTypes.CreateFieldResult createResult =
            new AbsFieldCreatorTypes.CreateFieldResult();
        createResult.success = true;
        createResult.exists = true;
        createResult.id = '00N000000000001AAA';
        createResult.fullName = 'Account.Install_Date__c';
        createResult.setupUrl = '/setup';
        createResult.message = 'Created';
        createResult.error = '';

        AbsFieldCreatorTypes.DeleteFieldsResult deleteResult =
            new AbsFieldCreatorTypes.DeleteFieldsResult();
        deleteResult.success = true;
        deleteResult.deleted.add('Account.Install_Date__c');
        deleteResult.errors.add('Skipped');
        deleteResult.message = 'Deleted';

        AbsFieldCreatorTypes.FieldPermissionRequest permissionRequest =
            new AbsFieldCreatorTypes.FieldPermissionRequest();
        permissionRequest.parentIds.add('0PS000000000001');
        permissionRequest.fields.add('Account.Install_Date__c');
        permissionRequest.permissionsRead = true;
        permissionRequest.permissionsEdit = true;

        AbsFieldCreatorTypes.FieldPermissionResult permissionResult =
            new AbsFieldCreatorTypes.FieldPermissionResult();
        permissionResult.success = true;
        permissionResult.created = 1;
        permissionResult.updated = 1;
        permissionResult.skipped = 1;
        permissionResult.warnings.add('Skipped profile access.');
        permissionResult.errors.add('Error');
        permissionResult.error = '';

        AbsFieldCreatorTypes.FieldPermissionStatus status =
            new AbsFieldCreatorTypes.FieldPermissionStatus();
        status.parentId = '0PS000000000001';
        status.field = 'Account.Install_Date__c';
        status.permissionsRead = true;
        status.permissionsEdit = true;

        AbsFieldCreatorTypes.ExistingFieldResult existing =
            new AbsFieldCreatorTypes.ExistingFieldResult();
        existing.fullName = 'Account.Name';
        existing.exists = true;

        AbsFieldCreatorTypes.ScoutResponse scout =
            new AbsFieldCreatorTypes.ScoutResponse();
        scout.text = '[]';
        scout.conversationId = 'conversation-test';
        scout.traceId = 'trace-test';

        System.assertEquals('Account', createRequest.objectApiName);
        System.assertEquals('Account.Name', existing.fullName);
        System.assertEquals('conversation-test', scout.conversationId);
        System.assertEquals(1, grantTargets.permissionSets.size());
        System.assertEquals(1, describeResult.fields.size());
    }

    private static AbsFieldCreatorTypes.CreateFieldRequest buildCreateRequest(
        String objectApiName,
        AbsFieldCreatorTypes.FieldRow row
    ) {
        AbsFieldCreatorTypes.CreateFieldRequest request =
            new AbsFieldCreatorTypes.CreateFieldRequest();
        request.objectApiName = objectApiName;
        request.field = row;
        return request;
    }

    private static AbsFieldCreatorTypes.FieldRow field(
        String label,
        String api,
        String type
    ) {
        AbsFieldCreatorTypes.FieldRow row = new AbsFieldCreatorTypes.FieldRow();
        row.label = label;
        row.api = api;
        row.type = type;
        return row;
    }

    private static void setMetadataOverrides() {
        AbsFieldCreatorService.sessionIdOverride = 'test-session';
        AbsFieldCreatorService.orgBaseUrlOverride = 'https://example.my.salesforce.com';
    }

    private static void setScoutOverrides() {
        AbsProjectTemplateCreatorScoutService.namedCredentialNameOverride = 'Abs_Scout_Test';
        AbsProjectTemplateCreatorScoutService.agentIdOverride = 'sitetracker';
        AbsProjectTemplateCreatorScoutService.modelOverride = null;
        AbsProjectTemplateCreatorScoutService.conversationIdOverride = 'conversation-test';
        AbsProjectTemplateCreatorScoutService.traceIdOverride = 'trace-test';
    }

    private static void assertAppearsBeforeInAnyBody(
        List<String> sources,
        String left,
        String right
    ) {
        for (String source : sources) {
            if (source != null && source.contains(left) && source.contains(right)) {
                assertAppearsBefore(source, left, right);
                return;
            }
        }
        System.assert(false, 'Expected to find ' + left + ' and ' + right + ' in one body.');
    }

    private static void assertAppearsBefore(String source, String left, String right) {
        Integer leftIndex = source.indexOf(left);
        Integer rightIndex = source.indexOf(right);
        System.assert(leftIndex >= 0, 'Expected to find ' + left);
        System.assert(rightIndex >= 0, 'Expected to find ' + right);
        System.assert(
            leftIndex < rightIndex,
            'Expected ' + left + ' to appear before ' + right
        );
    }

    private class FieldCreatorHttpMock implements HttpCalloutMock {
        private String mode;
        public List<String> bodies = new List<String>();

        FieldCreatorHttpMock(String mode) {
            this.mode = mode;
        }

        public HttpResponse respond(HttpRequest request) {
            if (request.getBody() != null) {
                bodies.add(request.getBody());
            }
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
            if (mode == 'soapFault') {
                response.setBody(
                    '<Envelope><Body><Fault><faultstring>Broken metadata request</faultstring></Fault></Body></Envelope>'
                );
                return response;
            }
            if (mode == 'deletePartial') {
                response.setBody(
                    '<Envelope><Body><deleteMetadataResponse>' +
                    '<result><success>true</success><fullName>Account.Install_A__c</fullName></result>' +
                    '<result><success>false</success><fullName>Account.Install_B__c</fullName><statusCode>FIELD_IN_USE</statusCode><message>Field in use</message></result>' +
                    '</deleteMetadataResponse></Body></Envelope>'
                );
                return response;
            }
            if (mode == 'deleteEmpty') {
                response.setBody(
                    '<Envelope><Body><deleteMetadataResponse></deleteMetadataResponse></Body></Envelope>'
                );
                return response;
            }
            if (mode == 'delete') {
                response.setBody(
                    '<Envelope><Body><deleteMetadataResponse><result><success>true</success><fullName>Account.Install_Date__c</fullName></result></deleteMetadataResponse></Body></Envelope>'
                );
                return response;
            }
            if (mode == 'duplicate') {
                response.setBody(
                    '<Envelope><Body><createMetadataResponse><result><success>false</success><statusCode>DUPLICATE_DEVELOPER_NAME</statusCode><message>There is already a field named Install_Date on Account.</message><fullName>Account.Install_Date__c</fullName></result></createMetadataResponse></Body></Envelope>'
                );
                return response;
            }

            response.setBody(
                '<Envelope><Body><createMetadataResponse><result><success>true</success><fullName>Account.Install_Date__c</fullName><id>00N000000000001AAA</id></result></createMetadataResponse></Body></Envelope>'
            );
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
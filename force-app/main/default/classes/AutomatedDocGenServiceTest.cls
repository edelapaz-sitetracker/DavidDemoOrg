@isTest
private class AutomatedDocGenServiceTest {

    private class DocGenCalloutMock implements HttpCalloutMock {
        private Boolean useRedirect;

        DocGenCalloutMock(Boolean useRedirect) {
            this.useRedirect = useRedirect;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            String endpoint = req.getEndpoint();

            if (endpoint != null && endpoint.endsWith('/services/oauth2/token')) {
                System.assertEquals('POST', req.getMethod());
                res.setStatusCode(200);
                res.setStatus('OK');
                res.setHeader('Content-Type', 'application/json');
                res.setBody('{"access_token":"token-123","token_type":"Bearer"}');
                return res;
            }

            if (endpoint != null && endpoint.contains('templateId=')) {
                System.assertEquals('GET', req.getMethod());
                System.assertEquals('*/*', req.getHeader('Accept'));

                if (useRedirect) {
                    res.setStatusCode(302);
                    res.setStatus('Found');
                    res.setHeader('Location', 'https://download.example.com/final-file');
                    res.setHeader('Set-Cookie', 'sid=abc123');
                    return res;
                }

                res.setStatusCode(200);
                res.setStatus('OK');
                res.setHeader('Content-Type', 'application/pdf');
                res.setBodyAsBlob(Blob.valueOf('PDF FILE DATA'));
                return res;
            }

            if (endpoint != null && endpoint.startsWith('https://download.example.com/')) {
                System.assertEquals('GET', req.getMethod());
                System.assertEquals('*/*', req.getHeader('Accept'));
                System.assertEquals('sid=abc123', req.getHeader('Cookie'));

                res.setStatusCode(200);
                res.setStatus('OK');
                res.setHeader('Content-Type', 'application/pdf');
                res.setBodyAsBlob(Blob.valueOf('REDIRECTED PDF FILE DATA'));
                return res;
            }

            System.assert(false, 'Unexpected endpoint in mock: ' + endpoint);
            return null;
        }
    }

    private static Account makeAccount() {
        Account a = new Account(Name = 'DocGen Test Account');
        insert a;
        return a;
    }

    private static Contact makeContact() {
        Contact c = new Contact(LastName = 'DocGen Test Contact');
        insert c;
        return c;
    }

    private static ContentVersion makeTemplate(String title) {
        ContentVersion cv = new ContentVersion();
        cv.Title = title;
        cv.PathOnClient = title + '.docx';
        cv.VersionData = Blob.valueOf('template bytes');
        cv.IsMajorVersion = true;
        insert cv;

        return [
            SELECT Id, Title, FileExtension, ContentDocumentId
            FROM ContentVersion
            WHERE Id = :cv.Id
        ];
    }

    private static String getAnyValidSettingsDeveloperName() {
        List<Automated_DocGen_Setting__mdt> settings = [
            SELECT DeveloperName, Client_Id__c, Client_Secret__c, Target_Url__c
            FROM Automated_DocGen_Setting__mdt
            WHERE Client_Id__c != null
            AND Client_Secret__c != null
            AND Target_Url__c != null
            LIMIT 1
        ];

        System.assert(
            !settings.isEmpty(),
            'Expected at least one Automated_DocGen_Setting__mdt record with Client_Id__c, Client_Secret__c, and Target_Url__c.'
        );

        return settings[0].DeveloperName;
    }

    private static AutomatedDocGenService.DocGenRequest makeValidRequest(Id launchRecordId) {
        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();
        req.launchRecordId = launchRecordId;
        req.attachToRecordId = null;
        req.templateTitle = 'My Template';
        req.documentName = 'Generated Scope';
        req.outputFormat = 'PDF';
        req.settingsDeveloperName = getAnyValidSettingsDeveloperName();
        return req;
    }

    @isTest
    static void testEnqueue_nullAndEmpty_returnNull() {
        System.assertEquals(null, AutomatedDocGenService.enqueue(null));
        System.assertEquals(
            null,
            AutomatedDocGenService.enqueue(new List<AutomatedDocGenService.DocGenRequest>())
        );
    }

    @isTest
    static void testEnqueue_nonEmpty_returnsJobId() {
        Account a = makeAccount();
        AutomatedDocGenService.DocGenRequest req = makeValidRequest(a.Id);

        Id jobId = AutomatedDocGenService.enqueue(
            new List<AutomatedDocGenService.DocGenRequest>{ req }
        );

        System.assertNotEquals(null, jobId);
    }

    @isTest
    static void testNormalizeRequests_trimsAndDefaults() {
        Account a = makeAccount();

        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();
        req.launchRecordId = a.Id;
        req.attachToRecordId = a.Id;
        req.templateTitle = '  My Template  ';
        req.documentName = '  My File  ';
        req.outputFormat = '  DOCX  ';
        req.settingsDeveloperName = '  CustomSettings  ';
        req.statusFieldApiName = '  AssistantName  ';
        req.messageFieldApiName = '  Description  ';
        req.lastRunFieldApiName = '  Birthdate  ';
        req.fileIdFieldApiName = '  Department  ';

        List<AutomatedDocGenService.DocGenRequest> normalized =
            AutomatedDocGenService.normalizeRequests(
                new List<AutomatedDocGenService.DocGenRequest>{ null, req }
            );

        System.assertEquals(1, normalized.size());
        System.assertEquals(a.Id, normalized[0].launchRecordId);
        System.assertEquals(a.Id, normalized[0].attachToRecordId);
        System.assertEquals('My Template', normalized[0].templateTitle);
        System.assertEquals('My File', normalized[0].documentName);
        System.assertEquals('docx', normalized[0].outputFormat);
        System.assertEquals('CustomSettings', normalized[0].settingsDeveloperName);
        System.assertEquals('AssistantName', normalized[0].statusFieldApiName);
        System.assertEquals('Description', normalized[0].messageFieldApiName);
        System.assertEquals('Birthdate', normalized[0].lastRunFieldApiName);
        System.assertEquals('Department', normalized[0].fileIdFieldApiName);
    }

    @isTest
    static void testResolveWritebackFieldApiNames_defaultsAndPartialOverrides() {
        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();

        System.assertEquals(false, AutomatedDocGenService.hasExplicitWritebackConfiguration(req));
        System.assertEquals(
            'Automated_DocGen_Status__c',
            AutomatedDocGenService.resolveStatusFieldApiName(req)
        );
        System.assertEquals(
            'Automated_DocGen_Message__c',
            AutomatedDocGenService.resolveMessageFieldApiName(req)
        );
        System.assertEquals(
            'Automated_DocGen_Last_Run__c',
            AutomatedDocGenService.resolveLastRunFieldApiName(req)
        );
        System.assertEquals(
            'Automated_DocGen_File_Id__c',
            AutomatedDocGenService.resolveFileIdFieldApiName(req)
        );

        req.statusFieldApiName = '  AssistantName  ';
        req.messageFieldApiName = '  Description  ';

        System.assertEquals(true, AutomatedDocGenService.hasExplicitWritebackConfiguration(req));
        System.assertEquals(
            'AssistantName',
            AutomatedDocGenService.resolveStatusFieldApiName(req)
        );
        System.assertEquals(
            'Description',
            AutomatedDocGenService.resolveMessageFieldApiName(req)
        );
        System.assertEquals(
            null,
            AutomatedDocGenService.resolveLastRunFieldApiName(req)
        );
        System.assertEquals(
            null,
            AutomatedDocGenService.resolveFileIdFieldApiName(req)
        );
    }

    @isTest
    static void testValidateResolvedRequest_errorsAndSuccess() {
        try {
            AutomatedDocGenService.validateResolvedRequest(null);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('Request was blank.'));
        }

        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();

        try {
            AutomatedDocGenService.validateResolvedRequest(req);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('launchRecordId is required'));
        }

        Account a = makeAccount();
        req.launchRecordId = a.Id;

        try {
            AutomatedDocGenService.validateResolvedRequest(req);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('templateTitle is required'));
        }

        req.templateTitle = 'Template A';

        try {
            AutomatedDocGenService.validateResolvedRequest(req);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('outputFormat is required'));
        }

        req.outputFormat = 'pdf';
        AutomatedDocGenService.validateResolvedRequest(req);
        System.assert(true);
    }

    @isTest
    static void testResolveHelpers() {
        Account a = makeAccount();

        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();
        req.launchRecordId = a.Id;

        System.assertEquals(a.Id, AutomatedDocGenService.resolveAttachToRecordId(req));
        System.assertEquals(a.Id, AutomatedDocGenService.resolveParentId(req));
        System.assertEquals('Account', AutomatedDocGenService.resolveParentType(req));

        req.attachToRecordId = a.Id;
        System.assertEquals(a.Id, AutomatedDocGenService.resolveAttachToRecordId(req));

        System.assertEquals(null, AutomatedDocGenService.resolveAttachToRecordId(null));
        System.assertEquals(null, AutomatedDocGenService.resolveParentId(null));
        System.assertEquals(null, AutomatedDocGenService.resolveParentType(null));
    }

    @isTest
    static void testResolveOutputFormat() {
        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();

        try {
            AutomatedDocGenService.resolveOutputFormat(req);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('outputFormat is required'));
        }

        req.outputFormat = '  PDF  ';
        System.assertEquals('pdf', AutomatedDocGenService.resolveOutputFormat(req));

        req.outputFormat = 'DoCx';
        System.assertEquals('docx', AutomatedDocGenService.resolveOutputFormat(req));

        req.outputFormat = 'xlsx';
        try {
            AutomatedDocGenService.resolveOutputFormat(req);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('Unsupported output format'));
        }
    }

    @isTest
    static void testResolveDocumentNameAndSafeResolve() {
        Account a = makeAccount();

        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();
        req.launchRecordId = a.Id;
        req.outputFormat = 'pdf';

        String generatedName = AutomatedDocGenService.resolveDocumentName(req, 'pdf');
        System.assert(generatedName.startsWith('Generated Document - '));
        System.assert(generatedName.endsWith('.pdf'));

        req.documentName = '  My Scope  ';
        System.assertEquals(
            'My Scope.docx',
            AutomatedDocGenService.resolveDocumentName(req, 'docx')
        );

        req.documentName = 'Already There.pdf';
        System.assertEquals(
            'Already There.pdf',
            AutomatedDocGenService.resolveDocumentName(req, 'pdf')
        );

        req.documentName = null;
        req.outputFormat = null;
        String safeName = AutomatedDocGenService.safeResolveDocumentNameForError(req);
        System.assert(safeName.endsWith('.pdf'));
    }

    @isTest
    static void testNormalizeTargetUrlAndFileHelpers() {
        System.assertEquals(
            'https://example.com/docgen',
            AutomatedDocGenService.normalizeTargetUrl(' https://example.com/docgen/// ')
        );

        try {
            AutomatedDocGenService.normalizeTargetUrl('   ');
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('Target_Url__c is missing'));
        }

        System.assertEquals(
            'file.pdf',
            AutomatedDocGenService.ensureFileExtension('file', 'pdf')
        );
        System.assertEquals(
            'file.docx',
            AutomatedDocGenService.ensureFileExtension('file.docx', 'pdf')
        );
        System.assertEquals(
            'file',
            AutomatedDocGenService.stripExtension('file.pdf')
        );
        System.assertEquals(
            'file',
            AutomatedDocGenService.stripExtension('file.docx')
        );
        System.assertEquals(
            'file.txt',
            AutomatedDocGenService.stripExtension('file.txt')
        );
    }

    @isTest
    static void testLooksLikeTextResponseBuildHttpErrorAndAbbreviate() {
        System.assertEquals(
            true,
            AutomatedDocGenService.looksLikeTextResponse('application/json')
        );
        System.assertEquals(
            true,
            AutomatedDocGenService.looksLikeTextResponse('text/html')
        );
        System.assertEquals(
            false,
            AutomatedDocGenService.looksLikeTextResponse('application/pdf')
        );
        System.assertEquals(
            false,
            AutomatedDocGenService.looksLikeTextResponse(null)
        );

        HttpResponse res = new HttpResponse();
        res.setStatusCode(500);
        res.setStatus('Server Error');
        res.setBody('something bad happened');

        String msg = AutomatedDocGenService.buildHttpErrorMessage(
            'DocGen request failed',
            res
        );
        System.assert(msg.contains('DocGen request failed'));
        System.assert(msg.contains('Status=500 Server Error'));
        System.assert(msg.contains('something bad happened'));

        System.assertEquals(null, AutomatedDocGenService.abbreviate(null, 10));
        System.assertEquals('abc', AutomatedDocGenService.abbreviate('abc', 10));
        System.assertEquals('ab...', AutomatedDocGenService.abbreviate('abcdef', 2));
    }

    @isTest
    static void testGetTemplatesByTitle_returnsLatestForRequestedTitle() {
        makeTemplate('Template One');
        makeTemplate('Template Two');

        AutomatedDocGenService.DocGenRequest req1 =
            new AutomatedDocGenService.DocGenRequest();
        req1.templateTitle = 'Template One';

        AutomatedDocGenService.DocGenRequest req2 =
            new AutomatedDocGenService.DocGenRequest();
        req2.templateTitle = 'Template Two';

        Map<String, ContentVersion> templates =
            AutomatedDocGenService.getTemplatesByTitle(
                new List<AutomatedDocGenService.DocGenRequest>{ req1, req2 }
            );

        System.assertEquals(2, templates.size());
        System.assertEquals('Template One', templates.get('Template One').Title);
        System.assertEquals('Template Two', templates.get('Template Two').Title);
    }

    @isTest
    static void testBuildGenerateEndpoint_containsExpectedParams() {
        Account a = makeAccount();

        String endpoint = AutomatedDocGenService.buildGenerateEndpoint(
            'https://example.com/docgen',
            '068000000000001AAA',
            a.Id,
            'Account',
            'My File.pdf',
            'pdf',
            'token-123'
        );

        System.assert(endpoint.startsWith('https://example.com/docgen?'));
        System.assert(endpoint.contains('templateId=068000000000001AAA'));
        System.assert(
            endpoint.contains(
                'parentId=' + EncodingUtil.urlEncode(String.valueOf(a.Id), 'UTF-8')
            )
        );
        System.assert(endpoint.contains('parentType=Account'));
        System.assert(
            endpoint.contains(
                'documentName=' + EncodingUtil.urlEncode('My File.pdf', 'UTF-8')
            )
        );
        System.assert(endpoint.contains('documentFormat=pdf'));
        System.assert(endpoint.contains('sessionId=token-123'));
        System.assert(endpoint.contains('pdf=1'));

        String docxEndpoint = AutomatedDocGenService.buildGenerateEndpoint(
            'https://example.com/docgen',
            '068000000000001AAA',
            a.Id,
            'Account',
            'My File.docx',
            'docx',
            'token-123'
        );

        System.assert(!docxEndpoint.contains('pdf=1'));
    }

    @isTest
    static void testSendGenerateRequest() {
        Test.setMock(HttpCalloutMock.class, new DocGenCalloutMock(false));

        Test.startTest();
        HttpResponse res = AutomatedDocGenService.sendGenerateRequest(
            new Http(),
            'https://example.com/docgen',
            '068000000000001AAA',
            '001000000000001AAA',
            'Account',
            'My File.pdf',
            'pdf',
            'token-123'
        );
        Test.stopTest();

        System.assertEquals(200, res.getStatusCode());
        System.assertEquals('application/pdf', res.getHeader('Content-Type'));
    }

    @isTest
    static void testExtractBinaryOrThrow_variants() {
        try {
            AutomatedDocGenService.extractBinaryOrThrow(null, 'stage1');
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('No response received during stage1'));
        }

        HttpResponse errorRes = new HttpResponse();
        errorRes.setStatusCode(500);
        errorRes.setStatus('Server Error');
        errorRes.setBody('boom');

        try {
            AutomatedDocGenService.extractBinaryOrThrow(errorRes, 'stage2');
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('Unexpected response during stage2'));
        }

        HttpResponse textRes = new HttpResponse();
        textRes.setStatusCode(200);
        textRes.setStatus('OK');
        textRes.setHeader('Content-Type', 'application/json');
        textRes.setBody('{"error":"bad"}');

        try {
            AutomatedDocGenService.extractBinaryOrThrow(textRes, 'stage3');
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('text/HTML instead of a file'));
        }

        HttpResponse emptyRes = new HttpResponse();
        emptyRes.setStatusCode(200);
        emptyRes.setStatus('OK');
        emptyRes.setHeader('Content-Type', 'application/pdf');
        emptyRes.setBodyAsBlob(Blob.valueOf(''));

        try {
            AutomatedDocGenService.extractBinaryOrThrow(emptyRes, 'stage4');
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('Downloaded file was empty'));
        }

        HttpResponse goodRes = new HttpResponse();
        goodRes.setStatusCode(200);
        goodRes.setStatus('OK');
        goodRes.setHeader('Content-Type', 'application/pdf');
        goodRes.setBodyAsBlob(Blob.valueOf('real file'));

        Blob downloaded = AutomatedDocGenService.extractBinaryOrThrow(goodRes, 'stage5');
        System.assertNotEquals(null, downloaded);
        System.assert(downloaded.size() > 0);
    }

    @isTest
    static void testExtractDownloadedFile_variants() {
        try {
            AutomatedDocGenService.extractDownloadedFile(new Http(), null);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('DocGen did not return a response'));
        }

        HttpResponse badRes = new HttpResponse();
        badRes.setStatusCode(500);
        badRes.setStatus('Server Error');
        badRes.setBody('bad response');

        try {
            AutomatedDocGenService.extractDownloadedFile(new Http(), badRes);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('DocGen request failed'));
        }

        HttpResponse redirectMissingLocation = new HttpResponse();
        redirectMissingLocation.setStatusCode(302);
        redirectMissingLocation.setStatus('Found');

        try {
            AutomatedDocGenService.extractDownloadedFile(new Http(), redirectMissingLocation);
            System.assert(false, 'Expected DocGenException.');
        } catch (AutomatedDocGenService.DocGenException e) {
            System.assert(e.getMessage().contains('no Location header was present'));
        }

        Test.setMock(HttpCalloutMock.class, new DocGenCalloutMock(true));

        HttpResponse redirectRes = new HttpResponse();
        redirectRes.setStatusCode(302);
        redirectRes.setStatus('Found');
        redirectRes.setHeader('Location', 'https://download.example.com/final-file');
        redirectRes.setHeader('Set-Cookie', 'sid=abc123');

        Test.startTest();
        Blob redirectBlob = AutomatedDocGenService.extractDownloadedFile(
            new Http(),
            redirectRes
        );
        Test.stopTest();

        System.assertNotEquals(null, redirectBlob);
        System.assert(redirectBlob.size() > 0);

        HttpResponse directRes = new HttpResponse();
        directRes.setStatusCode(200);
        directRes.setStatus('OK');
        directRes.setHeader('Content-Type', 'application/pdf');
        directRes.setBodyAsBlob(Blob.valueOf('direct file'));

        Blob directBlob = AutomatedDocGenService.extractDownloadedFile(new Http(), directRes);
        System.assertNotEquals(null, directBlob);
        System.assert(directBlob.size() > 0);
    }

    @isTest
    static void testPutIfFieldExistsAddLaunchRecordUpdateAndPersist() {
        Account a = makeAccount();

        SObject recordToUpdate = Account.SObjectType.newSObject(a.Id);
        Map<String, Schema.SObjectField> fields =
            Account.SObjectType.getDescribe().fields.getMap();

        Boolean changed = AutomatedDocGenService.putIfFieldExists(
            recordToUpdate,
            fields,
            'Name',
            'Updated Account Name'
        );

        System.assertEquals(true, changed);
        System.assertEquals(
            'Updated Account Name',
            (String) recordToUpdate.get('Name')
        );

        System.assertEquals(
            false,
            AutomatedDocGenService.putIfFieldExists(
                recordToUpdate,
                fields,
                'Definitely_Not_A_Field__c',
                'x'
            )
        );

        Map<String, List<SObject>> updatesByType = new Map<String, List<SObject>>();
        AutomatedDocGenService.addLaunchRecordUpdate(updatesByType, recordToUpdate);

        System.assertEquals(true, updatesByType.containsKey('Account'));
        System.assertEquals(1, updatesByType.get('Account').size());

        AutomatedDocGenService.persistLaunchRecordUpdates(updatesByType);

        Account refreshed = [SELECT Name FROM Account WHERE Id = :a.Id];
        System.assertEquals('Updated Account Name', refreshed.Name);
    }

    @isTest
    static void testBuildLaunchRecordStatusUpdate_noStatusFieldsReturnsNull() {
        Account a = makeAccount();

        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();
        req.launchRecordId = a.Id;

        AutomatedDocGenService.DocGenResult result = new AutomatedDocGenService.DocGenResult();
        result.success = true;
        result.message = 'done';
        result.contentDocumentId = '069000000000001AAA';

        SObject updateRecord = AutomatedDocGenService.buildLaunchRecordStatusUpdate(req, result);
        System.assertEquals(null, updateRecord);
    }

    @isTest
    static void testBuildLaunchRecordStatusUpdate_customConfiguredFields() {
        Contact c = makeContact();

        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();
        req.launchRecordId = c.Id;
        req.statusFieldApiName = 'AssistantName';
        req.messageFieldApiName = 'Description';
        req.lastRunFieldApiName = 'Birthdate';
        req.fileIdFieldApiName = 'Department';

        AutomatedDocGenService.DocGenResult result = new AutomatedDocGenService.DocGenResult();
        result.success = true;
        result.message = 'done';
        result.contentDocumentId = '069000000000001AAA';

        SObject updateRecord = AutomatedDocGenService.buildLaunchRecordStatusUpdate(req, result);

        System.assertNotEquals(null, updateRecord);
        System.assertEquals('Success', (String) updateRecord.get('AssistantName'));
        System.assertEquals('done', (String) updateRecord.get('Description'));
        System.assertEquals(System.today(), (Date) updateRecord.get('Birthdate'));
        System.assertEquals('069000000000001AAA', (String) updateRecord.get('Department'));

        Map<String, List<SObject>> updatesByType = new Map<String, List<SObject>>();
        AutomatedDocGenService.addLaunchRecordUpdate(updatesByType, updateRecord);
        AutomatedDocGenService.persistLaunchRecordUpdates(updatesByType);

        Contact refreshed = [
            SELECT AssistantName, Description, Birthdate, Department
            FROM Contact
            WHERE Id = :c.Id
        ];
        System.assertEquals('Success', refreshed.AssistantName);
        System.assertEquals('done', refreshed.Description);
        System.assertEquals(System.today(), refreshed.Birthdate);
        System.assertEquals('069000000000001AAA', refreshed.Department);
    }

    @isTest
    static void testBuildLaunchRecordStatusUpdate_customConfiguredFields_failureClearsFileId() {
        Contact c = makeContact();
        c.Department = 'OLDFILEID';
        update c;

        AutomatedDocGenService.DocGenRequest req = new AutomatedDocGenService.DocGenRequest();
        req.launchRecordId = c.Id;
        req.statusFieldApiName = 'AssistantName';
        req.messageFieldApiName = 'Description';
        req.lastRunFieldApiName = 'Birthdate';
        req.fileIdFieldApiName = 'Department';

        AutomatedDocGenService.DocGenResult result = new AutomatedDocGenService.DocGenResult();
        result.success = false;
        result.message = 'failed';
        result.contentDocumentId = null;

        SObject updateRecord = AutomatedDocGenService.buildLaunchRecordStatusUpdate(req, result);

        System.assertNotEquals(null, updateRecord);
        System.assertEquals('Error', (String) updateRecord.get('AssistantName'));
        System.assertEquals('failed', (String) updateRecord.get('Description'));
        System.assertEquals(System.today(), (Date) updateRecord.get('Birthdate'));
        System.assertEquals(null, updateRecord.get('Department'));

        Map<String, List<SObject>> updatesByType = new Map<String, List<SObject>>();
        AutomatedDocGenService.addLaunchRecordUpdate(updatesByType, updateRecord);
        AutomatedDocGenService.persistLaunchRecordUpdates(updatesByType);

        Contact refreshed = [
            SELECT AssistantName, Description, Birthdate, Department
            FROM Contact
            WHERE Id = :c.Id
        ];
        System.assertEquals('Error', refreshed.AssistantName);
        System.assertEquals('failed', refreshed.Description);
        System.assertEquals(System.today(), refreshed.Birthdate);
        System.assertEquals(null, refreshed.Department);
    }

    @isTest
    static void testProcessRequests_templateMissing_returnsErrorResult() {
        Account a = makeAccount();

        AutomatedDocGenService.DocGenRequest req = makeValidRequest(a.Id);
        req.templateTitle = 'Definitely Missing Template';

        List<AutomatedDocGenService.DocGenResult> results =
            AutomatedDocGenService.processRequests(
                new List<AutomatedDocGenService.DocGenRequest>{ req }
            );

        System.assertEquals(1, results.size());
        System.assertEquals(false, results[0].success);
        System.assert(results[0].message.contains('Template not found'));
        System.assert(results[0].fileName.endsWith('.pdf'));
    }

    @isTest
    static void testProcessRequests_success_directDownload() {
        Account a = makeAccount();
        makeTemplate('My Template');

        AutomatedDocGenService.DocGenRequest req = makeValidRequest(a.Id);
        req.outputFormat = 'pdf';
        req.documentName = 'Generated Proposal';

        Test.setMock(HttpCalloutMock.class, new DocGenCalloutMock(false));

        Test.startTest();
        List<AutomatedDocGenService.DocGenResult> results =
            AutomatedDocGenService.processRequests(
                new List<AutomatedDocGenService.DocGenRequest>{ req }
            );
        Test.stopTest();

        System.assertEquals(1, results.size());
        System.assertEquals(true, results[0].success);
        System.assertEquals(a.Id, results[0].launchRecordId);
        System.assertEquals(a.Id, results[0].attachToRecordId);
        System.assertEquals(a.Id, results[0].docGenParentId);
        System.assertEquals('Account', results[0].docGenParentType);
        System.assertEquals('My Template', results[0].templateTitle);
        System.assertEquals('Generated Proposal.pdf', results[0].fileName);
        System.assertNotEquals(null, results[0].contentVersionId);
        System.assertNotEquals(null, results[0].contentDocumentId);
        System.assert(
            results[0].message.contains('Document generated and linked successfully')
        );

        List<ContentDocumentLink> links = [
            SELECT Id, LinkedEntityId, ContentDocumentId
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :a.Id
        ];
        System.assertEquals(1, links.size());
    }

    @isTest
    static void testQueueable_execute_redirectDownload() {
        Account a = makeAccount();
        makeTemplate('My Template');

        AutomatedDocGenService.DocGenRequest req = makeValidRequest(a.Id);
        req.outputFormat = 'pdf';
        req.documentName = 'Queueable Output';

        Test.setMock(HttpCalloutMock.class, new DocGenCalloutMock(true));

        Test.startTest();
        Id jobId = AutomatedDocGenService.enqueue(
            new List<AutomatedDocGenService.DocGenRequest>{ req }
        );
        Test.stopTest();

        System.assertNotEquals(null, jobId);

        List<ContentDocumentLink> links = [
            SELECT Id, LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :a.Id
        ];
        System.assertEquals(1, links.size());
    }
}
@isTest
private class AutomatedDocGenFlowActionTest {

    private static Account makeAccount() {
        Account a = new Account(Name = 'DocGen Test Account');
        insert a;
        return a;
    }

    private static AutomatedDocGenFlowAction.Request makeValidRequest(Id launchRecordId) {
        AutomatedDocGenFlowAction.Request req = new AutomatedDocGenFlowAction.Request();
        req.launchRecordId = launchRecordId;
        req.templateTitle = 'My Template';
        req.documentName = 'My Generated File';
        req.outputFormat = 'PDF';
        req.settingsDeveloperName = ' Settings ';
        return req;
    }

    @isTest
    static void testGenerateDocuments_nullList_returnsEmpty() {
        List<AutomatedDocGenFlowAction.Result> results =
            AutomatedDocGenFlowAction.generateDocuments(null);

        System.assertNotEquals(null, results);
        System.assertEquals(0, results.size());
    }

    @isTest
    static void testGenerateDocuments_emptyList_returnsEmpty() {
        List<AutomatedDocGenFlowAction.Result> results =
            AutomatedDocGenFlowAction.generateDocuments(
                new List<AutomatedDocGenFlowAction.Request>()
            );

        System.assertNotEquals(null, results);
        System.assertEquals(0, results.size());
    }

    @isTest
    static void testBuildBaseResult_nullRequest() {
        AutomatedDocGenFlowAction.Result result =
            AutomatedDocGenFlowAction.buildBaseResult(null);

        System.assertEquals(false, result.queued);
        System.assertEquals('Request was blank.', result.message);
        System.assertEquals('Settings', result.settingsDeveloperName);
        System.assertEquals(null, result.launchRecordId);
        System.assertEquals(null, result.attachToRecordId);
        System.assertEquals(null, result.docGenParentId);
        System.assertEquals(null, result.docGenParentType);
    }

    @isTest
    static void testBuildBaseResult_populatesAndNormalizesFields() {
        Account a = makeAccount();

        AutomatedDocGenFlowAction.Request req = new AutomatedDocGenFlowAction.Request();
        req.launchRecordId = a.Id;
        req.attachToRecordId = null;
        req.templateTitle = '  My Template  ';
        req.documentName = '  My File  ';
        req.outputFormat = '  DOCX  ';
        req.settingsDeveloperName = '  MySettings  ';

        AutomatedDocGenFlowAction.Result result =
            AutomatedDocGenFlowAction.buildBaseResult(req);

        System.assertEquals(a.Id, result.launchRecordId);
        System.assertEquals(a.Id, result.attachToRecordId);
        System.assertEquals(a.Id, result.docGenParentId);
        System.assertEquals('Account', result.docGenParentType);
        System.assertEquals('My Template', result.templateTitle);
        System.assertEquals('My File', result.documentName);
        System.assertEquals('docx', result.outputFormat);
        System.assertEquals('MySettings', result.settingsDeveloperName);
    }

    @isTest
    static void testToServiceRequest_mapsAndNormalizesFields() {
        Account a = makeAccount();

        AutomatedDocGenFlowAction.Request req = new AutomatedDocGenFlowAction.Request();
        req.launchRecordId = a.Id;
        req.attachToRecordId = a.Id;
        req.templateTitle = '  My Template  ';
        req.documentName = '  My File  ';
        req.outputFormat = '  PDF  ';
        req.settingsDeveloperName = '  Settings2  ';
        req.statusFieldApiName = '  AssistantName  ';
        req.messageFieldApiName = '  Description  ';
        req.lastRunFieldApiName = '  Birthdate  ';
        req.fileIdFieldApiName = '  Department  ';

        AutomatedDocGenService.DocGenRequest svcReq =
            AutomatedDocGenFlowAction.toServiceRequest(req);

        System.assertEquals(a.Id, svcReq.launchRecordId);
        System.assertEquals(a.Id, svcReq.attachToRecordId);
        System.assertEquals('My Template', svcReq.templateTitle);
        System.assertEquals('My File', svcReq.documentName);
        System.assertEquals('pdf', svcReq.outputFormat);
        System.assertEquals('Settings2', svcReq.settingsDeveloperName);
        System.assertEquals('AssistantName', svcReq.statusFieldApiName);
        System.assertEquals('Description', svcReq.messageFieldApiName);
        System.assertEquals('Birthdate', svcReq.lastRunFieldApiName);
        System.assertEquals('Department', svcReq.fileIdFieldApiName);
    }

    @isTest
    static void testValidate_errors() {
        AutomatedDocGenFlowAction.Request req = new AutomatedDocGenFlowAction.Request();

        System.assertEquals(
            'Request was blank.',
            AutomatedDocGenFlowAction.validate(null)
        );

        System.assertEquals(
            'Launch Record Id is required.',
            AutomatedDocGenFlowAction.validate(req)
        );

        Account a = makeAccount();
        req.launchRecordId = a.Id;

        System.assertEquals(
            'Template Title is required.',
            AutomatedDocGenFlowAction.validate(req)
        );

        req.templateTitle = 'Template A';

        System.assertEquals(
            'Output Format is required.',
            AutomatedDocGenFlowAction.validate(req)
        );

        req.outputFormat = 'xlsx';

        System.assertEquals(
            'Output Format must be pdf or docx.',
            AutomatedDocGenFlowAction.validate(req)
        );
    }

    @isTest
    static void testValidate_success() {
        Account a = makeAccount();
        AutomatedDocGenFlowAction.Request req = makeValidRequest(a.Id);

        String validationMessage = AutomatedDocGenFlowAction.validate(req);

        System.assertEquals(null, validationMessage);
    }

    @isTest
    static void testNormalizeHelpers() {
        System.assertEquals(
            'Settings',
            AutomatedDocGenFlowAction.normalizeSettingsDeveloperName(null)
        );
        System.assertEquals(
            'Settings',
            AutomatedDocGenFlowAction.normalizeSettingsDeveloperName('   ')
        );
        System.assertEquals(
            'CustomSettings',
            AutomatedDocGenFlowAction.normalizeSettingsDeveloperName('  CustomSettings  ')
        );

        System.assertEquals(null, AutomatedDocGenFlowAction.normalizeOutputFormat(null));
        System.assertEquals(null, AutomatedDocGenFlowAction.normalizeOutputFormat('   '));
        System.assertEquals('pdf', AutomatedDocGenFlowAction.normalizeOutputFormat('  PDF  '));
        System.assertEquals('docx', AutomatedDocGenFlowAction.normalizeOutputFormat('Docx'));

        System.assertEquals(null, AutomatedDocGenFlowAction.trimToNull(null));
        System.assertEquals(null, AutomatedDocGenFlowAction.trimToNull('   '));
        System.assertEquals('hello', AutomatedDocGenFlowAction.trimToNull('  hello  '));
    }

    @isTest
    static void testInferSObjectType() {
        Account a = makeAccount();

        System.assertEquals(null, AutomatedDocGenFlowAction.inferSObjectType(null));
        System.assertEquals('Account', AutomatedDocGenFlowAction.inferSObjectType(a.Id));
    }

    @isTest
    static void testGenerateDocuments_invalidRequest_returnsValidationError() {
        AutomatedDocGenFlowAction.Request req = new AutomatedDocGenFlowAction.Request();
        req.templateTitle = 'Template A';
        req.outputFormat = 'pdf';

        List<AutomatedDocGenFlowAction.Result> results =
            AutomatedDocGenFlowAction.generateDocuments(
                new List<AutomatedDocGenFlowAction.Request>{ req }
            );

        System.assertEquals(1, results.size());
        System.assertEquals(false, results[0].queued);
        System.assertEquals('Launch Record Id is required.', results[0].message);
        System.assertEquals(null, results[0].queueJobId);
    }

    @isTest
    static void testGenerateDocuments_mixedRequests() {
        Account a = makeAccount();

        AutomatedDocGenFlowAction.Request validReq = makeValidRequest(a.Id);

        AutomatedDocGenFlowAction.Request invalidReq = new AutomatedDocGenFlowAction.Request();
        invalidReq.launchRecordId = a.Id;
        invalidReq.templateTitle = 'Template B';
        invalidReq.outputFormat = 'txt';

        List<AutomatedDocGenFlowAction.Result> results =
            AutomatedDocGenFlowAction.generateDocuments(
                new List<AutomatedDocGenFlowAction.Request>{ validReq, invalidReq }
            );

        System.assertEquals(2, results.size());

        System.assertEquals(true, results[0].queued);
        System.assertEquals('Document generation queued successfully.', results[0].message);
        System.assertNotEquals(null, results[0].queueJobId);
        System.assertEquals(a.Id, results[0].launchRecordId);
        System.assertEquals(a.Id, results[0].attachToRecordId);
        System.assertEquals(a.Id, results[0].docGenParentId);
        System.assertEquals('Account', results[0].docGenParentType);
        System.assertEquals('My Template', results[0].templateTitle);
        System.assertEquals('My Generated File', results[0].documentName);
        System.assertEquals('pdf', results[0].outputFormat);
        System.assertEquals('Settings', results[0].settingsDeveloperName);

        System.assertEquals(false, results[1].queued);
        System.assertEquals('Output Format must be pdf or docx.', results[1].message);
        System.assertEquals(null, results[1].queueJobId);
        System.assertEquals(a.Id, results[1].launchRecordId);
    }
}
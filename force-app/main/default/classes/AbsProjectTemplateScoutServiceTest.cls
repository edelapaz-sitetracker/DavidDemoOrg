@IsTest
private class AbsProjectTemplateScoutServiceTest {
    private class ScoutMock implements HttpCalloutMock {
        private Integer streamStatusCode = 200;
        private Integer uploadStatusCode = 200;
        private String streamBody =
            'data: {"type":"token","content":"Project Template Name,Scout Template\\n"}\n' +
            'data: {"type":"token","content":"WBS,Name,ActivityType,Section,Owner,ActivityOwnerField,EnableScheduling,DaysType,Duration,Predecessor,Milestone,Optional,Critical,RenderedLogic,Description\\n"}\n' +
            'data: {"type":"message","content":"1.0,Start,Activity,Planning,PM,,TRUE,Business,1,,FALSE,FALSE,FALSE,,Start"}\n' +
            'data: [DONE]\n';
        private List<String> endpoints = new List<String>();
        private List<String> methods = new List<String>();
        private List<String> contentTypes = new List<String>();
        private List<String> bodies = new List<String>();

        public HTTPResponse respond(HTTPRequest request) {
            endpoints.add(request.getEndpoint());
            methods.add(request.getMethod());
            contentTypes.add(request.getHeader('Content-Type'));
            bodies.add(request.getBody());

            HttpResponse response = new HttpResponse();
            if (request.getEndpoint().contains('/api/v1/storage/upload-chat-file')) {
                response.setStatusCode(uploadStatusCode);
                response.setHeader('Content-Type', 'application/json');
                response.setBody(
                    '{"filename":"scope.pdf","contentType":"application/pdf","fileSize":5,"url":"https://files.example/scope.pdf","tempKey":"tmp-1","jobId":"job-1","expiresAt":"2026-04-27T00:00:00Z"}'
                );
                return response;
            }

            if (request.getEndpoint().contains('/api/v1/agents/')) {
                response.setStatusCode(streamStatusCode);
                response.setHeader('Content-Type', 'text/event-stream');
                response.setBody(streamBody);
                return response;
            }

            response.setStatusCode(404);
            response.setBody('Not found');
            return response;
        }
    }

    @IsTest
    static void parseScoutStreamText_joinsSupportedEvents() {
        String streamBody =
            'event: token\n' +
            'data: {"type":"token","content":"WBS"}\n' +
            'data: not-json\n' +
            'data: {"type":"message","content":{"text":",Name"}}\n' +
            'data: [DONE]\n' +
            'data: {"type":"token","content":"ignored"}\n';

        System.assertEquals(
            'WBS,Name',
            AbsProjectTemplateCreatorScoutService.parseScoutStreamText(streamBody)
        );
    }

    @IsTest
    static void parseScoutText_dedupesTokenStreamAndFinalMessage() {
        String csv =
            'Project Template Name,Fiber Project Template\n' +
            'WBS,Name,ActivityType,Section,Owner,ActivityOwnerField,EnableScheduling,DaysType,Duration,Predecessor,Milestone,Optional,Critical,RenderedLogic,Description\n' +
            '1.0,Design,Activity,,Project Manager,,TRUE,Business,10,,FALSE,FALSE,FALSE,,Initial design';
        String streamBody =
            'data: {"type":"token","content":"' + csv.replace('\n', '\\n') + '"}\n' +
            'data: {"type":"message","content":"' + csv.replace('\n', '\\n') + '"}\n' +
            'data: [DONE]\n';

        System.assertEquals(
            csv,
            AbsProjectTemplateCreatorScoutService.parseScoutText(streamBody)
        );
    }

    @IsTest
    static void generateTemplate_postsStreamRequestToConfiguredAgent() {
        setScoutOverrides();
        ScoutMock mock = new ScoutMock();
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        AbsProjectTemplateCreatorTypes.ScoutResponse result =
            new AbsProjectTemplateCreatorScoutService().generateTemplate(
                'Generate a project template.',
                new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
            );
        Test.stopTest();

        System.assert(result.text.contains('Project Template Name,Scout Template'));
        System.assertEquals('conversation-test', result.conversationId);
        System.assertEquals('trace-test', result.traceId);
        System.assertEquals(1, mock.endpoints.size());
        System.assertEquals(
            'callout:Abs_Scout_Test/api/v1/agents/sitetracker/stream',
            mock.endpoints[0]
        );
        System.assertEquals('POST', mock.methods[0]);
        System.assertEquals('application/json', mock.contentTypes[0]);

        Map<String, Object> body =
            (Map<String, Object>) JSON.deserializeUntyped(mock.bodies[0]);
        System.assertEquals('trace-test', body.get('traceId'));
        System.assertEquals('conversation-test', body.get('conversationId'));
        System.assertEquals(true, body.get('streamTokens'));
        System.assert(String.valueOf(body.get('message')).contains('Generate a project template.'));
    }

    @IsTest
    static void enhancePrompt_requestsTextOnlyRewriteWithoutCsvSyntax() {
        setScoutOverrides();
        ScoutMock mock = new ScoutMock();
        mock.streamBody =
            'data: {"type":"token","content":"Create a clear fiber rollout template request."}\n' +
            'data: [DONE]\n';
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        AbsProjectTemplateCreatorTypes.ScoutResponse result =
            new AbsProjectTemplateCreatorScoutService().enhancePrompt(
                'fiber rollout',
                'Existing rows: blank starter row'
            );
        Test.stopTest();

        System.assertEquals('Create a clear fiber rollout template request.', result.text);
        Map<String, Object> body =
            (Map<String, Object>) JSON.deserializeUntyped(mock.bodies[0]);
        String message = String.valueOf(body.get('message'));
        System.assert(message.contains('Start with this exact standalone sentence: Create a Sitetracker ABS Project Template.'));
        System.assert(message.contains('Do not append the project type, company, URL, region, or program to that opening sentence.'));
        System.assert(message.contains('Use ABS only in that standard opening sentence'));
        System.assert(message.contains('about 2 to 3 times more detailed'));
        System.assert(message.contains('planning, field survey, design, permitting'));
        System.assert(message.contains('Do not phrase them as the client, customer, requester, or owner.'));
        System.assert(message.contains('Do not generate the project template.'));
        System.assert(message.contains('Do not include CSV syntax'));
        System.assert(message.contains('Existing rows: blank starter row'));
        System.assert(!message.contains('Output only CSV using this exact format'));
    }

    @IsTest
    static void generateTemplate_uploadsFilesAndIncludesAttachments() {
        setScoutOverrides();
        ScoutMock mock = new ScoutMock();
        Test.setMock(HttpCalloutMock.class, mock);

        AbsProjectTemplateCreatorTypes.ScoutFileRequest file =
            new AbsProjectTemplateCreatorTypes.ScoutFileRequest();
        file.name = 'scope.pdf';
        file.contentType = 'application/pdf';
        file.sizeBytes = 5;
        file.base64Data = EncodingUtil.base64Encode(Blob.valueOf('scope'));

        Test.startTest();
        AbsProjectTemplateCreatorTypes.ScoutResponse result =
            new AbsProjectTemplateCreatorScoutService().generateTemplate(
                'Use the attached scope.',
                new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>{ file }
            );
        Test.stopTest();

        System.assertEquals(1, result.attachments.size());
        System.assertEquals('scope.pdf', result.attachments[0].filename);
        System.assertEquals(
            'callout:Abs_Scout_Test/api/v1/storage/upload-chat-file',
            mock.endpoints[0]
        );
        System.assert(mock.contentTypes[0].startsWith('multipart/form-data; boundary='));
        System.assertEquals(
            'callout:Abs_Scout_Test/api/v1/agents/sitetracker/stream',
            mock.endpoints[1]
        );

        Map<String, Object> streamBody =
            (Map<String, Object>) JSON.deserializeUntyped(mock.bodies[1]);
        System.assert(String.valueOf(streamBody.get('message')).contains('scope.pdf'));
        Map<String, Object> agentConfig =
            (Map<String, Object>) streamBody.get('agentConfig');
        List<Object> attachments = (List<Object>) agentConfig.get('attachments');
        System.assertEquals(1, attachments.size());
    }

    @IsTest
    static void generateTemplate_rejectsInvalidFiles() {
        AbsProjectTemplateCreatorTypes.ScoutFileRequest file =
            new AbsProjectTemplateCreatorTypes.ScoutFileRequest();
        file.name = 'notes.txt';
        file.contentType = 'text/plain';
        file.sizeBytes = 5;
        file.base64Data = EncodingUtil.base64Encode(Blob.valueOf('notes'));

        try {
            new AbsProjectTemplateCreatorScoutService().generateTemplate(
                'Use the attachment.',
                new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>{ file }
            );
            System.assert(false, 'Expected invalid attachment to fail.');
        } catch (AbsProjectTemplateCreatorScoutService.ScoutException ex) {
            System.assert(ex.getMessage().contains('images or PDFs'));
        }
    }

    @IsTest
    static void controllerSurfacesScoutErrorsAsHandledExceptions() {
        setScoutOverrides();
        ScoutMock mock = new ScoutMock();
        mock.streamStatusCode = 500;
        mock.streamBody = '{"message":"Scout unavailable"}';
        Test.setMock(HttpCalloutMock.class, mock);

        try {
            AbsProjectTemplateCreatorController.generateScoutTemplate('Prompt', '[]');
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }

    private static void setScoutOverrides() {
        AbsProjectTemplateCreatorScoutService.namedCredentialNameOverride = 'Abs_Scout_Test';
        AbsProjectTemplateCreatorScoutService.agentIdOverride = 'sitetracker';
        AbsProjectTemplateCreatorScoutService.modelOverride = null;
        AbsProjectTemplateCreatorScoutService.conversationIdOverride = 'conversation-test';
        AbsProjectTemplateCreatorScoutService.traceIdOverride = 'trace-test';
    }
}
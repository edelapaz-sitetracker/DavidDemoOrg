public with sharing class AbsProjectTemplateCreatorScoutService {
    private static final String DEFAULT_NAMED_CREDENTIAL = 'Abs_Scout';
    private static final String DEFAULT_AGENT_ID = 'sitetracker';
    private static final Integer CALLOUT_TIMEOUT_MS = 120000;
    private static final Integer MAX_FILE_COUNT = 3;
    private static final Integer MAX_FILE_BYTES = 3 * 1024 * 1024;

    @TestVisible
    static String namedCredentialNameOverride;
    @TestVisible
    static String agentIdOverride;
    @TestVisible
    static String modelOverride;
    @TestVisible
    static String conversationIdOverride;
    @TestVisible
    static String traceIdOverride;

    public class ScoutException extends Exception {
    }

    public AbsProjectTemplateCreatorTypes.ScoutResponse generateTemplate(
        String prompt,
        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files
    ) {
        String normalizedPrompt = normalizeRequired(
            prompt,
            'Enter a request before generating.'
        );
        List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile> uploadedFiles =
            uploadFiles(files);
        return sendScoutMessage(
            buildGenerationMessage(normalizedPrompt, uploadedFiles),
            uploadedFiles
        );
    }

    public AbsProjectTemplateCreatorTypes.ScoutResponse enhancePrompt(
        String prompt,
        String contextPrompt
    ) {
        String normalizedPrompt = normalizeRequired(
            prompt,
            'Enter a request before enhancing.'
        );
        String message = String.join(
            new List<String>{
                'You are editing text that will be placed back into the user request box before generation.',
                'Improve the user request into a clear request for Scout to create a Sitetracker ABS Project Template.',
                'Start with this exact standalone sentence: Create a Sitetracker ABS Project Template.',
                'Do not append the project type, company, URL, region, or program to that opening sentence. Put those details in the next sentence instead.',
                'Use ABS only in that standard opening sentence unless the user explicitly asks for additional ABS wording.',
                'Make short or broad requests about 2 to 3 times more detailed by adding a compact set of likely process steps the template should contain.',
                'For industry or project-type requests, include practical workflow detail such as planning, field survey, design, permitting, procurement, construction, quality checks, testing, and closeout when relevant.',
                'Keep the user intent, facts, terminology, and constraints. Do not invent unrelated requirements or make the request excessive.',
                'Preserve named companies, URLs, regions, technologies, and programs as project context only. Do not phrase them as the client, customer, requester, or owner.',
                'Write from the perspective of the team using the template for its own delivery work.',
                'Do not generate the project template.',
                'Do not include CSV syntax, column headers, output-format rules, markdown, headings, commentary, or explanations.',
                'Return only the improved request text.',
                '',
                'User request:',
                normalizedPrompt,
                '',
                'Current builder context for background only. Do not copy this context verbatim:',
                String.isBlank(contextPrompt) ? '(none)' : contextPrompt
            },
            '\n'
        );
        return sendScoutMessage(message, new List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile>());
    }

    private List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile> uploadFiles(
        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files
    ) {
        List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile> uploadedFiles =
            new List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile>();
        if (files == null || files.isEmpty()) {
            return uploadedFiles;
        }
        if (files.size() > MAX_FILE_COUNT) {
            throw new ScoutException('Attach up to 3 images or PDFs.');
        }

        for (AbsProjectTemplateCreatorTypes.ScoutFileRequest file : files) {
            if (file == null || String.isBlank(file.base64Data)) {
                continue;
            }
            validateFile(file);
            uploadedFiles.add(uploadFile(file));
        }
        return uploadedFiles;
    }

    private static void validateFile(AbsProjectTemplateCreatorTypes.ScoutFileRequest file) {
        String filename = String.valueOf(file.name == null ? '' : file.name).trim();
        String contentType = String.valueOf(
                file.contentType == null ? '' : file.contentType
            )
            .trim()
            .toLowerCase();
        Boolean isPdf = contentType == 'application/pdf' || filename.toLowerCase().endsWith('.pdf');
        Boolean isImage = contentType.startsWith('image/');
        if (!isPdf && !isImage) {
            throw new ScoutException('Scout attachments must be images or PDFs.');
        }
        if (file.sizeBytes != null && file.sizeBytes > MAX_FILE_BYTES) {
            throw new ScoutException('Scout attachments must be 3 MB or smaller.');
        }
    }

    private AbsProjectTemplateCreatorTypes.ScoutUploadedFile uploadFile(
        AbsProjectTemplateCreatorTypes.ScoutFileRequest file
    ) {
        String boundary = buildBoundary();
        HttpRequest request = new HttpRequest();
        request.setEndpoint(buildEndpoint('/api/v1/storage/upload-chat-file'));
        request.setMethod('POST');
        request.setTimeout(CALLOUT_TIMEOUT_MS);
        request.setHeader('Accept', 'application/json');
        request.setHeader('Content-Type', 'multipart/form-data; boundary=' + boundary);
        request.setBodyAsBlob(buildMultipartFileBody(file, boundary));

        HttpResponse response = new Http().send(request);
        assertSuccessfulResponse(response, 'Scout file upload failed');

        Map<String, Object> payload = parseJsonObject(response.getBody());
        AbsProjectTemplateCreatorTypes.ScoutUploadedFile uploaded =
            new AbsProjectTemplateCreatorTypes.ScoutUploadedFile();
        uploaded.filename = getString(payload, 'filename');
        uploaded.contentType = getString(payload, 'contentType');
        uploaded.fileSize = getInteger(payload, 'fileSize');
        uploaded.url = getString(payload, 'url');
        uploaded.tempKey = getString(payload, 'tempKey');
        uploaded.jobId = getString(payload, 'jobId');
        uploaded.expiresAt = getString(payload, 'expiresAt');

        if (String.isBlank(uploaded.filename)) {
            uploaded.filename = String.isBlank(file.name) ? 'attachment' : file.name;
        }
        if (String.isBlank(uploaded.contentType)) {
            uploaded.contentType = String.isBlank(file.contentType)
                ? 'application/octet-stream'
                : file.contentType;
        }
        if (uploaded.fileSize == null) {
            uploaded.fileSize = file.sizeBytes;
        }
        return uploaded;
    }

    private AbsProjectTemplateCreatorTypes.ScoutResponse sendScoutMessage(
        String message,
        List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile> uploadedFiles
    ) {
        String conversationId = String.isBlank(conversationIdOverride)
            ? generateUuid()
            : conversationIdOverride;
        String traceId = String.isBlank(traceIdOverride) ? generateUuid() : traceIdOverride;

        Map<String, Object> body = new Map<String, Object>{
            'traceId' => traceId,
            'conversationId' => conversationId,
            'message' => message,
            'streamTokens' => true
        };

        String model = getConfiguredModel();
        if (String.isNotBlank(model)) {
            body.put('model', model);
        }

        Map<String, Object> agentConfig = new Map<String, Object>{
            'source' => 'project-template-creator'
        };
        if (uploadedFiles != null && !uploadedFiles.isEmpty()) {
            agentConfig.put('attachments', serializeUploadedFiles(uploadedFiles));
        }
        body.put('agentConfig', agentConfig);

        HttpRequest request = new HttpRequest();
        request.setEndpoint(
            buildEndpoint(
                '/api/v1/agents/' +
                EncodingUtil.urlEncode(getConfiguredAgentId(), 'UTF-8') +
                '/stream'
            )
        );
        request.setMethod('POST');
        request.setTimeout(CALLOUT_TIMEOUT_MS);
        request.setHeader('Accept', 'text/event-stream, application/json');
        request.setHeader('Content-Type', 'application/json');
        request.setBody(JSON.serialize(body));

        HttpResponse response = new Http().send(request);
        assertSuccessfulResponse(response, 'Scout generation failed');

        String generatedText = parseScoutText(response.getBody());
        if (String.isBlank(generatedText)) {
            throw new ScoutException('Scout returned an empty response.');
        }

        AbsProjectTemplateCreatorTypes.ScoutResponse result =
            new AbsProjectTemplateCreatorTypes.ScoutResponse();
        result.text = generatedText;
        result.conversationId = conversationId;
        result.traceId = traceId;
        result.attachments = uploadedFiles == null
            ? new List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile>()
            : uploadedFiles;
        return result;
    }

    private static String buildGenerationMessage(
        String prompt,
        List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile> uploadedFiles
    ) {
        if (uploadedFiles == null || uploadedFiles.isEmpty()) {
            return prompt;
        }

        List<String> lines = new List<String>{
            prompt,
            '',
            'Attached files for context:'
        };
        for (AbsProjectTemplateCreatorTypes.ScoutUploadedFile file : uploadedFiles) {
            List<String> parts = new List<String>();
            parts.add('- ' + file.filename);
            if (String.isNotBlank(file.contentType)) {
                parts.add('Content-Type: ' + file.contentType);
            }
            if (file.fileSize != null) {
                parts.add('Size: ' + String.valueOf(file.fileSize) + ' bytes');
            }
            if (String.isNotBlank(file.url)) {
                parts.add('URL: ' + file.url);
            }
            lines.add(String.join(parts, ' | '));
        }
        lines.add('Use the attached files only as supporting context. Output only the requested format.');
        return String.join(lines, '\n');
    }

    private static List<Object> serializeUploadedFiles(
        List<AbsProjectTemplateCreatorTypes.ScoutUploadedFile> uploadedFiles
    ) {
        List<Object> out = new List<Object>();
        for (AbsProjectTemplateCreatorTypes.ScoutUploadedFile file : uploadedFiles) {
            out.add(
                new Map<String, Object>{
                    'filename' => file.filename,
                    'contentType' => file.contentType,
                    'fileSize' => file.fileSize,
                    'url' => file.url,
                    'tempKey' => file.tempKey,
                    'jobId' => file.jobId,
                    'expiresAt' => file.expiresAt
                }
            );
        }
        return out;
    }

    private static String normalizeRequired(String value, String message) {
        String normalized = String.valueOf(value == null ? '' : value).trim();
        if (String.isBlank(normalized)) {
            throw new ScoutException(message);
        }
        return normalized;
    }

    private static Blob buildMultipartFileBody(
        AbsProjectTemplateCreatorTypes.ScoutFileRequest file,
        String boundary
    ) {
        String filename = sanitizeHeaderValue(
            String.isBlank(file.name) ? 'attachment' : file.name
        );
        String contentType = sanitizeHeaderValue(
            String.isBlank(file.contentType) ? 'application/octet-stream' : file.contentType
        );
        String header =
            '--' +
            boundary +
            '\r\nContent-Disposition: form-data; name="file"; filename="' +
            filename +
            '"\r\nContent-Type: ' +
            contentType +
            '\r\n\r\n';
        String footer = '\r\n--' + boundary + '--\r\n';
        Blob fileBlob = EncodingUtil.base64Decode(file.base64Data);
        String bodyHex =
            EncodingUtil.convertToHex(Blob.valueOf(header)) +
            EncodingUtil.convertToHex(fileBlob) +
            EncodingUtil.convertToHex(Blob.valueOf(footer));
        return EncodingUtil.convertFromHex(bodyHex);
    }

    private static String sanitizeHeaderValue(String value) {
        return String.valueOf(value == null ? '' : value)
            .replace('\r', '')
            .replace('\n', '')
            .replace('"', '\'');
    }

    private static String buildBoundary() {
        return '----absScout' + generateUuid().replace('-', '');
    }

    private static String buildEndpoint(String path) {
        String normalizedPath = String.isBlank(path) ? '' : path;
        if (!normalizedPath.startsWith('/')) {
            normalizedPath = '/' + normalizedPath;
        }
        return 'callout:' + getConfiguredNamedCredentialName() + normalizedPath;
    }

    private static String getConfiguredNamedCredentialName() {
        if (String.isNotBlank(namedCredentialNameOverride)) {
            return namedCredentialNameOverride;
        }
        String configured = Label.AbsScoutNamedCredentialName;
        return String.isBlank(configured) || configured == '__BLANK__'
            ? DEFAULT_NAMED_CREDENTIAL
            : configured.trim();
    }

    private static String getConfiguredAgentId() {
        if (String.isNotBlank(agentIdOverride)) {
            return agentIdOverride;
        }
        String configured = Label.AbsScoutDefaultAgentId;
        return String.isBlank(configured) || configured == '__BLANK__'
            ? DEFAULT_AGENT_ID
            : configured.trim();
    }

    private static String getConfiguredModel() {
        if (String.isNotBlank(modelOverride)) {
            return modelOverride;
        }
        String configured = Label.AbsScoutDefaultModel;
        return String.isBlank(configured) || configured == '__BLANK__'
            ? null
            : configured.trim();
    }

    private static void assertSuccessfulResponse(HttpResponse response, String prefix) {
        Integer statusCode = response == null ? 0 : response.getStatusCode();
        if (statusCode >= 200 && statusCode < 300) {
            return;
        }
        String body = response == null ? '' : response.getBody();
        String detail = String.isBlank(body) ? 'HTTP ' + statusCode : body;
        throw new ScoutException(prefix + ': ' + detail);
    }

    private static Map<String, Object> parseJsonObject(String body) {
        if (String.isBlank(body)) {
            return new Map<String, Object>();
        }
        Object parsed = JSON.deserializeUntyped(body);
        return parsed instanceof Map<String, Object>
            ? (Map<String, Object>) parsed
            : new Map<String, Object>();
    }

    @TestVisible
    static String parseScoutText(String body) {
        String streamText = parseScoutStreamText(body);
        if (String.isNotBlank(streamText)) {
            return normalizeScoutGeneratedText(streamText);
        }
        return normalizeScoutGeneratedText(parseScoutJsonText(body));
    }

    @TestVisible
    static String parseScoutStreamText(String body) {
        if (String.isBlank(body)) {
            return '';
        }

        List<String> tokenParts = new List<String>();
        List<String> messageParts = new List<String>();
        for (String rawLine : body.replace('\r\n', '\n').replace('\r', '\n').split('\n')) {
            String line = String.valueOf(rawLine == null ? '' : rawLine).trim();
            if (!line.startsWith('data:')) {
                continue;
            }

            String payload = line.substring(5).trim();
            if (payload == '[DONE]') {
                break;
            }

            try {
                Object parsed = JSON.deserializeUntyped(payload);
                if (!(parsed instanceof Map<String, Object>)) {
                    continue;
                }
                Map<String, Object> event = (Map<String, Object>) parsed;
                String eventType = getString(event, 'type');
                Object content = event.get('content');
                if (eventType == 'token' && content instanceof String) {
                    tokenParts.add((String) content);
                } else if (eventType == 'message' && content instanceof String) {
                    messageParts.add((String) content);
                } else if (eventType == 'message' && content instanceof Map<String, Object>) {
                    String text = getFirstString(
                        (Map<String, Object>) content,
                        new List<String>{ 'text', 'content', 'response', 'output' }
                    );
                    if (String.isNotBlank(text)) {
                        messageParts.add(text);
                    }
                }
            } catch (Exception ignored) {
                continue;
            }
        }
        return chooseScoutStreamText(String.join(tokenParts, ''), String.join(messageParts, ''));
    }

    private static String chooseScoutStreamText(String tokenText, String messageText) {
        String tokens = String.valueOf(tokenText == null ? '' : tokenText);
        String messages = String.valueOf(messageText == null ? '' : messageText);
        if (String.isBlank(tokens)) {
            return messages;
        }
        if (String.isBlank(messages)) {
            return tokens;
        }

        String normalizedTokens = collapseWhitespace(tokens);
        String normalizedMessages = collapseWhitespace(messages);
        if (normalizedTokens == normalizedMessages || tokens.contains(messages)) {
            return tokens;
        }
        if (messages.contains(tokens)) {
            return messages;
        }
        if (looksLikeProjectTemplateCsv(tokens) && looksLikeProjectTemplateCsv(messages)) {
            return messages;
        }
        return tokens + messages;
    }

    private static String normalizeScoutGeneratedText(String rawText) {
        String text = String.valueOf(rawText == null ? '' : rawText).trim();
        if (String.isBlank(text)) {
            return '';
        }

        if (text.startsWith('```')) {
            Integer firstNewline = text.indexOf('\n');
            Integer lastFence = text.lastIndexOf('```');
            if (firstNewline >= 0 && lastFence > firstNewline) {
                text = text.substring(firstNewline + 1, lastFence).trim();
            }
        }

        text = trimAtRepeatedMarker(text, 'Project Template Name,');
        text = trimAtRepeatedMarker(
            text,
            'WBS,Name,ActivityType,Section,Owner,ActivityOwnerField,EnableScheduling,DaysType,Duration,Predecessor,Milestone,Optional,Critical,RenderedLogic,Description'
        );
        return text.trim();
    }

    private static String trimAtRepeatedMarker(String text, String marker) {
        if (String.isBlank(text) || String.isBlank(marker)) {
            return text;
        }
        String haystack = text.toLowerCase();
        String needle = marker.toLowerCase();
        Integer firstIndex = haystack.indexOf(needle);
        if (firstIndex < 0) {
            return text;
        }
        Integer secondIndex = haystack.indexOf(needle, firstIndex + needle.length());
        return secondIndex > firstIndex ? text.substring(0, secondIndex) : text;
    }

    private static String collapseWhitespace(String value) {
        return String.valueOf(value == null ? '' : value).replaceAll('\\s+', ' ').trim();
    }

    private static Boolean looksLikeProjectTemplateCsv(String value) {
        String normalized = String.valueOf(value == null ? '' : value).toLowerCase();
        return normalized.contains('project template name,') ||
            normalized.contains('wbs,name,activitytype');
    }

    private static String parseScoutJsonText(String body) {
        if (String.isBlank(body)) {
            return '';
        }
        try {
            Map<String, Object> payload = parseJsonObject(body);
            return getFirstString(
                payload,
                new List<String>{ 'response', 'text', 'content', 'output', 'message' }
            );
        } catch (Exception ignored) {
            return String.valueOf(body == null ? '' : body).trim();
        }
    }

    private static String getFirstString(Map<String, Object> payload, List<String> keys) {
        if (payload == null) {
            return '';
        }
        for (String key : keys) {
            Object value = payload.get(key);
            if (value instanceof String && String.isNotBlank((String) value)) {
                return (String) value;
            }
        }
        return '';
    }

    private static String getString(Map<String, Object> payload, String key) {
        Object value = payload == null ? null : payload.get(key);
        return value == null ? null : String.valueOf(value);
    }

    private static Integer getInteger(Map<String, Object> payload, String key) {
        Object value = payload == null ? null : payload.get(key);
        if (value == null) {
            return null;
        }
        if (value instanceof Integer) {
            return (Integer) value;
        }
        if (value instanceof Long) {
            return Integer.valueOf(String.valueOf(value));
        }
        if (value instanceof Decimal) {
            return ((Decimal) value).intValue();
        }
        return Integer.valueOf(String.valueOf(value));
    }

    private static String generateUuid() {
        String hex = EncodingUtil.convertToHex(Crypto.generateAesKey(128)).toLowerCase();
        return String.join(
            new List<String>{
                hex.substring(0, 8),
                hex.substring(8, 12),
                '4' + hex.substring(13, 16),
                '8' + hex.substring(17, 20),
                hex.substring(20, 32)
            },
            '-'
        );
    }
}
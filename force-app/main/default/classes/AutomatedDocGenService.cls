public without sharing class AutomatedDocGenService {
    @TestVisible
    private static final String DEFAULT_SETTINGS_DEVELOPER_NAME = 'Settings';

    @TestVisible
    private static final String ERROR_FILE_NAME_FALLBACK_FORMAT = 'pdf';

    @TestVisible
    private static final String DEFAULT_STATUS_FIELD = 'Automated_DocGen_Status__c';

    @TestVisible
    private static final String DEFAULT_MESSAGE_FIELD = 'Automated_DocGen_Message__c';

    @TestVisible
    private static final String DEFAULT_LAST_RUN_FIELD = 'Automated_DocGen_Last_Run__c';

    @TestVisible
    private static final String DEFAULT_FILE_ID_FIELD = 'Automated_DocGen_File_Id__c';

    @TestVisible
    private static final Integer MAX_STATUS_MESSAGE_LENGTH = 32000;

    public class DocGenException extends Exception {}

    public class DocGenRequest {
        public Id launchRecordId;
        public Id attachToRecordId;
        public String templateTitle;
        public String documentName;
        public String outputFormat;
        public String settingsDeveloperName;
        public String statusFieldApiName;
        public String messageFieldApiName;
        public String lastRunFieldApiName;
        public String fileIdFieldApiName;
    }

    public class DocGenResult {
        public Boolean success;
        public Id launchRecordId;
        public Id attachToRecordId;
        public Id docGenParentId;
        public String docGenParentType;
        public String templateTitle;
        public String fileName;
        public Id contentVersionId;
        public Id contentDocumentId;
        public String message;
    }

    public static Id enqueue(List<DocGenRequest> requests) {
        List<DocGenRequest> normalized = normalizeRequests(requests);
        if (normalized.isEmpty()) {
            return null;
        }

        return System.enqueueJob(new DocGenQueueable(JSON.serialize(normalized)));
    }

    public class DocGenQueueable implements Queueable, Database.AllowsCallouts {
        private final String requestsJson;

        public DocGenQueueable(String requestsJson) {
            this.requestsJson = requestsJson;
        }

        public void execute(QueueableContext context) {
            List<DocGenRequest> requests = (List<DocGenRequest>) JSON.deserialize(
                requestsJson,
                List<DocGenRequest>.class
            );

            List<DocGenResult> results = processRequests(requests);

            for (DocGenResult result : results) {
                if (result.success) {
                    System.debug(
                        LoggingLevel.INFO,
                        'AutomatedDocGenService success: ' + JSON.serialize(result)
                    );
                } else {
                    System.debug(
                        LoggingLevel.ERROR,
                        'AutomatedDocGenService failure: ' + JSON.serialize(result)
                    );
                }
            }
        }
    }

    @TestVisible
    private static List<DocGenResult> processRequests(List<DocGenRequest> requests) {
        List<DocGenResult> results = new List<DocGenResult>();
        List<DocGenRequest> normalized = normalizeRequests(requests);

        if (normalized.isEmpty()) {
            return results;
        }

        Map<String, ContentVersion> templateByTitle = getTemplatesByTitle(normalized);
        Map<String, Automated_DocGen_Setting__mdt> settingsByName =
            new Map<String, Automated_DocGen_Setting__mdt>();
        Map<String, String> accessTokenBySettings = new Map<String, String>();
        Map<String, List<SObject>> launchRecordUpdatesByType =
            new Map<String, List<SObject>>();

        Http http = new Http();

        for (DocGenRequest request : normalized) {
            DocGenResult result = new DocGenResult();
            result.launchRecordId = request.launchRecordId;
            result.attachToRecordId = resolveAttachToRecordId(request);
            result.docGenParentId = resolveParentId(request);
            result.docGenParentType = resolveParentType(request);
            result.templateTitle = request.templateTitle;

            try {
                validateResolvedRequest(request);

                String settingsName = normalizeSettingsDeveloperName(request.settingsDeveloperName);

                Automated_DocGen_Setting__mdt setting = settingsByName.get(settingsName);
                if (setting == null) {
                    setting = AutomatedDocGenAuthService.getSettings(settingsName);
                    settingsByName.put(settingsName, setting);
                }

                ContentVersion templateVersion = templateByTitle.get(request.templateTitle);
                if (templateVersion == null) {
                    throw new DocGenException(
                        'Template not found. Expected a latest ContentVersion with Title = "' +
                        request.templateTitle +
                        '".'
                    );
                }

                String accessToken = accessTokenBySettings.get(settingsName);
                if (String.isBlank(accessToken)) {
                    accessToken = AutomatedDocGenAuthService.getApiAccessToken(settingsName);
                    accessTokenBySettings.put(settingsName, accessToken);
                }

                if (String.isBlank(accessToken)) {
                    throw new DocGenException(
                        'No OAuth access token was available for settings "' +
                        settingsName +
                        '".'
                    );
                }

                String outputFormat = resolveOutputFormat(request);
                String targetUrl = normalizeTargetUrl(setting.Target_Url__c);
                String documentName = resolveDocumentName(request, outputFormat);

                HttpResponse generateResponse = sendGenerateRequest(
                    http,
                    targetUrl,
                    templateVersion.Id,
                    result.docGenParentId,
                    result.docGenParentType,
                    documentName,
                    outputFormat,
                    accessToken
                );

                Blob fileContent = extractDownloadedFile(http, generateResponse);
                SavedFileInfo savedFile = saveFileToRecord(
                    result.attachToRecordId,
                    documentName,
                    fileContent
                );

                result.success = true;
                result.fileName = documentName;
                result.contentVersionId = savedFile.contentVersionId;
                result.contentDocumentId = savedFile.contentDocumentId;
                result.message =
                    'Document generated and linked successfully. File Id: ' +
                    String.valueOf(savedFile.contentDocumentId);
            } catch (Exception e) {
                result.success = false;
                result.fileName = safeResolveDocumentNameForError(request);
                result.message = e.getMessage();
            }

            addLaunchRecordUpdate(
                launchRecordUpdatesByType,
                buildLaunchRecordStatusUpdate(request, result)
            );

            results.add(result);
        }

        persistLaunchRecordUpdates(launchRecordUpdatesByType);

        return results;
    }

    @TestVisible
    private static Map<String, ContentVersion> getTemplatesByTitle(List<DocGenRequest> requests) {
        Set<String> templateTitles = new Set<String>();
        for (DocGenRequest request : requests) {
            if (!String.isBlank(request.templateTitle)) {
                templateTitles.add(request.templateTitle.trim());
            }
        }

        Map<String, ContentVersion> templateByTitle = new Map<String, ContentVersion>();
        if (templateTitles.isEmpty()) {
            return templateByTitle;
        }

        for (ContentVersion cv : [
            SELECT Id, Title, FileExtension, LastModifiedDate
            FROM ContentVersion
            WHERE Title IN :templateTitles
            AND IsLatest = true
            ORDER BY LastModifiedDate DESC
        ]) {
            if (!templateByTitle.containsKey(cv.Title)) {
                templateByTitle.put(cv.Title, cv);
            }
        }

        return templateByTitle;
    }

    @TestVisible
    private static HttpResponse sendGenerateRequest(
        Http http,
        String targetUrl,
        Id templateVersionId,
        Id parentId,
        String parentType,
        String documentName,
        String outputFormat,
        String accessToken
    ) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(buildGenerateEndpoint(
            targetUrl,
            templateVersionId,
            parentId,
            parentType,
            documentName,
            outputFormat,
            accessToken
        ));
        req.setMethod('GET');
        req.setTimeout(120000);
        req.setHeader('Accept', '*/*');

        return http.send(req);
    }

    @TestVisible
    private static Blob extractDownloadedFile(Http http, HttpResponse generateResponse) {
        if (generateResponse == null) {
            throw new DocGenException('DocGen did not return a response.');
        }

        Integer statusCode = generateResponse.getStatusCode();

        if (statusCode == 302) {
            String redirectUrl = generateResponse.getHeader('Location');
            if (String.isBlank(redirectUrl)) {
                throw new DocGenException(
                    'DocGen returned a 302 redirect, but no Location header was present.'
                );
            }

            String cookie = generateResponse.getHeader('Set-Cookie');

            HttpRequest redirectReq = new HttpRequest();
            redirectReq.setEndpoint(redirectUrl);
            redirectReq.setMethod('GET');
            redirectReq.setTimeout(120000);
            redirectReq.setHeader('Accept', '*/*');

            if (!String.isBlank(cookie)) {
                redirectReq.setHeader('Cookie', cookie);
            }

            HttpResponse redirectRes = http.send(redirectReq);
            return extractBinaryOrThrow(redirectRes, 'download redirect');
        }

        if (statusCode == 200) {
            return extractBinaryOrThrow(generateResponse, 'initial generate response');
        }

        throw new DocGenException(buildHttpErrorMessage(
            'DocGen request failed',
            generateResponse
        ));
    }

    @TestVisible
    private static Blob extractBinaryOrThrow(HttpResponse response, String stageLabel) {
        if (response == null) {
            throw new DocGenException('No response received during ' + stageLabel + '.');
        }

        Integer statusCode = response.getStatusCode();
        if (statusCode < 200 || statusCode >= 300) {
            throw new DocGenException(buildHttpErrorMessage(
                'Unexpected response during ' + stageLabel,
                response
            ));
        }

        String contentType = response.getHeader('Content-Type');
        if (looksLikeTextResponse(contentType)) {
            String body = response.getBody();
            throw new DocGenException(
                'DocGen returned text/HTML instead of a file during ' +
                stageLabel +
                '. This usually means the template, parent record, or request parameters are wrong. ' +
                'Response body: ' +
                abbreviate(body, 2000)
            );
        }

        Blob bodyBlob = response.getBodyAsBlob();
        if (bodyBlob == null || bodyBlob.size() == 0) {
            throw new DocGenException(
                'Downloaded file was empty during ' + stageLabel + '.'
            );
        }

        return bodyBlob;
    }

    @TestVisible
    private static String buildGenerateEndpoint(
        String targetUrl,
        Id templateVersionId,
        Id parentId,
        String parentType,
        String documentName,
        String outputFormat,
        String accessToken
    ) {
        Map<String, String> params = new Map<String, String>{
            'templateId' => String.valueOf(templateVersionId),
            'parentId' => String.valueOf(parentId),
            'parentType' => parentType,
            'documentName' => documentName,
            'documentFormat' => outputFormat,
            'domain' => Url.getOrgDomainUrl().getHost(),
            'sessionId' => accessToken
        };

        if (outputFormat == 'pdf') {
            params.put('pdf', '1');
        }

        List<String> queryParts = new List<String>();
        for (String key : params.keySet()) {
            String value = params.get(key);
            if (!String.isBlank(value)) {
                queryParts.add(key + '=' + EncodingUtil.urlEncode(value, 'UTF-8'));
            }
        }

        return targetUrl + '?' + String.join(queryParts, '&');
    }

    @TestVisible
    private static SavedFileInfo saveFileToRecord(
        Id parentId,
        String fileName,
        Blob fileData
    ) {
        if (parentId == null) {
            throw new DocGenException('Attach-to record Id was blank.');
        }
        if (String.isBlank(fileName)) {
            throw new DocGenException('File name was blank.');
        }
        if (fileData == null || fileData.size() == 0) {
            throw new DocGenException('File data was empty.');
        }

        String cleanedFileName = fileName.trim();
        String title = stripExtension(cleanedFileName);

        ContentVersion cv = new ContentVersion();
        cv.Title = title;
        cv.PathOnClient = cleanedFileName;
        cv.VersionData = fileData;
        cv.IsMajorVersion = true;
        insert cv;

        Id contentDocumentId = [
            SELECT ContentDocumentId
            FROM ContentVersion
            WHERE Id = :cv.Id
        ].ContentDocumentId;

        ContentDocumentLink cdl = new ContentDocumentLink();
        cdl.ContentDocumentId = contentDocumentId;
        cdl.LinkedEntityId = parentId;
        cdl.ShareType = 'V';
        insert cdl;

        SavedFileInfo info = new SavedFileInfo();
        info.contentVersionId = cv.Id;
        info.contentDocumentId = contentDocumentId;
        return info;
    }

    private class SavedFileInfo {
        public Id contentVersionId;
        public Id contentDocumentId;
    }

    @TestVisible
    private static List<DocGenRequest> normalizeRequests(List<DocGenRequest> requests) {
        List<DocGenRequest> normalized = new List<DocGenRequest>();

        if (requests == null) {
            return normalized;
        }

        for (DocGenRequest request : requests) {
            if (request == null) {
                continue;
            }

            DocGenRequest copy = new DocGenRequest();
            copy.launchRecordId = request.launchRecordId;
            copy.attachToRecordId = request.attachToRecordId;
            copy.templateTitle = String.isBlank(request.templateTitle)
                ? null
                : request.templateTitle.trim();
            copy.documentName = String.isBlank(request.documentName)
                ? null
                : request.documentName.trim();
            copy.outputFormat = String.isBlank(request.outputFormat)
                ? null
                : request.outputFormat.trim().toLowerCase();
            copy.settingsDeveloperName =
                normalizeSettingsDeveloperName(request.settingsDeveloperName);
            copy.statusFieldApiName =
                normalizeOptionalFieldApiName(request.statusFieldApiName);
            copy.messageFieldApiName =
                normalizeOptionalFieldApiName(request.messageFieldApiName);
            copy.lastRunFieldApiName =
                normalizeOptionalFieldApiName(request.lastRunFieldApiName);
            copy.fileIdFieldApiName =
                normalizeOptionalFieldApiName(request.fileIdFieldApiName);

            normalized.add(copy);
        }

        return normalized;
    }

    @TestVisible
    private static void validateResolvedRequest(DocGenRequest request) {
        if (request == null) {
            throw new DocGenException('Request was blank.');
        }

        if (request.launchRecordId == null) {
            throw new DocGenException(
                'launchRecordId is required because it is used as the DocGen parent record.'
            );
        }

        if (resolveAttachToRecordId(request) == null) {
            throw new DocGenException(
                'attachToRecordId was not provided, and launchRecordId was blank.'
            );
        }

        if (String.isBlank(resolveParentType(request))) {
            throw new DocGenException(
                'docGenParentType could not be determined from launchRecordId.'
            );
        }

        if (String.isBlank(request.templateTitle)) {
            throw new DocGenException('templateTitle is required.');
        }

        if (String.isBlank(request.outputFormat)) {
            throw new DocGenException('outputFormat is required.');
        }
    }

    @TestVisible
    private static Id resolveAttachToRecordId(DocGenRequest request) {
        if (request == null) {
            return null;
        }

        return request.attachToRecordId != null
            ? request.attachToRecordId
            : request.launchRecordId;
    }

    @TestVisible
    private static Id resolveParentId(DocGenRequest request) {
        return request == null ? null : request.launchRecordId;
    }

    @TestVisible
    private static String resolveParentType(DocGenRequest request) {
        Id parentId = resolveParentId(request);
        if (parentId == null) {
            return null;
        }

        return parentId.getSObjectType().getDescribe().getName();
    }

    @TestVisible
    private static String resolveOutputFormat(DocGenRequest request) {
        String outputFormat = request != null ? request.outputFormat : null;
        outputFormat = String.isBlank(outputFormat)
            ? null
            : outputFormat.trim().toLowerCase();

        if (String.isBlank(outputFormat)) {
            throw new DocGenException('outputFormat is required.');
        }

        if (outputFormat != 'pdf' && outputFormat != 'docx') {
            throw new DocGenException(
                'Unsupported output format "' + outputFormat + '". Use pdf or docx.'
            );
        }

        return outputFormat;
    }

    @TestVisible
    private static String resolveDocumentName(
        DocGenRequest request,
        String outputFormat
    ) {
        String baseName = request != null ? request.documentName : null;

        if (String.isBlank(baseName)) {
            Id nameSeed = request != null
                ? (
                    request.launchRecordId != null
                        ? request.launchRecordId
                        : request.attachToRecordId
                )
                : null;

            baseName = 'Generated Document' +
                (nameSeed != null ? ' - ' + String.valueOf(nameSeed) : '');
        }

        return ensureFileExtension(baseName.trim(), outputFormat);
    }

    @TestVisible
    private static String safeResolveDocumentNameForError(DocGenRequest request) {
        try {
            String outputFormat = request != null && !String.isBlank(request.outputFormat)
                ? request.outputFormat.trim().toLowerCase()
                : ERROR_FILE_NAME_FALLBACK_FORMAT;

            return resolveDocumentName(request, outputFormat);
        } catch (Exception e) {
            return null;
        }
    }

    @TestVisible
    private static String normalizeSettingsDeveloperName(String settingsDeveloperName) {
        return String.isBlank(settingsDeveloperName)
            ? DEFAULT_SETTINGS_DEVELOPER_NAME
            : settingsDeveloperName.trim();
    }

    @TestVisible
    private static String normalizeOptionalFieldApiName(String fieldApiName) {
        return String.isBlank(fieldApiName) ? null : fieldApiName.trim();
    }

    @TestVisible
    private static Boolean hasExplicitWritebackConfiguration(DocGenRequest request) {
        if (request == null) {
            return false;
        }

        return normalizeOptionalFieldApiName(request.statusFieldApiName) != null
            || normalizeOptionalFieldApiName(request.messageFieldApiName) != null
            || normalizeOptionalFieldApiName(request.lastRunFieldApiName) != null
            || normalizeOptionalFieldApiName(request.fileIdFieldApiName) != null;
    }

    @TestVisible
    private static String resolveConfiguredFieldApiName(
        String configuredFieldApiName,
        String defaultFieldApiName,
        Boolean hasExplicitWritebackConfiguration
    ) {
        String normalizedConfigured = normalizeOptionalFieldApiName(configuredFieldApiName);

        if (normalizedConfigured != null) {
            return normalizedConfigured;
        }

        return hasExplicitWritebackConfiguration ? null : defaultFieldApiName;
    }

    @TestVisible
    private static String resolveStatusFieldApiName(DocGenRequest request) {
        return resolveConfiguredFieldApiName(
            request != null ? request.statusFieldApiName : null,
            DEFAULT_STATUS_FIELD,
            hasExplicitWritebackConfiguration(request)
        );
    }

    @TestVisible
    private static String resolveMessageFieldApiName(DocGenRequest request) {
        return resolveConfiguredFieldApiName(
            request != null ? request.messageFieldApiName : null,
            DEFAULT_MESSAGE_FIELD,
            hasExplicitWritebackConfiguration(request)
        );
    }

    @TestVisible
    private static String resolveLastRunFieldApiName(DocGenRequest request) {
        return resolveConfiguredFieldApiName(
            request != null ? request.lastRunFieldApiName : null,
            DEFAULT_LAST_RUN_FIELD,
            hasExplicitWritebackConfiguration(request)
        );
    }

    @TestVisible
    private static String resolveFileIdFieldApiName(DocGenRequest request) {
        return resolveConfiguredFieldApiName(
            request != null ? request.fileIdFieldApiName : null,
            DEFAULT_FILE_ID_FIELD,
            hasExplicitWritebackConfiguration(request)
        );
    }

    @TestVisible
    private static String normalizeTargetUrl(String targetUrl) {
        if (String.isBlank(targetUrl)) {
            throw new DocGenException('Target_Url__c is missing on Automated DocGen Setting.');
        }

        String normalized = targetUrl.trim();
        while (normalized.endsWith('/')) {
            normalized = normalized.substring(0, normalized.length() - 1);
        }
        return normalized;
    }

    @TestVisible
    private static String ensureFileExtension(String fileName, String outputFormat) {
        String lowerFileName = fileName.toLowerCase();
        String extension = '.' + outputFormat.toLowerCase();

        if (lowerFileName.endsWith('.pdf') || lowerFileName.endsWith('.docx')) {
            return fileName;
        }

        return fileName + extension;
    }

    @TestVisible
    private static String stripExtension(String fileName) {
        if (String.isBlank(fileName)) {
            return fileName;
        }

        String lowerFileName = fileName.toLowerCase();
        if (lowerFileName.endsWith('.pdf')) {
            return fileName.substring(0, fileName.length() - 4);
        }
        if (lowerFileName.endsWith('.docx')) {
            return fileName.substring(0, fileName.length() - 5);
        }

        return fileName;
    }

    @TestVisible
    private static Boolean looksLikeTextResponse(String contentType) {
        if (String.isBlank(contentType)) {
            return false;
        }

        String normalized = contentType.toLowerCase();
        return normalized.contains('text/')
            || normalized.contains('application/json')
            || normalized.contains('application/xml')
            || normalized.contains('text/html')
            || normalized.contains('text/plain');
    }

    @TestVisible
    private static String buildHttpErrorMessage(String prefix, HttpResponse response) {
        String details = response != null ? response.getBody() : null;
        return prefix +
            '. Status=' +
            (response != null ? response.getStatusCode() : null) +
            ' ' +
            (response != null ? response.getStatus() : null) +
            '. Body=' +
            abbreviate(details, 2000);
    }

    @TestVisible
    private static SObject buildLaunchRecordStatusUpdate(
        DocGenRequest request,
        DocGenResult result
    ) {
        if (request == null || request.launchRecordId == null || result == null) {
            return null;
        }

        Schema.SObjectType launchType = request.launchRecordId.getSObjectType();
        Map<String, Schema.SObjectField> fields = launchType.getDescribe().fields.getMap();
        SObject recordToUpdate = launchType.newSObject(request.launchRecordId);

        String statusFieldApiName = resolveStatusFieldApiName(request);
        String messageFieldApiName = resolveMessageFieldApiName(request);
        String lastRunFieldApiName = resolveLastRunFieldApiName(request);
        String fileIdFieldApiName = resolveFileIdFieldApiName(request);

        Boolean hasValues = false;

        hasValues = putIfFieldExists(
            recordToUpdate,
            fields,
            statusFieldApiName,
            result.success == true ? 'Success' : 'Error'
        ) || hasValues;

        hasValues = putIfFieldExists(
            recordToUpdate,
            fields,
            messageFieldApiName,
            abbreviate(result.message, MAX_STATUS_MESSAGE_LENGTH)
        ) || hasValues;

        hasValues = putIfFieldExists(
            recordToUpdate,
            fields,
            lastRunFieldApiName,
            resolveLastRunFieldValue(fields, lastRunFieldApiName)
        ) || hasValues;

        hasValues = putIfFieldExists(
            recordToUpdate,
            fields,
            fileIdFieldApiName,
            (result.success == true && result.contentDocumentId != null)
                ? String.valueOf(result.contentDocumentId)
                : null
        ) || hasValues;

        if (!hasValues) {
            System.debug(
                LoggingLevel.WARN,
                'No configured Automated DocGen writeback fields were found on launch object ' +
                launchType.getDescribe().getName() +
                ' for record ' +
                String.valueOf(request.launchRecordId) +
                '. Config=' +
                JSON.serialize(new Map<String, String>{
                    'statusFieldApiName' => statusFieldApiName,
                    'messageFieldApiName' => messageFieldApiName,
                    'lastRunFieldApiName' => lastRunFieldApiName,
                    'fileIdFieldApiName' => fileIdFieldApiName
                })
            );
            return null;
        }

        return recordToUpdate;
    }

    @TestVisible
    private static Object resolveLastRunFieldValue(
        Map<String, Schema.SObjectField> fields,
        String fieldApiName
    ) {
        if (fields == null || String.isBlank(fieldApiName) || !fields.containsKey(fieldApiName)) {
            return System.now();
        }

        Schema.DisplayType fieldType = fields.get(fieldApiName).getDescribe().getType();

        if (fieldType == Schema.DisplayType.Date) {
            return System.today();
        }

        if (isStringLikeFieldType(fieldType)) {
            return String.valueOf(System.now());
        }

        return System.now();
    }

    @TestVisible
    private static Boolean isStringLikeFieldType(Schema.DisplayType fieldType) {
        return fieldType == Schema.DisplayType.String
            || fieldType == Schema.DisplayType.TextArea
            || fieldType == Schema.DisplayType.Email
            || fieldType == Schema.DisplayType.Url
            || fieldType == Schema.DisplayType.Phone
            || fieldType == Schema.DisplayType.Picklist
            || fieldType == Schema.DisplayType.MultiPicklist;
    }

    @TestVisible
    private static Boolean putIfFieldExists(
        SObject recordToUpdate,
        Map<String, Schema.SObjectField> fields,
        String fieldApiName,
        Object value
    ) {
        if (recordToUpdate == null || fields == null || String.isBlank(fieldApiName)) {
            return false;
        }

        if (!fields.containsKey(fieldApiName)) {
            return false;
        }

        Schema.DescribeFieldResult fieldDescribe = fields.get(fieldApiName).getDescribe();
        if (!fieldDescribe.isUpdateable()) {
            return false;
        }

        recordToUpdate.put(fieldApiName, value);
        return true;
    }

    @TestVisible
    private static void addLaunchRecordUpdate(
        Map<String, List<SObject>> updatesByType,
        SObject recordToUpdate
    ) {
        if (updatesByType == null || recordToUpdate == null) {
            return;
        }

        String objectApiName = recordToUpdate.getSObjectType().getDescribe().getName();

        if (!updatesByType.containsKey(objectApiName)) {
            updatesByType.put(objectApiName, new List<SObject>());
        }

        updatesByType.get(objectApiName).add(recordToUpdate);
    }

    @TestVisible
    private static void persistLaunchRecordUpdates(Map<String, List<SObject>> updatesByType) {
        if (updatesByType == null || updatesByType.isEmpty()) {
            return;
        }

        for (String objectApiName : updatesByType.keySet()) {
            List<SObject> recordsToUpdate = updatesByType.get(objectApiName);

            if (recordsToUpdate == null || recordsToUpdate.isEmpty()) {
                continue;
            }

            Database.SaveResult[] saveResults = Database.update(recordsToUpdate, false);

            for (Integer i = 0; i < saveResults.size(); i++) {
                if (saveResults[i].isSuccess()) {
                    continue;
                }

                List<String> errors = new List<String>();
                for (Database.Error err : saveResults[i].getErrors()) {
                    errors.add(err.getStatusCode() + ': ' + err.getMessage());
                }

                System.debug(
                    LoggingLevel.ERROR,
                    'Failed to update Automated DocGen status on ' +
                    objectApiName +
                    ' record ' +
                    String.valueOf(recordsToUpdate[i].get('Id')) +
                    '. Errors: ' +
                    String.join(errors, ' | ')
                );
            }
        }
    }

    @TestVisible
    private static String abbreviate(String input, Integer maxLength) {
        if (input == null) {
            return null;
        }
        if (maxLength == null || maxLength <= 0 || input.length() <= maxLength) {
            return input;
        }
        return input.substring(0, maxLength) + '...';
    }
}
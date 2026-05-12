public with sharing class AbsFieldCreatorController {
    @AuraEnabled(cacheable=true)
    public static List<AbsFieldCreatorTypes.ObjectOption> listObjects() {
        try {
            return new AbsFieldCreatorService().listObjects();
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static AbsFieldCreatorTypes.DescribeResult describeObject(String objectApiName) {
        try {
            return new AbsFieldCreatorService().describeObject(objectApiName);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static AbsFieldCreatorTypes.GrantTargetsResult listGrantTargets() {
        try {
            return new AbsFieldCreatorService().listGrantTargets();
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.CreateFieldResult createCustomField(
        String requestJson
    ) {
        try {
            return new AbsFieldCreatorService().createCustomField(
                parseCreateFieldRequest(requestJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.CreateFieldResult createCustomFieldWithSession(
        String requestJson,
        String sessionId
    ) {
        try {
            return new AbsFieldCreatorService().createCustomFieldWithSession(
                parseCreateFieldRequest(requestJson),
                sessionId
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.DeleteFieldsResult deleteCustomFields(
        List<String> fieldFullNames
    ) {
        try {
            return new AbsFieldCreatorService().deleteCustomFields(fieldFullNames);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.DeleteFieldsResult deleteCustomFieldsWithSession(
        List<String> fieldFullNames,
        String sessionId
    ) {
        try {
            return new AbsFieldCreatorService().deleteCustomFieldsWithSession(
                fieldFullNames,
                sessionId
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.FieldPermissionResult upsertFieldPermissions(
        String requestJson
    ) {
        try {
            return new AbsFieldCreatorService().upsertFieldPermissions(
                parseFieldPermissionRequest(requestJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<AbsFieldCreatorTypes.FieldPermissionStatus> verifyFieldPermissions(
        List<String> parentIds,
        List<String> fields
    ) {
        try {
            return new AbsFieldCreatorService().verifyFieldPermissions(parentIds, fields);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<AbsFieldCreatorTypes.ExistingFieldResult> checkExistingCustomFields(
        List<String> fieldFullNames
    ) {
        try {
            return new AbsFieldCreatorService().checkExistingCustomFields(fieldFullNames);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static AbsFieldCreatorTypes.ScoutAccessStatus getScoutAccessStatus() {
        AbsFieldCreatorTypes.ScoutAccessStatus status =
            new AbsFieldCreatorTypes.ScoutAccessStatus();
        status.namedCredentialName = getConfiguredScoutNamedCredentialName();
        status.agentId = getConfiguredScoutAgentId();
        status.model = getConfiguredScoutModel();

        try {
            Integer credentialCount = [
                SELECT COUNT()
                FROM NamedCredential
                WHERE DeveloperName = :status.namedCredentialName
            ];
            status.enabled = credentialCount > 0;
            status.label = status.enabled ? 'Enabled' : 'Not Enabled';
            status.detail = status.enabled
                ? 'Scout named credential is available.'
                : 'Scout named credential was not found.';
        } catch (Exception ex) {
            status.enabled = false;
            status.label = 'Unable To Verify';
            status.detail = ex.getMessage();
        }

        return status;
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.ScoutResponse generateScoutRows(
        String prompt,
        String contextJson,
        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files
    ) {
        try {
            return new AbsFieldCreatorService().generateScoutRows(prompt, contextJson, files);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    public static AbsFieldCreatorTypes.ScoutResponse generateScoutRows(
        String prompt,
        String contextJson
    ) {
        return generateScoutRows(
            prompt,
            contextJson,
            new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
        );
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.ScoutResponse generateScoutFormula(
        String prompt,
        String contextJson,
        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files
    ) {
        try {
            return new AbsFieldCreatorService().generateScoutFormula(prompt, contextJson, files);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    public static AbsFieldCreatorTypes.ScoutResponse generateScoutFormula(
        String prompt,
        String contextJson
    ) {
        return generateScoutFormula(
            prompt,
            contextJson,
            new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
        );
    }

    @AuraEnabled
    public static AbsFieldCreatorTypes.ScoutResponse enhanceScoutPrompt(
        String prompt,
        String contextJson,
        String mode
    ) {
        try {
            return new AbsFieldCreatorService().enhanceScoutPrompt(
                prompt,
                contextJson,
                mode
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @TestVisible
    static AbsFieldCreatorTypes.CreateFieldRequest parseCreateFieldRequest(
        String requestJson
    ) {
        if (String.isBlank(requestJson)) {
            return new AbsFieldCreatorTypes.CreateFieldRequest();
        }
        AbsFieldCreatorTypes.CreateFieldRequest request =
            (AbsFieldCreatorTypes.CreateFieldRequest) JSON.deserialize(
                requestJson,
                AbsFieldCreatorTypes.CreateFieldRequest.class
            );
        return request == null
            ? new AbsFieldCreatorTypes.CreateFieldRequest()
            : request;
    }

    @TestVisible
    static AbsFieldCreatorTypes.FieldPermissionRequest parseFieldPermissionRequest(
        String requestJson
    ) {
        if (String.isBlank(requestJson)) {
            return new AbsFieldCreatorTypes.FieldPermissionRequest();
        }
        AbsFieldCreatorTypes.FieldPermissionRequest request =
            (AbsFieldCreatorTypes.FieldPermissionRequest) JSON.deserialize(
                requestJson,
                AbsFieldCreatorTypes.FieldPermissionRequest.class
            );
        return request == null
            ? new AbsFieldCreatorTypes.FieldPermissionRequest()
            : request;
    }

    private static AuraHandledException buildHandledException(Exception ex) {
        return new AuraHandledException(ex.getMessage());
    }

    private static String getConfiguredScoutNamedCredentialName() {
        String configured = Label.AbsScoutNamedCredentialName;
        return String.isBlank(configured) || configured == '__BLANK__'
            ? 'Abs_Scout'
            : configured.trim();
    }

    private static String getConfiguredScoutAgentId() {
        String configured = Label.AbsScoutDefaultAgentId;
        return String.isBlank(configured) || configured == '__BLANK__'
            ? 'sitetracker'
            : configured.trim();
    }

    private static String getConfiguredScoutModel() {
        String configured = Label.AbsScoutDefaultModel;
        return String.isBlank(configured) || configured == '__BLANK__'
            ? null
            : configured.trim();
    }
}
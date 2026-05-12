public with sharing class AbsFileMigratorController {
    @AuraEnabled
    public static AbsFileMigratorTypes.SaveCheckpointResult saveCheckpoint(
        String requestJson
    ) {
        try {
            return new AbsFileMigratorService().saveCheckpoint(
                parseSaveCheckpointRequest(requestJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static AbsFileMigratorTypes.ResolveTargetsResult resolveTargets(
        String requestJson
    ) {
        try {
            return new AbsFileMigratorService().resolveTargets(
                parseResolveTargetsRequest(requestJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @TestVisible
    static AbsFileMigratorTypes.SaveCheckpointRequest parseSaveCheckpointRequest(
        String requestJson
    ) {
        if (String.isBlank(requestJson)) {
            return new AbsFileMigratorTypes.SaveCheckpointRequest();
        }
        AbsFileMigratorTypes.SaveCheckpointRequest request =
            (AbsFileMigratorTypes.SaveCheckpointRequest) JSON.deserialize(
                requestJson,
                AbsFileMigratorTypes.SaveCheckpointRequest.class
            );
        return request == null
            ? new AbsFileMigratorTypes.SaveCheckpointRequest()
            : request;
    }

    @TestVisible
    static AbsFileMigratorTypes.ResolveTargetsRequest parseResolveTargetsRequest(
        String requestJson
    ) {
        if (String.isBlank(requestJson)) {
            return new AbsFileMigratorTypes.ResolveTargetsRequest();
        }
        AbsFileMigratorTypes.ResolveTargetsRequest request =
            (AbsFileMigratorTypes.ResolveTargetsRequest) JSON.deserialize(
                requestJson,
                AbsFileMigratorTypes.ResolveTargetsRequest.class
            );
        return request == null
            ? new AbsFileMigratorTypes.ResolveTargetsRequest()
            : request;
    }

    private static AuraHandledException buildHandledException(Exception ex) {
        return new AuraHandledException(ex.getMessage());
    }
}
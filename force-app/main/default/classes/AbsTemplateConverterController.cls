public with sharing class AbsTemplateConverterController {
    @AuraEnabled(cacheable=true)
    public static String getHelpUrl() {
        return System.Label.AbsTemplateConverterHelpUrl;
    }

    @AuraEnabled(cacheable=true)
    public static List<AbsTemplateConverterTypes.TemplateOption> getProjectTemplateOptions(String searchText) {
        try {
            return new AbsTemplateConverterService().getProjectTemplateOptions(searchText);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsTemplateConverterTypes.PreflightResult preflight(
        Id sourceTemplateId,
        String targetName,
        String remediationDraftJson
    ) {
        try {
            return new AbsTemplateConverterService().preflight(
                sourceTemplateId,
                targetName,
                parseRemediationDraft(remediationDraftJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsTemplateConverterTypes.TargetTemplateStatus getTargetTemplateStatus(
        String targetName
    ) {
        try {
            return new AbsTemplateConverterService().getTargetTemplateStatus(targetName);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static Id startConversion(
        Id sourceTemplateId,
        String targetName,
        String remediationDraftJson
    ) {
        try {
            return System.enqueueJob(
                new AbsTemplateConverterAsyncJob(
                    sourceTemplateId,
                    targetName,
                    remediationDraftJson
                )
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsTemplateConverterTypes.ConversionJobStatus getConversionJobStatus(
        Id jobId
    ) {
        try {
            if (jobId == null) {
                return null;
            }

            AsyncApexJob job = [
                SELECT Id, Status, NumberOfErrors, ExtendedStatus, CompletedDate
                FROM AsyncApexJob
                WHERE Id = :jobId
                LIMIT 1
            ];

            AbsTemplateConverterTypes.ConversionJobStatus status =
                new AbsTemplateConverterTypes.ConversionJobStatus();
            status.jobId = job.Id;
            status.status = job.Status;
            status.numberOfErrors = job.NumberOfErrors;
            status.extendedStatus = job.ExtendedStatus;
            status.completedDate = job.CompletedDate;
            return status;
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsTemplateConverterTypes.TemplateFinalizeResult finalizeConvertedTemplate(
        Id templateId
    ) {
        try {
            return new AbsTemplateConverterService().finalizeConvertedTemplate(templateId);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static String runConversion(
        Id sourceTemplateId,
        String targetName,
        String remediationDraftJson
    ) {
        try {
            return System.JSON.serialize(
                new AbsTemplateConverterService().runConversion(
                    sourceTemplateId,
                    targetName,
                    parseRemediationDraft(remediationDraftJson)
                )
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static AbsTemplateConverterTypes.ActivityPreviewResult getActivityPreview(
        Id sourceTemplateId,
        String remediationDraftJson,
        Integer pageNumber,
        Integer pageSize
    ) {
        try {
            return new AbsTemplateConverterService().getActivityPreview(
                sourceTemplateId,
                parseRemediationDraft(remediationDraftJson),
                pageNumber,
                pageSize
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static String buildWbsPredecessorAssistPrompt(
        Id sourceTemplateId,
        String remediationDraftJson
    ) {
        try {
            return new AbsTemplateConverterService().buildWbsPredecessorAssistPrompt(
                sourceTemplateId,
                parseRemediationDraft(remediationDraftJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled
    public static String buildMigrationAuditPrompt(
        Id sourceTemplateId,
        String targetName,
        String remediationDraftJson
    ) {
        try {
            return new AbsTemplateConverterService().buildMigrationAuditPrompt(
                sourceTemplateId,
                targetName,
                parseRemediationDraft(remediationDraftJson)
            );
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    public static AbsTemplateConverterTypes.RemediationDraft parseRemediationDraft(
        String remediationDraftJson
    ) {
        if (String.isBlank(remediationDraftJson)) {
            return new AbsTemplateConverterTypes.RemediationDraft();
        }

        AbsTemplateConverterTypes.RemediationDraft draft =
            (AbsTemplateConverterTypes.RemediationDraft) System.JSON.deserialize(
                remediationDraftJson,
                AbsTemplateConverterTypes.RemediationDraft.class
            );

        return draft == null ? new AbsTemplateConverterTypes.RemediationDraft() : draft;
    }

    private static AuraHandledException buildHandledException(Exception ex) {
        return new AuraHandledException(ex.getMessage());
    }
}
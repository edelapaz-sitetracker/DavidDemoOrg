public with sharing class AbsTemplateLibraryController {
    private static final Integer TEMPLATE_LIMIT = 100;

    public class TemplateLibraryException extends Exception {
    }

    @AuraEnabled(cacheable=true)
    public static List<AbsTemplateLibraryTypes.TemplateSummary> listTemplates(
        String searchTerm
    ) {
        try {
            return queryTemplateSummaries(searchTerm);
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @AuraEnabled(cacheable=true)
    public static AbsTemplateLibraryTypes.TemplatePayload getTemplate(Id templateId) {
        try {
            if (templateId == null) {
                throw new TemplateLibraryException('Choose a template from the library.');
            }

            List<Abs_Template_Library__c> records = [
                SELECT Id,
                    Name,
                    TemplateName__c,
                    Category__c,
                    PayloadJson__c,
                    PayloadJsonPart2__c,
                    PayloadJsonPart3__c
                FROM Abs_Template_Library__c
                WHERE Id = :templateId AND IsActive__c = true
                LIMIT 1
            ];
            if (records.isEmpty()) {
                throw new TemplateLibraryException(
                    'The selected template is no longer available.'
                );
            }

            Abs_Template_Library__c record = records[0];
            String requestJson = concatenatePayload(record);
            parseTemplatePayload(requestJson);

            AbsTemplateLibraryTypes.TemplatePayload payload =
                new AbsTemplateLibraryTypes.TemplatePayload();
            payload.id = record.Id;
            payload.name = record.Name;
            payload.templateName = record.TemplateName__c;
            payload.category = record.Category__c;
            payload.requestJson = requestJson;
            return payload;
        } catch (Exception ex) {
            throw buildHandledException(ex);
        }
    }

    @TestVisible
    static List<AbsTemplateLibraryTypes.TemplateSummary> queryTemplateSummaries(
        String searchTerm
    ) {
        String normalizedSearch = String.isBlank(searchTerm)
            ? ''
            : searchTerm.trim();
        List<Abs_Template_Library__c> records;
        if (String.isBlank(normalizedSearch)) {
            records = [
                SELECT Id,
                    Name,
                    TemplateName__c,
                    Category__c,
                    Description__c,
                    SortOrder__c,
                    LastModifiedDate
                FROM Abs_Template_Library__c
                WHERE IsActive__c = true
                ORDER BY SortOrder__c ASC NULLS LAST, LastModifiedDate DESC
                LIMIT :TEMPLATE_LIMIT
            ];
        } else {
            String likeTerm = '%' + normalizedSearch + '%';
            records = [
                SELECT Id,
                    Name,
                    TemplateName__c,
                    Category__c,
                    Description__c,
                    SortOrder__c,
                    LastModifiedDate
                FROM Abs_Template_Library__c
                WHERE IsActive__c = true
                    AND (
                        Name LIKE :likeTerm
                        OR TemplateName__c LIKE :likeTerm
                        OR Category__c LIKE :likeTerm
                    )
                ORDER BY SortOrder__c ASC NULLS LAST, LastModifiedDate DESC
                LIMIT :TEMPLATE_LIMIT
            ];
        }

        List<AbsTemplateLibraryTypes.TemplateSummary> summaries =
            new List<AbsTemplateLibraryTypes.TemplateSummary>();
        for (Abs_Template_Library__c record : records) {
            summaries.add(toSummary(record));
        }
        return summaries;
    }

    @TestVisible
    static String concatenatePayload(Abs_Template_Library__c record) {
        if (record == null) {
            return '';
        }
        return String.valueOf(record.PayloadJson__c == null ? '' : record.PayloadJson__c) +
            String.valueOf(
                record.PayloadJsonPart2__c == null ? '' : record.PayloadJsonPart2__c
            ) +
            String.valueOf(
                record.PayloadJsonPart3__c == null ? '' : record.PayloadJsonPart3__c
            );
    }

    @TestVisible
    static AbsProjectTemplateCreatorTypes.CreateRequest parseTemplatePayload(
        String requestJson
    ) {
        if (String.isBlank(requestJson)) {
            throw new TemplateLibraryException(
                'The selected template does not have payload JSON.'
            );
        }

        try {
            Map<String, Object> rawPayload =
                (Map<String, Object>) JSON.deserializeUntyped(requestJson);
            if (
                rawPayload == null ||
                !rawPayload.containsKey('templateName') ||
                !rawPayload.containsKey('activityRows')
            ) {
                throw new TemplateLibraryException(
                    'Template payload JSON must include templateName and activityRows.'
                );
            }
            List<Object> rawRows = (List<Object>) rawPayload.get('activityRows');
            if (rawRows == null) {
                throw new TemplateLibraryException(
                    'Template payload JSON activityRows must be a list.'
                );
            }

            return AbsProjectTemplateCreatorController.parseRequest(requestJson);
        } catch (TemplateLibraryException ex) {
            throw ex;
        } catch (Exception ex) {
            throw new TemplateLibraryException(
                'Template payload JSON must match the Project Template Creator format.'
            );
        }
    }

    private static AbsTemplateLibraryTypes.TemplateSummary toSummary(
        Abs_Template_Library__c record
    ) {
        AbsTemplateLibraryTypes.TemplateSummary summary =
            new AbsTemplateLibraryTypes.TemplateSummary();
        summary.id = record.Id;
        summary.name = record.Name;
        summary.templateName = record.TemplateName__c;
        summary.category = record.Category__c;
        summary.description = record.Description__c;
        summary.sortOrder = record.SortOrder__c;
        summary.lastModifiedDate = record.LastModifiedDate;
        return summary;
    }

    private static AuraHandledException buildHandledException(Exception ex) {
        return new AuraHandledException(ex.getMessage());
    }
}
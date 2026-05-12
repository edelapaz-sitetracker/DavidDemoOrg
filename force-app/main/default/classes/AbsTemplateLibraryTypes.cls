public class AbsTemplateLibraryTypes {
    public class TemplateSummary {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String templateName;
        @AuraEnabled public String category;
        @AuraEnabled public String description;
        @AuraEnabled public Decimal sortOrder;
        @AuraEnabled public Datetime lastModifiedDate;
    }

    public class TemplatePayload {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String templateName;
        @AuraEnabled public String category;
        @AuraEnabled public String requestJson;
    }
}
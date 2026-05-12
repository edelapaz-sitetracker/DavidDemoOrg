@IsTest
private class AbsTemplateConverterConfigTest {
    @IsTest
    static void accessors_returnExpectedConverterMetadata() {
        System.assertEquals(
            'sitetracker__Project_Template__c',
            AbsTemplateConverterConfig.PROJECT_TEMPLATE_OBJECT
        );
        System.assertEquals(
            25,
            AbsTemplateConverterConfig.TEMPLATE_SEARCH_LIMIT
        );
        System.assertEquals(
            10,
            AbsTemplateConverterConfig.MAX_PREDECESSOR_COUNT
        );
        System.assertEquals(
            225,
            AbsTemplateConverterConfig.MAX_PREDECESSOR_FIELD_LENGTH
        );

        List<String> searchFields = AbsTemplateConverterConfig.getProjectTemplateSearchFields();
        List<String> queryFields = AbsTemplateConverterConfig.getProjectTemplateQueryFields();
        List<String> projectCopyFields = AbsTemplateConverterConfig.getProjectTemplateCopyFields();
        List<String> activityQueryFields = AbsTemplateConverterConfig.getActivityTemplateQueryFields();
        List<String> activityCopyFields = AbsTemplateConverterConfig.getActivityTemplateCopyFields();
        List<String> promptFields = AbsTemplateConverterConfig.getActivityTemplatePromptFields();
        List<String> previewFields = AbsTemplateConverterConfig.getActivityTemplatePreviewFields();
        Map<String, String> lookupWarnings = AbsTemplateConverterConfig.getActivityLookupWarningFields();
        List<String> supportedFieldTypes = AbsTemplateConverterConfig.getSupportedProjectFieldTypes();
        List<String> projectMappingNotes = AbsTemplateConverterConfig.getProjectTemplateMappingNotes();
        List<String> activityMappingNotes = AbsTemplateConverterConfig.getActivityTemplateMappingNotes();
        List<String> migrationNotes = AbsTemplateConverterConfig.getMigrationGuideSummaryNotes();
        List<String> auditSections = AbsTemplateConverterConfig.getMigrationAuditResponseSections();

        System.assert(searchFields.contains('LastModifiedBy.Name'));
        System.assert(queryFields.contains('sitetracker__Complete_Status__c'));
        System.assert(projectCopyFields.contains('sitetracker__Schedule_Show_WBS__c'));
        System.assert(activityQueryFields.contains('sitetracker__Rendered_Logic__c'));
        System.assert(activityCopyFields.contains('sitetracker__Rendered_Logic__c'));
        System.assert(promptFields.contains('sitetracker__Predecessor__c'));
        System.assert(previewFields.contains('sitetracker__Predecessor__c'));
        System.assertEquals(false, previewFields.contains('Name'));
        System.assertEquals('Job Template', lookupWarnings.get('sitetracker__Job_Template__c'));
        System.assert(supportedFieldTypes.contains('Lookup(User)'));
        System.assertEquals(18, AbsTemplateConverterConfig.getProjectTemplateMappedFieldCount());
        System.assertEquals(2, AbsTemplateConverterConfig.getProjectTemplateTransformRuleCount());
        System.assertEquals(47, AbsTemplateConverterConfig.getActivityTemplateMappedFieldCount());
        System.assertEquals(5, AbsTemplateConverterConfig.getActivityTemplateTransformRuleCount());
        System.assert(projectMappingNotes[0].contains('Copy 16 project template fields directly'));
        System.assert(activityMappingNotes[3].contains('Convert legacy predecessors'));
        System.assert(
            migrationNotes.contains(
                'Zero-lag ABS predecessors should follow the org-standard syntax without a trailing 0, such as 1.0FS instead of 1.0FS0.'
            )
        );
        System.assertEquals('Executive summary', auditSections[0]);
        System.assertEquals(
            true,
            AbsTemplateConverterConfig.ALLOWED_DEPENDENCY_TYPES.contains('FS')
        );
        System.assertEquals(
            true,
            AbsTemplateConverterConfig.ALLOWED_RENDERED_LOGIC_PREFIXES.contains('sitetracker__Project__c')
        );
    }
}
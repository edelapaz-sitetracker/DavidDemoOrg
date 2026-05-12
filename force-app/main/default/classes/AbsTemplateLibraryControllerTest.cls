@IsTest
private class AbsTemplateLibraryControllerTest {
    @IsTest
    static void listTemplates_returnsActiveFilteredAndSortedSummaries() {
        insert new List<Abs_Template_Library__c>{
            buildLibraryRecord('Fiber Closeout', 'SD West', true, 20, '{}'),
            buildLibraryRecord('Fiber Kickoff', 'SD West', true, 10, '{}'),
            buildLibraryRecord('Inactive Fiber', 'SD West', false, 1, '{}'),
            buildLibraryRecord('Permitting', 'BDG', true, 5, '{}')
        };

        List<AbsTemplateLibraryTypes.TemplateSummary> result =
            AbsTemplateLibraryController.listTemplates('fiber');

        System.assertEquals(2, result.size());
        System.assertEquals('Fiber Kickoff', result[0].templateName);
        System.assertEquals('Fiber Closeout', result[1].templateName);
        System.assertEquals('SD West', result[0].category);
        System.assertEquals(null, findSummary(result, 'Inactive Fiber'));
        System.assertEquals(null, findSummary(result, 'Permitting'));
    }

    @IsTest
    static void listTemplates_sortsNullSortOrdersByLastModifiedDateDescending() {
        Abs_Template_Library__c older =
            buildLibraryRecord('Older', 'General', true, null, '{}');
        Abs_Template_Library__c newer =
            buildLibraryRecord('Newer', 'General', true, null, '{}');
        insert new List<Abs_Template_Library__c>{ older, newer };

        older.Description__c = 'Updated later';
        update older;

        List<AbsTemplateLibraryTypes.TemplateSummary> result =
            AbsTemplateLibraryController.listTemplates(null);

        System.assertEquals('Older', result[0].templateName);
        System.assertEquals('Newer', result[1].templateName);
    }

    @IsTest
    static void getTemplate_concatenatesPayloadChunksAndParsesBuilderJson() {
        String part1 = '{"templateName":"Chunked Template","activityRows":[';
        String part2 = '{"rowOrder":1,"wbsCode":"1.0","name":"Kickoff",';
        String part3 =
            '"activityType":"Activity","enableScheduling":false,"daysType":"Business"}]}';
        Abs_Template_Library__c record =
            buildLibraryRecord('Chunked Template', 'General', true, 1, part1);
        record.PayloadJsonPart2__c = part2;
        record.PayloadJsonPart3__c = part3;
        insert record;

        AbsTemplateLibraryTypes.TemplatePayload result =
            AbsTemplateLibraryController.getTemplate(record.Id);

        System.assertEquals(record.Id, result.id);
        System.assertEquals('Chunked Template', result.templateName);
        System.assertEquals(part1 + part2 + part3, result.requestJson);

        AbsProjectTemplateCreatorTypes.CreateRequest parsed =
            AbsTemplateLibraryController.parseTemplatePayload(result.requestJson);
        System.assertEquals('Chunked Template', parsed.templateName);
        System.assertEquals(1, parsed.activityRows.size());
    }

    @IsTest
    static void getTemplate_rejectsMissingMalformedAndInactivePayloads() {
        Abs_Template_Library__c blankPayload =
            buildLibraryRecord('Blank', 'General', true, 1, null);
        Abs_Template_Library__c malformedPayload =
            buildLibraryRecord('Malformed', 'General', true, 2, 'not json');
        Abs_Template_Library__c missingRows =
            buildLibraryRecord('Missing Rows', 'General', true, 3, '{"templateName":"No Rows"}');
        Abs_Template_Library__c inactive =
            buildLibraryRecord(
                'Inactive',
                'General',
                false,
                4,
                '{"templateName":"Inactive","activityRows":[]}'
            );
        insert new List<Abs_Template_Library__c>{
            blankPayload,
            malformedPayload,
            missingRows,
            inactive
        };

        assertHandledGetTemplateFailure(blankPayload.Id);
        assertHandledGetTemplateFailure(malformedPayload.Id);
        assertHandledGetTemplateFailure(missingRows.Id);
        assertHandledGetTemplateFailure(inactive.Id);
        assertHandledGetTemplateFailure(null);
    }

    private static Abs_Template_Library__c buildLibraryRecord(
        String templateName,
        String category,
        Boolean active,
        Decimal sortOrder,
        String payloadJson
    ) {
        return new Abs_Template_Library__c(
            TemplateName__c = templateName,
            Category__c = category,
            Description__c = templateName + ' description',
            IsActive__c = active,
            SortOrder__c = sortOrder,
            PayloadJson__c = payloadJson
        );
    }

    private static AbsTemplateLibraryTypes.TemplateSummary findSummary(
        List<AbsTemplateLibraryTypes.TemplateSummary> summaries,
        String templateName
    ) {
        for (AbsTemplateLibraryTypes.TemplateSummary summary : summaries) {
            if (summary.templateName == templateName) {
                return summary;
            }
        }
        return null;
    }

    private static void assertHandledGetTemplateFailure(Id templateId) {
        try {
            AbsTemplateLibraryController.getTemplate(templateId);
            System.assert(false, 'Expected handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }
}
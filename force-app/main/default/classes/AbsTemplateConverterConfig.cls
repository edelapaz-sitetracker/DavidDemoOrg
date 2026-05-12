public class AbsTemplateConverterConfig {
    public static final String PROJECT_TEMPLATE_OBJECT = 'sitetracker__Project_Template__c';
    public static final String ACTIVITY_TEMPLATE_OBJECT = 'sitetracker__Activity_Template__c';
    public static final String PROJECT_OBJECT = 'sitetracker__Project__c';

    public static final String STEP_PROJECT_TEMPLATE = 'projectTemplate';
    public static final String STEP_ACTIVITY_TEMPLATE = 'activityTemplate';

    public static final String PROJECT_TEMPLATE_LABEL = 'Project Template Conversion';
    public static final String ACTIVITY_TEMPLATE_LABEL = 'Activity Template Conversion';

    public static final String PROJECT_TEMPLATE_ABS_FIELD = 'sitetracker__st_Enable_Enhanced_Scheduling__c';
    public static final String PROJECT_TEMPLATE_NAME_FIELD = 'Name';

    public static final String ACTIVITY_TEMPLATE_NAME_FIELD = 'Name';
    public static final String ACTIVITY_TEMPLATE_WBS_FIELD = 'sitetracker__WBS_Code__c';
    public static final String ACTIVITY_TEMPLATE_PREDECESSOR_FIELD = 'sitetracker__Predecessor__c';
    public static final String ACTIVITY_TEMPLATE_PREDECESSOR_TYPE_FIELD = 'sitetracker__Predecessor_Type__c';
    public static final String ACTIVITY_TEMPLATE_PROJECT_TEMPLATE_FIELD = 'sitetracker__Project_Template__c';
    public static final String ACTIVITY_TEMPLATE_CONDITION_FIELD = 'sitetracker__Condition__c';
    public static final String ACTIVITY_TEMPLATE_OWNER_FIELD = 'sitetracker__Activity_Owner_Field__c';
    public static final String ACTIVITY_TEMPLATE_RENDERED_LOGIC_FIELD = 'sitetracker__Rendered_Logic__c';
    public static final String ACTIVITY_TEMPLATE_ACTIVITY_TYPE_FIELD = 'sitetracker__Activity_Type__c';
    public static final String ACTIVITY_TEMPLATE_ST_MILESTONE_FIELD = 'sitetracker__st_Milestone__c';

    public static final Integer TEMPLATE_SEARCH_LIMIT = 25;
    public static final Integer MAX_SUPPORTED_ACTIVITY_TEMPLATE_COUNT = 1000;
    public static final Integer LARGE_TEMPLATE_THRESHOLD = 250;
    public static final Integer LARGE_TEMPLATE_PREVIEW_PAGE_SIZE = 100;
    public static final Integer LARGE_TEMPLATE_ISSUE_PAGE_SIZE = 50;
    public static final Integer LARGE_TEMPLATE_PROMPT_ISSUE_LIMIT = 25;
    public static final Integer CONVERSION_CHUNK_SIZE = 200;
    public static final Integer MAX_PREDECESSOR_COUNT = 10;
    public static final Integer MAX_PREDECESSOR_FIELD_LENGTH = 225;
    public static final String WBS_REGEX = '^[0-9]+(\\.[0-9]+)*(-[0-9]+(\\.[0-9]+)*)*$';
    public static final String ABS_PREDECESSOR_REGEX =
        '^[0-9]+(\\.[0-9]+)*(FS|FF|SS|SF)(?:[+-]?[0-9]+)?(?:,\\s*[0-9]+(\\.[0-9]+)*(FS|FF|SS|SF)(?:[+-]?[0-9]+)?)*$';
    public static final String PROJECT_FIELD_API_REGEX = '^[A-Za-z][A-Za-z0-9_]*__c$';

    public static final Set<String> ALLOWED_DEPENDENCY_TYPES = new Set<String>{ 'FS', 'FF', 'SS', 'SF' };
    public static final Set<String> ALLOWED_RENDERED_LOGIC_PREFIXES = new Set<String>{
        'sitetracker__Project__c',
        'sitetracker__Project__r',
        'Project__c',
        'Project__r'
    };

    public static List<String> getProjectTemplateSearchFields() {
        return new List<String>{
            'Id',
            'Name',
            'LastModifiedDate',
            'LastModifiedBy.Name',
            PROJECT_TEMPLATE_ABS_FIELD
        };
    }

    public static List<String> getProjectTemplateQueryFields() {
        return new List<String>{
            'Id',
            'Name',
            'sitetracker__Active__c',
            'sitetracker__Allow_Updates_to_Rendered_Items_Only__c',
            'sitetracker__Category__c',
            'sitetracker__Complete_Status__c',
            'sitetracker__Default_Price_Book__c',
            'sitetracker__File_Tags_Applied_On_Upload__c',
            'sitetracker__Manual_Forecast_Change_Behavior__c',
            'sitetracker__Project_Extension_Objects__c',
            'sitetracker__Project_Template_Key__c',
            'sitetracker__Schedule_Icon_API__c',
            'sitetracker__Schedule_Optional_Column_APIs_CSV__c',
            'sitetracker__Schedule_Optional_Column_Labels_CSV__c',
            'sitetracker__Schedule_Show_Duration__c',
            'sitetracker__Schedule_Show_WBS__c',
            'sitetracker__Schedule_Use_Layouts__c',
            'sitetracker__SiteTraker_Object__c',
            'sitetracker__st_Project_Type__c',
            'sitetracker__st_Allow_Custom_Predecessors__c',
            PROJECT_TEMPLATE_ABS_FIELD
        };
    }

    public static List<String> getProjectTemplateCopyFields() {
        return new List<String>{
            'sitetracker__Active__c',
            'sitetracker__st_Allow_Custom_Predecessors__c',
            'sitetracker__Allow_Updates_to_Rendered_Items_Only__c',
            'sitetracker__Category__c',
            'sitetracker__Complete_Status__c',
            'sitetracker__Default_Price_Book__c',
            'sitetracker__Manual_Forecast_Change_Behavior__c',
            'sitetracker__st_Project_Type__c',
            'sitetracker__Schedule_Icon_API__c',
            'sitetracker__Schedule_Optional_Column_APIs_CSV__c',
            'sitetracker__Schedule_Optional_Column_Labels_CSV__c',
            'sitetracker__Schedule_Show_Duration__c',
            'sitetracker__Schedule_Show_WBS__c',
            'sitetracker__Schedule_Use_Layouts__c',
            'sitetracker__SiteTraker_Object__c',
            'sitetracker__File_Tags_Applied_On_Upload__c'
        };
    }

    public static List<String> getActivityTemplateQueryFields() {
        return new List<String>{
            'Id',
            'Name',
            'sitetracker__Project_Template__c',
            'sitetracker__Activity_Category__c',
            'sitetracker__Activity_Owner_Field__c',
            'sitetracker__Activity_Owner__c',
            'sitetracker__Activity_Section__c',
            'sitetracker__Activity_Template_Key__c',
            'sitetracker__Activity_Type__c',
            'sitetracker__Actualize_on_Checklist_Completion__c',
            'sitetracker__Actualize_on_Document_Upload__c',
            'sitetracker__Actualize_on_Job_Completion__c',
            'sitetracker__Amount__c',
            'sitetracker__Checklist_Template__c',
            'sitetracker__Condition__c',
            'sitetracker__Critical__c',
            'sitetracker__Custom_Scheduling_Apex_Class__c',
            'sitetracker__Days_Type__c',
            'sitetracker__Description__c',
            'sitetracker__Document_Uploads__c',
            'sitetracker__Duration__c',
            'sitetracker__Email_on_Activity_Start__c',
            'sitetracker__Enable_Promise_Date__c',
            'sitetracker__Enable_Scheduling__c',
            'sitetracker__Field_Name__c',
            'sitetracker__File_Tags_Applied_On_Upload__c',
            'sitetracker__Financial_Activity__c',
            'sitetracker__Form_Page__c',
            'sitetracker__Form_Type__c',
            'sitetracker__Hide_Forecast__c',
            'sitetracker__Job_Template__c',
            'sitetracker__Optional_Activity__c',
            'sitetracker__Order__c',
            'sitetracker__Page_Layout__c',
            'sitetracker__Predecessor_Type__c',
            'sitetracker__Predecessor__c',
            'sitetracker__Project_Milestone__c',
            'sitetracker__Project_Status__c',
            'sitetracker__Propagate_Name_Changes__c',
            'sitetracker__Rendered_Logic__c',
            'sitetracker__Require_Completed_Checklist_to_Actualize__c',
            'sitetracker__Require_Job_Completion_to_Actualize__c',
            'sitetracker__Schedule_Activity_Color__c',
            'sitetracker__Schedule_Using_Predecessor_Forecast_Date__c',
            'sitetracker__Schedule_Width__c',
            'sitetracker__Sub_Milestone__c',
            'sitetracker__WBS_Code__c',
            'sitetracker__Milestone_Object_Type__c',
            'sitetracker__st_Require_Reason_for_ForecastDateChange__c',
            'sitetracker__st_RequirePredecessorCompletion__c',
            'sitetracker__st_Actualize_on_Predecessor_Completion__c',
            'sitetracker__st_Dependency_Type__c',
            'sitetracker__st_Is_Interconnection_Milestone__c',
            'sitetracker__st_Milestone__c',
            'sitetracker__st_Render_Object__c'
        };
    }

    public static List<String> getActivityTemplateCopyFields() {
        return new List<String>{
            'sitetracker__Activity_Category__c',
            'Name',
            'sitetracker__Activity_Owner__c',
            'sitetracker__Activity_Section__c',
            'sitetracker__Actualize_on_Document_Upload__c',
            'sitetracker__Actualize_on_Checklist_Completion__c',
            'sitetracker__Actualize_on_Job_Completion__c',
            'sitetracker__st_Actualize_on_Predecessor_Completion__c',
            'sitetracker__Amount__c',
            'sitetracker__Condition__c',
            'sitetracker__Critical__c',
            'sitetracker__Custom_Scheduling_Apex_Class__c',
            'sitetracker__Days_Type__c',
            'sitetracker__st_Dependency_Type__c',
            'sitetracker__Description__c',
            'sitetracker__Document_Uploads__c',
            'sitetracker__Duration__c',
            'sitetracker__Email_on_Activity_Start__c',
            'sitetracker__Enable_Promise_Date__c',
            'sitetracker__Enable_Scheduling__c',
            'sitetracker__Field_Name__c',
            'sitetracker__Financial_Activity__c',
            'sitetracker__Form_Page__c',
            'sitetracker__Checklist_Template__c',
            'sitetracker__Form_Type__c',
            'sitetracker__Hide_Forecast__c',
            'sitetracker__Job_Template__c',
            'sitetracker__Optional_Activity__c',
            'sitetracker__Order__c',
            'sitetracker__Page_Layout__c',
            'sitetracker__Project_Status__c',
            'sitetracker__Propagate_Name_Changes__c',
            'sitetracker__Require_Completed_Checklist_to_Actualize__c',
            'sitetracker__Require_Job_Completion_to_Actualize__c',
            'sitetracker__st_RequirePredecessorCompletion__c',
            'sitetracker__st_Require_Reason_for_ForecastDateChange__c',
            'sitetracker__Schedule_Activity_Color__c',
            'sitetracker__Schedule_Using_Predecessor_Forecast_Date__c',
            'sitetracker__Schedule_Width__c',
            'sitetracker__File_Tags_Applied_On_Upload__c',
            'sitetracker__WBS_Code__c',
            'sitetracker__Rendered_Logic__c'
        };
    }

    public static List<String> getActivityTemplatePromptFields() {
        return new List<String>{
            'Id',
            'Name',
            'sitetracker__WBS_Code__c',
            'sitetracker__Predecessor__c',
            'sitetracker__Predecessor_Type__c',
            'sitetracker__st_Dependency_Type__c',
            'sitetracker__Activity_Type__c',
            'sitetracker__st_Milestone__c',
            'sitetracker__Sub_Milestone__c',
            'sitetracker__Project_Milestone__c',
            'sitetracker__Duration__c',
            'sitetracker__Days_Type__c',
            'sitetracker__Activity_Owner_Field__c',
            'sitetracker__Rendered_Logic__c',
            'sitetracker__Condition__c',
            'sitetracker__Job_Template__c',
            'sitetracker__Checklist_Template__c',
            'sitetracker__Page_Layout__c',
            'sitetracker__Enable_Scheduling__c',
            'sitetracker__Activity_Template_Key__c',
            'sitetracker__st_Render_Object__c'
        };
    }

    public static List<String> getActivityTemplatePreviewFields() {
        List<String> previewFields = new List<String>();
        for (String fieldApi : getActivityTemplateQueryFields()) {
            if (fieldApi != 'Name') {
                previewFields.add(fieldApi);
            }
        }
        return previewFields;
    }

    public static List<String> getLargeTemplatePreviewFields() {
        return new List<String>{
            'sitetracker__Order__c',
            'sitetracker__Activity_Type__c',
            'sitetracker__WBS_Code__c',
            'sitetracker__Predecessor__c',
            'sitetracker__Rendered_Logic__c',
            'sitetracker__Activity_Owner_Field__c',
            'sitetracker__Condition__c'
        };
    }

    public static Map<String, String> getActivityLookupWarningFields() {
        return new Map<String, String>{
            'sitetracker__Job_Template__c' => 'Job Template',
            'sitetracker__Checklist_Template__c' => 'Checklist Template',
            'sitetracker__Page_Layout__c' => 'Page Layout'
        };
    }

    public static List<String> getSupportedProjectFieldTypes() {
        return new List<String>{
            'Text',
            'Checkbox',
            'Number',
            'Date',
            'DateTime',
            'Picklist',
            'Lookup(User)'
        };
    }

    public static Integer getProjectTemplateMappedFieldCount() {
        return 18;
    }

    public static Integer getProjectTemplateTransformRuleCount() {
        return 2;
    }

    public static Integer getActivityTemplateMappedFieldCount() {
        return 47;
    }

    public static Integer getActivityTemplateTransformRuleCount() {
        return 5;
    }

    public static List<String> getProjectTemplateMappingNotes() {
        return new List<String>{
            'Copy 16 project template fields directly from the source template.',
            'Set Name from the editable target template name input.',
            'Force sitetracker__st_Enable_Enhanced_Scheduling__c to true.',
            'Do not copy sitetracker__Project_Extension_Objects__c or sitetracker__Project_Template_Key__c.'
        };
    }

    public static List<String> getActivityTemplateMappingNotes() {
        return new List<String>{
            'Copy 42 activity template fields directly from the source template.',
            'Convert Activity Type "Milestone" to "Activity" and set sitetracker__st_Milestone__c = true.',
            'Strip any object prefix from sitetracker__Activity_Owner_Field__c before insert.',
            'Convert legacy predecessors to ABS WBS + dependency type + lag format.',
            'Rebind sitetracker__Project_Template__c to the newly inserted project template.',
            'Do not copy legacy-only template key, milestone-link, render-object, or predecessor-type helper fields.'
        };
    }

    public static List<String> getMigrationGuideSummaryNotes() {
        return new List<String>{
            'Do not convert a legacy template in place. Create a new ABS-enabled Project Template instead.',
            'Audit the legacy Activity Templates before migration, especially WBS codes, milestone usage, predecessor fields, owner fields, rendered logic, and project milestone links.',
            'If a WBS code is populated, it must be numeric and unique within the template. Blank WBS values pass through unchanged.',
            'Legacy predecessors move from WBS-only values plus a separate dependency type into the combined ABS predecessor format such as 1.0FS.',
            'Zero-lag ABS predecessors should follow the org-standard syntax without a trailing 0, such as 1.0FS instead of 1.0FS0.',
            'The converter can create a new ABS template even if another Project Template already uses the same Name value.',
            'Legacy Activity Type = "Milestone" should not remain Milestone in ABS. Use sitetracker__st_Milestone__c on an ABS activity instead.',
            'Project milestone links are not used in ABS and should not be carried forward as part of the ABS activity template model.',
            'Extension-object owner field and rendered-logic references must move onto sitetracker__Project__c because ABS evaluates render logic in the Project context.',
            'Sections 2-4 of the guide cover metadata migration, optional activity-data migration, and related-record relinking. They are outside this converter unless explicitly shown in the payload.'
        };
    }

    public static List<String> getMigrationAuditResponseSections() {
        return new List<String>{
            'Executive summary',
            'What happens to the legacy template',
            'What the ABS converter will create/change',
            'Blocking issues before conversion',
            'Cleanup needed before conversion',
            'Cleanup or follow-up needed after conversion',
            'Migration-guide steps this converter does not perform',
            'Activity-specific risks or notable records',
            'Any mismatch between the guide and the converter code'
        };
    }
}
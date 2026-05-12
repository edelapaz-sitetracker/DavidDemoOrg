public inherited sharing class AutomatedDocGenFlowAction {
    @TestVisible
    private static final String DEFAULT_SETTINGS_DEVELOPER_NAME = 'Settings';

    public class Request {
        @InvocableVariable(
            label='Launch Record Id'
            required=true
            description='Required. Record that launched the Flow. Also used as the DocGen parent record and the record that receives optional status writeback updates.'
        )
        public Id launchRecordId;

        @InvocableVariable(
            label='Attach Generated File To Record Id'
            description='Optional. If blank, Apex attaches the generated file to Launch Record Id.'
        )
        public Id attachToRecordId;

        @InvocableVariable(
            label='Template Title'
            required=true
            description='Exact ContentVersion Title of the template file.'
        )
        public String templateTitle;

        @InvocableVariable(
            label='Generated File Name'
            description='Optional. Example: Scope of Work - {!$Record.Name}. Extension is added automatically if missing.'
        )
        public String documentName;

        @InvocableVariable(
            label='Output Format'
            required=true
            description='Required. Allowed values: pdf or docx.'
        )
        public String outputFormat;

        @InvocableVariable(
            label='Settings Developer Name'
            description='Optional. Defaults to Settings.'
        )
        public String settingsDeveloperName;

        @InvocableVariable(
            label='Status Field API Name'
            description='Optional. Field on Launch Record Id to receive Success or Error. If all four writeback field inputs are blank, Apex uses the legacy default fields.'
        )
        public String statusFieldApiName;

        @InvocableVariable(
            label='Message Field API Name'
            description='Optional. Field on Launch Record Id to receive the final success or error message.'
        )
        public String messageFieldApiName;

        @InvocableVariable(
            label='Last Run Field API Name'
            description='Optional. Field on Launch Record Id to receive the final run timestamp/date.'
        )
        public String lastRunFieldApiName;

        @InvocableVariable(
            label='File Id Field API Name'
            description='Optional. Field on Launch Record Id to receive the generated ContentDocument Id.'
        )
        public String fileIdFieldApiName;
    }

    public class Result {
        @InvocableVariable(label='Queued')
        public Boolean queued;

        @InvocableVariable(label='Message')
        public String message;

        @InvocableVariable(label='Queue Job Id')
        public Id queueJobId;

        @InvocableVariable(label='Launch Record Id')
        public Id launchRecordId;

        @InvocableVariable(label='Attach To Record Id')
        public Id attachToRecordId;

        @InvocableVariable(label='DocGen Parent Record Id')
        public Id docGenParentId;

        @InvocableVariable(label='DocGen Parent Object API Name')
        public String docGenParentType;

        @InvocableVariable(label='Template Title')
        public String templateTitle;

        @InvocableVariable(label='Generated File Name')
        public String documentName;

        @InvocableVariable(label='Output Format')
        public String outputFormat;

        @InvocableVariable(label='Settings Developer Name')
        public String settingsDeveloperName;
    }

    @InvocableMethod(
        label='Generate Automated DocGen Document'
        description='Queues Sitetracker DocGen generation and links the generated file to the target record.'
    )
    public static List<Result> generateDocuments(List<Request> flowRequests) {
        List<Result> results = new List<Result>();

        if (flowRequests == null || flowRequests.isEmpty()) {
            return results;
        }

        List<AutomatedDocGenService.DocGenRequest> serviceRequests =
            new List<AutomatedDocGenService.DocGenRequest>();
        List<Integer> queuedResultIndexes = new List<Integer>();

        for (Request flowRequest : flowRequests) {
            Result result = buildBaseResult(flowRequest);

            String validationError = validate(flowRequest);
            if (!String.isBlank(validationError)) {
                result.queued = false;
                result.message = validationError;
            } else {
                serviceRequests.add(toServiceRequest(flowRequest));
                queuedResultIndexes.add(results.size());
                result.queued = true;
                result.message = 'Ready to queue.';
            }

            results.add(result);
        }

        if (!serviceRequests.isEmpty()) {
            try {
                Id queueJobId = AutomatedDocGenService.enqueue(serviceRequests);

                for (Integer resultIndex : queuedResultIndexes) {
                    Result result = results[resultIndex];
                    result.queueJobId = queueJobId;

                    if (queueJobId == null) {
                        result.queued = false;
                        result.message = 'No requests were queued.';
                    } else {
                        result.queued = true;
                        result.message = 'Document generation queued successfully.';
                    }
                }
            } catch (Exception e) {
                for (Integer resultIndex : queuedResultIndexes) {
                    Result result = results[resultIndex];
                    result.queued = false;
                    result.message = 'Failed to queue document generation: ' + e.getMessage();
                }
            }
        }

        return results;
    }

    @TestVisible
    private static Result buildBaseResult(Request flowRequest) {
        Result result = new Result();

        if (flowRequest == null) {
            result.queued = false;
            result.message = 'Request was blank.';
            result.settingsDeveloperName = DEFAULT_SETTINGS_DEVELOPER_NAME;
            return result;
        }

        result.launchRecordId = flowRequest.launchRecordId;
        result.attachToRecordId = flowRequest.attachToRecordId != null
            ? flowRequest.attachToRecordId
            : flowRequest.launchRecordId;
        result.docGenParentId = flowRequest.launchRecordId;
        result.docGenParentType = inferSObjectType(flowRequest.launchRecordId);
        result.templateTitle = trimToNull(flowRequest.templateTitle);
        result.documentName = trimToNull(flowRequest.documentName);
        result.outputFormat = normalizeOutputFormat(flowRequest.outputFormat);
        result.settingsDeveloperName = normalizeSettingsDeveloperName(flowRequest.settingsDeveloperName);

        return result;
    }

    @TestVisible
    private static AutomatedDocGenService.DocGenRequest toServiceRequest(Request flowRequest) {
        AutomatedDocGenService.DocGenRequest serviceRequest =
            new AutomatedDocGenService.DocGenRequest();
        serviceRequest.launchRecordId = flowRequest.launchRecordId;
        serviceRequest.attachToRecordId = flowRequest.attachToRecordId;
        serviceRequest.templateTitle = trimToNull(flowRequest.templateTitle);
        serviceRequest.documentName = trimToNull(flowRequest.documentName);
        serviceRequest.outputFormat = normalizeOutputFormat(flowRequest.outputFormat);
        serviceRequest.settingsDeveloperName =
            normalizeSettingsDeveloperName(flowRequest.settingsDeveloperName);
        serviceRequest.statusFieldApiName = trimToNull(flowRequest.statusFieldApiName);
        serviceRequest.messageFieldApiName = trimToNull(flowRequest.messageFieldApiName);
        serviceRequest.lastRunFieldApiName = trimToNull(flowRequest.lastRunFieldApiName);
        serviceRequest.fileIdFieldApiName = trimToNull(flowRequest.fileIdFieldApiName);
        return serviceRequest;
    }

    @TestVisible
    private static String validate(Request flowRequest) {
        if (flowRequest == null) {
            return 'Request was blank.';
        }

        if (flowRequest.launchRecordId == null) {
            return 'Launch Record Id is required.';
        }

        if (String.isBlank(flowRequest.templateTitle)) {
            return 'Template Title is required.';
        }

        if (String.isBlank(flowRequest.outputFormat)) {
            return 'Output Format is required.';
        }

        String normalizedOutputFormat = normalizeOutputFormat(flowRequest.outputFormat);
        if (normalizedOutputFormat != 'pdf' && normalizedOutputFormat != 'docx') {
            return 'Output Format must be pdf or docx.';
        }

        return null;
    }

    @TestVisible
    private static String normalizeSettingsDeveloperName(String settingsDeveloperName) {
        String normalized = trimToNull(settingsDeveloperName);
        return normalized == null ? DEFAULT_SETTINGS_DEVELOPER_NAME : normalized;
    }

    @TestVisible
    private static String normalizeOutputFormat(String outputFormat) {
        String normalized = trimToNull(outputFormat);
        return normalized == null ? null : normalized.toLowerCase();
    }

    @TestVisible
    private static String inferSObjectType(Id recordId) {
        return recordId == null
            ? null
            : recordId.getSObjectType().getDescribe().getName();
    }

    @TestVisible
    private static String trimToNull(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        return value.trim();
    }
}
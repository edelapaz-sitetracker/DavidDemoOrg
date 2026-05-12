public with sharing class AbsTemplateConverterAsyncJob implements Queueable {
    public class ConversionAsyncException extends Exception {
    }

    private Id sourceTemplateId;
    private String targetName;
    private String remediationDraftJson;

    public AbsTemplateConverterAsyncJob(
        Id sourceTemplateId,
        String targetName,
        String remediationDraftJson
    ) {
        this.sourceTemplateId = sourceTemplateId;
        this.targetName = targetName;
        this.remediationDraftJson = remediationDraftJson;
    }

    public void execute(QueueableContext context) {
        AbsTemplateConverterTypes.ConversionRunResult result =
            new AbsTemplateConverterService().runConversion(
            sourceTemplateId,
            targetName,
            AbsTemplateConverterController.parseRemediationDraft(remediationDraftJson)
        );

        if (result == null || result.success != true) {
            String message = result != null && String.isNotBlank(result.message)
                ? result.message
                : 'Conversion failed while Salesforce was running the background job.';
            throw new ConversionAsyncException(message);
        }
    }
}
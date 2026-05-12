public with sharing class AgentProviderConfig {
    @AuraEnabled public String provider { get; set; }
    @AuraEnabled public String model { get; set; }
    @AuraEnabled public String reasoningEffort { get; set; }
    @AuraEnabled public Integer maxTokens { get; set; }

    public static AgentProviderConfig defaultConfig() {
        AgentProviderConfig config = new AgentProviderConfig();
        config.provider = 'openai';
        config.model = 'gpt-5.5';
        config.reasoningEffort = 'high';
        config.maxTokens = 4096;
        return config;
    }

    public void applyOverrides(String requestedProvider, String requestedModel) {
        if (String.isNotBlank(requestedProvider)) {
            provider = requestedProvider.trim().toLowerCase();
        }
        if (String.isNotBlank(requestedModel)) {
            model = requestedModel.trim();
        }
        if (String.isBlank(provider)) {
            provider = 'openai';
        }
        if (String.isBlank(model)) {
            model = provider == 'anthropic' ? 'claude-placeholder' : 'gpt-5.5';
        }
        if (String.isBlank(reasoningEffort)) {
            reasoningEffort = 'high';
        }
        if (maxTokens == null || maxTokens <= 0) {
            maxTokens = 4096;
        }
    }
}
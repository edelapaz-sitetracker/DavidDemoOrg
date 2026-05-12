public with sharing class AgentProviderFactory {
    public static AgentModelProvider create(AgentProviderConfig config) {
        AgentProviderConfig effectiveConfig = config == null ? AgentProviderConfig.defaultConfig() : config;
        effectiveConfig.applyOverrides(effectiveConfig.provider, effectiveConfig.model);

        if (effectiveConfig.provider == 'openai') {
            return new OpenAIProvider(effectiveConfig);
        }
        if (effectiveConfig.provider == 'anthropic') {
            return new AnthropicProvider(effectiveConfig);
        }
        throw new AgentProviderFactoryException('Unsupported agent model provider: ' + effectiveConfig.provider);
    }

    public class AgentProviderFactoryException extends Exception {}
}
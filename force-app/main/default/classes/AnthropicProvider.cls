public with sharing class AnthropicProvider implements AgentModelProvider {
    private AgentProviderConfig config;

    public AnthropicProvider(AgentProviderConfig config) {
        this.config = config == null ? AgentProviderConfig.defaultConfig() : config;
    }

    public List<AgentEvent> runTurn(AgentTurn turn, AgentToolRegistry registry) {
        return new List<AgentEvent>{
            AgentEvent.status('Anthropic provider selected with model ' + config.model + '.'),
            AgentEvent.error('AnthropicProvider is a placeholder adapter. Add an Anthropic Named Credential and implement the provider event normalizer before enabling it.')
        };
    }
}
@IsTest
private class AgentProviderConfigTest {
    @IsTest
    static void defaultConfig_usesOpenAIGpt55HighReasoning() {
        AgentProviderConfig config = AgentProviderConfig.defaultConfig();

        System.assertEquals('openai', config.provider);
        System.assertEquals('gpt-5.5', config.model);
        System.assertEquals('high', config.reasoningEffort);
        System.assertEquals(4096, config.maxTokens);

        AgentTurn emptyTurn = new AgentTurn();
        System.assertEquals(false, emptyTurn.writeApproved);
    }

    @IsTest
    static void factory_returnsAnthropicPlaceholderWithoutKey() {
        AgentProviderConfig config = AgentProviderConfig.defaultConfig();
        config.provider = 'anthropic';
        config.model = 'claude-placeholder';

        Test.startTest();
        List<AgentEvent> events = AgentProviderFactory.create(config).runTurn(
            new AgentTurn('diagnose this', false),
            new AgentToolRegistry()
        );
        Test.stopTest();

        System.assertEquals(2, events.size());
        System.assertEquals(AgentEventTypes.ERROR, events[1].type);
        System.assert(events[1].message.contains('placeholder'));
    }
}
public with sharing class SalesforceTroubleshootingAgentController {
    @AuraEnabled(cacheable=true)
    public static AgentProviderConfig getDefaultConfig() {
        return AgentProviderConfig.defaultConfig();
    }

    @AuraEnabled
    public static List<AgentEvent> sendMessage(String message, String provider, String model, Boolean writeApproved) {
        AgentProviderConfig config = AgentProviderConfig.defaultConfig();
        config.applyOverrides(provider, model);
        AgentTurn turn = new AgentTurn(message, writeApproved);
        AgentToolRegistry registry = new AgentToolRegistry();
        try {
            return AgentProviderFactory.create(config).runTurn(turn, registry);
        } catch (Exception ex) {
            return new List<AgentEvent>{ AgentEvent.error(ex.getMessage()) };
        }
    }
}
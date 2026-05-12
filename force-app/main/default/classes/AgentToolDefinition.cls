public with sharing class AgentToolDefinition {
    @AuraEnabled public String name { get; set; }
    @AuraEnabled public String description { get; set; }
    @AuraEnabled public String parametersJson { get; set; }
    @AuraEnabled public Boolean isMutating { get; set; }

    public AgentToolDefinition(String name, String description, String parametersJson, Boolean isMutating) {
        this.name = name;
        this.description = description;
        this.parametersJson = parametersJson;
        this.isMutating = isMutating == true;
    }

    public Map<String, Object> toOpenAITool() {
        return new Map<String, Object>{
            'type' => 'function',
            'name' => name,
            'description' => description,
            'parameters' => JSON.deserializeUntyped(parametersJson),
            'strict' => false
        };
    }
}
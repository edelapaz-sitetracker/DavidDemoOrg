public with sharing class AgentTurn {
    @AuraEnabled public String userMessage { get; set; }
    @AuraEnabled public String conversationId { get; set; }
    @AuraEnabled public Boolean writeApproved { get; set; }

    public AgentTurn() {
        writeApproved = false;
    }

    public AgentTurn(String userMessage, Boolean writeApproved) {
        this.userMessage = userMessage;
        this.writeApproved = writeApproved == true;
    }
}
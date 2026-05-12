public with sharing class AgentFinalAnswer {
    @AuraEnabled public String likelyRootCause { get; set; }
    @AuraEnabled public String evidenceGathered { get; set; }
    @AuraEnabled public String proposedFix { get; set; }
    @AuraEnabled public String actionsTaken { get; set; }
    @AuraEnabled public String remainingRisksOrNextSteps { get; set; }
    @AuraEnabled public String rawText { get; set; }

    public static AgentFinalAnswer fromText(String text) {
        AgentFinalAnswer answer = new AgentFinalAnswer();
        answer.rawText = text;
        answer.likelyRootCause = extractSection(text, 'likely root cause');
        answer.evidenceGathered = extractSection(text, 'evidence gathered');
        answer.proposedFix = extractSection(text, 'proposed fix');
        answer.actionsTaken = extractSection(text, 'actions taken');
        answer.remainingRisksOrNextSteps = extractSection(text, 'remaining risks or next steps');
        return answer;
    }

    private static String extractSection(String text, String label) {
        if (String.isBlank(text)) {
            return '';
        }
        String normalized = text.replace('\r\n', '\n');
        List<String> sectionLabels = new List<String>{
            'likely root cause',
            'evidence gathered',
            'proposed fix',
            'actions taken',
            'remaining risks or next steps'
        };
        String lower = normalized.toLowerCase();
        Integer start = lower.indexOf(label);
        if (start < 0) {
            return '';
        }
        Integer afterLabel = lower.indexOf('\n', start);
        if (afterLabel < 0) {
            afterLabel = start + label.length();
        }
        Integer endIndex = normalized.length();
        for (String nextLabel : sectionLabels) {
            if (nextLabel == label) {
                continue;
            }
            Integer candidate = lower.indexOf(nextLabel, afterLabel + 1);
            if (candidate > afterLabel && candidate < endIndex) {
                endIndex = candidate;
            }
        }
        return normalized.substring(afterLabel, endIndex).trim();
    }
}
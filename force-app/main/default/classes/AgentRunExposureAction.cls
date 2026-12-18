public with sharing class AgentRunExposureAction {
    @InvocableMethod(label='Run Exposure Analysis'
        description='Finds supplier sites near the disruption. Geography only, not proof of damage'
        category='DisruptionRadar')
    public static List<AgentResponse> run(List<AgentRequest> requests) {
        List<AgentResponse> out = new List<AgentResponse>();
        for (AgentRequest r : requests) { out.add(AgentSupport.runExposure(r)); }
        return out;
    }
}
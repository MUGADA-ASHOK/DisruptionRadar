public with sharing class AgentRunImpactAction {
    @InvocableMethod(label='Run Impact Analysis'
        description='Recalculates shortages and revenue at risk'
        category='DisruptionRadar')
    public static List<AgentResponse> run(List<AgentRequest> requests) {
        List<AgentResponse> out = new List<AgentResponse>();
        for (AgentRequest r : requests) { out.add(AgentSupport.runImpact(r)); }
        return out;
    }
}
public with sharing class AgentImpactSummaryAction {
    @InvocableMethod(label='Get Impact Summary'
        description='Returns shortages, affected orders and revenue at risk calculated by Salesforce'
        category='DisruptionRadar')
    public static List<AgentResponse> run(List<AgentRequest> requests) {
        List<AgentResponse> out = new List<AgentResponse>();
        for (AgentRequest r : requests) { out.add(AgentSupport.impactSummary(r)); }
        return out;
    }
}